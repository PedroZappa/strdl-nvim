--- Native tabbed sidebar for Strudel editing and reference.
--
-- Renders five sections (patterns, sounds, reference, settings and export)
-- in a non-focusing split with pinned header and footer overlays. The footer
-- keeps the help hint in view even when the window shrinks or the content
-- scrolls. On the reference tab the header also pins the Current row
-- above a separator, so only the catalogue below it scrolls. Pattern and sample listings honour
-- workspace trust; reference and resource data are offline and generated from
-- vendored Strudel docs. Settings edits are
-- validated and session-only, and no row evaluation happens automatically.
-- Hover, preview and guide floats, debounce timers and autocmds are torn down
-- on close and `VimLeavePre`.
---@module 'strdl.sidebar'

local M = {}

local open_float
local close_sound_float
local show_sound_float
local show_synth_float
local show_help_reference
local split_without_resizing_sidebar
local sidebar_left_placement
local sidebar_available_width
local wrap_note
--- Pinned footer helpers for the overlay renderer.
local footer_ui = {}
local state

--- Resize one window to a width without using deprecated option helpers.
--
-- Newer Neovim releases provide `nvim_win_resize`; older ones fall back to an
-- Ex resize executed in the target window. Height is left unchanged.
---@param winid integer Window handle to resize.
---@param width integer New width in columns.
---@return nil Nothing; the function acts through side effects.
---@private
local function set_win_width(winid, width)
  if vim.api.nvim_win_resize then
    vim.api.nvim_win_resize(winid, width, -1)
  else
    vim.fn.win_execute(winid, 'vertical resize ' .. width)
  end
end

local reference = require('strdl.reference')
local dashboard = require('strdl.dashboard')
local eval_module = require('strdl.eval')
local workspace = require('strdl.workspace')
local samples = require('strdl.samples')
local sound_voices = require('strdl.sound_voices')
local config = require('strdl.config')
local audio_devices = require('strdl.audio_devices')
local status_module = require('strdl.status')
local perf = require('strdl.perf')
local events = require('strdl.events')
local ui = require('strdl.ui')

local NAMES = {
  sidebar = 'strdl://sidebar',
  filter = 'strdl://sidebar/filter',
  filetype = 'strdl-sidebar',
  filter_augroup = 'strdl_sidebar_filter',
  augroup = 'strdl_sidebar',
  win_augroup = 'strdl_sidebar_window',
}
-- The footer is drawn in a pinned overlay, so it does not depend on the
-- user's statusline settings and does not follow the content when it scrolls.
-- It carries the help hint; Reset Settings lives only in the Settings section.
local FOOTER_TEXT = ' Press ? for help'
local STOP_STATES = { stopped = true, disconnected = true, absent = true, error = true }
local SECTIONS = { 'patterns', 'sounds', 'reference', 'settings', 'export' }
local SECTION_SET = {}
for _, section in ipairs(SECTIONS) do
  SECTION_SET[section] = true
end
--- Return the tab index of a named section.
--
-- Unknown names fall back to the first section so the tab highlight always
-- points at a valid entry.
---@param name string Section key from `SECTIONS`.
---@return number 1-based index of `name`, or 1.
---@private
local function section_index(name)
  for index, section in ipairs(SECTIONS) do
    if section == name then
      return index
    end
  end
  return 1
end
local DEFAULT_SECTION = 'reference'
local SECTION_INFO = {
  patterns = 'Trusted .strudel and .strdl files under the workspace root and configured snippet roots. Enter opens a file without evaluating it.',
  sounds = 'Local samples, offline synths, display-only network maps, and name-only voice category folders: o toggles a voice folder, / filters it, hover or K shows details, Enter opens a map float or inserts a handle, i inserts the snippet at the code cursor. The bottom row adds a session-only custom map.',
  reference = 'Current word, categorized method catalogue, and resource links. Enter opens detail, i copies an example, / live-filters by name, synonym or tag.',
  settings = 'Configuration values, safe toggles, live runtime status, advisory counters and event schemas. :StrdlConsole shows live console output. No config write or persistence occurs here.',
  export = 'Bounded local view of the configured export directory and WAV/PNG/event gates. Enter on an action delegates to the existing export API; no export happens on open or selection.',
}
local KEY_HELP = {
  { '<Tab>', 'next section' },
  { '<S-Tab>', 'previous section' },
  { '<', 'previous section' },
  { '>', 'next section' },
  { '<Left>/<Right>', 'move between tabs on the top row or between item columns' },
  { '<Down>/j', 'jump to the next useful row, skipping blanks and titles' },
  { '<Up>/k', 'jump to the previous useful row' },
  { '<count>j/k', 'jump that many useful rows' },
  { 'G', 'jump to the last useful row above the footer' },
  { '<CR>', 'confirm the selected tab or open the current row' },
  { 'K', 'show details for the current row' },
  { '?', 'show this key list' },
  { '/', 'live-filter the catalogue by name, synonym or tag' },
  { 'i', 'insert an example or sound snippet at the code cursor' },
  { 'p/P', 'preview the file under the cursor (arrows keep moving)' },
  { 'o', 'toggle a pattern folder, voice category or reference category' },
  { 'h', 'previous reference or sounds item column' },
  { 'l', 'next reference or sounds item column' },
  { 's/S', 'open a pattern or resource in a vertical split' },
  { 'n', 'create a new pattern file in the current folder' },
  { 'd', 'create a new pattern folder in the current folder' },
  { 'N', 'toggle relative line numbers in the sidebar' },
  { 'R', 'refresh the current section' },
  { '+', 'widen the sidebar by 2 columns' },
  { '-', 'narrow the sidebar by 2 columns' },
  { '] / [', 'coarse widen / narrow by 12 columns' },
  { 'm / M', 'minimum / maximum sidebar width' },
  { '<leader>1..4', 'snap to 1, 2, 3 or 4 reference method columns' },
  { '<LeftDrag>', 'resize by dragging the left edge' },
  { 'q', 'dismiss an open float, then close the sidebar' },
  { '<Esc>', 'close the sidebar' },
  { '<LeftMouse>', 'click a section tab, toggle a folder/category or open a reference method' },
}
local SYNTH_NAMES = { 'sine', 'saw', 'triangle', 'square' }
-- Curated from the pinned @strudel/web registerSynthSounds list (ADR-0030):
-- oscillator voices need no sample files. The bundled reference documents
-- sine/saw/square as signal *functions*, which is a different thing, so this
-- table describes the voices without reusing those entries.
local SYNTH_INFO = {
  sine = {
    waveform = 'sine oscillator',
    aliases = 'sin -> sine',
    example = 'note("<c4 e4 g4 e4>").s("sine")',
  },
  saw = {
    waveform = 'sawtooth oscillator',
    aliases = 'saw -> sawtooth',
    example = 'note("<c4 e4 g4 e4>").s("saw")',
  },
  triangle = {
    waveform = 'triangle oscillator',
    aliases = 'tri -> triangle',
    example = 'note("<c4 e4 g4 e4>").s("triangle")',
  },
  square = {
    waveform = 'square oscillator',
    aliases = 'sqr -> square',
    example = 'note("<c4 e4 g4 e4>").s("square")',
  },
}
-- Registered by the hidden page (runtime-helper/public/index.html) under
-- ADR-0031. Shared with the samples picker; the plugin never fetches them.
local SAMPLE_MAPS_MODULE = require('strdl.sample_maps')
local LIMITS = {
  recent_evals = 3,
  sounds = 32,
  custom_maps = 16,
  voice_folders = 11,
  voices_per_folder = 24,
  voice_subfolders = 80,
  tree_lines = 80,
  preview_lines = 60,
}
M.MAX_VOICE_SUBFOLDERS = LIMITS.voice_subfolders
-- Reference methods use as many columns as stay readable in the sidebar, up
-- to four; a narrow sidebar falls back to a single column with full names.
local METHOD_LEFT_COL = 4
local MIN_METHOD_COL_WIDTH = 22
local METHOD_COL_GAP = 2
local MAX_METHOD_COLS = 4
-- The minimum is owned by config so setup validation and live resizing agree.
local MIN_WIDTH = config.MIN_SIDEBAR_WIDTH
local GLYPHS = {
  dir_open = '▾', dir_closed = '▸', folder = '󰉋', file = '🌀',
  sample = '󱑽', separator = '─',
}
local ASCII_GLYPHS = {
  dir_open = '-', dir_closed = '+', folder = '[+]', file = '*',
  sample = '*', separator = '-',
}
local NS = {
  hover = vim.api.nvim_create_namespace('strdl_sidebar_hover'),
  code = vim.api.nvim_create_namespace('strdl_sidebar_code'),
  field = vim.api.nvim_create_namespace('strdl_sidebar_fields'),
  icon = vim.api.nvim_create_namespace('strdl_sidebar_icons'),
}
local GIT_HL = { M = 'StrdlGitModified', A = 'StrdlGitAdded', ['?'] = 'StrdlGitUntracked' }
--- Define git marker highlight groups as theme-linked defaults.
--
-- Delegates to `strdl.highlights` so user themes win.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_git_highlight()
  require('strdl.highlights').ensure({ 'StrdlGitModified', 'StrdlGitAdded', 'StrdlGitUntracked' })
end

--- Resolve a tree glyph for the current encoding.
--
-- Uses Unicode glyphs under UTF-8 and an ASCII fallback otherwise; an
-- unknown name is returned verbatim.
---@param name string Glyph key such as `dir_open` or `file`.
---@return string Glyph suited to `vim.o.encoding`.
---@private
local function glyph(name)
  local unicode = vim.o.encoding == 'utf-8' and state.icons ~= false
  local set = unicode and GLYPHS or ASCII_GLYPHS
  return set[name] or name
end

--- Define the hover title highlight as a theme-linked default.
--
-- Safe to call repeatedly; existing user highlights are preserved.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_hover_highlight()
  require('strdl.highlights').ensure({ 'StrdlHoverTitle' })
end

--- Define the comment highlight used by wrapped code floats.
--
-- Wrapped comment rows no longer start with `//`, so parser captures alone
-- would colour their continuations like code. Links to `Comment` through
-- `strdl.highlights` so the active theme wins; safe to call repeatedly.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_comment_highlight()
  require('strdl.highlights').ensure({ 'StrdlFloatComment' })
end

--- Define all sidebar and float highlight groups as theme-linked defaults.
--
-- Covers headers, selected and unselected tabs, separators, folders, filters,
-- fields, console keys, footer and float labels. Every group links to a
-- standard Neovim highlight group via `strdl.highlights` with `default = true`
-- so the active colorscheme and user overrides win.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_ui_highlight()
  require('strdl.highlights').ensure()
end

-- Titles and sub-headings share the same treatment in every float, whether it
-- is a hover preview (markdown) or a detail/help/example buffer (plain text).
--- Highlight markdown-style titles in a float buffer.
--
-- Applies `StrdlHoverTitle` to `# ` lines and `StrdlFloatHeader` to `## `
-- lines using extmarks. Ensures the highlight groups first.
---@param bufnr bufnr Float buffer to mark.
---@param lines string[] Lines currently displayed in the buffer.
---@private
---@return nil Nothing; the function acts through side effects.
local function apply_float_highlights(bufnr, lines)
  ensure_ui_highlight()
  ensure_hover_highlight()
  for index, line in ipairs(lines) do
    local group
    if line:match('^# ') then
      group = 'StrdlHoverTitle'
    elseif line:match('^## ') then
      group = 'StrdlFloatHeader'
    end
    if group then
      vim.api.nvim_buf_set_extmark(bufnr, NS.hover, index - 1, 0, {
        end_col = #line, hl_group = group,
      })
    end
  end
end

-- Examples are Strudel code even when they sit inside a prose float. Parse
-- just those lines in a scratch buffer with the pinned parser, then replay the
-- query captures as extmarks on the displayed lines. Without a parser the text
-- stays plain, exactly like a normal .strudel buffer.
--- Locate the example code lines inside a documentation float.
--
-- For prose docs, returns the range after `## Examples`; for sound floats,
-- only the lines up to the blank line after `## Example`. Returns nil when no
-- example heading exists.
---@param lines string[] Rendered float lines.
---@return number|nil First example line, or nil.
---@return number|nil Last example line, or nil.
---@private
local function example_line_range(lines)
  for index, line in ipairs(lines) do
    if line == '## Examples' then
      return index + 1, #lines
    elseif line == '## Example' then
      -- Sound floats carry one short snippet followed by prose; only the
      -- code lines up to the next blank line should be parsed as Strudel.
      local last = index + 1
      while last <= #lines and lines[last] ~= '' do
        last = last + 1
      end
      return index + 1, math.max(index + 1, last - 1)
    end
  end
  return nil
end

--- Syntax-highlight embedded Strudel examples in a float.
--
-- Parses the example lines in a throwaway buffer with the pinned parser and
-- highlights queries, then replays captures as extmarks on the display buffer.
-- A missing parser, query or parse result leaves the text plain; the scratch
-- buffer is always deleted.
---@param bufnr bufnr Float buffer to mark.
---@param lines string[] Rendered float lines.
---@param first number|nil First example line.
---@param last number|nil Last example line.
---@param comment_rows table|nil Set of wrapped rows belonging to comment lines; those rows stay comment-coloured.
---@private
---@return nil Nothing; the function acts through side effects.
local function apply_example_highlights(bufnr, lines, first, last, comment_rows)
  if not first or not last or first > last or first > #lines then
    return
  end
  local ok, ts = pcall(require, 'strdl.ts')
  if not ok then
    return
  end
  local scratch = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(scratch, 0, -1, false,
    vim.list_slice(lines, first, math.min(last, #lines)))
  vim.bo[scratch].filetype = 'strudel'
  pcall(ts.start, scratch)
  local parser_ok, parser = pcall(vim.treesitter.get_parser, scratch, 'strudel')
  local query_ok, query = pcall(vim.treesitter.query.get, 'strudel', 'highlights')
  if parser_ok and parser and query_ok and query then
    local parsed_ok, trees = pcall(parser.parse, parser)
    local tree = parsed_ok and trees and trees[1] or nil
    if tree then
      local iter_ok, iterator = pcall(query.iter_captures, query, tree:root(), scratch, 0, -1)
      if iter_ok then
        for match_id, node, metadata in iterator do
          local capture = query.captures[match_id]
          if capture then
            local srow, scol, erow, ecol = node:range()
            if srow >= 0 and erow + first <= last + 1 then
              local row = srow + first - 1
              -- A wrapped comment continuation has no `//`, so the parser can
              -- mistake it for code. Keep those rows comment-coloured instead.
              if not (comment_rows and comment_rows[row]) then
                pcall(vim.api.nvim_buf_set_extmark, bufnr, NS.code, row, scol, {
                  end_row = erow + first - 1,
                  end_col = ecol,
                  hl_group = '@' .. capture,
                  -- Outrank the float's markdown highlights; keep query priority.
                  priority = 200 + (tonumber(metadata and metadata.priority) or 0),
                })
              end
            end
          end
        end
      end
    end
  end
  if comment_rows and next(comment_rows) ~= nil then
    ensure_comment_highlight()
    for row in pairs(comment_rows) do
      if row >= first - 1 and row <= last then
        pcall(vim.api.nvim_buf_set_extmark, bufnr, NS.code, row, 0, {
          end_col = #(lines[row + 1] or ''), hl_group = 'StrdlFloatComment', priority = 400,
        })
      end
    end
  end
  vim.api.nvim_buf_delete(scratch, { force = true })
end

--- Locate the typed argument lines in a documentation float.
--
-- Starts after `## Arguments` and ends at the next heading or a `Returns`,
-- `Synonyms:` or `source:` line. Returns nil when the heading is absent.
---@param lines string[] Rendered float lines.
---@return number|nil First argument line, or nil.
---@return number|nil Last argument line, or nil.
---@private
local function argument_line_range(lines)
  local first
  for index, line in ipairs(lines) do
    if line == '## Arguments' then
      first = index + 1
      break
    end
  end
  if not first then
    return nil
  end
  local last = #lines
  for index = first, #lines do
    local line = lines[index]
    if line:match('^## ') or line:find('^Returns ', 1)
      or line:find('^Synonyms: ', 1) or line:find('^source:', 1) then
      last = index - 1
      break
    end
  end
  return first, last
end

-- "  name : type - description": colour only the key and type, leaving the
-- description plain. Keys may be dotted (e.g. "options.onSchedule" in the
-- REPL reference). The legacy v1 layout ("name: description") has no type
-- and is deliberately left alone.
--- Highlight typed argument keys and types in a float.
--
-- Matches indented `name : type - description` rows and colours only the key
-- and type. Legacy `name: description` rows are deliberately left alone.
---@param bufnr bufnr Float buffer to mark.
---@param lines string[] Rendered float lines.
---@param first number|nil First argument line.
---@param last number|nil Last argument line.
---@private
---@return nil Nothing; the function acts through side effects.
local function apply_argument_highlights(bufnr, lines, first, last)
  if not first or not last or first > last or first > #lines then
    return
  end
  ensure_ui_highlight()
  for row = first, math.min(last, #lines) do
    local line = lines[row]
    local indent, key = line:match('^(%s*)([%w_.]+)%s+:%s+')
    if key then
      local rest = line:sub(#indent + #key + 1):gsub('^%s+:%s+', ''):gsub('%s+$', '')
      local type_text = rest:match('^(.-)%s+%-%s+') or rest
      local type_start = type_text ~= ''
        and line:find(type_text, #indent + #key + 1, true) or nil
      if type_start then
        local key_start = #indent
        vim.api.nvim_buf_set_extmark(bufnr, NS.field, row - 1, key_start, {
          end_col = key_start + #key, hl_group = 'StrdlFloatArgKey',
        })
        vim.api.nvim_buf_set_extmark(bufnr, NS.field, row - 1, type_start - 1, {
          end_col = type_start - 1 + #type_text, hl_group = 'StrdlFloatArgType',
        })
      end
    end
  end
end

-- Put the entry's tags on the title line, right-aligned to the float's inner
-- width. If they cannot fit, the original two lines are kept.
--- Right-align an entry's tags onto its title line when they fit.
--
-- Keeps the original two lines when the title does not start with `# `, the
-- tags are missing, or the combined line would exceed `width`. Otherwise
-- returns a copy with the tags merged and the second line removed.
---@param lines string[] Rendered float lines.
---@param width number Available inner width in bytes.
---@return string[] Lines with tags merged when possible.
---@return string|nil The merged tag string, or nil when unchanged.
---@private
local function merge_title_tags(lines, width)
  local name = (lines[1] or ''):match('^# (.+)$')
  if not name then
    return lines
  end
  local entry = reference.lookup(name)
  if not entry or type(entry.tags) ~= 'table' or #entry.tags == 0 then
    return lines
  end
  local tags = table.concat(entry.tags, ', ')
  if lines[2] ~= tags then
    return lines
  end
  local padding = math.max(2, width - #lines[1] - #tags)
  if #lines[1] + padding + #tags > width then
    return lines
  end
  local merged = vim.deepcopy(lines)
  merged[1] = lines[1] .. string.rep(' ', padding) .. tags
  table.remove(merged, 2)
  return merged, tags
end

--- Highlight merged tags on a float's title line.
--
-- Applies `StrdlFloatTag` to the right-aligned tag string. A nil tag list or
-- a missing substring is a no-op.
---@param bufnr bufnr Float buffer to mark.
---@param lines string[] Rendered float lines.
---@param tags string|nil Tag string returned by `merge_title_tags`.
---@private
---@return nil Nothing; the function acts through side effects.
local function apply_tag_highlights(bufnr, lines, tags)
  if not tags then
    return
  end
  local line = lines[1] or ''
  local start = line:find(tags, 1, true)
  if not start then
    return
  end
  ensure_ui_highlight()
  vim.api.nvim_buf_set_extmark(bufnr, NS.field, 0, start - 1, {
    end_col = #line, hl_group = 'StrdlFloatTag', priority = 300,
  })
end

--- Highlight `Returns ...` labels in a float.
--
-- Colours the label with `StrdlFloatArgKey` and the value with
-- `StrdlFloatArgType` on every matching line.
---@param bufnr bufnr Float buffer to mark.
---@param lines string[] Rendered float lines.
---@private
---@return nil Nothing; the function acts through side effects.
local function apply_return_highlights(bufnr, lines)
  ensure_ui_highlight()
  for index, line in ipairs(lines) do
    local value = line:match('^Returns (.+)$')
    if value then
      vim.api.nvim_buf_set_extmark(bufnr, NS.field, index - 1, 0, {
        end_col = #line - #value - 1, hl_group = 'StrdlFloatArgKey',
      })
      vim.api.nvim_buf_set_extmark(bufnr, NS.field, index - 1, #line - #value, {
        end_col = #line, hl_group = 'StrdlFloatArgType',
      })
    end
  end
end

-- Float docs mix prose with labelled fields such as "Config path: ...",
-- "Type: ...", "Synonyms: ..." and "Waveform: ...". Colour only the label,
-- using the same key highlight as the sidebar's own key/value rows, and leave
-- the value plain. Typed arguments and example code have dedicated
-- highlighters, so callers pass their row ranges in `skip` to avoid marking
-- those lines twice.
--
-- The colon must directly follow the key, so "  name : type - description"
-- argument rows and prose such as "Then :StrdlEval ..." stay untouched.
--- Highlight documentation labels without colouring their values.
--
-- Matches `key: value` and trailing `key:` lines with the colon directly after
-- the key, so argument rows and command prose are untouched. Row ranges listed
-- in `skip` are ignored to avoid double-marking typed fields and examples.
-- Shared with the reference picker preview.
---@param bufnr bufnr Float buffer to mark.
---@param lines string[] Rendered float lines.
---@param skip table[]|nil List of `{ first, last }` row ranges to skip.
---@private
---@return nil Nothing; the function acts through side effects.
local function apply_key_value_highlights(bufnr, lines, skip)
  ensure_ui_highlight()
  for index, line in ipairs(lines) do
    local skipped = false
    for _, range in ipairs(skip or {}) do
      if range[1] and range[2] and index >= range[1] and index <= range[2] then
        skipped = true
        break
      end
    end
    if not skipped then
      -- A narrow float can wrap the value onto the next line, leaving the
      -- label alone, so accept both "key: value" and a trailing "key:".
      local indent, key = line:match('^(%s*)([%a][%w_%.%-%s]-[%w_%.%-]):%s+')
      if not key then
        indent, key = line:match('^(%s*)([%a][%w_%.%-%s]-[%w_%.%-]):$')
      end
      if key then
        local start = #indent
        vim.api.nvim_buf_set_extmark(bufnr, NS.field, index - 1, start, {
          end_col = start + #key, hl_group = 'StrdlConsoleKey',
        })
      end
    end
  end
end

-- Shared with the reference picker preview so the same documentation reads
-- the same way in every float.
M.highlight_key_values = apply_key_value_highlights

--- Highlight the example code block of a shared documentation preview.
--
-- Finds the `Examples` or `examples:` heading and replays pinned Tree-sitter
-- captures on the code lines below it. Text stays plain when no parser or
-- captures are available. Shared with the reference picker preview so its
-- examples match every other documentation float.
---@param bufnr number Preview buffer to mark.
---@param lines string[] Rendered preview lines.
---@see strdl.reference_picker
---@return nil Nothing; the function acts through side effects.
function M.highlight_examples(bufnr, lines)
  local first
  for index, line in ipairs(lines) do
    if line == 'Examples' or line == 'examples:' then
      first = index + 1
      break
    end
  end
  if first and first <= #lines then
    apply_example_highlights(bufnr, lines, first, #lines)
  end
end

--- Highlight a range of Strudel code lines in a float buffer.
--
-- Replays pinned Tree-sitter captures as extmarks over the given 1-based line
-- range. The lines are read from the buffer itself so a float that wrapped or
-- merged its source rows cannot shift the marked range. Text stays plain when
-- no parser or captures are available. Used by the file preview so pattern
-- source reads like a normal Strudel buffer.
---@param bufnr number Float buffer to mark.
---@param first number First code line, 1-based.
---@param last number Last code line, 1-based.
---@param comment_rows table|nil Set of wrapped comment rows to keep plain.
---@see strdl.sidebar.highlight_examples
---@return nil Nothing; the function acts through side effects.
function M.highlight_code(bufnr, first, last, comment_rows)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  apply_example_highlights(bufnr, lines, first, last, comment_rows)
end

-- Guide floats are plain prose, so the shared float highlighter leaves their
-- technical tokens unstyled. Mark the few patterns a reader scans for: the
-- title, numbered steps, commands, widget calls, dotted identifiers and quoted
-- literals. All groups are overridable: the existing helpers define them with
-- `default = true`.
--- Mark one pattern's matches on a guide float line.
--
-- Walks non-overlapping matches of `pattern` and marks each span in the field
-- namespace. With `capture`, only the first parenthesised sub-match is marked
-- (used for a step's number and the `q` in `Press q or <Esc>`); otherwise the
-- whole match is marked.
---@param bufnr bufnr Guide float buffer.
---@param row number Zero-based buffer row.
---@param line string Buffer line to scan.
---@param pattern string Lua pattern whose match is highlighted.
---@param group string Highlight group name.
---@param capture boolean|nil Whether to mark the first sub-match only.
---@private
---@return nil Nothing; the function acts through side effects.
local function mark_guide_pattern(bufnr, row, line, pattern, group, capture)
  local from = 1
  while from <= #line do
    local start, finish, first = line:find(pattern, from)
    if not start then
      return
    end
    local token = capture and first or line:sub(start, finish)
    local token_start = type(token) == 'string' and line:find(token, start, true) or nil
    if token_start then
      vim.api.nvim_buf_set_extmark(bufnr, NS.field, row, token_start - 1, {
        end_col = token_start - 1 + #token, hl_group = group,
      })
    end
    from = finish + 1
  end
end

--- Highlight a plain-text guide float for easier reading.
--
-- Colours the leading title block (including wrapped rows) as a title, leading
-- step numbers and `:Command`/`_widget` tokens as keys, and dotted identifiers,
-- whole `<leader>` shortcut sequences and quoted literals as values. Never
-- changes buffer text; extmarks go into the hover and field namespaces.
---@param bufnr bufnr Guide float buffer.
---@note Side effect: sets buffer extmarks and may define default highlight groups.
---@private
---@return nil Nothing; the function acts through side effects.
local function highlight_guide(bufnr)
  ensure_ui_highlight()
  ensure_hover_highlight()
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  -- The leading block is the title. Wrapping can split it over several rows,
  -- so mark all of them until the first blank row and scan only the prose that
  -- follows for technical tokens.
  local title_last = 0
  for index, line in ipairs(lines) do
    if line:match('%S') then
      title_last = index
    elseif title_last > 0 then
      break
    end
  end
  for index = 1, title_last do
    vim.api.nvim_buf_set_extmark(bufnr, NS.hover, index - 1, 0, {
      end_col = #lines[index], hl_group = 'StrdlHoverTitle',
    })
  end
  for index = title_last + 1, #lines do
    local row, line = index - 1, lines[index]
    -- Quoted literals are applied last so they win over dotted identifiers
    -- inside quotes, e.g. "vim.ui.img".
    mark_guide_pattern(bufnr, row, line, '^%s*(%d+%.)', 'StrdlConsoleKey', true)
    mark_guide_pattern(bufnr, row, line, ':%a[%w]*', 'StrdlConsoleKey')
    mark_guide_pattern(bufnr, row, line, '_%a[%w]*', 'StrdlConsoleKey')
    mark_guide_pattern(bufnr, row, line, '%a[%w_]*%.[%w_%.]+', 'StrdlConsoleSubKey')
    -- Include the keys after a leader token so "<leader>sE" is marked as one
    -- shortcut instead of colouring "<leader>" and leaving "sE" plain.
    mark_guide_pattern(bufnr, row, line, '<%a+>[%w]*', 'StrdlConsoleSubKey')
    mark_guide_pattern(bufnr, row, line, 'Press (%a) or', 'StrdlConsoleKey', true)
    mark_guide_pattern(bufnr, row, line, '"[^"]*"', 'StrdlFloatArgType')
  end
end

--- Highlight key labels in a float's instruction lines.
--
-- Colours whole-token occurrences of the given keys with `StrdlConsoleKey`.
-- Tokens must be bounded by non-word characters, so the `y` in `you` stays
-- plain. Intended for floats whose text carries key hints rather than docs.
---@param bufnr bufnr Float buffer to mark.
---@param tokens string[] Exact key labels to colour, e.g. `{ 'q', '<Esc>' }`.
---@note Side effect: sets extmarks in the field namespace.
---@private
---@return nil Nothing; the function acts through side effects.
local function highlight_float_keys(bufnr, tokens)
  ensure_ui_highlight()
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    for _, token in ipairs(tokens) do
      local from = 1
      while from <= #line do
        local start = line:find(token, from, true)
        if not start then
          break
        end
        local finish = start + #token - 1
        local before = line:sub(start - 1, start - 1)
        local after = line:sub(finish + 1, finish + 1)
        if not before:match('[%w_]') and not after:match('[%w_]') then
          vim.api.nvim_buf_set_extmark(bufnr, NS.field, index - 1, start - 1, {
            end_col = finish, hl_group = 'StrdlConsoleKey',
          })
        end
        from = finish + 1
      end
    end
  end
end

--- Open a local guide about the inline image backend.
--
-- Opens a read-only, syntax-coloured float beside the sidebar explaining
-- Kitty-protocol and `vim.ui.img` requirements. No backend is installed,
-- probed or changed.
---@see strdl.sidebar.open_float
---@private
---@return nil Nothing; the function acts through side effects.
local function show_image_help()
  local winid = open_float({
    'strdl.nvim inline image backend',
    '',
    'Visual frames are image-only and inline. There is no text fallback,',
    'alternate backend, or visual window.',
    '',
    '1. Inline visuals need Neovim 0.13+; strdl.nvim installs nothing.',
    '2. Use a Kitty-protocol terminal; :checkhealth vim.health confirms support.',
    '3. In tmux, set -g allow-passthrough on; strdl wraps its own image sends.',
    '4. strdl.nvim defaults visual.inline.image_backend to "vim.ui.img".',
    '5. :checkhealth strdl reports the backend and current image-only mode.',
    '',
    'Then :StrdlEval a pattern with _pianoroll() or _animate({ smear: 0.5 }).',
    'Without a working backend, one notice is shown and zero visuals are drawn.',
    '',
    'Press q or <Esc> to return to the Strudel sidebar.',
  }, nil, 'strdl://image-backend', sidebar_left_placement, sidebar_available_width())
  if winid and vim.api.nvim_win_is_valid(winid) then
    highlight_guide(vim.api.nvim_win_get_buf(winid))
  end
end

--- Open a local guide about inline visuals.
--
-- Opens a read-only, syntax-coloured float beside the sidebar listing supported
-- graphics calls and noting there is no text fallback or visual window. Purely
-- informational.
---@private
---@return nil Nothing; the function acts through side effects.
local function show_visual_help()
  local winid = open_float({
    'strdl.nvim inline visuals',
    '',
    'Write a graphics call in a .strudel buffer and evaluate it, for example:',
    '  note("c4 e4 g4")._pianoroll()',
    'The hidden page renders a real @strudel/draw canvas frame and vim.ui.img',
    'places the PNG below its source line.',
    '',
    'Implemented calls: _pianoroll, _punchcard, _spiral, _pitchwheel, _scope,',
    '_spectrum, and the plugin-specific _animate.',
    'There is no text fallback or visual window; :checkhealth strdl reports the',
    'image backend. See docs/VISUAL_MATRIX.md for the manual coverage matrix.',
    '',
    'Press q or <Esc> to return to the Strudel sidebar.',
  }, nil, 'strdl://visuals', sidebar_left_placement, sidebar_available_width())
  if winid and vim.api.nvim_win_is_valid(winid) then
    highlight_guide(vim.api.nvim_win_get_buf(winid))
  end
end

--- Open the plugin info report as a guide float beside the sidebar.
--
-- Renders `strdl.api.info_lines` in a read-only, focusable float with the same
-- placement and highlighting as the other sidebar guides. Describes the code
-- window's buffer rather than the sidebar, evaluates nothing and leaves the
-- sidebar current so q returns to it.
---@return boolean True when the guide float opened.
---@private
local function show_info_guide()
  local api = require('strdl.api')
  local info = api.info()
  local code_win = state.origin_win
  if type(code_win) == 'number' and vim.api.nvim_win_is_valid(code_win)
    and code_win ~= state.winid then
    local bufnr = vim.api.nvim_win_get_buf(code_win)
    if vim.api.nvim_buf_is_valid(bufnr) then
      info.buffer = bufnr
      info.filetype = vim.bo[bufnr].filetype
    end
  end
  local lines = api.info_lines(info)
  -- Separate the title from the report so the guide highlighter treats only
  -- the first row as a title and leaves the fields as prose.
  table.insert(lines, 2, '')
  lines[#lines + 1] = ''
  lines[#lines + 1] = 'Press q or <Esc> to return to the Strudel sidebar.'
  local winid = open_float(lines, nil, 'strdl://sidebar/info',
    sidebar_left_placement, sidebar_available_width())
  if winid and vim.api.nvim_win_is_valid(winid) then
    highlight_guide(vim.api.nvim_win_get_buf(winid))
  end
  return winid ~= nil
end

--- Open the dashboard report as a guide float beside the sidebar.
--
-- Renders `strdl.dashboard.lines()` in a read-only, focusable float with the
-- same placement and highlighting as the other sidebar guides. Shows the same
-- session and runtime state as `:Strdl`, emits no notification, evaluates
-- nothing and leaves the sidebar current so q returns to it.
---@return boolean True when the guide float opened.
---@private
local function show_dashboard_guide()
  local lines = vim.deepcopy(dashboard.lines())
  lines[#lines + 1] = ''
  lines[#lines + 1] = 'Press q or <Esc> to return to the Strudel sidebar.'
  local winid = open_float(lines, nil, 'strdl://sidebar/dashboard',
    sidebar_left_placement, sidebar_available_width())
  if winid and vim.api.nvim_win_is_valid(winid) then
    highlight_guide(vim.api.nvim_win_get_buf(winid))
  end
  return winid ~= nil
end

--- Open the command and shortcut cheatsheet as a guide float beside the sidebar.
--
-- Renders `strdl.tutorial.lines()` in a read-only, focusable float with the
-- same placement and highlighting as the other sidebar guides. Shows the same
-- cheatsheet as `:StrdlTutorial`, evaluates nothing and leaves the sidebar
-- current so q returns to it.
---@return boolean True when the guide float opened.
---@private
local function show_tutorial_guide()
  local tutorial = require('strdl.tutorial')
  local lines = vim.deepcopy(tutorial.lines())
  lines[#lines + 1] = ''
  lines[#lines + 1] = 'Press q or <Esc> to return to the Strudel sidebar.'
  local winid = open_float(lines, nil, 'strdl://sidebar/tutorial',
    sidebar_left_placement, sidebar_available_width())
  if winid and vim.api.nvim_win_is_valid(winid) then
    highlight_guide(vim.api.nvim_win_get_buf(winid))
  end
  return winid ~= nil
end

local RESOURCES = {
  { label = 'Tutorial', command = 'StrdlTutorial', action = show_tutorial_guide },
  { label = 'Dashboard', command = 'Strdl', action = show_dashboard_guide },
  { label = 'Snippets', command = 'StrdlSnippets' },
  { label = 'Samples', command = 'StrdlSamples' },
  { label = 'Inline visuals', action = show_visual_help },
  { label = 'Info and health', command = 'StrdlInfo', action = show_info_guide },
  { label = 'Image backend setup', action = show_image_help },
  { label = 'Help reference', command = 'HelpReference', action = function() show_help_reference() end },
}

state = {
  enabled = false,
  auto_open = true,
  width = 54,
  follow_cursor = true,
  section = DEFAULT_SECTION,
  pinned = nil,
  filter = '',
  winid = nil,
  header_win = nil,
  footer_win = nil,
  footer_buf = nil,
  bufnr = nil,
  augroup = nil,
  win_augroup = nil,
  lines = {},
  entry_at = {},
  method_cells = {},
  resource_at = {},
  file_at = {},
  sound_at = {},
  sound_meta_at = {},
  sound_cells_at = {},
  node_cells_at = {},
  sound_win = nil,
  preview_sound = nil,
  git_status_root = nil,
  git_status_at = 0,
  git_status = nil,
  git_status_ttl_ms = 1000,
  custom_maps = {},
  toggle_at = {},
  setting_at = {},
  repl_expanded = false,
  repl_hide_actions = false,
  repl_zen = false,
  node_at = {},
  icon_at = {},
  marker_at = {},
  key_at = {},
  expanded = {},
  icons = true,
  origin_win = nil,
  tab_spans = {},
  tab_rows = {},
  tab_line = nil,
  tab_index = 1,
  hover_win = nil,
  hover_timer = nil,
  preview_win = nil,
  preview_buf = nil,
  preview_path = nil,
  word_win = nil,
  word_augroup = nil,
  word_close_buf = nil,
  word_mapped_keys = nil,
  debounce = nil,
  filter_win = nil,
  filter_buf = nil,
  filter_augroup = nil,
  filter_previous = '',
  filter_closing = false,
  filter_edited = false,
  header_last = 2,
  reference_first_row = nil,
}

-- The content split keeps relative numbers on by default and does not wrap, so
-- its four-column number gutter clips rows laid out at the full window width.
--- Return the usable text width of the sidebar content window.
--
-- Uses the live number gutter when the window is open; before it exists, or
-- when the screen position is unavailable, reserves the default four columns.
-- Pinned header and footer floats have no gutter and keep the full width.
---@return number Usable text columns, at least 1.
---@private
function M.content_width()
  local width = math.max(1, state.width)
  local win = state.winid
  if type(win) ~= 'number' or not vim.api.nvim_win_is_valid(win) then
    return math.max(1, width - 4)
  end
  local statuscolumn = vim.wo[win].statuscolumn
  local custom_numbers = type(statuscolumn) == 'string' and statuscolumn ~= ''
  if not (vim.wo[win].number or vim.wo[win].relativenumber or custom_numbers) then
    return width
  end
  local pos = vim.fn.win_screenpos(win)
  local text = vim.fn.screenpos(win, 1, 1)
  if type(pos) == 'table' and type(text) == 'table'
    and pos[2] > 0 and text.col > 0 then
    local gutter = text.col - pos[2]
    if gutter > 0 then
      return math.max(1, width - gutter)
    end
  end
  return math.max(1, width - 4)
end

-- Resource guides open left of the sidebar so the sidebar stays visible while
-- they are focused. The width is capped at the code area beside the sidebar.
--- Return the sidebar window's screen column.
--
-- Falls back to `vim.o.columns` when the window has no valid screen position,
-- so placement helpers still produce usable geometry.
---@return number 1-based screen column of the sidebar.
---@private
local function sidebar_screen_col()
  local screen = vim.fn.win_screenpos(state.winid)
  return type(screen) == 'table' and type(screen[2]) == 'number'
    and screen[2] or vim.o.columns
end

--- Return the usable width left of the sidebar for guide floats.
--
-- Caps at the code area beside the sidebar with a minimum of 20 columns.
---@return number Available width in columns.
---@private
sidebar_available_width = function()
  return math.max(20, sidebar_screen_col() - 2)
end

--- Build a float geometry placed to the left of the sidebar.
--
-- Clamps the requested width to the available space and centers the float
-- vertically. Guides open here so the sidebar stays visible while focused.
---@param width number Requested float width.
---@param height number Requested float height.
---@return table Editor-relative float configuration.
---@private
sidebar_left_placement = function(width, height)
  local sidebar_col = sidebar_screen_col()
  width = math.max(8, math.min(width, sidebar_available_width()))
  return {
    relative = 'editor',
    row = math.max(0, math.floor((vim.o.lines - height) / 2)),
    col = math.max(0, sidebar_col - width - 1),
    width = width,
    height = height,
    border = 'rounded',
    focusable = true,
    style = 'minimal',
  }
end

local close_hover
local reference_detail_lines
local hover_reference_only

--- Close the file preview float and clear its state.
--
-- Validity checks and `pcall` make repeated closing safe. Clears the window,
-- buffer and path fields without touching the sidebar itself.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function close_preview()
  if type(state.preview_win) == 'number' and vim.api.nvim_win_is_valid(state.preview_win) then
    pcall(vim.api.nvim_win_close, state.preview_win, true)
  end
  state.preview_win = nil
  state.preview_buf = nil
  state.preview_path = nil
  state.preview_sound = nil
end

-- Optional nvim-web-devicons integration: never installed or required by the
-- plugin. Any lookup failure keeps the built-in glyph so rendering stays local.
--- Resolve an optional nvim-web-devicons icon.
--
-- The plugin never installs devicons. Any lookup failure, missing module or
-- disabled `state.icons` keeps the built-in fallback, so rendering stays local.
-- The module is resolved at most once per `M.build()` and cached in
-- `state.devicons` so hundreds of reference rows do not each trigger Lua module
-- resolution.
---@param name string File or directory name.
---@param extension string|nil File extension.
---@param default boolean Whether devicons may use its generic default icon.
---@param fallback string Built-in glyph when no override is found.
---@return string Icon to display.
---@return string|nil Highlight group for the icon.
---@private
local function devicon(name, extension, default, fallback)
  if state.icons == false then
    return fallback, nil
  end
  local devicons = state.devicons
  if devicons == nil then
    local ok, mod = pcall(require, 'nvim-web-devicons')
    devicons = ok and type(mod) == 'table'
      and type(mod.get_icon) == 'function' and mod or false
    state.devicons = devicons
  end
  if not devicons then
    return fallback, nil
  end
  local found, icon, hl = pcall(devicons.get_icon, name, extension, { default = default })
  if not found or type(icon) ~= 'string' or icon == '' then
    return fallback, nil
  end
  if type(hl) ~= 'string' or hl == '' then
    hl = nil
  end
  return icon, hl
end

--- Resolve a pattern file icon with a strict devicons lookup.
--
-- Disables devicons' generic default so the built-in swirl is not hidden by a
-- generic file icon; a real user override still wins.
---@param name string File name.
---@param extension string|nil File extension.
---@return string Icon glyph.
---@return string|nil Icon highlight group.
---@private
local function file_icon(name, extension)
  -- Strict lookup: devicons has no strudel entry, so its generic default file
  -- icon would otherwise hide the built-in swirl. A real user override wins.
  return devicon(name, extension, false, glyph('file'))
end

-- devicons has no standard folder entry, so a user override is looked up
-- strictly; otherwise the built-in folder glyph is used.
--- Resolve a folder icon with a strict devicons lookup.
--
-- Falls back to the built-in folder glyph when no user override exists.
---@return string Folder icon glyph.
---@return string|nil Icon highlight group.
---@private
local function folder_icon()
  return devicon('folder', nil, false, glyph('folder'))
end

--- Gate sidebar actions on the master enable flag.
--
-- Emits a WARN notice once per call when disabled instead of opening windows.
---@return boolean True when the sidebar is enabled.
---@private
local function ensure_enabled()
  if not state.enabled then
    vim.notify('strdl.nvim: enable reference.sidebar.enable to use the sidebar',
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  return true
end

-- vim.defer_fn can return a uv timer handle rather than a numeric timer id.
--- Stop and close a deferred-call timer handle.
--
-- Accepts both numeric `vim.fn.timer` ids and the userdata handles returned by
-- `vim.defer_fn`. All calls are protected so stale handles are harmless.
---@param handle number|userdata|nil Timer handle to stop.
---@return nil Always nil, suitable for clearing a state field.
---@private
local function stop_timer(handle)
  if type(handle) == 'number' then
    pcall(vim.fn.timer_stop, handle)
  elseif type(handle) == 'userdata' then
    local timer = handle ---@type strdl.TimerHandle
    if type(timer.stop) == 'function' then
      pcall(timer.stop, timer)
    end
    if type(timer.close) == 'function' then
      pcall(timer.close, timer)
    end
  end
  return nil
end

--- Flatten a value to one display line with an ellipsis when too long.
--
-- Replaces newlines with spaces and truncates to `width` bytes.
---@param value any Value to display.
---@param width number Maximum line width.
---@return string Single-line text with an ellipsis when truncated.
---@private
local function first_line(value, width)
  local text = tostring(value or ''):gsub('\n', ' ')
  return #text > width and (text:sub(1, width - 1) .. '…') or text
end

--- Return the display column of a reference method column.
--
-- Columns are laid out from `METHOD_LEFT_COL` with a fixed minimum width and
-- gap.
---@param index number 1-based column index.
---@return number Byte column for that column.
---@private
local function method_col_display_col(index)
  return METHOD_LEFT_COL + (index - 1) * (MIN_METHOD_COL_WIDTH + METHOD_COL_GAP)
end

--- Compute how many method columns fit the current sidebar width.
--
-- Starts at one and grows up to `MAX_METHOD_COLS` while each column keeps its
-- minimum readable width.
---@return number Number of columns that fit.
---@private
local function method_column_count()
  local count = 1
  while count < MAX_METHOD_COLS
    and method_col_display_col(count + 1) + MIN_METHOD_COL_WIDTH <= state.width do
    count = count + 1
  end
  return count
end

--- Clamp a sidebar width to the supported range.
--
-- The lower bound keeps the tab titles readable in at most two rows and a
-- single-column reference entry unwrapped; see `config.MIN_SIDEBAR_WIDTH`.
---@param width number Requested width.
---@return number Integer width between the readable minimum and 100 inclusive.
---@private
local function clamp_width(width)
  return math.max(MIN_WIDTH, math.min(100, math.floor(width)))
end

--- Measure a value's displayed width using Neovim's cell rules.
--
---@param text any Value to measure.
---@return number Display width in cells.
---@private
local function display_width(text)
  return vim.fn.strdisplaywidth(tostring(text))
end

-- Truncate by displayed cells: an ellipsis is one cell but three bytes, and
-- devicons can be double-width, so byte slicing would misalign the columns.
--- Truncate text by displayed cells rather than bytes.
--
-- Accounts for multi-byte and double-width characters and appends an ellipsis
-- when truncation occurred.
---@param text any Value to truncate.
---@param max_width number Maximum display width.
---@return string Text truncated to `max_width` cells.
---@private
local function truncate_display(text, max_width)
  text = tostring(text)
  if display_width(text) <= max_width then
    return text
  end
  local budget = math.max(0, max_width - 1)
  local chars = {}
  local width = 0
  for index = 1, vim.fn.strchars(text) do
    local char = vim.fn.strcharpart(text, index - 1, 1)
    local char_width = display_width(char)
    if width + char_width > budget then
      break
    end
    chars[#chars + 1] = char
    width = width + char_width
  end
  return table.concat(chars) .. '…'
end

--- Pad text with spaces until it reaches a display column.
--
-- Returns the original text unchanged when it is already at or past `col`.
---@param text any Text to pad.
---@param col number Target display column.
---@return string Padded text.
---@private
local function pad_to_display(text, col)
  local width = display_width(text)
  return width >= col and text or (text .. string.rep(' ', col - width))
end

--- Build the display label for one section tab.
--
-- The active section is bracketed; inactive titles keep a space on each side.
---@param section string Section key from `SECTIONS`.
---@return string Tab label.
---@private
local function tab_label(section)
  local name = section:sub(1, 1):upper() .. section:sub(2)
  return section == state.section and ('[' .. name .. ']') or (' ' .. name .. ' ')
end

--- Join a consecutive slice of tab parts into one row's text.
---@param parts table[] Tab parts with `label` and `section`.
---@param from number First index in the slice.
---@param to number Last index in the slice.
---@return string Tab row text.
---@private
local function tab_row_text(parts, from, to)
  local chunks = {}
  for index = from, to do
    if index > from then
      chunks[#chunks + 1] = '|'
    end
    chunks[#chunks + 1] = parts[index].label
  end
  return table.concat(chunks)
end

--- Split the tab titles into one or two rows that fit the sidebar width.
--
-- Splits only at separators, so a title is never broken. A two-row layout is
-- used when the full row overflows; the split with the smallest widest row
-- keeps both halves readable. An impossible split keeps the single row.
---@param parts table[] Tab parts in section order.
---@return table[][] One or two lists of tab parts.
---@private
local function tab_row_groups(parts)
  if display_width(tab_row_text(parts, 1, #parts)) <= state.width then
    return { parts }
  end
  local best
  for split = 1, #parts - 1 do
    local left = tab_row_text(parts, 1, split)
    local right = tab_row_text(parts, split + 1, #parts)
    local left_width, right_width = display_width(left), display_width(right)
    if left_width <= state.width and right_width <= state.width then
      local cost = math.max(left_width, right_width)
      if not best or cost < best.cost then
        best = { cost = cost, split = split }
      end
    end
  end
  if not best then
    return { parts }
  end
  --- Copy a slice of the tab parts.
  ---@param from number First index.
  ---@param to number Last index.
  ---@return table[] Part slice.
  ---@private
  local function slice(from, to)
    local out = {}
    for index = from, to do
      out[#out + 1] = parts[index]
    end
    return out
  end
  return { slice(1, best.split), slice(best.split + 1, #parts) }
end

--- Append the centered section tab rows and separator.
--
-- Titles wrap into at most two rows when they do not fit one line. Each part's
-- byte span and row are recorded in `state.tab_spans`; `state.tab_line` is the
-- first row and `state.header_last` counts the pinned tab rows plus separator.
-- Mutates both the supplied line list and sidebar state.
---@param lines string[] Accumulator of rendered lines.
---@private
---@return nil Nothing; the function acts through side effects.
local function add_tab_row(lines)
  local parts = {}
  for _, section in ipairs(SECTIONS) do
    parts[#parts + 1] = { label = tab_label(section), section = section }
  end
  local spans, rows = {}, {}
  local header_width = state.width
  for _, group in ipairs(tab_row_groups(parts)) do
    local text = ''
    for _, part in ipairs(group) do
      if text ~= '' then
        text = text .. '|'
      end
      local start_col = #text + 1
      text = text .. part.label
      spans[#spans + 1] = {
        start = start_col, stop = #text, section = part.section, row = #lines + 1,
      }
    end
    local width = math.max(state.width, display_width(text))
    header_width = math.max(header_width, width)
    local pad = math.floor((width - display_width(text)) / 2)
    lines[#lines + 1] = string.rep(' ', pad) .. text
    for _, span in ipairs(spans) do
      if span.row == #lines then
        span.start = span.start + pad
        span.stop = span.stop + pad
      end
    end
    rows[#rows + 1] = #lines
  end
  state.tab_spans = spans
  state.tab_rows = rows
  state.tab_line = rows[1]
  state.header_last = #rows + 1
  lines[#lines + 1] = string.rep(glyph('separator'), header_width)
end

--- Report whether a buffer row is one of the tab rows.
---@param line number|nil 1-based row to check.
---@return boolean True on a tab row.
---@private
local function is_tab_row(line)
  for _, row in ipairs(state.tab_rows or {}) do
    if row == line then
      return true
    end
  end
  return false
end

--- Find the tab span under a row and column.
---@param line number|nil 1-based row.
---@param column number|nil Cursor column (zero-based when `zero_based`).
---@param zero_based boolean|nil Whether `column` came from `nvim_win_get_cursor`.
---@return table|nil Matching span with `section`, `start`, `stop` and `row`.
---@private
local function tab_span_at(line, column, zero_based)
  if type(line) ~= 'number' or type(column) ~= 'number' then
    return nil
  end
  local col = zero_based and column + 1 or column
  for _, span in ipairs(state.tab_spans or {}) do
    if span.row == line and col >= span.start and col <= span.stop then
      return span
    end
  end
  return nil
end

--- Return the overlay footer width.
--
-- At least the width of `FOOTER_TEXT` and the current sidebar width, so the
-- hint always fits on one row.
---@return number Footer width in columns.
---@private
local function footer_width()
  return math.max(state.width, #FOOTER_TEXT)
end

--- Return how many rows the pinned footer may occupy.
--
-- Keeps at least one content row visible and uses two rows when space allows.
-- The help hint is always included as the window shrinks; the separator is the
-- row that gets dropped.
---@return number Footer height in rows, from 1 to 2.
---@private
function footer_ui.row_count()
  local height = M.is_open() and vim.api.nvim_win_get_height(state.winid) or 3
  return math.max(1, math.min(2, height - 1))
end

--- Build the right-aligned footer help text.
--
---@return string Padded help line ending in `FOOTER_TEXT`.
---@private
local function footer_text()
  return string.rep(' ', footer_width() - #FOOTER_TEXT) .. FOOTER_TEXT
end

--- Build the pinned footer rows.
--
-- Returns the separator and help hint when the window is tall enough; narrower
-- windows drop the separator but never the hint.
---@return string[] Footer rows, top to bottom.
---@private
function footer_ui.layout()
  if footer_ui.row_count() >= 2 then
    return {
      string.rep(glyph('separator'), footer_width()),
      footer_text(),
    }
  end
  return { footer_text() }
end

--- Highlight the separator and help hint in the footer.
--
---@param bufnr number Footer scratch buffer.
---@param lines string[] Rendered footer rows.
---@private
---@return nil Nothing; the function acts through side effects.
function footer_ui.highlight(bufnr, lines)
  ensure_ui_highlight()
  local help_row = #lines
  for index, line in ipairs(lines) do
    local group, start, finish
    if index == help_row then
      group, start, finish = 'StrdlSidebarFooter', footer_width() - #FOOTER_TEXT, footer_width()
    else
      group, start, finish = 'StrdlSidebarSeparator', 0, #line
    end
    vim.api.nvim_buf_set_extmark(bufnr, NS.icon, index - 1, start, {
      end_col = finish, hl_group = group,
    })
  end
end

-- A small overlay pins the buffer's own leading rows above the scrolling
-- content: the tab row with its selected-tab extmark, the ─ separator, and on
-- the reference tab the Current section followed by a second ─ separator.
-- Because it is the same buffer, the header never changes appearance when
-- scrolling. Mouse events pass through to the real split: focusing this window
-- would let it scroll away from the tab row while the sidebar froze.
--- Return the number of leading buffer rows pinned by the header overlay.
--
-- Every section pins the tab row and its separator. The reference section also
-- pins the Current section and the separator that closes it, so only the
-- catalogue below that separator scrolls.
---@return number Pinned header height in rows.
---@private
local function header_height()
  return type(state.header_last) == 'number' and state.header_last or 2
end

--- Close the pinned header overlay window.
--
-- Validity-checked and protected; clears `state.header_win`.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function close_header()
  if type(state.header_win) == 'number' and vim.api.nvim_win_is_valid(state.header_win) then
    pcall(vim.api.nvim_win_close, state.header_win, true)
  end
  state.header_win = nil
end

--- Build the geometry for the pinned header overlay.
--
-- Returns nil when the sidebar has no valid screen position. Mouse events are
-- disabled so clicks reach the real split beneath it. The height is capped so
-- a short sidebar still shows scrollable rows above the pinned footer.
---@return table|nil Editor-relative float configuration.
---@private
local function header_float_config()
  local screen = vim.fn.win_screenpos(state.winid)
  if type(screen) ~= 'table' or type(screen[1]) ~= 'number'
    or type(screen[2]) ~= 'number' or screen[1] < 1 or screen[2] < 1 then
    return nil
  end
  local height = math.min(header_height(),
    math.max(2, vim.api.nvim_win_get_height(state.winid) - 3))
  return {
    relative = 'editor', row = screen[1] - 1, col = screen[2] - 1,
    width = vim.api.nvim_win_get_width(state.winid), height = height,
    zindex = 10, style = 'minimal', focusable = false, mouse = false,
  }
end

-- The footer is pinned to the bottom of the sidebar window with a small
-- non-focusable float, so the help hint stays visible while the content
-- scrolls. Its own scratch buffer keeps cursor handling in the sidebar buffer.
--- Close the pinned footer overlay and delete its scratch buffer.
--
-- Validity-checked and protected; clears both `state.footer_win` and
-- `state.footer_buf`.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function close_footer()
  if type(state.footer_win) == 'number' and vim.api.nvim_win_is_valid(state.footer_win) then
    pcall(vim.api.nvim_win_close, state.footer_win, true)
  end
  if type(state.footer_buf) == 'number' and vim.api.nvim_buf_is_valid(state.footer_buf) then
    vim.api.nvim_buf_delete(state.footer_buf, { force = true })
  end
  state.footer_win, state.footer_buf = nil, nil
end

--- Build the geometry for the pinned footer overlay.
--
-- Places a non-focusable float at the bottom of the sidebar window. Its height
-- follows `footer_ui.row_count()`, so the help hint stays in view even when the
-- window is too short for the separator.
-- Returns nil when the sidebar has no valid screen position.
---@return table|nil Editor-relative float configuration.
---@private
local function footer_float_config()
  local screen = vim.fn.win_screenpos(state.winid)
  if type(screen) ~= 'table' or type(screen[1]) ~= 'number'
    or type(screen[2]) ~= 'number' or screen[1] < 1 or screen[2] < 1 then
    return nil
  end
  local height = vim.api.nvim_win_get_height(state.winid)
  local rows = footer_ui.row_count()
  return {
    relative = 'editor',
    row = math.max(0, screen[1] - 1 + math.max(0, height - rows)),
    col = screen[2] - 1,
    width = vim.api.nvim_win_get_width(state.winid), height = rows,
    zindex = 10, style = 'minimal', focusable = false,
  }
end

--- Keep the pinned footer overlay open, positioned and current.
--
-- Closes it when the sidebar is closed or has no geometry; otherwise creates,
-- repositions or repaints its scratch buffer and applies the separator and help
-- highlights.
-- Called by `sync_header` after each header update.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function sync_footer()
  if not M.is_open() then
    close_footer()
    return
  end
  local floater = footer_float_config()
  if not floater then
    close_footer()
    return
  end
  local need_open = type(state.footer_win) ~= 'number'
    or not vim.api.nvim_win_is_valid(state.footer_win)
    or type(state.footer_buf) ~= 'number'
    or not vim.api.nvim_buf_is_valid(state.footer_buf)
  if need_open then
    close_footer()
    state.footer_buf = vim.api.nvim_create_buf(false, true)
    state.footer_win = vim.api.nvim_open_win(state.footer_buf, false, floater)
    vim.wo[state.footer_win].number = false
    vim.wo[state.footer_win].relativenumber = false
    vim.wo[state.footer_win].statuscolumn = ''
    vim.wo[state.footer_win].signcolumn = 'no'
    vim.wo[state.footer_win].cursorline = false
    vim.wo[state.footer_win].cursorcolumn = false
    vim.wo[state.footer_win].wrap = false
    vim.wo[state.footer_win].winhighlight = 'NormalFloat:Normal,FloatBorder:Normal'
  else
    local current = vim.api.nvim_win_get_config(state.footer_win)
    if current.row ~= floater.row or current.col ~= floater.col
      or current.width ~= floater.width or current.height ~= floater.height then
      pcall(vim.api.nvim_win_set_config, state.footer_win, floater)
    end
  end
  local lines = footer_ui.layout()
  local existing = vim.api.nvim_buf_get_lines(state.footer_buf, 0, -1, false)
  local changed = #existing ~= #lines
  if not changed then
    for index, line in ipairs(lines) do
      if existing[index] ~= line then
        changed = true
        break
      end
    end
  end
  if changed then
    vim.api.nvim_buf_set_lines(state.footer_buf, 0, -1, false, lines)
    vim.api.nvim_buf_clear_namespace(state.footer_buf, NS.icon, 0, -1)
    footer_ui.highlight(state.footer_buf, lines)
  end
end

--- Keep the pinned header overlay open and aligned with the sidebar.
--
-- Shares the sidebar buffer so the tab row never changes appearance while
-- scrolling, and forwards to `sync_footer`. Closes both overlays when the
-- sidebar is closed or has no valid geometry.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function sync_header()
  if not M.is_open() then
    close_header()
    sync_footer()
    return
  end
  local floater = header_float_config()
  if not floater then
    close_header()
    sync_footer()
    return
  end
  if type(state.header_win) ~= 'number' or not vim.api.nvim_win_is_valid(state.header_win) then
    state.header_win = vim.api.nvim_open_win(state.bufnr, false, floater)
    vim.wo[state.header_win].number = false
    vim.wo[state.header_win].relativenumber = false
    vim.wo[state.header_win].statuscolumn = ''
    vim.wo[state.header_win].signcolumn = 'no'
    vim.wo[state.header_win].cursorline = false
    vim.wo[state.header_win].cursorcolumn = false
    vim.wo[state.header_win].wrap = false
    -- Match the sidebar's own background rather than the usual float colour.
    vim.wo[state.header_win].winhighlight = 'NormalFloat:Normal,FloatBorder:Normal'
    pcall(vim.api.nvim_win_set_cursor, state.header_win, { 1, 0 })
  else
    local current = vim.api.nvim_win_get_config(state.header_win)
    if current.row ~= floater.row or current.col ~= floater.col
      or current.width ~= floater.width or current.height ~= floater.height then
      pcall(vim.api.nvim_win_set_config, state.header_win, floater)
    end
  end
  sync_footer()
end

--- Render the reference catalogue and resource links.
--
-- Groups offline entries by category, honours the live filter and fold state
-- (a filter temporarily opens categories with matches), lays out as many method
-- columns as fit, and records row-to-entry, node, icon
-- and key metadata for cursor actions. Reports when nothing matches.
---@param lines string[] Accumulator of rendered lines.
---@param add callback Appender used instead of writing `lines` directly.
---@param section callback Section-title callback.
---@param entry_at table Row-to-entry map to populate.
---@param resource_at table Row-to-resource map to populate.
---@param node_at table Row-to-fold-node map to populate.
---@param icon_at table Row-to-icon metadata map to populate.
---@param method_cells table Row-to-column cells map to populate.
---@param key_at table Row-to-key metadata map to populate.
---@private
---@return nil Nothing; the function acts through side effects.
local function render_reference(lines, add, section, entry_at, resource_at, node_at, icon_at, method_cells, key_at)
  -- Current is the live companion to the catalogue: it shows the word the
  -- performer is editing, or a bounded hint when follow-cursor has no match.
  -- The first heading follows the tab separator directly; later sections keep
  -- a blank divider so the catalogue stays scannable.
  add('## Current')
  local current = state.pinned
  -- Keep Current compact and inside the split: wrap the description to the
  -- sidebar width and cap it at three rows, marking the method name as a key.
  --- Append a bounded, width-wrapped Current row.
  --
  -- Wraps at the current sidebar width and keeps at most three rows, with an
  -- ellipsis on the last one. Mutates `lines` through `add`.
  ---@param text string Text to render, including its leading indent.
  ---@param key_name string|nil Identifier to highlight on the first row.
  ---@private
  local function add_wrapped(text, key_name)
    local rows = wrap_note(text, state.width)
    if #rows > 3 then
      rows = vim.list_slice(rows, 1, 3)
      rows[3] = truncate_display(rows[3], math.max(4, state.width - 1))
    end
    for _, row in ipairs(rows) do
      add(row)
    end
    if type(key_name) == 'string' and key_name ~= '' and rows[1] then
      -- Current is pinned above the scrollable catalogue; keyboard navigation
      -- must step over it rather than park the cursor under the overlay.
      key_at[#lines - #rows + 1] = {
        col = 2, len = #key_name, hl = 'StrdlConsoleKey', skip_nav = true,
      }
    end
  end
  if type(current) == 'string' and current ~= '' then
    local entry = reference.lookup(current)
    local first_row = #lines + 1
    if entry then
      local name = tostring(entry.name or current)
      add_wrapped('  ' .. name .. '  ' .. tostring(entry.description or ''), name)
      entry_at[first_row] = entry
    else
      -- Plugin-specific calls have no offline entry; still show and highlight
      -- the method so follow-cursor is visible for the whole composition.
      add_wrapped('  ' .. current .. '  no offline reference entry', current)
    end
  else
    add_wrapped('  move the cursor over a known word in a Strudel buffer')
  end

  -- Close the pinned block with a second separator. Everything below it is the
  -- scrollable reference catalogue; Current itself stays fixed like the header.
  add(string.rep(glyph('separator'), state.width))
  state.header_last = #lines

  section('Reference', true)
  if state.filter ~= '' then
    local text = '  filter: ' .. state.filter
    add(text)
    key_at[#lines] = { col = 2, len = #text - 2, hl = 'StrdlSidebarFilter', skip_nav = true }
  end
  -- Group once, then render every method. Folding controls visibility; the
  -- catalogue itself is never truncated.
  local grouped = {}
  for _, entry in ipairs(reference.entries()) do
    local category = entry.category or 'Pattern'
    grouped[category] = grouped[category] or {}
    if reference.matches(entry, state.filter) then
      grouped[category][#grouped[category] + 1] = entry
    end
  end
  local rows = 0
  local first_folder_row
  for _, category in ipairs(reference.categories()) do
    local name = category.name
    local id = 'reference/' .. name
    -- Categories start closed like pattern folders. An active filter opens
    -- only the categories with matches, without changing the stored fold
    -- state, so clearing the filter restores the previous folds.
    local expanded = state.expanded[id] == true
      or (state.filter ~= '' and #(grouped[name] or {}) > 0)
    local fold = glyph(expanded and 'dir_open' or 'dir_closed')
    local folder = folder_icon()
    local prefix = '  ' .. fold .. ' '
    first_folder_row = first_folder_row or #lines + 1
    add(prefix .. folder .. ' ' .. name .. ' (' .. category.count .. ')')
    icon_at[#lines] = { col = #prefix, icon = folder, hl = 'StrdlSidebarFolder' }
    node_at[#lines] = {
      id = id, name = name, type = 'directory', reference_category = true,
    }
    rows = rows + 1
    if expanded then
      local entries = grouped[name] or {}
      local columns = method_column_count()
      local index = 1
      while index <= #entries do
        local count = math.min(columns, #entries - index + 1)
        local text = ''
        local cells, icons = {}, {}
        for offset = 1, count do
          local entry = entries[index + offset - 1]
          local icon, hl = file_icon(tostring(entry.name) .. '.mjs', 'mjs')
          local method = tostring(entry.name)
          if count > 1 then
            method = truncate_display(method, MIN_METHOD_COL_WIDTH - display_width(icon) - 1)
          end
          local col
          if offset == 1 then
            col = METHOD_LEFT_COL
            text = string.rep(' ', col) .. icon .. ' ' .. method
          else
            text = pad_to_display(text, method_col_display_col(offset))
            -- Cursor columns are byte offsets, so record where the cell
            -- actually starts after display-width padding.
            col = #text
            text = text .. icon .. ' ' .. method
          end
          cells[#cells + 1] = { col = col, entry = entry }
          icons[#icons + 1] = { col = col, icon = icon, hl = hl }
        end
        add(text)
        entry_at[#lines] = cells[1].entry
        method_cells[#lines] = cells
        icon_at[#lines] = count > 1 and icons or icons[1]
        rows = rows + 1
        index = index + count
      end
    end
  end
  if rows == 0 then
    add('  no matching functions')
  end
  state.reference_first_row = first_folder_row

  section('Resources')
  for _, resource in ipairs(RESOURCES) do
    add('  ' .. resource.label .. '  ' .. (resource.command and (':' .. resource.command) or '(guide)'))
    key_at[#lines] = { col = 2, len = #resource.label }
    resource_at[#lines] = resource
  end
end

-- One local subprocess per short TTL window; any git failure yields no markers.
--- Map workspace paths to git status markers.
--
-- Runs `git status --porcelain -uall` for the workspace root at most once per
-- `state.git_status_ttl_ms` (filter keystrokes and status refreshes reuse the map).
-- Any failure yields an empty map; nothing is written to the repository.
---@param root string Workspace root passed to `git -C`.
---@return table<string,string> Path-to-marker map, possibly empty.
---@private
local function git_status_map(root)
  local uv = vim.uv or vim.loop
  local now = (uv and uv.hrtime and uv.hrtime() or os.clock() * 1e9) / 1e6
  if state.git_status_root == root and state.git_status
    and now - (state.git_status_at or 0) < state.git_status_ttl_ms then
    return state.git_status
  end
  local result = {}
  local ok, lines = pcall(vim.fn.systemlist, {
    'git', '-C', root, 'status', '--porcelain', '-uall',
  })
  if not ok or type(lines) ~= 'table' then
    return result
  end
  for _, line in ipairs(lines) do
    if type(line) == 'string' and #line >= 4 then
      local code = line:sub(1, 2)
      local path = line:sub(4)
      if path:sub(1, 1) == '"' and path:sub(-1) == '"' then
        path = path:sub(2, -2)
      end
      if code:find('?', 1, true) then
        result[path] = '?'
      else
        local marker = code:sub(1, 1) ~= ' ' and code:sub(1, 1) or code:sub(2, 2)
        if marker ~= ' ' and marker ~= '' then
          result[path] = marker
        end
      end
    end
  end
  state.git_status_root = root
  state.git_status_at = now
  state.git_status = result
  return result
end

-- Diagnostics exist only for buffers that are open; unopened files have none.
--- Derive a diagnostic severity marker for a file path.
--
-- Only loaded buffers can have diagnostics. Returns `E`, `W`, `I` or `H` for
-- the worst severity found, or nil when the file is not open or has none.
---@param path string File path to match against open buffers.
---@return string|nil One-character marker, or nil.
---@private
local function diagnostic_marker(path)
  local normalized = vim.fs.normalize(path)
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) then
      local name = vim.api.nvim_buf_get_name(bufnr)
      if name ~= '' and vim.fs.normalize(name) == normalized then
        local ok, diagnostics = pcall(vim.diagnostic.get, bufnr)
        if ok and type(diagnostics) == 'table' then
          local worst
          for _, diagnostic in ipairs(diagnostics) do
            local severity = diagnostic.severity or vim.diagnostic.severity.ERROR
            if worst == nil or severity < worst then
              worst = severity
            end
          end
          if worst then
            if worst <= vim.diagnostic.severity.ERROR then return 'E' end
            if worst <= vim.diagnostic.severity.WARN then return 'W' end
            if worst <= vim.diagnostic.severity.INFO then return 'I' end
            return 'H'
          end
        end
      end
    end
  end
  return nil
end

--- Build a sorted directory tree from a flat list of file paths.
--
-- Directories sort before files and siblings alphabetically. Each file node
-- keeps its absolute path; directory nodes carry children and a by-name lookup.
---@param root string Workspace root used to relativize paths.
---@param paths string[] Absolute file paths.
---@return table[] Root-level tree nodes.
---@private
local function build_tree(root, paths)
  local children = {}
  local root_lookup = {}
  for _, path in ipairs(paths) do
    local relative = vim.fs.relpath(root, path) or path
    local parts = vim.split(relative, '/', { plain = true })
    local level, lookup, prefix = children, root_lookup, ''
    for index = 1, #parts do
      local part = parts[index]
      local is_file = index == #parts
      local id = prefix == '' and part or (prefix .. '/' .. part)
      local node = lookup[part]
      if not node then
        node = { id = id, name = part, type = is_file and 'file' or 'directory', children = {} }
        level[#level + 1] = node
        lookup[part] = node
      end
      if is_file then
        node.path = path
      else
        prefix = id
        level, lookup = node.children, node.by_name or {}
        node.by_name = lookup
      end
    end
  end
  --- Sort tree nodes recursively, directories first.
  --
  -- Mutates the supplied node lists in place.
  ---@param nodes table[] Sibling nodes to sort.
  ---@private
  local function sort_nodes(nodes)
    table.sort(nodes, function(a, b)
      if a.type ~= b.type then
        return a.type == 'directory'
      end
      return a.name < b.name
    end)
    for _, node in ipairs(nodes) do
      if node.type == 'directory' then
        sort_nodes(node.children)
      end
    end
  end
  sort_nodes(children)
  return children
end

--- Count tree nodes visible under the current fold state.
--
-- Recurses into directories only when they are explicitly expanded.
---@param nodes table[] Root-level tree nodes.
---@return number Number of visible nodes.
---@private
local function count_visible(nodes)
  local total = 0
  --- Accumulate one count per expanded node.
  --
  -- Mutates the enclosing `total` counter; recursion follows `state.expanded`.
  ---@param list table[] Nodes to visit.
  ---@private
  local function walk(list)
    for _, node in ipairs(list) do
      total = total + 1
      if node.type == 'directory' and state.expanded[node.id] then
        walk(node.children)
      end
    end
  end
  walk(nodes)
  return total
end

--- Render trusted Strudel files as a folded workspace tree.
--
-- Globs `.strudel` and `.strdl` files under the workspace root and configured
-- snippet directories, keeps only trusted readable paths, then builds and
-- renders the tree with git and diagnostic markers. Output is bounded by
-- `LIMITS.tree_lines` and row metadata is recorded for cursor actions.
---@param lines string[] Accumulator of rendered lines.
---@param add callback Appender used instead of writing `lines` directly.
---@param section callback Section-title callback.
---@param file_at table Row-to-file-path map to populate.
---@param node_at table Row-to-tree-node map to populate.
---@param icon_at table Row-to-icon metadata map to populate.
---@param marker_at table Row-to-git-marker metadata map to populate.
---@private
---@return nil Nothing; the function acts through side effects.
local function render_patterns(lines, add, section, file_at, node_at, icon_at, marker_at)
  section('Patterns')
  local root = workspace.root() or vim.fn.getcwd()
  local paths = {}
  for _, extension in ipairs({ 'strudel', 'strdl' }) do
    for _, path in ipairs(vim.fn.glob(vim.fs.joinpath(root, '**', '*.' .. extension), true, true)) do
      paths[#paths + 1] = path
    end
  end
  for _, dir in ipairs(config.get().snippets.dirs or {}) do
    for _, extension in ipairs({ 'strudel', 'strdl' }) do
      for _, path in ipairs(vim.fn.glob(vim.fs.joinpath(dir, '**', '*.' .. extension), true, true)) do
        paths[#paths + 1] = path
      end
    end
  end
  table.sort(paths)
  local trusted, seen = {}, {}
  for _, path in ipairs(paths) do
    if not seen[path] and workspace.is_trusted(path) and vim.fn.filereadable(path) == 1 then
      seen[path] = true
      trusted[#trusted + 1] = path
    end
  end

  local git = git_status_map(root)
  local nodes = build_tree(root, trusted)
  local total = count_visible(nodes)
  local visible = 0
  --- Render tree nodes recursively until the visible-row budget is spent.
  --
  -- Records file paths, icons, git markers and nodes against their row numbers,
  -- and recurses only into expanded directories.
  ---@param list table[] Sibling nodes to render.
  ---@param depth number Current indentation depth.
  ---@private
  local function render_nodes(list, depth)
    for _, node in ipairs(list) do
      if visible >= LIMITS.tree_lines then
        return
      end
      local indent = string.rep('  ', depth)
      local relative = node.type == 'file'
        and (vim.fs.relpath(root, node.path) or node.name) or node.id
      local line, file_path, diagnostic, icon_meta, marker_meta
      if node.type == 'directory' then
        local expanded = state.expanded[node.id] == true
        local fold = glyph(expanded and 'dir_open' or 'dir_closed')
        local folder, folder_hl = folder_icon()
        local prefix = indent .. fold .. ' '
        line = prefix .. folder .. ' ' .. node.name .. '/'
        icon_meta = { col = #prefix, icon = folder, hl = folder_hl }
      else
        local markers = {}
        local git_code = git[relative]
        if git_code then
          markers[#markers + 1] = '[' .. git_code .. ']'
        end
        file_path = node.path
        diagnostic = diagnostic_marker(file_path)
        if diagnostic then
          markers[#markers + 1] = '[' .. diagnostic .. ']'
        end
        local extension = node.name:match('%.([^.]+)$')
        local icon, hl = file_icon(node.name, extension)
        icon_meta = { col = #indent + 2, icon = icon, hl = hl }
        line = indent .. '  ' .. icon .. ' ' .. node.name
        if #markers > 0 then
          line = line .. '  ' .. table.concat(markers, ' ')
        end
        if git_code and GIT_HL[git_code] then
          local text = '[' .. git_code .. ']'
          local start = line:find(text, 1, true)
          if start then
            marker_meta = { col = start - 1, text = text, hl = GIT_HL[git_code] }
          end
        end
      end
      add(line)
      node_at[#lines] = node
      if icon_meta then
        icon_at[#lines] = icon_meta
      end
      if marker_meta then
        marker_at[#lines] = marker_meta
      end
      if file_path then
        file_at[#lines] = file_path
      end
      visible = visible + 1
      if node.type == 'directory' and state.expanded[node.id] then
        render_nodes(node.children, depth + 1)
      end
    end
  end
  render_nodes(nodes, 0)
  if visible == 0 then
    add('  none — add .strudel files under the workspace root')
  elseif visible < total then
    add('  ... ' .. (total - visible) .. ' more')
  end
end

--- Render Sounds sections: local samples, offline synths, voice categories,
--- custom maps and network sample maps.
--
-- Lists trusted local samples up to `LIMITS.sounds`, the curated offline synth
-- voices, source-derived voice category folders and the display-only network
-- maps at the bottom, plus session-only custom maps and an add-map row. Rows
-- carry sound metadata for hover, detail and insert actions. Nothing is
-- fetched or evaluated here.
---@param lines string[] Accumulator of rendered lines.
---@param add callback Appender used instead of writing `lines` directly.
---@param section callback Section-title callback.
---@param sound_at table Row-to-sound-name map to populate.
---@param sound_meta_at table Row-to-sound-metadata map to populate.
---@param key_at table Row-to-key metadata map to populate.
---@param resource_at table Row-to-resource map to populate.
---@param node_at table Row-to-fold-node map to populate.
---@param icon_at table Row-to-icon metadata map to populate.
---@param sound_cells_at table Row-to-multi-column sound cells to populate.
---@param node_cells_at table Row-to-multi-column folder cells to populate.
---@private
---@return nil Nothing; the function acts through side effects.
local function render_sounds(lines, add, section, sound_at, sound_meta_at, key_at,
    resource_at, node_at, icon_at, sound_cells_at, node_cells_at)
  section('Sounds')
  add('  local samples:')
  local shown = 0
  local entries = {}
  local sample_root = config.get().workspace.sample_root
  if type(sample_root) == 'string' and sample_root ~= ''
    and vim.fn.isdirectory(vim.fs.joinpath(workspace.root() or '', sample_root)) == 1 then
    entries = samples.available({}) or {}
  end
  for _, entry in ipairs(entries) do
    if shown >= LIMITS.sounds then
      break
    end
    local name = tostring(entry.name)
    add('    ' .. name .. '  ' .. first_line(entry.description, 32))
    sound_at[#lines] = name
    sound_meta_at[#lines] = {
      kind = 'local', name = name,
      reference = tostring(entry.lines[1] or entry.name),
    }
    key_at[#lines] = { col = 4, len = #name }
    shown = shown + 1
  end
  if shown == 0 then
    add('    none — set workspace.sample_root with local audio files')
  end

  section('Offline Synths')
  for _, name in ipairs(SYNTH_NAMES) do
    add('    ' .. name)
    sound_at[#lines] = name
    sound_meta_at[#lines] = { kind = 'synth', name = name }
    key_at[#lines] = { col = 4, len = #name }
  end

  --- Return the display column of one packed Sounds column at an indent.
  ---
  ---@param offset number 1-based column index.
  ---@param extra number Extra display cells of indentation.
  ---@return number Display column.
  ---@private
  local function display_col(offset, extra)
    return 2 + (offset - 1) * (MIN_METHOD_COL_WIDTH + METHOD_COL_GAP) + extra
  end

  --- Count packed item columns that fit at one sidebar width with an indent.
  ---
  ---@param extra number Extra display cells reserved on the left.
  ---@return number Number of columns between 1 and `MAX_METHOD_COLS`.
  ---@private
  local function packed_cols(extra)
    local count = 1
    while count < MAX_METHOD_COLS
      and display_col(count + 1, extra) + MIN_METHOD_COL_WIDTH <= state.width do
      count = count + 1
    end
    return count
  end

  --- Append one packed row of segments with byte-accurate extmark metadata.
  ---
  --- Each segment owns a display column, an optional icon and an optional
  --- handle or plain label. Used for flat voice rows and for aligned member
  --- rows beneath expanded family subfolders.
  ---@param segments table[] Segments with `display_start`, `icon`, `label`,
  ---   and optional `entry`.
  ---@return nil Nothing; appends to the sidebar accumulators.
  ---@private
  local function append_packed_segments(segments)
    local text, cells, marks, icons = '', {}, {}, {}
    for index, seg in ipairs(segments) do
      local start = seg.display_start
      text = index == 1 and string.rep(' ', start)
        or pad_to_display(text, start)
      local icon_byte = #text
      if seg.icon ~= '' then
        text = text .. seg.icon
        text = pad_to_display(text, start + 2)
      end
      local label_byte = #text
      text = text .. seg.label
      if seg.entry then
        local entry = seg.entry
        local meta = {
          kind = 'voice', name = entry.name,
          category = entry.category, origin = entry.origin,
          source = entry.source, network = entry.network,
        }
        cells[#cells + 1] = { col = icon_byte, value = entry.name, meta = meta }
        marks[#marks + 1] = {
          col = label_byte, len = #seg.label, hl = 'StrdlSidebarVoice',
        }
        icons[#icons + 1] = {
          col = icon_byte, icon = seg.icon, hl = 'StrdlSidebarVoice',
        }
      end
    end
    add(text)
    sound_cells_at[#lines] = cells
    if cells[1] then
      sound_at[#lines] = cells[1].value
      sound_meta_at[#lines] = cells[1].meta
    end
    if #marks > 0 then
      key_at[#lines] = marks
    end
    if #icons > 0 then
      icon_at[#lines] = icons
    end
  end

  --- Append voice handles across as many packed columns as fit at `extra` indent.
  ---
  ---@param entries table[] Ordered catalogue entries.
  ---@param extra number Extra display cells of indentation.
  ---@return nil Nothing; appends to the sidebar accumulators.
  ---@private
  local function append_leaf_rows(entries, extra)
    local cols = packed_cols(extra)
    local sample = glyph('sample')
    local bounded = {}
    for index, entry in ipairs(entries) do
      if index > LIMITS.voices_per_folder then
        break
      end
      bounded[#bounded + 1] = entry
    end
    for index = 1, #bounded, cols do
      local segments = {}
      for offset = 1, cols do
        local entry = bounded[index + offset - 1]
        if entry then
          segments[#segments + 1] = {
            display_start = display_col(offset, extra),
            icon = sample,
            label = truncate_display(entry.name, MIN_METHOD_COL_WIDTH - 2),
            entry = entry,
          }
        end
      end
      append_packed_segments(segments)
    end
    if #entries > LIMITS.voices_per_folder then
      add(string.rep(' ', display_col(1, extra)) .. '+ '
        .. (#entries - LIMITS.voices_per_folder) .. ' more')
    end
  end

  --- Append one packed row of folder nodes at one depth.
  ---
  ---@param nodes table[] Folder descriptors with `id`, `label` and `count`.
  ---@param depth number Zero for main categories, one for derived families.
  ---@param parent_id string Owning node id prefix.
  ---@param category table Category descriptor for node metadata.
  ---@param folder string Folder icon glyph.
  ---@param hl string Highlight group for folder icons and labels.
  ---@return nil Nothing; appends to the sidebar accumulators.
  ---@private
  local function append_folder_row(nodes, depth, parent_id, category, folder, hl)
    local extra = depth * 2
    local text, icons, marks, node_cells = '', {}, {}, {}
    for offset, node in ipairs(nodes) do
      local col = display_col(offset, extra)
      text = offset == 1 and string.rep(' ', col)
        or pad_to_display(text, col)
      local sub_id = parent_id .. '/' .. node.id
      local is_expanded = state.expanded[sub_id] == true
        or (state.filter ~= '' and node.count > 0)
      local fold = glyph(is_expanded and 'dir_open' or 'dir_closed')
      local prefix = fold .. ' ' .. folder .. ' '
      local max_width = #nodes == 1
        and math.max(18, state.width - col - display_width(prefix) - 2)
        or (MIN_METHOD_COL_WIDTH - display_width(prefix))
      local label = truncate_display(node.label .. '  (' .. node.count .. ')',
        max_width)
      local start_byte = #text
      local icon_byte = start_byte + #(fold .. ' ')
      local label_byte = icon_byte + #folder + 1
      text = text .. prefix .. label
      icons[#icons + 1] = { col = icon_byte, icon = folder, hl = hl }
      marks[#marks + 1] = { col = label_byte, len = #label, hl = hl }
      node_cells[#node_cells + 1] = {
        col = start_byte,
        node = {
          type = 'directory', id = sub_id, category = category.id,
          family = depth > 0 and node.id or nil,
          count = node.count, network = category.network,
        },
      }
    end
    add(text)
    icon_at[#lines] = icons
    key_at[#lines] = marks
    node_cells_at[#lines] = node_cells
    node_at[#lines] = node_cells[1].node
  end

  --- Render one level of folders, packing collapsed runs into 1-4 columns.
  ---
  --- An expanded folder gets its own row followed by its children rendered at
  --- full available width, so handles never merge across sibling folders.
  ---@param items table[] Folder descriptors; `children` returns child items.
  ---@param depth number Tree depth (0 = main categories).
  ---@param parent_id string Owning node id prefix.
  ---@param category table Category descriptor for node metadata.
  ---@param folder string Folder icon glyph.
  ---@param hl string Highlight group for folder icons and labels.
  ---@return nil Nothing; appends to the sidebar accumulators.
  ---@private
  local function render_level(items, depth, parent_id, category, folder, hl)
    local cols = packed_cols(depth * 2)
    local shown = 0
    local index = 1
    while index <= #items and shown < M.MAX_VOICE_SUBFOLDERS do
      local item = items[index]
      local sub_id = parent_id .. '/' .. item.id
      local is_expanded = state.expanded[sub_id] == true
        or (state.filter ~= '' and item.count > 0)
      if is_expanded then
        append_folder_row({ item }, depth, parent_id, category, folder, hl)
        shown = shown + 1
        local children = item.children and item.children() or {}
        if item.leaf then
          append_leaf_rows(children, 4)
        else
          render_level(children, depth + 1, sub_id, item, folder,
            'StrdlSidebarFamily')
        end
        index = index + 1
      else
        local chunk = {}
        for offset = 0, cols - 1 do
          local candidate = items[index + offset]
          if candidate and shown + #chunk < M.MAX_VOICE_SUBFOLDERS then
            local cid = parent_id .. '/' .. candidate.id
            local expanded = state.expanded[cid] == true
              or (state.filter ~= '' and candidate.count > 0)
            if expanded then
              break
            end
            chunk[#chunk + 1] = candidate
          end
        end
        if #chunk == 0 then
          break
        end
        append_folder_row(chunk, depth, parent_id, category, folder, hl)
        shown = shown + #chunk
        index = index + #chunk
      end
    end
  end

  -- Name-only voice folders from the pinned LSP snapshot (ADR-0103).
  -- Folders reuse the Reference tab's `state.expanded` and `node_at` mechanics.
  section('Voice Categories')
  local filter = state.section == 'sounds' and state.filter or ''
  local categories = sound_voices.categories({ filter = filter })
  local folder = folder_icon()
  local main_items = {}
  for _, category in ipairs(categories) do
    if #main_items >= LIMITS.voice_folders then
      break
    end
    local view = sound_voices.family_view(category.id, { filter = filter })
    local children, leaf = view.flat, true
    if view.grouped then
      leaf = false
      children = {}
      for _, group in ipairs(view.groups) do
        children[#children + 1] = {
          id = group.id, label = group.id, count = group.count,
          children = function() return group.entries end, leaf = true,
        }
      end
      if #view.flat > 0 then
        local flat = view.flat
        children[#children + 1] = {
          id = '__flat', label = 'Other', count = #flat,
          children = function() return flat end, leaf = true,
        }
      end
    end
    main_items[#main_items + 1] = {
      id = category.id, label = category.id, count = category.count,
      children = function() return children end, leaf = leaf,
    }
  end
  render_level(main_items, 0, 'sounds', { id = 'sounds' }, folder,
    'StrdlSidebarFolder')
  if #categories == 0 then
    add('  no matching voice categories')
  end

  section('Custom Sample Maps (Session-Only)')
  local custom = state.custom_maps or {}
  for index, map in ipairs(custom) do
    if index > LIMITS.custom_maps then
      break
    end
    add('    ' .. map.name .. '  ' .. first_line(map.url, 36))
    sound_at[#lines] = map.name
    sound_meta_at[#lines] = { kind = 'map', name = map.name, url = map.url, custom = true }
    key_at[#lines] = { col = 4, len = #map.name }
  end
  if #custom == 0 then
    add('    none — add one below')
  end
  local add_label = 'Add custom sample map (Enter to add)'
  add('    ' .. add_label)
  resource_at[#lines] = {
    label = 'Add custom sample map',
    detail = 'Prompts for a sample map URL and optional display name. Session-only: no config file is written, nothing is fetched, and the entry is gone after a reload.',
    action = function()
      M.add_custom_map()
    end,
  }
  key_at[#lines] = { col = 4, len = #add_label }

  section('Network Sample Maps')
  for _, map in ipairs(SAMPLE_MAPS_MODULE.network_entries()) do
    add('    ' .. map.name .. '  ' .. first_line(map.url, 36))
    sound_at[#lines] = map.name
    sound_meta_at[#lines] = { kind = 'map', name = map.name, url = map.url }
    key_at[#lines] = { col = 4, len = #map.name }
  end
  add('  registered by the hidden page (ADR-0031); not fetched by the sidebar')
end

-- Local explanations for live status and schema keys in the settings hover
-- float. They mirror doc/strdl.txt and SPEC.md; nothing here reads a file.
local LIVE_DETAIL = {
  state = 'Runtime session state reported by the active provider. `absent` means no helper has connected.',
  consent = 'Audio consent for this session: `not granted`, `prompt configured` or `granted`. Audio starts only after :StrdlEnableAudio / strdl.grant_autoplay().',
  session = 'Identifier of the current runtime session; the default comes from config.',
  attached = 'True when the client is attached to the helper transport. `disconnect` detaches without killing the helper.',
  evaluating = 'True while an evaluation is in flight in the hidden runtime.',
  pending = 'True while an eval request is queued behind another one; the in-flight policy is `latest`.',
  ['auto-eval'] = 'Auto-eval state: `refresh_only` refreshes a running set only; `autostart` is opt-in and still requires audio consent.',
  muted = 'True when the active session is muted. Muting does not change audio consent.',
  logs = 'Count of bounded runtime log entries kept in the local ring buffer; :StrdlConsole streams them live and :StrdlLogs shows full entries.',
  ['recent evaluations'] = 'Up to three most recent evaluations with scope, buffer number and success flag; history is bounded by runtime.history.max_entries.',
  eval = 'Advisory local eval counter: triggered, completed, cancelled and superseded evaluations. Never transmitted.',
  frame = 'Advisory local frame counter: frames received, queued, dropped and decoded. Never transmitted.',
  event = 'Advisory local event counter: events received, dispatched, dropped and emitted as user autocmds. Never transmitted.',
}

--- Render live runtime status, advisory counters and event schemas in Settings.
--
-- Includes only dynamic values that have no matching configuration row in
-- Settings, so no information is duplicated. Each subsystem is collected
-- through `pcall` so a failure renders `unavailable` instead of breaking the
-- sidebar. All data is read-only; `R` refreshes it and `:StrdlConsole` streams
-- log entries live.
---@param lines string[] Accumulator of rendered lines.
---@param add callback Appender used instead of writing `lines` directly.
---@param section callback Section-title callback.
---@param key_at table Row-to-key metadata map to populate.
---@param console_at table Row-to-detail metadata map to populate.
---@private
---@return nil Nothing; the function acts through side effects.
local function render_live_status(lines, add, section, key_at, console_at)
  --- Append a labelled key/value live-status row.
  --
  -- Records the label span in `key_at` for highlighting and its explanation in
  -- `console_at` for hover.
  ---@param name string Key label.
  ---@param value any Display value.
  ---@private
  local function add_key(name, value)
    add('  ' .. name .. ': ' .. tostring(value))
    key_at[#lines] = { col = 2, len = #name }
    console_at[#lines] = { label = name, detail = LIVE_DETAIL[name] }
  end
  section('Runtime Status')
  local ok_status, live = pcall(status_module.build, {})
  if ok_status then
    add_key('state', live.state)
    add_key('consent', live.consent)
    add_key('session', live.session)
    add_key('attached', tostring(live.attached == true))
    add_key('evaluating', tostring(live.evaluating == true))
    add_key('pending', tostring(live.pending_eval == true))
    local eval_ok, auto_eval = pcall(eval_module.auto_eval_enabled)
    add_key('auto-eval', eval_ok and tostring(auto_eval) or 'unavailable')
    local api_ok, api = pcall(require, 'strdl.api')
    add_key('muted', api_ok and tostring(api.muted()) or 'unavailable')
    add_key('logs', live.log_count)
  else
    add('  status unavailable')
  end
  add_key('recent evaluations')
  local recent = eval_module.history({ limit = LIMITS.recent_evals }) or {}
  if #recent == 0 then
    add('    none')
  end
  for _, entry in ipairs(recent) do
    add('    ' .. tostring(entry.scope or 'buffer') .. ' buf=' .. tostring(entry.bufnr or '?')
      .. ' ' .. (entry.success and 'ok' or 'error'))
  end

  section('Advisory Counters')
  local ok_perf, snapshot = pcall(perf.snapshot, {})
  if ok_perf then
    local counters = snapshot.counters or {}
    add_key('eval', counters.eval)
    add_key('frame', counters.frame)
    add_key('event', counters.events)
  else
    add('  unavailable')
  end

  section('Event Schemas')
  local schemas = events.schemas() or {}
  local names = {}
  for name in pairs(schemas) do
    names[#names + 1] = name
  end
  table.sort(names)
  for _, name in ipairs(names) do
    add('  ' .. name)
    key_at[#lines] = { col = 2, len = #name }
    local schema = schemas[name]
    local detail = 'User autocommand emitted by strdl.nvim; every payload carries version `strdl/1`.'
    if schema then
      detail = detail .. '\nRequired fields: ' .. table.concat(schema.required or {}, ', ')
      local optional = schema.optional or {}
      if #optional > 0 then
        detail = detail .. '\nOptional fields: ' .. table.concat(optional, ', ')
      end
    end
    console_at[#lines] = { label = name, detail = detail }
  end
  add('  :StrdlConsole streams live output')
end

--- Read a dotted configuration path from the active config.
--
-- Returns nil as soon as a segment is not a table or the key is absent. No
-- configuration is modified.
---@param path string Dot-separated configuration path.
---@return any Value at `path`, or nil when missing.
---@private
local function config_value(path)
  local node = config.get() or config.defaults()
  for _, key in ipairs(vim.split(path, '.', { plain = true })) do
    if type(node) ~= 'table' then
      return nil
    end
    node = node[key]
  end
  return node
end

-- Relative numbering is a window option, not a buffer or config-file change.
-- The helper is safe before the sidebar opens and after every session-only
-- edit, so setup defaults, `n`, the Settings row and Reset all agree.
--- Apply the sidebar's line-number window options from config.
--
-- When `reference.sidebar.relative_numbers` is true, replaces the built-in
-- number columns with a `statuscolumn` expression that numbers only navigable
-- rows via `strdl.sidebar.status_number`. Disabling the setting clears the
-- custom column. Absolute `number` stays off either way. No buffer text changes.
---@note Takes no parameters; changes only the sidebar window's options.
---@private
---@return nil Nothing; the function acts through side effects.
local function apply_number_options()
  if type(state.winid) ~= 'number' or not vim.api.nvim_win_is_valid(state.winid) then
    return
  end
  local enabled = config_value('reference.sidebar.relative_numbers') == true
  vim.wo[state.winid].number = false
  -- Keep relativenumber on so Neovim invalidates the statuscolumn when the
  -- cursor moves; the custom column replaces the built-in digits entirely.
  vim.wo[state.winid].relativenumber = enabled
  vim.wo[state.winid].statuscolumn = enabled
    and [[%{luaeval('require("strdl.sidebar").status_number(_A)', v:lnum)} ]]
    or ''
end

-- Short, local explanations used by the settings hover float. They mirror the
-- user manual and doc/strdl.txt; nothing here reads a file or fetches docs.
local SETTING_DETAIL = {
  ['reference.sidebar.enable'] = 'Master switch for the native tabbed sidebar. Enabled by default; set false in setup() to hide it.',
  ['reference.sidebar.width'] = 'Sidebar width in columns (' .. MIN_WIDTH .. '-100). Narrower values are clamped so tab titles and single-column method names stay readable. Use +/- (2 columns), [ / ] (12 columns), m / M (min/max), <leader>1..4 (method column snaps) or drag the left edge; the session-only edit applies immediately.',
  ['reference.sidebar.default_section'] = 'Section shown when the sidebar opens: patterns, sounds, reference, settings or export. Enter opens a float picker of those five sections.',
  ['reference.sidebar.follow_cursor'] = 'When enabled, moving the code cursor updates the Current reference row after a short debounce.',
  ['reference.sidebar.icons'] = 'Use nvim-web-devicons for pattern file icons when available; false keeps the built-in text icons.',
  ['reference.sidebar.relative_numbers'] = 'Show relative line numbers in the sidebar window, on by default. Press N or toggle this row to change it for the session; nothing is written to config.',
  ['runtime.enable'] = 'Enable the hidden runtime client. false selects the noop provider; editing and LSP keep working with no helper process.',
  ['runtime.provider'] = 'Runtime backend: headless (hidden Node/Chromium helper), custom (user adapter) or noop. A change applies to the next session.',
  ['runtime.engine.autoplay_gesture'] = "Audio consent policy: false never simulates a gesture, 'prompt' asks on first audio start. Consent is per session via :StrdlEnableAudio.",
  ['visual.enable'] = 'Enable inline image visuals for Strudel code. The sidebar toggle applies immediately; setup() controls the default.',
  ['visual.inline.image_backend'] = 'Backend used to place inline frames. vim.ui.img is the supported first-release path; there is no text fallback.',
  ['snippets.trust_external'] = "Policy for snippets outside trusted roots. 'warn' requires accept_external in the current session before browsing.",
  ['visual.image.fps'] = 'Maximum inline frame rate for images. Lower values reduce image traffic; frames are bounded by size and rate.',
  ['visual.source_highlight.enable'] = 'Highlight the currently sounding note on Strudel code lines without editing the buffer.',
  ['runtime.eval.auto_eval_mode'] = "refresh_only (default) can only refresh a running set; autostart needs an explicit manual or save-triggered eval with consent. Enter opens a float picker of both modes.",
  ['runtime.eval.debounce_ms'] = 'Debounce for auto-eval refresh requests in milliseconds. Shorter values refresh more often.',
  ['runtime.history.max_entries'] = 'Bounded number of retained evaluation history entries and runtime logs shown in Settings and :StrdlConsole.',
  ['diagnostics.update_in_insert'] = 'Allow LSP diagnostics to refresh while in Insert mode; false keeps updates to Normal mode.',
  ['lsp.completion.autotrigger'] = 'Allow built-in LSP completion to trigger automatically in Strudel buffers.',
  ['ui.statusline'] = 'Show strdl status tokens in the Neovim statusline. A display choice only.',
  ['ui.eval_marks'] = 'Show a short-lived highlight on evaluated source lines. Visual feedback only; audio consent is unaffected.',
  ['ui.logs'] = 'Target for structured StrdlLog entries; logs stay bounded and never include full compositions by default. Enter opens a float picker of quickfix or scratch.',
}

-- Session-only, validated edits (see config.set). Persistent changes still
-- belong in setup() or .strdl/config.json; nothing here writes a file.
local EDITABLE_SETTINGS = {
  { path = 'reference.sidebar.width', label = 'sidebar width', kind = 'number' },
  { path = 'reference.sidebar.follow_cursor', label = 'sidebar follow_cursor', kind = 'boolean' },
  { path = 'reference.sidebar.icons', label = 'sidebar file icons', kind = 'boolean' },
  { path = 'reference.sidebar.relative_numbers', label = 'sidebar relative_numbers', kind = 'boolean' },
  { path = 'reference.sidebar.default_section', label = 'sidebar default_section', kind = 'choice',
    choices = vim.list_slice(SECTIONS) },
  { path = 'visual.enable', label = 'inline visuals', kind = 'boolean' },
  { path = 'visual.image.fps', label = 'visual image fps', kind = 'number' },
  { path = 'visual.source_highlight.enable', label = 'current-note highlight', kind = 'boolean' },
  { path = 'runtime.eval.auto_eval_mode', label = 'auto-eval mode', kind = 'choice',
    choices = { 'refresh_only', 'autostart' } },
  { path = 'runtime.eval.debounce_ms', label = 'eval debounce_ms', kind = 'number' },
  { path = 'runtime.history.max_entries', label = 'history max_entries', kind = 'number' },
  { path = 'diagnostics.update_in_insert', label = 'diagnostics in insert', kind = 'boolean' },
  { path = 'lsp.completion.autotrigger', label = 'LSP autotrigger', kind = 'boolean' },
  { path = 'ui.statusline', label = 'statusline', kind = 'boolean' },
  { path = 'ui.eval_marks', label = 'eval marks', kind = 'boolean' },
  { path = 'ui.logs', label = 'logs target', kind = 'choice', choices = { 'quickfix', 'scratch' } },
}
for _, setting in ipairs(EDITABLE_SETTINGS) do
  setting.detail = SETTING_DETAIL[setting.path]
end

-- Web REPL settings mirrored in the sidebar. Only actionable or uniquely
-- informative rows are listed: browser-editor placeholders handled by Neovim
-- and paths already offered under Editable Settings are omitted so every
-- setting appears once. Audio knobs reach the hidden engine only on the next
-- hello/connect (ADR-0029 packet contract).
local REPL_GROUPS = { 'Audio', 'Behaviour' }
local REPL_SETTINGS = {
  { group = 'Audio', label = 'Audio Output Device', path = 'runtime.audio.audio_device_name', kind = 'device',
    detail = 'Enter opens a float picker of detected system audio outputs. Choose Default to clear the override, or type a sink name the local probe missed. The value is sent on the next hello/connect, not to an already connected session.' },
  { group = 'Audio', label = 'Audio Engine Target', value = 'webaudio', read_only = true,
    kind = 'choice', choices = { 'webaudio' },
    detail = 'Enter opens a float picker listing webaudio, the only engine target in this client. The hidden engine is built on @strudel/webaudio, so the row is display-only and nothing is changed.' },
  { group = 'Audio', label = 'Maximum Polyphony', path = 'runtime.audio.max_polyphony', kind = 'number',
    detail = 'Positive integer, sent as maxPolyphony on the next hello/connect. A connected session keeps its current value until it reconnects.' },
  { group = 'Audio', label = 'Multi Channel Orbits', path = 'runtime.audio.multi_channel_orbits', kind = 'boolean',
    detail = 'Toggles multiChannelOrbits on the next hello/connect. A connected session keeps its current value until it reconnects.' },

  { group = 'Behaviour', label = 'Hide action buttons', ui_field = 'repl_hide_actions', kind = 'ui', advanced = true,
    detail = 'Hides this section\'s Actions subsection. It is a sidebar-only display choice and is never persisted.' },
  { group = 'Behaviour', label = 'Zen Mode', ui_field = 'repl_zen', kind = 'ui', advanced = true,
    detail = 'Shows only the Web REPL settings and the More Settings control, hiding the config overview, plugin-only settings and actions.' },
}

local REPL_ADVANCED_COUNT = 0
for _, setting in ipairs(REPL_SETTINGS) do
  if setting.advanced then
    REPL_ADVANCED_COUNT = REPL_ADVANCED_COUNT + 1
  end
end

--- Resolve the displayed value of a web REPL setting row.
--
-- Reads sidebar UI fields as `on`/`off`, configuration paths through
-- `config_value` with a `default` device display, and falls back to the
-- setting's literal `value`.
---@param setting table REPL setting descriptor.
---@return string Display value.
---@private
local function repl_value(setting)
  if setting.ui_field then
    return state[setting.ui_field] and 'on' or 'off'
  end
  if setting.path then
    local value = config_value(setting.path)
    if setting.kind == 'device' and (value == false or value == nil) then
      return 'default'
    end
    return tostring(value)
  end
  return tostring(setting.value)
end

--- Render one web REPL setting row and record its metadata.
--
-- Appends the label and value, marks read-only rows and stores a copy of the
-- setting in `setting_at` with `repl = true` for hover and Enter actions.
---@param lines string[] Accumulator of rendered lines.
---@param add callback Row callback accepting the line and label keys.
---@param setting_at table Row-to-setting map to populate.
---@param setting table REPL setting descriptor.
---@param key_at table Row-to-key metadata map to populate.
---@private
---@return nil Nothing; the function acts through side effects.
local function add_repl_setting(lines, add, setting_at, setting, key_at)
  local value = repl_value(setting)
  local line = '  ' .. setting.label .. ': ' .. value
  add(line, { setting.label })
  if key_at and setting.kind == 'choice' then
    local row = #lines
    local existing = key_at[row] or {}
    local marks = type(existing[1]) == 'table' and vim.list_extend({}, existing) or { existing }
    marks[#marks + 1] = {
      col = #setting.label + 4, len = #value, hl = 'StrdlSidebarAction',
    }
    key_at[row] = marks
  end
  setting_at[#lines] = vim.tbl_extend('force', { repl = true }, setting)
end

--- Render the mirrored web REPL settings by group.
--
-- Shows advanced rows only when expanded and adds a `More Settings` fold row
-- under Audio. Every row is either display-only or a validated session-only
-- edit; no browser setting is fetched or persisted.
---@param lines string[] Accumulator of rendered lines.
---@param add callback Row callback used by `add_repl_setting`.
---@param section callback Section-title callback.
---@param setting_at table Row-to-setting map to populate.
---@param key_at table Row-to-key metadata map to populate.
---@private
---@return nil Nothing; the function acts through side effects.
local function render_repl_settings(lines, add, section, setting_at, key_at)
  for _, group in ipairs(REPL_GROUPS) do
    local shown = false
    for _, setting in ipairs(REPL_SETTINGS) do
      if setting.group == group and (not setting.advanced or state.repl_expanded) then
        shown = true
        break
      end
    end
    if shown then
      section('Web REPL — ' .. group)
      for _, setting in ipairs(REPL_SETTINGS) do
        if setting.group == group and (not setting.advanced or state.repl_expanded) then
          add_repl_setting(lines, add, setting_at, setting, key_at)
        end
      end
    end
    if group == 'Audio' then
      -- A fold glyph and a hidden-row count make it obvious this row expands
      -- more settings, using the same affordance as the reference tree.
      local fold = glyph(state.repl_expanded and 'dir_open' or 'dir_closed')
      local label = state.repl_expanded
        and 'More Settings (Enter to hide advanced)'
        or ('More Settings (' .. REPL_ADVANCED_COUNT .. ' hidden — Enter to show advanced)')
      local row = '  ' .. fold .. ' ' .. label
      add(row)
      key_at[#lines] = { { col = 2, len = #row - 2, hl = 'StrdlSidebarFold' } }
      setting_at[#lines] = {
        repl = true, kind = 'expander', label = 'More Settings',
        detail = 'Reveals the web REPL editor and behaviour settings. This is a local display choice; nothing is persisted.',
      }
    end
  end
end

-- Wrap a prose note to the current sidebar width so it reflows when the split
-- is resized. Continuation lines keep the leading indentation of the first
-- line; words wider than the available room are split by display width.
--- Wrap a prose note to the current sidebar width.
--
-- Preserves the leading indentation on continuation lines and splits words
-- wider than the available room by display width so notes reflow on resize.
---@param text string Prose note, possibly indented.
---@param width number Available sidebar width.
---@return string[] Wrapped note lines.
---@private
wrap_note = function(text, width)
  local indent = text:match('^(%s*)') or ''
  local room = math.max(1, width - #indent - 1)
  local out, current = {}, nil
  --- Flush the current wrapped word into the output list.
  --
  -- Mutates the enclosing `out` and `current` locals.
  ---@note Takes no parameters and returns nothing.
  ---@private
  local function push()
    if current then
      out[#out + 1] = indent .. current
      current = nil
    end
  end
  for word in text:gmatch('%S+') do
    while vim.fn.strdisplaywidth(word) > room do
      push()
      local chunk, used, index = '', 0, 1
      while index <= #word do
        local char = word:sub(index, index)
        local char_width = vim.fn.strdisplaywidth(char)
        if used + char_width > room then
          break
        end
        chunk = chunk .. char
        used = used + char_width
        index = index + 1
      end
      if chunk == '' then
        chunk, index = word:sub(1, 1), 2
      end
      out[#out + 1] = indent .. chunk
      word = word:sub(index)
    end
    if word ~= '' then
      if not current then
        current = word
      elseif vim.fn.strdisplaywidth(current) + 1 + vim.fn.strdisplaywidth(word) <= room then
        current = current .. ' ' .. word
      else
        push()
        current = word
      end
    end
  end
  push()
  return #out > 0 and out or { text }
end

--- Render read-only configuration, mirrored REPL rows, live status and toggles.
--
-- In non-zen mode shows the config overview, editable session-only paths and
-- deduplicated runtime status. Zen mode hides the overview and actions;
-- `repl_hide_actions` hides actions.
-- Every row is either display-only or an existing safe toggle; no config file
-- is written and no snippet is evaluated.
---@param lines string[] Accumulator of rendered lines.
---@param add callback Row callback accepting the line and optional label keys.
---@param section callback Section-title callback.
---@param toggle_at table Row-to-toggle map to populate.
---@param setting_at table Row-to-setting map to populate.
---@param key_at table Row-to-key metadata map to populate.
---@param console_at table Row-to-detail metadata map to populate.
---@private
---@return nil Nothing; the function acts through side effects.
local function render_settings(lines, add, section, toggle_at, setting_at, key_at, console_at)
  --- Append a second highlight mark to a settings row.
  --
  -- Used for active choice values and actionable labels so the user can see
  -- which option is selected and which words can be applied with Enter.
  ---@param row number One-based row in the rendered sidebar.
  ---@param col number Zero-based byte column where the mark starts.
  ---@param len number Byte length of the mark.
  ---@param hl string Highlight group to apply.
  ---@private
  local function append_mark(row, col, len, hl)
    local existing = key_at[row] or {}
    local marks = type(existing[1]) == 'table' and vim.list_extend({}, existing) or { existing }
    marks[#marks + 1] = { col = col, len = len, hl = hl }
    key_at[row] = marks
  end
  --- Append a settings key/value row with optional hover metadata.
  --
  -- Records the key span for highlighting and, when `path` is given, a
  -- read-only setting descriptor for the hover float.
  ---@param indent string Leading indentation.
  ---@param key string Setting label.
  ---@param value any Display value.
  ---@param hl string|nil Optional highlight group.
  ---@param path string|nil Configuration path for hover info.
  ---@param kind string|nil Setting kind for hover info.
  ---@param pad_to number|nil Target column for the colon, aligning values.
  ---@private
  local function add_pair(indent, key, value, hl, path, kind, pad_to)
    local key_width = pad_to and math.max(#key, pad_to - #indent) or #key
    local pad = string.rep(' ', key_width - #key)
    add(indent .. key .. pad .. ': ' .. tostring(value))
    key_at[#lines] = { col = #indent, len = #key, hl = hl }
    if kind == 'choice' then
      append_mark(#lines, #indent + key_width + 2, #tostring(value), 'StrdlSidebarAction')
    end
    if path then
      setting_at[#lines] = {
        label = path, path = path, read_only = true, detail = SETTING_DETAIL[path],
      }
    end
  end
  --- Append a visual group label that navigation should skip.
  --
  -- Marks the row with `skip_nav` so `<Down>`/`<Up>` do not stop on it.
  ---@param indent string Leading indentation.
  ---@param key string Group label.
  ---@private
  local function add_group(indent, key)
    add(indent .. key .. ':')
    -- Group labels are visual separators, not stops for <Down>/<Up>.
    key_at[#lines] = { col = #indent, len = #key, skip_nav = true }
  end
  -- Web REPL rows arrive as a full line plus their label; mark the label as a
  -- key so it keeps the same colour as the other settings keys.
  --- Append a REPL row and highlight each labelled key it contains.
  --
  -- Records one key range per label whose colon directly follows it.
  ---@param value string Complete row text.
  ---@param keys string[]|nil Labels to highlight.
  ---@private
  local function add_keyed(value, keys)
    add(value)
    local marks = {}
    for _, key in ipairs(keys or {}) do
      local start = value:find(key, 1, true)
      if start and value:sub(start + #key, start + #key) == ':' then
        marks[#marks + 1] = { col = start - 1, len = #key }
      end
    end
    if #marks > 0 then
      key_at[#lines] = marks
    end
  end
  -- Reset is a destructive local action, so it lives at the very bottom of
  -- the section and is coloured red to set it apart from ordinary settings.
  --- Append the session-only Reset Settings action at the section bottom.
  --
  -- Colours it as a destructive action and registers a `reset` setting row.
  ---@note Takes no parameters and returns nothing.
  ---@private
  local function add_reset_row()
    add('')
    local label = 'Reset Settings'
    local col = math.max(0, M.content_width() - #label)
    local row = string.rep(' ', col) .. label
    add(row)
    key_at[#lines] = { { col = col, len = #label, hl = 'StrdlSidebarReset' } }
    setting_at[#lines] = {
      repl = true, kind = 'reset', label = 'Reset Settings',
      detail = 'Restores session-only sidebar edits to setup() defaults. No config file is written; reload or setup() reapplies project config.',
    }
  end
  if not state.repl_zen then
    section('Settings')
    local cfg = config.get() or config.defaults()
    add_pair('  ', 'enable', cfg.reference.sidebar.enable, nil, 'reference.sidebar.enable')
    add_pair('  ', 'width', cfg.reference.sidebar.width, nil, 'reference.sidebar.width')
    add_pair('  ', 'section', cfg.reference.sidebar.default_section, nil, 'reference.sidebar.default_section')
    add_pair('  ', 'follow_cursor', cfg.reference.sidebar.follow_cursor, nil, 'reference.sidebar.follow_cursor')
    add_pair('  ', 'icons', cfg.reference.sidebar.icons, nil, 'reference.sidebar.icons')
    add_pair('  ', 'relative_numbers', cfg.reference.sidebar.relative_numbers, nil, 'reference.sidebar.relative_numbers')
    add_group('  ', 'runtime')
    add_pair('    ', 'enable', cfg.runtime.enable, 'StrdlConsoleSubKey', 'runtime.enable')
    add_pair('    ', 'provider', cfg.runtime.provider, 'StrdlConsoleSubKey', 'runtime.provider')
    add_pair('  ', 'autoplay_gesture', cfg.runtime.engine.autoplay_gesture, nil, 'runtime.engine.autoplay_gesture')
    add_group('  ', 'visual')
    add_pair('    ', 'enable', cfg.visual.enable, 'StrdlConsoleSubKey', 'visual.enable')
    add_pair('    ', 'backend', cfg.visual.inline.image_backend, 'StrdlConsoleSubKey', 'visual.inline.image_backend')
    add_pair('  ', 'snippets.trust_external', cfg.snippets.trust_external, nil, 'snippets.trust_external')
  end

  render_repl_settings(lines, add_keyed, section, setting_at, key_at)

  if state.repl_zen then
    add_reset_row()
    return
  end

  section('Editable Settings (Enter to Change)')
  for _, setting in ipairs(EDITABLE_SETTINGS) do
    add_pair('    ', setting.label, config_value(setting.path), nil, nil, setting.kind, 28)
    setting_at[#lines] = setting
  end
  for _, part in ipairs(wrap_note('  session-only; width, relative numbers and visuals apply immediately; persistent changes belong in setup() or .strdl/config.json', M.content_width())) do
    add(part)
  end

  render_live_status(lines, add, section, key_at, console_at)

  if state.repl_hide_actions then
    add_reset_row()
    return
  end

  section('Actions (Enter to Apply)')
  local toggles = {
    {
      label = 'mute / unmute',
      detail = 'Toggles playback muting for the current session. No config file is written.',
      action = function()
        require('strdl.api').mute(nil)
      end,
    },
    {
      label = 'auto-eval toggle',
      detail = 'Enables or disables opt-in auto-evaluation. Defaults to off; refresh_only never starts a set.',
      action = function()
        require('strdl.api').toggle_auto_eval()
      end,
    },
    {
      label = 'grant audio consent',
      detail = 'Grants per-session autoplay consent. It is never persisted.',
      action = function()
        require('strdl.api').grant_autoplay()
      end,
    },
  }
  for _, toggle in ipairs(toggles) do
    add('    ' .. toggle.label)
    key_at[#lines] = { col = 4, len = #toggle.label, hl = 'StrdlSidebarAction' }
    toggle_at[#lines] = toggle
  end
  add_reset_row()
end

--- Build a notification callback for an export action.
---
--- Reports the saved path on success and the helper error on failure. No
--- notification is emitted until the action is explicitly invoked.
---@param label string Human-readable export kind.
---@return callback Callback called as `(err, result)` by the export API.
---@private
function M._export_callback(label)
  return function(err, result)
    if err then
      vim.notify('strdl.nvim: ' .. tostring(err.message or err), vim.log.levels.WARN,
        { title = 'strdl.nvim' })
    elseif result and result.path then
      vim.notify('strdl.nvim: saved ' .. label .. ': ' .. result.path,
        vim.log.levels.INFO, { title = 'strdl.nvim' })
    end
  end
end

--- Render the bounded local export view.
---
--- Reads only the configured directory and gates from config; every action
--- delegates to the public export API, which revalidates against the active
--- session. Rendering never starts an export, writes a file or contacts a
--- network. Disabled kinds are displayed as unavailable.
---@param lines string[] Line accumulator.
---@param add fun(value: any) Line append helper.
---@param section fun(title: string, adjacent?: boolean) Heading helper.
---@param toggle_at table Row-to-action map to populate.
---@param key_at table Row-to-highlight map to populate.
---@param console_at table Row-to-detail map to populate.
---@return nil Nothing; the function acts through side effects.
---@private
function M._render_export(lines, add, section, toggle_at, key_at, console_at)
  local cfg = config.get()
  local io = (cfg.runtime and cfg.runtime.io) or {}
  local export_cfg = io.export or {}
  section('Export Gates')
  add('  dir: ' .. tostring(export_cfg.dir or '.strdl/export'))
  console_at[#lines] = {
    label = 'dir',
    detail = 'Exports may only write inside runtime.io.export.dir. No path is written by opening this tab.',
  }
  for _, kind in ipairs({ 'wav', 'png', 'events' }) do
    local enabled = export_cfg[kind] == true
    add('  ' .. kind .. ': ' .. (enabled and 'enabled' or 'disabled'))
    console_at[#lines] = {
      label = kind,
      detail = 'runtime.io.export.' .. kind .. ' is ' .. (enabled and 'enabled' or 'disabled')
        .. '. The active session gate is authoritative when an action runs.',
    }
  end

  section('Actions (Enter to Apply)')
  local actions = {
    { label = 'export wav', detail = 'Render the active pattern to WAV under the configured export directory.',
      action = function() require('strdl.api').export_wav({}, M._export_callback('WAV')) end },
    { label = 'export png', detail = 'Export a local @strudel/draw or Hydra canvas frame as PNG.',
      action = function() require('strdl.api').export_png({}, M._export_callback('PNG')) end },
    { label = 'export events', detail = 'Write redacted pattern events as JSONL.',
      action = function() require('strdl.api').export_events({}, M._export_callback('events')) end },
  }
  for _, action in ipairs(actions) do
    add('    ' .. action.label)
    key_at[#lines] = { col = 4, len = #action.label, hl = 'StrdlSidebarAction' }
    toggle_at[#lines] = action
  end
  for _, part in ipairs(wrap_note(
    '  opt-in and default-off; no export on open or selection; disabled kinds report io_disabled',
    M.content_width())) do
    add(part)
  end
end

--- Render the current sidebar section into lines and row metadata.
--
-- Dispatches to the active section renderer then publishes all row maps into
-- module state for cursor, mouse and hover actions. Pure rendering: no buffers
-- or windows are created or focused.
---@return string[] Rendered lines.
---@return table Row-to-reference-entry map.
---@return table Row-to-resource map.
function M.build()
  state.devicons = nil
  -- Recomputed by add_tab_row (one or two tab rows plus separator); the
  -- reference renderer extends it to include the pinned Current block.
  state.header_last = 2
  state.reference_first_row = nil
  local lines = {}
  local entry_at = {}
  local method_cells = {}
  local resource_at = {}
  local file_at = {}
  local sound_at = {}
  local sound_meta_at = {}
  local toggle_at = {}
  local setting_at = {}
  local node_at = {}
  local icon_at = {}
  local marker_at = {}
  local key_at = {}
  local console_at = {}
  --- Append a rendered line to the build accumulator.
  --
  -- Converts the value with `tostring`.
  ---@param value any Line content.
  ---@private
  local function add(value)
    lines[#lines + 1] = tostring(value)
  end
  --- Append a markdown-style section heading.
  --
  -- Adds a blank separator first unless the caller already placed one, as the
  -- pinned Reference header does with its closing separator row.
  ---@param title string Section title.
  ---@param adjacent boolean|nil Whether the heading follows a separator row.
  ---@private
  local function section(title, adjacent)
    if not adjacent then
      add('')
    end
    add('## ' .. title)
  end

  state.sound_cells_at = {}
  state.node_cells_at = {}
  add_tab_row(lines)
  if state.section == 'patterns' then
    render_patterns(lines, add, section, file_at, node_at, icon_at, marker_at)
  elseif state.section == 'sounds' then
    render_sounds(lines, add, section, sound_at, sound_meta_at, key_at,
      resource_at, node_at, icon_at, state.sound_cells_at, state.node_cells_at)
  elseif state.section == 'settings' then
    render_settings(lines, add, section, toggle_at, setting_at, key_at, console_at)
  elseif state.section == 'export' then
    M._render_export(lines, add, section, toggle_at, key_at, console_at)
  else
    render_reference(lines, add, section, entry_at, resource_at, node_at, icon_at, method_cells, key_at)
  end

  state.entry_at = entry_at
  state.method_cells = method_cells
  state.resource_at = resource_at
  state.file_at = file_at
  state.sound_at = sound_at
  state.sound_meta_at = sound_meta_at
  state.toggle_at = toggle_at
  state.setting_at = setting_at
  state.node_at = node_at
  state.icon_at = icon_at
  state.marker_at = marker_at
  state.key_at = key_at
  state.console_at = console_at
  -- Cache the navigable rows so the statuscolumn can number only stops that
  -- j/k actually visits, making count-based jumps match the displayed numbers.
  state.useful_rows = {}
  state.useful_index = {}
  for index in ipairs(lines) do
    if M.useful_row(index) then
      state.useful_index[index] = #state.useful_rows + 1
      state.useful_rows[#state.useful_rows + 1] = index
    end
  end
  return lines, entry_at, resource_at
end

--- Repaint the sidebar buffer with freshly rendered lines.
--
-- Rebuilds through `M.build`, writes the lines with modifiable temporarily
-- enabled, reapplies headers, selected/unselected tabs, separators, icons, git
-- markers and keys as extmarks,
-- then syncs the pinned header overlay. A missing or invalid buffer is a no-op.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function apply_lines()
  if type(state.bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(state.bufnr) then
    return
  end
  local lines = M.build()
  state.lines = lines
  vim.api.nvim_buf_clear_namespace(state.bufnr, NS.icon, 0, -1)
  vim.bo[state.bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(state.bufnr, 0, -1, true, lines)
  vim.bo[state.bufnr].modifiable = false
  ensure_ui_highlight()
  -- Lua patterns cannot repeat a multibyte glyph, so compare whole rows built
  -- from the separator glyph instead of matching `─+`.
  local sep_glyph = glyph('separator')
  local sep_len = #sep_glyph
  for index, line in ipairs(lines) do
    if line:match('^## ') then
      vim.api.nvim_buf_set_extmark(state.bufnr, NS.icon, index - 1, 0, {
        end_col = #line, hl_group = 'StrdlSidebarHeader',
      })
    end
    if #line > 0 and #line % sep_len == 0
      and line == string.rep(sep_glyph, #line / sep_len) then
      vim.api.nvim_buf_set_extmark(state.bufnr, NS.icon, index - 1, 0, {
        end_col = #line, hl_group = 'StrdlSidebarSeparator',
      })
    end
  end
  local tab = state.tab_spans and state.tab_spans[state.tab_index]
  if tab then
    vim.api.nvim_buf_set_extmark(state.bufnr, NS.icon, tab.row - 1,
      tab.start - 1, { end_col = tab.stop, hl_group = 'StrdlSidebarTab' })
    for index, span in ipairs(state.tab_spans) do
      if index ~= state.tab_index then
        vim.api.nvim_buf_set_extmark(state.bufnr, NS.icon, span.row - 1,
          span.start - 1, { end_col = span.stop, hl_group = 'StrdlSidebarTabInactive' })
      end
    end
  end
  for row, meta in pairs(state.icon_at or {}) do
    if meta then
      -- A multi-column method row carries one icon per column.
      local metas = meta.hl and { meta } or meta
      for _, cell in ipairs(metas) do
        if cell and cell.hl then
          vim.api.nvim_buf_set_extmark(state.bufnr, NS.icon, row - 1, cell.col, {
            end_col = cell.col + #cell.icon, hl_group = cell.hl,
          })
        end
      end
    end
  end
  if next(state.marker_at or {}) ~= nil then
    ensure_git_highlight()
    for row, meta in pairs(state.marker_at) do
      if meta and meta.hl then
        vim.api.nvim_buf_set_extmark(state.bufnr, NS.icon, row - 1, meta.col, {
          end_col = meta.col + #meta.text, hl_group = meta.hl,
        })
      end
    end
  end
  for row, meta in pairs(state.key_at or {}) do
    if meta then
      -- A settings row can highlight several keys (for example "enable" and
      -- "width"), so key_at rows may hold a list of ranges.
      local marks = meta[1] and meta or { meta }
      for _, mark in ipairs(marks) do
        vim.api.nvim_buf_set_extmark(state.bufnr, NS.icon, row - 1, mark.col, {
          end_col = mark.col + mark.len, hl_group = mark.hl or 'StrdlConsoleKey',
        })
      end
    end
  end
  sync_header()
end

--- Rebuild and repaint the open sidebar.
--
-- Safe to call when no buffer exists; still returns the freshly built lines.
-- Used by status events, toggle actions and section or width changes.
---@return string[] Current rendered lines.
function M.refresh()
  apply_lines()
  return state.lines
end

--- Switch the sidebar to a named section.
--
-- Closes hover and sound floats, cancels the hover timer, updates the active
-- tab and refreshes. When open, the cursor moves to the tab row, except on the
-- reference tab where it lands on the first catalogue folder below the pinned
-- Current section.
---@param name string One of `patterns`, `sounds`, `reference`, `settings`, `export`.
---@return boolean True when the section was valid and applied.
function M.set_section(name)
  if not SECTION_SET[name] then
    return false
  end
  state.hover_timer = stop_timer(state.hover_timer)
  if type(state.hover_win) == 'number' and vim.api.nvim_win_is_valid(state.hover_win) then
    pcall(vim.api.nvim_win_close, state.hover_win, true)
  end
  state.hover_win = nil
  close_sound_float()
  state.section = name
  state.tab_index = section_index(name)
  M.refresh()
  -- A section switch starts at the top of the new buffer, not at whatever row
  -- the previous section happened to be scrolled to. On the reference tab the
  -- first useful row is the first catalogue folder, not the pinned header.
  if M.is_open() then
    if name == 'reference' and type(state.reference_first_row) == 'number' then
      vim.api.nvim_win_set_cursor(state.winid, { state.reference_first_row, 0 })
    else
      local tab = state.tab_spans and state.tab_spans[state.tab_index]
      local col = tab and tab.start - 1 or 0
      local row = tab and tab.row or state.tab_line or 1
      vim.api.nvim_win_set_cursor(state.winid, { row, col })
    end
  end
  return true
end

-- One-line input float for settings values and custom maps. The plugin owns
-- the window, so <Esc> and <C-c> always cancel regardless of the user's
-- vim.ui.input provider, and closing it never leaves a stale prompt behind.
local INPUT_NAME = 'strdl://sidebar/input'
--- Open a one-line owned input float for settings values and custom maps.
--
-- The plugin owns the window so `<Esc>` and `<C-c>` always cancel regardless
-- of the user's `vim.ui.input` provider. Closing removes the autocmd group,
-- window and scratch buffer and returns focus to the sidebar. A non-empty
-- `default` is pre-filled and insert mode starts after it (end of line), so
-- typing never lands inside it. The confirm callback receives the entered
-- string, or nil on cancel.
---@param opts table|nil Options: `title` and `default` string.
---@param on_confirm callback Called with the input string or nil.
---@return number Window id of the opened input float.
---@private
local function open_input_float(opts, on_confirm)
  opts = type(opts) == 'table' and opts or {}
  local title = tostring(opts.title or 'Input')
  local initial = type(opts.default) == 'string' and opts.default or ''
  local bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, bufnr, INPUT_NAME)
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].buflisted = false
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { initial })
  local width = math.min(70, math.max(24, #title + 6, #initial + 2))
  local winid = vim.api.nvim_open_win(bufnr, true, {
    relative = 'editor',
    row = math.max(0, vim.o.lines - 4),
    col = math.max(0, vim.o.columns - width - 2),
    width = width, height = 1,
    border = 'rounded', style = 'minimal', focusable = true,
    title = ' ' .. title .. ' ',
  })
  vim.wo[winid].number = false
  vim.wo[winid].relativenumber = false
  vim.wo[winid].statuscolumn = ''
  vim.wo[winid].signcolumn = 'no'
  -- Colour the owned border title like other float titles; the prompt text
  -- itself stays plain so typed values are not restyled while editing. Define
  -- both groups first: an undefined winhighlight group would be created empty.
  ensure_ui_highlight()
  ensure_hover_highlight()
  vim.wo[winid].winhighlight = 'FloatTitle:StrdlHoverTitle'
  local group = vim.api.nvim_create_augroup('strdl_sidebar_input', { clear = true })
  local closed = false
  --- Close the input float once and deliver the result.
  --
  -- Guarded against re-entry, removes the augroup/window/buffer, restores the
  -- sidebar as the current window and normal mode, then calls `on_confirm`.
  -- Normal mode is restored before the callback so a nested prompt can start
  -- insert mode again.
  ---@param value string|nil Confirmed input, or nil on cancel.
  ---@private
  local function finish(value)
    if closed then
      return
    end
    closed = true
    pcall(vim.api.nvim_del_augroup_by_id, group)
    if vim.api.nvim_win_is_valid(winid) then
      pcall(vim.api.nvim_win_close, winid, true)
    end
    if vim.api.nvim_buf_is_valid(bufnr) then
      pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
    end
    if M.is_open() and vim.api.nvim_win_is_valid(state.winid) then
      vim.api.nvim_set_current_win(state.winid)
    end
    -- Prompts open with `startinsert!`; without this the sidebar stays in
    -- insert mode after the last confirm.
    if vim.fn.mode():sub(1, 1) == 'i' then
      vim.cmd('stopinsert')
    end
    on_confirm(value)
  end
  --- Confirm the current first line of the input buffer.
  --
  ---@note Takes no parameters; delegates to `finish` with the line text.
  ---@private
  local function apply()
    finish(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or '')
  end
  --- Cancel the input without applying a value.
  --
  ---@note Takes no parameters; delegates to `finish` with nil.
  ---@private
  local function cancel()
    finish(nil)
  end
  local map_opts = { buffer = bufnr, silent = true, nowait = true }
  for _, mode in ipairs({ 'i', 'n' }) do
    vim.keymap.set(mode, '<CR>', apply,
      vim.tbl_extend('force', map_opts, { desc = 'Confirm Strudel input' }))
    vim.keymap.set(mode, '<C-c>', cancel,
      vim.tbl_extend('force', map_opts, { desc = 'Cancel Strudel input' }))
    vim.keymap.set(mode, '<Esc>', cancel,
      vim.tbl_extend('force', map_opts, {
        -- Insert-mode Esc waits for a possible terminal escape sequence.
        nowait = mode == 'n',
        desc = 'Cancel Strudel input',
      }))
  end
  vim.keymap.set('n', 'q', cancel,
    vim.tbl_extend('force', map_opts, { desc = 'Cancel Strudel input' }))
  vim.api.nvim_create_autocmd('WinLeave', {
    group = group, buffer = bufnr, callback = cancel,
  })
  vim.api.nvim_win_set_cursor(winid, { 1, #initial })
  -- Normal-mode cursor columns clamp to the last character, which would start
  -- insert mode inside a pre-filled default. The `!` form appends at end of
  -- line, so typed text follows the default instead of splitting it.
  vim.cmd('startinsert!')
  return winid
end

-- Session-only custom sample maps. The sidebar asks for a URL, derives a
-- display name, and lists the result; it never fetches or registers the map
-- itself. Evaluating samples('<url>') in a code buffer remains the user's call.
--- Add a session-only custom sample map through two input floats.
--
-- Prompts for an `http(s)://` or `github:` URL (pre-filled with `https://`)
-- and a display name, rejects duplicates, appends the entry to
-- `state.custom_maps` and refreshes. The map is never fetched or registered
-- here, no config file is written, and the entry disappears on reload.
-- Returns false when the per-session cap is hit.
---@return boolean True when the prompt flow was started.
function M.add_custom_map()
  if #(state.custom_maps or {}) >= LIMITS.custom_maps then
    vim.notify('strdl.nvim: at most ' .. LIMITS.custom_maps .. ' custom sample maps per session',
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  open_input_float({ title = 'Sample map URL (https:// or github:)', default = 'https://' }, function(url_raw)
    if url_raw == nil then
      return
    end
    local url = vim.trim(url_raw)
    if url == '' then
      return
    end
    if not url:match('^https?://') and not url:match('^github:') then
      vim.notify('strdl.nvim: sample map URL must start with http://, https:// or github:',
        vim.log.levels.WARN, { title = 'strdl.nvim' })
      return
    end
    --- Check a custom map name or URL against built-in and custom maps.
    --
    ---@param name string Proposed display name.
    ---@param candidate string Proposed URL.
    ---@return boolean True when either value is already listed.
    ---@private
    local function known(name, candidate)
      for _, map in ipairs(SAMPLE_MAPS_MODULE.network_entries()) do
        if map.name == name or map.url == candidate then
          return true
        end
      end
      for _, map in ipairs(state.custom_maps) do
        if map.name == name or map.url == candidate then
          return true
        end
      end
      return false
    end
    local derived = vim.fs.basename((url:gsub('[?#].*$', ''))) or ''
    derived = derived:gsub('%.json$', '')
    if derived == '' then
      derived = 'custom map'
    end
    open_input_float({ title = 'Display name [' .. derived .. ']', default = derived },
      function(name_raw)
        if name_raw == nil then
          return
        end
        local name = vim.trim(name_raw)
        if name == '' then
          name = derived
        end
        if known(name, url) then
          vim.notify('strdl.nvim: sample map name or URL is already listed',
            vim.log.levels.WARN, { title = 'strdl.nvim' })
          return
        end
        state.custom_maps[#state.custom_maps + 1] = { name = name, url = url }
        M.refresh()
        vim.notify('strdl.nvim: added sample map ' .. name .. ' (session-only)',
          vim.log.levels.INFO, { title = 'strdl.nvim' })
      end)
  end)
  return true
end

--- Invert a fold node's expanded state and refresh.
--
-- Pattern folders and reference categories start collapsed, so toggling
-- explicitly stores the opposite boolean.
---@param id string Fold node id.
---@return string|boolean The new expanded state, or false for an invalid id.
function M.toggle_node(id)
  if type(id) ~= 'string' or id == '' then
    return false
  end
  state.expanded[id] = not state.expanded[id]
  M.refresh()
  return state.expanded[id]
end

--- Expand a fold node and refresh.
--
---@param id string Fold node id.
---@return boolean True when the id was valid.
function M.expand_node(id)
  if type(id) ~= 'string' or id == '' then
    return false
  end
  state.expanded[id] = true
  M.refresh()
  return true
end

--- Collapse a fold node and refresh.
--
-- Stores an explicit `false` so a category stays closed across refreshes.
---@param id string Fold node id.
---@return boolean True when the id was valid.
function M.collapse_node(id)
  if type(id) ~= 'string' or id == '' then
    return false
  end
  -- false is explicit so the node stays closed across refreshes.
  state.expanded[id] = false
  M.refresh()
  return true
end

--- Pin or clear the word shown in the Current reference row.
--
-- A non-empty string pins the word; any other value clears the pin. Refreshes
-- the sidebar and returns the stored pin.
---@param word string|nil Word to pin, or nil to clear.
---@return string|nil The resulting pinned word.
function M.pin(word)
  if type(word) == 'string' and word ~= '' then
    state.pinned = word
  else
    state.pinned = nil
  end
  M.refresh()
  return state.pinned
end

-- Top-level chained method positions (`.name(`), skipping strings and nested
-- calls so dots inside arguments are never treated as chain boundaries.
--- Find top-level chained-method positions in a Strudel line.
--
-- Scans for `.name(` at paren depth zero, skipping quoted strings and nested
-- calls so dots inside arguments are never mistaken for chain boundaries.
---@param line string Source line to scan.
---@return number[] Byte positions of chain dots.
---@private
local function chain_points(line)
  local points = {}
  local depth, quote, index = 0, nil, 1
  while index <= #line do
    local char = line:sub(index, index)
    if quote then
      if char == '\\' then
        index = index + 2
      else
        if char == quote then
          quote = nil
        end
        index = index + 1
      end
    elseif char == '"' or char == "'" or char == '`' then
      quote = char
      index = index + 1
    elseif char == '(' then
      depth = depth + 1
      index = index + 1
    elseif char == ')' then
      depth = math.max(0, depth - 1)
      index = index + 1
    elseif char == '.' and depth == 0 and line:sub(index + 1):match('^[%w_]+%s*%(') then
      points[#points + 1] = index
      index = index + 1
    else
      index = index + 1
    end
  end
  return points
end

-- Formatter-style display for a long chain: one method per line, indented like
-- the LSP formatter. Preview only; it never evaluates or edits a code buffer.
--- Format a long method chain as one indented method per line.
--
-- Preview only for documentation floats; never evaluates or edits a code
-- buffer. Returns nil when fewer than two top-level chain points exist.
---@param line string Source line to format.
---@return string[]|nil Formatted lines, or nil for a short chain.
---@private
local function format_strudel_chain(line)
  local prefix = line:match('^(%s*)') or ''
  local body = line:sub(#prefix + 1)
  local points = chain_points(body)
  if #points < 2 then
    return nil
  end
  local pieces, previous = {}, 1
  for _, point in ipairs(points) do
    local segment = body:sub(previous, point - 1):gsub('^%s+', ''):gsub('%s+$', '')
    pieces[#pieces + 1] = (#pieces == 0 and prefix or (prefix .. '  ')) .. segment
    previous = point
  end
  local tail = body:sub(previous):gsub('^%s+', ''):gsub('%s+$', '')
  pieces[#pieces + 1] = prefix .. '  ' .. tail
  return pieces
end

-- A call expression is one atom: parentheses and quoted strings are consumed
-- whole, so a wrap can never land in the middle of a method call.
--- Split a float line into wrap-safe atoms.
--
-- Parenthesized calls and quoted strings are consumed whole and marked as
-- code so wrapping never lands inside a call or literal.
---@param line string Line to split.
---@return table[] Atoms with `text` and `code` fields.
---@private
local function split_float_atoms(line)
  local atoms = {}
  local index = 1
  while index <= #line do
    if line:sub(index, index):match('%s') then
      index = index + 1
    else
      local start = index
      local name = line:sub(index):match('^%.?[%w_]+%s*%(')
      if name then
        local open = index + #name - 1
        local depth, quote = 0, nil
        while open <= #line do
          local char = line:sub(open, open)
          if quote then
            if char == '\\' then
              open = open + 2
            else
              if char == quote then
                quote = nil
              end
              open = open + 1
            end
          elseif char == '"' or char == "'" or char == '`' then
            quote = char
            open = open + 1
          elseif char == '(' then
            depth = depth + 1
            open = open + 1
          elseif char == ')' then
            depth = depth - 1
            open = open + 1
            if depth == 0 then
              break
            end
          else
            open = open + 1
          end
        end
        -- `open` sits just past the closing ')', so keep a following dot or
        -- comma but drop a trailing space that would double on rejoin.
        atoms[#atoms + 1] = { text = line:sub(start, open):gsub('%s+$', ''), code = true }
        index = open + 1
      else
        while index <= #line and not line:sub(index, index):match('%s') do
          index = index + 1
        end
        atoms[#atoms + 1] = { text = line:sub(start, index - 1), code = false }
      end
    end
  end
  return atoms
end

--- Wrap one float line to a width without breaking call expressions.
--
-- Long plain words may be split; code atoms stay whole and rely on the
-- window's wrap options when wider than the float. A short trailing row is
-- rebalanced against its predecessor so a lone word never sits between two
-- otherwise full rows.
---@param line string Line to wrap.
---@param width number Available width in bytes.
---@return string[] Wrapped lines.
---@private
local function wrap_float_line(line, width)
  if #line <= width then
    return { line }
  end
  local prefix = line:match('^(%s*)') or ''
  local room = math.max(8, width - #prefix)
  local out, current = {}, prefix
  local has_code, split_long = false, false
  --- Flush the accumulated wrapped line and reset to the prefix.
  --
  -- Mutates the enclosing `out` and `current` locals.
  ---@note Takes no parameters and returns nothing.
  ---@private
  local function push()
    if current ~= prefix then
      out[#out + 1] = current
      current = prefix
    end
  end
  for _, atom in ipairs(split_float_atoms(line)) do
    local word = atom.text
    has_code = has_code or atom.code == true
    -- Plain long words may still be split; a call stays whole even when it is
    -- wider than the float, leaving visual wrap to the window's wrap options.
    if #word > room and not atom.code then
      push()
      split_long = true
      local position = 1
      while position <= #word do
        out[#out + 1] = prefix .. word:sub(position, position + room - 1)
        position = position + room
      end
    elseif current == prefix then
      current = current .. word
    elseif #current + 1 + #word <= width then
      current = current .. ' ' .. word
    else
      push()
      current = current .. word
    end
  end
  push()
  -- A greedy wrap can leave a single word such as "is" alone on the last row.
  -- Move words back from the previous row until the tail is readable, without
  -- touching code rows or words that were split to fit.
  if #out >= 2 and not has_code and not split_long then
    local last, previous = out[#out], out[#out - 1]
    local tail = math.max(10, math.floor(width * 0.15))
    while #last < tail do
      local previous_words = {}
      for word in previous:sub(#prefix + 1):gmatch('%S+') do
        previous_words[#previous_words + 1] = word
      end
      if #previous_words <= 1 then
        break
      end
      local moved = table.remove(previous_words)
      local candidate = moved .. ' ' .. last:sub(#prefix + 1)
      if #prefix + #candidate > width then
        break
      end
      previous = prefix .. table.concat(previous_words, ' ')
      last = prefix .. candidate
    end
    out[#out - 1] = previous
    out[#out] = last
  end
  return #out > 0 and out or { line:sub(1, width) }
end

--- Wrap documentation float lines, formatting long chains first.
--
-- Applies `format_strudel_chain` then `wrap_float_line` to each input line.
---@param lines string[] Lines to wrap.
---@param width number Available width in bytes.
---@return string[] Wrapped lines.
---@private
local function wrap_float_lines(lines, width)
  local wrapped = {}
  for _, line in ipairs(lines) do
    for _, piece in ipairs(format_strudel_chain(line) or { line }) do
      for _, part in ipairs(wrap_float_line(piece, width)) do
        wrapped[#wrapped + 1] = part
      end
    end
  end
  return wrapped
end

--- Wrap float lines and record the source line behind each wrapped row.
--
-- Mirrors `wrap_float_lines` but also returns a 1-based row-to-source index
-- map. The file preview uses it to keep wrapped comment rows comment-coloured.
---@param lines string[] Lines to wrap.
---@param width number Available width in bytes.
---@return string[] Wrapped lines.
---@return table<number,number> Wrapped row to source line index.
---@private
local function wrap_float_lines_indexed(lines, width)
  local wrapped, source_at = {}, {}
  for index, line in ipairs(lines) do
    for _, piece in ipairs(format_strudel_chain(line) or { line }) do
      for _, part in ipairs(wrap_float_line(piece, width)) do
        wrapped[#wrapped + 1] = part
        source_at[#wrapped] = index
      end
    end
  end
  return wrapped, source_at
end

--- Open a read-only documentation float with shared highlighting.
--
-- Creates and names a scratch buffer, wraps lines, merges tags and applies
-- title, tag, argument, example and key highlights. Strudel filetypes use the
-- pinned parser; prose floats still parse embedded example lines. Installs
-- `q`/`<Esc>` close mappings and opens the window through `placement_for` or a
-- cursor-relative default.
---@param lines string[] Lines to display.
---@param filetype string|nil Optional buffer filetype, e.g. `'strudel'`.
---@param name string Buffer name such as `strdl://reference/detail`.
---@param placement_for callback|nil Geometry callback taking width and height.
---@param max_width number|nil Upper width bound for the float.
---@return number Window id of the opened float.
---@private
open_float = function(lines, filetype, name, placement_for, max_width)
  local bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, bufnr, name)
  local longest = 16
  for _, line in ipairs(lines) do
    longest = math.max(longest, #line)
  end
  local maximum = math.max(20, math.min(vim.o.columns - 4, 80))
  if type(max_width) == 'number' then
    maximum = math.min(maximum, math.max(20, max_width))
  end
  local target = math.min(longest + 2, maximum) - 2
  local header_lines, tags = merge_title_tags(lines, target)
  local wrapped = wrap_float_lines(header_lines, target)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, wrapped)
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].modifiable = false
  if filetype then
    vim.bo[bufnr].filetype = filetype
  end
  apply_float_highlights(bufnr, wrapped)
  apply_tag_highlights(bufnr, wrapped, tags)
  local skip = {}
  if filetype == 'strudel' then
    -- Example floats are Strudel code; use the same pinned parser and queries
    -- as normal files. A missing parser leaves the plain text untouched.
    local ok, ts = pcall(require, 'strdl.ts')
    if ok then
      pcall(ts.start, bufnr)
    end
  else
    -- Prose floats still carry Strudel snippets under "## Examples" and typed
    -- arguments under "## Arguments". Both keep their own highlighters.
    local first, last = example_line_range(wrapped)
    apply_example_highlights(bufnr, wrapped, first, last)
    skip[#skip + 1] = { first, last }
    first, last = argument_line_range(wrapped)
    apply_argument_highlights(bufnr, wrapped, first, last)
    skip[#skip + 1] = { first, last }
    apply_return_highlights(bufnr, wrapped)
  end
  apply_key_value_highlights(bufnr, wrapped, skip)
  local width = 16
  for _, line in ipairs(wrapped) do
    width = math.max(width, #line)
  end
  width = math.min(width + 2, maximum)
  local height = math.min(#wrapped, math.max(4, vim.o.lines - 4))
  local config = placement_for and placement_for(width, height) or {
    relative = 'cursor', row = 1, col = 0,
    width = width, height = height,
    border = 'rounded', focusable = true, style = 'minimal',
  }
  local winid = vim.api.nvim_open_win(bufnr, true, config)
  vim.wo[winid].number = false
  vim.wo[winid].relativenumber = false
  vim.wo[winid].statuscolumn = ''
  vim.wo[winid].signcolumn = 'no'
  vim.wo[winid].wrap = true
  vim.wo[winid].linebreak = true
  for _, key in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', key, function()
      if vim.api.nvim_win_is_valid(winid) then
        vim.api.nvim_win_close(winid, true)
      end
    end, { buffer = bufnr, silent = true, nowait = true, desc = 'Close strdl reference' })
  end
  return winid
end

--- Build the aligned keybinding help lines.
--
---@return string[] Markdown-style help lines for the key float.
---@private
local function key_help_lines()
  local width = 0
  for _, binding in ipairs(KEY_HELP) do
    width = math.max(width, #binding[1])
  end
  local lines = { '# StrdlSidebar keys', '' }
  for _, binding in ipairs(KEY_HELP) do
    lines[#lines + 1] = '  ' .. binding[1]
      .. string.rep(' ', width - #binding[1] + 2) .. binding[2]
  end
  lines[#lines + 1] = ''
  lines[#lines + 1] = 'q or <Esc> closes this help.'
  return lines
end

--- Colour the key names in the keybinding help float.
--
-- Marks only the leading key token of each aligned `  <key>  <description>`
-- row with `StrdlConsoleKey`. Wrapped continuation rows share the two-space
-- indent but never start with a key token, so their description stays plain.
---@param bufnr number Help float buffer.
---@private
---@return nil Nothing; the function acts through side effects.
local function highlight_key_help(bufnr)
  ensure_ui_highlight()
  local keys = {}
  for _, binding in ipairs(KEY_HELP) do
    keys[binding[1]] = true
  end
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    local indent, key, rest = line:match('^(%s+)(%S+)(.*)$')
    if indent == '  ' and keys[key] and rest:match('^%s') then
      vim.api.nvim_buf_set_extmark(bufnr, NS.field, index - 1, #indent, {
        end_col = #indent + #key, hl_group = 'StrdlConsoleKey',
      })
    end
  end
end

--- Show the sidebar keybinding help float.
--
-- Opens a read-only float and installs `q`/`<Esc>` and a `CursorMoved` autocmd
-- that closes it, ignoring the initial cursor event emitted on entry. The
-- leading key of each row is coloured so it stands out from its description.
---@return boolean True when the float opened.
function M.show_keys()
  local winid = open_float(key_help_lines(), nil, 'strdl://sidebar/keys')
  if type(winid) ~= 'number' or not vim.api.nvim_win_is_valid(winid) then
    return false
  end
  local bufnr = vim.api.nvim_win_get_buf(winid)
  highlight_key_help(bufnr)
  local group = vim.api.nvim_create_augroup('strdl_sidebar_keys', { clear = true })
  --- Close the key help float and remove its augroup.
  --
  ---@note Takes no parameters and returns nothing.
  ---@private
  local function close()
    pcall(vim.api.nvim_del_augroup_by_id, group)
    if vim.api.nvim_win_is_valid(winid) then
      vim.api.nvim_win_close(winid, true)
    end
  end
  local opts = { buffer = bufnr, silent = true, nowait = true }
  vim.keymap.set('n', 'q', close,
    vim.tbl_extend('force', opts, { desc = 'Close Strudel sidebar keys' }))
  vim.keymap.set('n', '<Esc>', close,
    vim.tbl_extend('force', opts, { desc = 'Close Strudel sidebar keys' }))
  -- Entering the float emits an initial CursorMoved on its buffer before the
  -- user has moved anywhere. Ignore that event so the help stays visible.
  local initial = vim.api.nvim_win_get_cursor(winid)
  vim.api.nvim_create_autocmd('CursorMoved', {
    group = group, buffer = bufnr,
    callback = function()
      if vim.api.nvim_win_is_valid(winid) then
        local pos = vim.api.nvim_win_get_cursor(winid)
        if pos[1] == initial[1] and pos[2] == initial[2] then
          return
        end
      end
      close()
    end,
  })
  return true
end

--- Open a full reference detail float for a word or the pinned word.
--
-- Falls back to `state.pinned` when no word is given. Returns false when the
-- word has no offline reference entry.
---@param word string|nil Word to describe.
---@return boolean True when a detail float opened.
function M.detail(word)
  local lines = reference_detail_lines(word or state.pinned)
  if not lines then
    return false
  end
  open_float(lines, nil, 'strdl://reference/detail')
  return true
end

--- Open the first reference example as a Strudel-code float.
--
-- Uses the word or the pinned word. The float is display-only; nothing is
-- inserted into a code buffer or evaluated.
---@param word string|nil Word whose example should be shown.
---@return boolean True when an example float opened.
---@note Snippet examples never evaluate automatically.
function M.example(word)
  local entry = reference.lookup(word or state.pinned)
  if not entry or not entry.examples or #entry.examples == 0 then
    return false
  end
  local lines = vim.split(tostring(entry.examples[1]), '\n')
  open_float(lines, 'strudel', 'strdl://reference/example')
  return true
end

-- A method is often typed as "gain()" or ".gain()" in Strudel, so accept the
-- call form as well as the bare name. Normalizing here keeps the displayed
-- filter equal to the query actually used against the catalogue.
--- Normalize a typed reference filter to a bare method name.
--
-- Trims whitespace, strips leading dots and any call suffix so `gain(0.2)`
-- normalizes to `gain` and the catalogue does not blank mid-query.
---@param value any Raw filter text.
---@return string Normalized filter.
---@private
local function normalize_filter(value)
  local text = type(value) == 'string' and value or ''
  text = text:gsub('^%s+', ''):gsub('%s+$', '')
  text = text:gsub('^%.+', '')
  -- Strip the call form at any point while it is being typed: gain(, gain()
  -- and gain(0.2) all normalize to gain so the list never blanks mid-query.
  text = text:gsub('%s*%(.*$', '')
  return text
end

--- Set the live reference filter and refresh.
--
-- Normalizes the value to a method name, repaints the catalogue and, when the
-- hover is active, updates it for the new selection.
---@param value any Raw filter text.
---@return nil Nothing; the function acts through side effects.
function M.filter(value)
  if state.section == 'sounds' then
    local text = type(value) == 'string' and value or ''
    state.filter = text:gsub('^%s+', ''):gsub('%s+$', '')
  else
    state.filter = normalize_filter(value)
  end
  M.refresh()
  if M.is_open() then
    hover_reference_only()
  end
end

--- Report whether the filter prompt window is open.
--
---@return boolean True when `state.filter_win` holds a valid window.
function M.is_filter_open()
  return state.filter_win ~= nil and vim.api.nvim_win_is_valid(state.filter_win)
end

--- Close the live filter prompt, applying or reverting the query.
--
-- Removing the augroup, window and buffer is protected against re-entry.
-- Without `apply` the previous filter is restored; applying an unedited
-- prompt clears the filter. Enter without edits therefore clears it.
---@param apply boolean True to keep the typed query, false to revert.
---@return boolean True when a prompt was closed.
function M.close_filter(apply)
  if state.filter_closing or not M.is_filter_open() then
    return false
  end
  state.filter_closing = true
  if state.filter_augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.filter_augroup)
    state.filter_augroup = nil
  end
  if not apply then
    state.filter = state.filter_previous
    M.refresh()
  elseif not state.filter_edited then
    -- Enter without editing clears the query, so '/' then <CR> is a clear.
    state.filter = ''
    M.refresh()
  end
  if vim.api.nvim_win_is_valid(state.filter_win) then
    pcall(vim.api.nvim_win_close, state.filter_win, true)
  end
  if vim.api.nvim_buf_is_valid(state.filter_buf) then
    vim.api.nvim_buf_delete(state.filter_buf, { force = true })
  end
  state.filter_win, state.filter_buf = nil, nil
  state.filter_closing = false
  state.filter_edited = false
  if vim.fn.mode():find('i') then
    vim.cmd('stopinsert')
  end
  if apply and M.is_open() then
    hover_reference_only()
  end
  return true
end

-- One-line floating prompt. TextChanged/TextChangedI refresh the sidebar on
-- every change, so matches narrow as the user types. Enter keeps the query;
-- Esc or <C-c> restores the filter that was active when the prompt opened, or
-- the last query cleared with an unedited Enter when the catalogue is empty.
--- Open the one-line live reference filter prompt.
--
-- Requires the sidebar enabled and open; returns the existing window when a
-- prompt is already visible. TextChanged events refresh the catalogue as the
-- user types. Enter keeps the query, while `<Esc>`/`<C-c>` or leaving the
-- window restores the previous one. After an unedited Enter clears the filter,
-- cancelling the next prompt restores that last query.
---@return number|boolean Window id, or false when unavailable.
function M.open_filter()
  if not ensure_enabled() or not M.is_open() then
    return false
  end
  if M.is_filter_open() then
    return state.filter_win
  end
  -- Clearing with '/' then <CR> leaves an empty filter but must not discard
  -- the query that was cleared: keep it as the restore point so the next
  -- prompt's Esc or <C-c> brings it back instead of restoring an empty filter.
  if state.filter ~= '' then
    state.filter_previous = state.filter
  end
  state.filter_edited = false
  local bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, bufnr, NAMES.filter)
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].buflisted = false
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { state.filter })
  local width = math.min(60, math.max(20, state.width))
  local winid = vim.api.nvim_open_win(bufnr, true, {
    relative = 'editor',
    row = math.max(0, vim.o.lines - 4),
    col = math.max(0, vim.o.columns - width - 2),
    width = width, height = 1,
    border = 'rounded', focusable = true, style = 'minimal',
    title = ' Filter ', title_pos = 'center',
  })
  state.filter_buf, state.filter_win = bufnr, winid
  vim.wo[winid].number = false
  vim.wo[winid].relativenumber = false
  vim.wo[winid].statuscolumn = ''
  vim.wo[winid].signcolumn = 'no'
  ensure_ui_highlight()
  ensure_hover_highlight()
  vim.wo[winid].winhighlight = 'FloatTitle:StrdlHoverTitle'
  vim.api.nvim_win_set_cursor(winid, { 1, #state.filter })
  local insert_opts = { buffer = bufnr, silent = true, nowait = true }
  vim.keymap.set('i', '<CR>', function() M.close_filter(true) end,
    vim.tbl_extend('force', insert_opts, { desc = 'Apply Strudel sidebar filter' }))
  vim.keymap.set('i', '<C-c>', function() M.close_filter(false) end,
    vim.tbl_extend('force', insert_opts, { desc = 'Cancel Strudel sidebar filter' }))
  -- Esc waits for a possible terminal escape sequence so arrow keys keep
  -- working while editing a query.
  vim.keymap.set('i', '<Esc>', function() M.close_filter(false) end,
    vim.tbl_extend('force', insert_opts, { nowait = false, desc = 'Cancel Strudel sidebar filter' }))
  state.filter_augroup = vim.api.nvim_create_augroup(NAMES.filter_augroup, { clear = true })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = state.filter_augroup, buffer = bufnr,
    callback = function()
      if state.filter_closing then
        return
      end
      local line = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or ''
      -- Neovim may deliver a deferred TextChanged for the lines written while
      -- opening the prompt. Equal text is the unchanged prefill, not an edit,
      -- so '/' then <CR> keeps its documented clear behaviour.
      state.filter_edited = line ~= state.filter
      M.filter(line)
    end,
  })
  vim.api.nvim_create_autocmd('WinLeave', {
    group = state.filter_augroup, buffer = bufnr,
    callback = function()
      M.close_filter(true)
    end,
  })
  vim.cmd('startinsert')
  return winid
end

-- Both the content split and the pinned header show the same buffer, so
-- cursor-driven actions work from either window.
--- Test whether a window belongs to the sidebar overlay set.
--
-- The content split and the pinned header and footer all share the sidebar
-- buffer, so cursor actions work from any of them.
---@param winid number Window id to test.
---@return boolean True for the content, header or footer window.
---@private
local function sidebar_win(winid)
  return winid == state.winid or winid == state.header_win or winid == state.footer_win
end

--- Return the current window when it is a sidebar overlay.
--
---@return number|nil Current window id, or nil outside the sidebar.
---@private
local function active_sidebar_win()
  local winid = vim.api.nvim_get_current_win()
  return M.is_open() and sidebar_win(winid) and winid or nil
end

--- Return the sidebar cursor's 1-based row.
--
---@return number|nil Row number, or nil when the sidebar is not focused.
---@private
local function current_line()
  local winid = active_sidebar_win()
  if not winid then
    return nil
  end
  return vim.api.nvim_win_get_cursor(winid)[1]
end

--- Resolve the trusted folder for a new pattern entry.
--
-- Uses the directory under the cursor, the parent of a file row, or the
-- workspace root. Returns nil outside the patterns section or for a path the
-- workspace does not trust. No filesystem changes are made.
---@return string|nil Absolute target directory.
---@private
function M.new_pattern_dir()
  if state.section ~= 'patterns' then
    return nil
  end
  local line = current_line()
  local node = line and state.node_at[line] or nil
  local root = workspace.root() or vim.fn.getcwd()
  local dir = root
  if node and node.type == 'directory' and node.path then
    dir = node.path
  elseif line and state.file_at[line] then
    dir = vim.fs.dirname(state.file_at[line])
  end
  local full = vim.fs.normalize(dir)
  if type(full) ~= 'string' or full == '' or not workspace.is_trusted(full) then
    return nil
  end
  return full
end

--- Create a new pattern file or folder from a prompted name.
--
-- Rejects empty names, separators, traversal segments and existing paths, then
-- creates the entry in the trusted patterns folder and refreshes the tree. A
-- file name without a Strudel extension gets `.strudel` appended. Nothing is
-- evaluated or fetched.
---@param directory boolean True to create a folder, false for a file.
---@return boolean True when the prompt opened; the entry is created in the
--   callback, which reports failures non-modally.
function M.create_pattern_entry(directory)
  local dir = M.new_pattern_dir()
  if not dir then
    vim.notify('strdl.nvim: no trusted pattern folder is available',
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  vim.ui.input({ prompt = directory and 'New folder: ' or 'New file: ' }, function(value)
    if type(value) ~= 'string' then
      return
    end
    local name = vim.trim(value)
    if name == '' or name == '.' or name == '..' or name:find('/', 1, true)
      or name:find('\\', 1, true) then
      vim.notify('strdl.nvim: invalid pattern name: ' .. name,
        vim.log.levels.WARN, { title = 'strdl.nvim' })
      return
    end
    if not directory and not (name:match('%.strudel$') or name:match('%.strdl$')) then
      name = name .. '.strudel'
    end
    local path = vim.fs.joinpath(dir, name)
    if vim.fn.filereadable(path) == 1 or vim.fn.isdirectory(path) == 1 then
      vim.notify('strdl.nvim: already exists: ' .. path,
        vim.log.levels.WARN, { title = 'strdl.nvim' })
      return
    end
    local ok = directory and vim.fn.mkdir(path, 'p') == 1
      or vim.fn.writefile({}, path) == 0
    if not ok then
      vim.notify('strdl.nvim: could not create ' .. path,
        vim.log.levels.ERROR, { title = 'strdl.nvim' })
      return
    end
    vim.notify('strdl.nvim: created ' .. path, vim.log.levels.INFO,
      { title = 'strdl.nvim' })
    M.refresh()
  end)
  return true
end

-- Resolve the method under the cursor. A multi-column reference row holds one
-- entry per column; every other row keeps the original line-to-entry mapping.
--- Resolve the sound handle and metadata under the sidebar cursor.
---
--- Multi-column Sounds rows carry one handle per column, so the cursor's byte
--- column selects the right cell; other rows use the simple row mapping.
---@param line number|nil Row to inspect; uses the cursor row when omitted.
---@return string|nil Handle name under the cursor.
---@return table|nil Sound metadata, or nil when absent.
---@private
function M._sound_at_cursor(line)
  local cells = line and state.sound_cells_at and state.sound_cells_at[line]
  if cells then
    local column = 0
    local winid = active_sidebar_win()
    if winid then
      column = vim.api.nvim_win_get_cursor(winid)[2]
    end
    local chosen = cells[1]
    for _, cell in ipairs(cells) do
      if column >= cell.col then
        chosen = cell
      end
    end
    return chosen.value, chosen.meta
  end
  return state.sound_at[line], state.sound_meta_at[line]
end

--- Resolve the fold node under the sidebar cursor.
---
--- Multi-column Sounds folder rows carry one node per column, so the cursor's
--- byte column selects the right cell; other rows use the simple row mapping.
---@param line number|nil Row to inspect.
---@return table|nil Fold node under the cursor, or nil.
---@private
function M._node_at_cursor(line)
  local cells = line and state.node_cells_at and state.node_cells_at[line]
  if not cells then
    return state.node_at[line]
  end
  local column = 0
  local winid = active_sidebar_win()
  if winid then
    column = vim.api.nvim_win_get_cursor(winid)[2]
  end
  local chosen = cells[1].node
  for _, cell in ipairs(cells) do
    if column >= cell.col then
      chosen = cell.node
    end
  end
  return chosen
end

--- Resolve the reference entry under the sidebar cursor.
--
-- Multi-column method rows hold one entry per column, so the cursor's byte
-- column selects the right cell; other rows use the simple row mapping.
---@param line number|nil Row to inspect; uses the cursor row when omitted.
---@return table|nil Entry under the cursor, or nil.
---@private
local function entry_at_cursor(line)
  local cells = line and state.method_cells and state.method_cells[line]
  if not cells then
    return state.entry_at[line]
  end
  if #cells == 1 then
    return cells[1].entry
  end
  local column = 0
  local winid = active_sidebar_win()
  if winid then
    column = vim.api.nvim_win_get_cursor(winid)[2]
  end
  local chosen = cells[1].entry
  for _, cell in ipairs(cells) do
    if column >= cell.col then
      chosen = cell.entry
    end
  end
  return chosen
end

--- Read the last mouse position with `pcall`.
--
-- Headless or synthetic contexts may not provide one; those cases yield nil.
---@return table|nil Mouse position table, or nil.
---@private
local function mouse_position()
  -- Some contexts (headless, synthetic clicks) return no position fields.
  local ok, pos = pcall(vim.fn.getmousepos)
  if not ok or type(pos) ~= 'table' then
    return nil
  end
  return pos
end

-- Neovim's getmousepos() uses "line"/"column"; older test stubs used
-- "lnum"/"col". Accept both so a real click resolves the same as a synthetic
-- one.
--- Extract a 1-based row from a mouse position.
--
-- Accepts both Neovim's `line` field and the older test-stub `lnum` field.
---@param pos table|nil Mouse position table.
---@return number|nil Row or nil when absent or non-numeric.
---@private
local function mouse_line(pos)
  if type(pos) ~= 'table' then
    return nil
  end
  local value = pos.line or pos.lnum
  return type(value) == 'number' and value or nil
end

--- Extract a 1-based column from a mouse position.
--
-- Accepts both Neovim's `column` field and the older test-stub `col` field.
---@param pos table|nil Mouse position table.
---@return number|nil Column or nil when absent or non-numeric.
---@private
local function mouse_column(pos)
  if type(pos) ~= 'table' then
    return nil
  end
  local value = pos.column or pos.col
  return type(value) == 'number' and value or nil
end

--- Resolve a mouse position on any tab row to a section name.
--
-- Requires an open sidebar and a click inside a recorded tab span in a sidebar
-- overlay window; spans may sit on one or two rows.
---@param pos table|nil Mouse position table.
---@return string|nil Section name, or nil when the click was not on a tab.
---@private
local function section_at(pos)
  if not M.is_open() or type(pos) ~= 'table' then
    return nil
  end
  if type(pos.winid) ~= 'number' or not sidebar_win(pos.winid) then
    return nil
  end
  local line, column = mouse_line(pos), mouse_column(pos)
  local span = tab_span_at(line, column, false)
  return span and span.section or nil
end

--- Focus the window the sidebar was opened from, or another code window.
--
-- Prefers `state.origin_win` when it is valid and not a sidebar overlay, then
-- falls back to the first non-overlay window in the current tabpage.
---@return number|nil Focused window id, or nil when none exists.
---@private
local function focus_code_window()
  if state.origin_win and vim.api.nvim_win_is_valid(state.origin_win)
    and not sidebar_win(state.origin_win) then
    vim.api.nvim_set_current_win(state.origin_win)
    return state.origin_win
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if not sidebar_win(win) and vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_set_current_win(win)
      return win
    end
  end
  return nil
end

-- Neovim resolves mouse mappings from the buffer the cursor is in, not the
-- buffer under the pointer. While the sidebar holds the cursor, a click in any
-- other window therefore arrives in this buffer-local mapping and suppresses
-- the default mouse action. Forward the click to the window that was clicked
-- so focus and the cursor follow the pointer as usual.
--- Re-feed a mouse click into the window that was actually clicked.
--
-- The buffer-local mapping fires for clicks in other windows while the sidebar
-- holds the cursor. Moves focus and cursor to the clicked window; overlay
-- windows and cross-tabpage clicks are ignored.
---@param pos table|nil Mouse position table.
---@return boolean True when the click was forwarded.
---@private
local function forward_click_to_window(pos)
  if type(pos) ~= 'table' or type(pos.winid) ~= 'number' then
    return false
  end
  local winid = pos.winid
  if winid == state.winid or winid == state.footer_win
    or not vim.api.nvim_win_is_valid(winid)
    or vim.api.nvim_win_get_tabpage(winid) ~= vim.api.nvim_get_current_tabpage() then
    return false
  end
  -- Leaving the sidebar also closes its hover and preview floats.
  vim.api.nvim_set_current_win(winid)
  local line = mouse_line(pos)
  local column = mouse_column(pos)
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  if type(line) == 'number' and line >= 1 and line <= line_count then
    local text = vim.api.nvim_buf_get_lines(bufnr, line - 1, line, false)[1] or ''
    local col = math.min(math.max(0, (column or 1) - 1), math.max(0, #text - 1))
    vim.api.nvim_win_set_cursor(winid, { line, col })
  end
  return true
end

--- Attach `q`/`<Esc>` mappings that return from an opened buffer to the sidebar.
--
-- Always installs a fresh mapping: a reused named scratch buffer may still
-- carry a stale closure from an earlier window. Closing deletes `nofile`
-- scratch buffers, restores the original buffer in the code window when one
-- was recorded, and focuses the sidebar.
---@param bufnr bufnr Buffer opened from the sidebar.
---@param code_win number|nil Window that held the original buffer.
---@param restore_buf number|nil Buffer to put back in the code window.
---@private
---@return nil Nothing; the function acts through side effects.
local function attach_sidebar_return(bufnr, code_win, restore_buf)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  --- Delete an opened `nofile` buffer and return focus to the sidebar.
  --
  ---@note Takes no parameters and returns nothing.
  ---@private
  local function back_to_sidebar()
    -- Leave the nofile scratch buffer hidden (`bufhidden = hide`) so deleting
    -- it cannot close the code window; a later open reuses it by name.
    if restore_buf and vim.api.nvim_buf_is_valid(restore_buf)
      and type(code_win) == 'number' and vim.api.nvim_win_is_valid(code_win) then
      vim.api.nvim_win_set_buf(code_win, restore_buf)
    end
    if M.is_open() and vim.api.nvim_win_is_valid(state.winid) then
      vim.api.nvim_set_current_win(state.winid)
    end
  end
  local opts = { buffer = bufnr, silent = true, nowait = true }
  vim.keymap.set('n', 'q', back_to_sidebar,
    vim.tbl_extend('force', opts, { desc = 'Return to Strudel sidebar' }))
  vim.keymap.set('n', '<Esc>', back_to_sidebar,
    vim.tbl_extend('force', opts, { desc = 'Return to Strudel sidebar' }))
end

-- Dev checkouts often have no generated doc/tags, and older installs may not
-- have the tag for this file. Refresh the plugin's tags on demand, then use
-- :help so the help filetype and its q mapping work as usual. A read-only
-- install cannot write tags, so fall back to opening the file directly.
--- Render the user manual into a code window with regenerated tags when possible.
--
-- Locates `doc/strdl.txt`, refreshes plugin tags with `helptags` and runs the
-- given help command, falling back to a direct edit with help filetype in
-- read-only installs. Attaches a return-to-sidebar mapping when the window's
-- buffer changes. The caller supplies the window so a vertical split keeps its
-- own buffer instead of being redirected to the origin window.
---@param command string Ex command such as `help` or `vertical help`.
---@param target number|nil Window to render in; defaults to the current one.
---@return boolean True when a help file was opened.
---@private
local function render_help(command, target)
  local found = vim.api.nvim_get_runtime_file('doc/strdl.txt', false)
  local path = type(found) == 'table' and found[1] or nil
  if type(path) ~= 'string' or path == '' then
    vim.notify('strdl.nvim: doc/strdl.txt is not on the runtime path',
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  pcall(vim.cmd, 'helptags ' .. vim.fn.fnameescape(vim.fn.fnamemodify(path, ':h')))
  local win = target or vim.api.nvim_get_current_win()
  local before = vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) or nil
  local ok = pcall(vim.cmd, command .. ' strdl.txt')
  if not ok then
    vim.cmd('edit ' .. vim.fn.fnameescape(path))
    vim.bo.buftype = 'help'
    vim.bo.filetype = 'help'
  end
  if vim.api.nvim_win_is_valid(win) then
    local after = vim.api.nvim_win_get_buf(win)
    if after ~= before then
      attach_sidebar_return(after)
    end
  end
  return true
end

--- Open the user manual in the focused code window.
--
-- Used by the Help reference resource's `<CR>` action; it never opens a split.
---@return boolean True when a help file was opened.
---@private
show_help_reference = function()
  return render_help('help', focus_code_window())
end

--- Run a code-area split while keeping the sidebar window width fixed.
--
-- Neovim gives new vertical splits the source window's width, taking the
-- difference from the sidebar. Capturing the sidebar width and giving the
-- remaining columns to the code windows keeps `S` from resizing the sidebar.
-- Errors from `fn` propagate.
---@param fn callback Split operation to run.
---@return any The result of `fn`.
---@private
split_without_resizing_sidebar = function(fn)
  local sidebar_win = M.is_open() and state.winid or nil
  local width = sidebar_win and vim.api.nvim_win_is_valid(sidebar_win)
    and vim.api.nvim_win_get_width(sidebar_win) or nil
  local results = { pcall(fn) }
  if width and sidebar_win and vim.api.nvim_win_is_valid(sidebar_win)
    and vim.api.nvim_win_get_width(sidebar_win) ~= width then
    local code_wins = {}
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if candidate ~= sidebar_win and vim.api.nvim_win_get_config(candidate).relative == '' then
        code_wins[#code_wins + 1] = candidate
      end
    end
    if #code_wins > 0 then
      local room = math.max(#code_wins, vim.o.columns - #code_wins - width)
      local each = math.max(1, math.floor(room / #code_wins))
      for _, candidate in ipairs(code_wins) do
        pcall(set_win_width, candidate, each)
      end
    end
    pcall(set_win_width, sidebar_win, width)
  end
  if not results[1] then
    error(results[2], 0)
  end
  return results[2]
end

--- Open the user manual in a vertical code split.
--
-- Focuses a code window and renders the help with `vertical help`, keeping the
-- sidebar width fixed. The help window gets the usual return-to-sidebar keys.
---@return boolean True when help opened in a new vertical split.
---@private
local function open_help_split()
  close_hover()
  if not focus_code_window() then
    return false
  end
  return split_without_resizing_sidebar(function()
    return render_help('vertical help', nil)
  end)
end

--- Open a pattern file with a non-modal swap-file fallback.
--
-- Runs the given Ex command on the escaped path. When Neovim reports an
-- existing swap file (E325/ATTENTION), retries with the `:noswapfile`
-- modifier instead of surfacing the interactive E325 prompt, and notifies
-- non-modally that the file was opened without swap protection. Other errors
-- are reported and return false.
---@param command string Ex command such as `edit` or `vsplit`.
---@param path string Pattern file path.
---@return boolean True when the file was opened.
---@private
local function edit_pattern(command, path)
  local escaped = vim.fn.fnameescape(path)
  local ok, err = pcall(vim.cmd, command .. ' ' .. escaped)
  if ok then
    return true
  end
  local message = tostring(err)
  if message:find('E325', 1, true) or message:find('ATTENTION', 1, true) then
    local retried, retry_err = pcall(vim.cmd, 'noswapfile ' .. command .. ' ' .. escaped)
    if retried then
      vim.notify('strdl.nvim: opened ' .. path .. ' without a swap file (existing swap detected)',
        vim.log.levels.WARN, { title = 'strdl.nvim' })
      return true
    end
    message = tostring(retry_err)
  end
  vim.notify('strdl.nvim: could not open ' .. path .. ': ' .. message,
    vim.log.levels.ERROR, { title = 'strdl.nvim' })
  return false
end

--- Open a pattern file in the code window without evaluating it.
--
-- Closes hover, focuses a code window and runs `:edit` or the given command
-- (for example `vsplit`) with the path escaped.
---@param path string Pattern file path.
---@param command string|nil Ex command; defaults to `edit`.
---@return boolean True when the file was opened.
---@note Enter on a pattern never evaluates it automatically. A `vsplit` never
--   resizes the sidebar; the code area is split as the user arranged it.
---@private
local function open_pattern(path, command)
  if type(path) ~= 'string' or path == '' then
    return false
  end
  close_hover()
  if not focus_code_window() then
    return false
  end
  if (command or 'edit') == 'vsplit' then
    return split_without_resizing_sidebar(function()
      return edit_pattern('vsplit', path)
    end)
  end
  -- `<CR>` replaces the code buffer in place. Keep a way back: q restores the
  -- buffer that was there instead of closing the window and leaving the sidebar
  -- as the only split.
  local code_win = vim.api.nvim_get_current_win()
  local restore_buf = vim.api.nvim_win_get_buf(code_win)
  if not edit_pattern('edit', path) then
    return false
  end
  local opened_buf = vim.api.nvim_win_get_buf(code_win)
  if opened_buf ~= restore_buf then
    attach_sidebar_return(opened_buf, code_win, restore_buf)
  end
  return true
end

-- Resources whose commands render into named scratch buffers rather than
-- pickers or help windows. `S` opens only these in a vertical split, calling
-- the API directly so it does not depend on user-command registration.
local SPLITTABLE_RESOURCES = {
  Strdl = {
    name = 'strdl://dashboard',
    run = function() require('strdl.api').dashboard() end,
  },
  StrdlTutorial = {
    name = 'strdl://tutorial',
    run = function() require('strdl.api').tutorial() end,
  },
  StrdlInfo = {
    name = 'strdl://info',
    run = function() require('strdl.api').show_info() end,
  },
}

--- Open a resource's scratch buffer in a vertical code split.
--
-- Splits the focused code window, renders the resource there through its API
-- and attaches the usual return-to-sidebar mappings. When the scratch buffer
-- is already displayed elsewhere, it is moved into the new split so `S`
-- always leaves the requested buffer under the cursor. The sidebar is never
-- resized.
---@param resource table Entry from `RESOURCES`.
---@return boolean True when the resource opened in a new split.
---@private
local function open_resource_split(resource)
  if resource.command == 'HelpReference' then
    return open_help_split()
  end
  local spec = type(resource.command) == 'string'
    and SPLITTABLE_RESOURCES[resource.command] or nil
  if not spec then
    return false
  end
  close_hover()
  if not focus_code_window() then
    return false
  end
  local opened = split_without_resizing_sidebar(function()
    local split_ok, split_err = pcall(vim.cmd, 'vsplit')
    if not split_ok then
      vim.notify('strdl.nvim: cannot split for ' .. resource.label .. ': ' .. tostring(split_err),
        vim.log.levels.WARN, { title = 'strdl.nvim' })
      return false
    end
    local run_ok, run_err = pcall(spec.run)
    if not run_ok then
      vim.notify('strdl.nvim: cannot open ' .. resource.label .. ': ' .. tostring(run_err),
        vim.log.levels.WARN, { title = 'strdl.nvim' })
      return false
    end
    return true
  end)
  if not opened then
    return false
  end
  local split_win = vim.api.nvim_get_current_win()
  local target = vim.fn.bufnr(spec.name)
  if target > 0 and vim.api.nvim_win_get_buf(split_win) ~= target then
    pcall(vim.api.nvim_win_set_buf, split_win, target)
  end
  if target > 0 then
    attach_sidebar_return(target)
  end
  return true
end

--- Open a reference detail buffer in the code window.
--
-- Uses the offline reference detail lines and attaches a return-to-sidebar
-- mapping. Returns false when the word has no entry or no code window exists.
---@param word string Word to describe.
---@return boolean True when a detail buffer opened.
---@private
local function open_reference_doc(word)
  local lines = reference_detail_lines(word)
  if not lines then
    return false
  end
  close_hover()
  local code_win = focus_code_window()
  if not code_win then
    return false
  end
  local restore_buf = vim.api.nvim_win_get_buf(code_win)
  local width = math.max(20, vim.api.nvim_win_get_width(code_win) - 2)
  local header, tags = merge_title_tags(lines, width)
  local bufnr = ui.open_buffer('strdl://reference/detail', header, 'markdown')
  if type(bufnr) == 'number' then
    vim.api.nvim_buf_clear_namespace(bufnr, NS.hover, 0, -1)
    vim.api.nvim_buf_clear_namespace(bufnr, NS.field, 0, -1)
    apply_float_highlights(bufnr, header)
    apply_tag_highlights(bufnr, header, tags)
    local skip = {}
    local first, last = example_line_range(header)
    apply_example_highlights(bufnr, header, first, last)
    skip[#skip + 1] = { first, last }
    first, last = argument_line_range(header)
    apply_argument_highlights(bufnr, header, first, last)
    skip[#skip + 1] = { first, last }
    apply_return_highlights(bufnr, header)
    apply_key_value_highlights(bufnr, header, skip)
    attach_sidebar_return(bufnr, code_win, restore_buf)
  end
  return true
end

-- Methods without a documented example still get a usable chain call: build
-- one from the declared argument types so `i` never silently does nothing.
--- Build a usable chain call for a method without a documented example.
--
-- Derives placeholder arguments from declared parameter types so `i` always
-- has something to insert. Handles both bare and dot-prefixed method names.
---@param entry table Reference entry with optional `params`.
---@return string|nil Chain call, or nil for an empty name.
---@see strdl.reference_picker
function M.fallback_chain(entry)
  local name = tostring(entry.name or '')
  if name == '' then
    return nil
  end
  local args = {}
  for _, param in ipairs(entry.params or {}) do
    local ptype = tostring(param.type or '')
    if ptype:find('string', 1, true) then
      args[#args + 1] = '""'
    elseif ptype:find('number', 1, true) then
      args[#args + 1] = '1'
    else
      args[#args + 1] = '1'
    end
  end
  local prefix = name:sub(1, 1) == '.' and '' or '.'
  return prefix .. name .. '(' .. table.concat(args, ', ') .. ')'
end

--- Append a generated chain call to the last non-blank code line.
--
-- Focuses the current buffer, appends `code` to the nearest source line and
-- places the cursor after it. Edits text only; nothing is evaluated.
---@param code string Chain call to append.
---@private
---@return nil Nothing; the function acts through side effects.
local function append_chain(code)
  local bufnr = vim.api.nvim_get_current_buf()
  local row = vim.api.nvim_win_get_cursor(0)[1] - 1
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  if not lines[row + 1] or lines[row + 1]:match('^%s*$') then
    for index = #lines, 1, -1 do
      if not lines[index]:match('^%s*$') then
        row = index - 1
        break
      end
    end
  end
  local line = lines[row + 1] or ''
  vim.api.nvim_buf_set_lines(bufnr, row, row + 1, false, { line .. code })
  vim.api.nvim_win_set_cursor(0, { row + 1, #(line .. code) })
end

--- Insert a reference example or generated chain into the code buffer.
--
-- Focuses a modifiable code window, puts the first documented example, or a
-- fallback chain, at the cursor. Insertion is the only action; nothing is
-- evaluated or played.
---@param word string Reference word to insert for.
---@return boolean True when text was inserted.
---@note Snippet pick actions never evaluate automatically.
---@private
local function insert_example(word)
  local entry = reference.lookup(word)
  if not entry then
    return false
  end
  close_hover()
  close_sound_float()
  if not focus_code_window() or not vim.bo.modifiable then
    return false
  end
  if type(entry.examples) == 'table' and #entry.examples > 0 then
    local lines = vim.split(tostring(entry.examples[1]), '\n')
    vim.api.nvim_put(lines, 'l', true, true)
    return true
  end
  local chain = M.fallback_chain(entry)
  if not chain then
    return false
  end
  append_chain(chain)
  return true
end

-- 'i' on a sound row inserts the snippet at the cursor of the code window the
-- sidebar was opened from, using the same put semantics as reference examples.
--- Build the insertable Strudel lines for a sound row.
--
-- Maps sample maps to `samples('<url>')`, local samples to `s('<name>')` and
-- synths to their curated example or a default `s('<name>')`.
---@param value string Sound name.
---@param meta table|nil Sound metadata from `sound_meta_at`.
---@return string[] Lines to insert.
---@private
local function sound_example_lines(value, meta)
  local info = type(meta) == 'table' and meta or {}
  local kind = info.kind or 'synth'
  if kind == 'map' then
    return { "samples('" .. tostring(info.url) .. "')" }
  end
  if kind == 'local' then
    return { 's("' .. tostring(value) .. '")' }
  end
  local info = SYNTH_INFO[tostring(value)]
  return { info and info.example or ('s("' .. tostring(value) .. '")') }
end

--- Insert a sound's playable snippet at the code cursor.
--
-- Focuses a modifiable code window and puts the lines from
-- `sound_example_lines`. Nothing is evaluated.
---@param value string Sound name.
---@param meta table|nil Sound metadata.
---@return boolean True when text was inserted.
---@note Snippet pick actions never evaluate automatically.
---@private
local function insert_sound_example(value, meta)
  close_hover()
  close_sound_float()
  if not focus_code_window() or not vim.bo.modifiable then
    return false
  end
  vim.api.nvim_put(sound_example_lines(value, meta), 'l', true, true)
  return true
end

--- Cancel the hover timer and close the hover float.
--
-- Validity-checked and protected; clears `state.hover_win` and timer handle.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
close_hover = function()
  state.hover_timer = stop_timer(state.hover_timer)
  if type(state.hover_win) == 'number' and vim.api.nvim_win_is_valid(state.hover_win) then
    pcall(vim.api.nvim_win_close, state.hover_win, true)
  end
  state.hover_win = nil
end

--- Convert offline reference detail into float-ready markdown lines.
--
-- Promotes the title to `#`, maps `Arguments`, `Examples`, `params:` and
-- aliases to `##` sections, and indents example bodies. Returns nil for an
-- empty or unknown word. Pure formatting; no editor state changes.
---@param word string|nil Word to describe.
---@return string[]|nil Formatted lines, or nil when unknown.
---@private
reference_detail_lines = function(word)
  if type(word) ~= 'string' or word == '' then
    return nil
  end
  local entry = reference.lookup(word)
  if not entry then
    return nil
  end
  local detail = reference.detail(word)
  local lines
  if detail then
    lines = vim.deepcopy(detail)
    -- v1 detail starts with "strdl reference:"; v2 uses the plain entry name.
    local legacy = lines[1]:find('^strdl reference:', 1) ~= nil
    lines[1] = legacy and tostring(entry.longname or entry.name or word)
      or tostring(entry.name or word)
  else
    lines = { tostring(word), '', tostring(entry.description or '') }
  end
  local formatted = {}
  local section
  --- Append a formatted detail line to the accumulator.
  --
  ---@param value string Line to append.
  ---@private
  local function push(value)
    formatted[#formatted + 1] = value
  end
  --- Insert a blank line between detail sections when needed.
  --
  ---@note Takes no parameters; mutates the local formatted line list.
  ---@private
  local function separate()
    if #formatted > 0 and formatted[#formatted] ~= '' then
      push('')
    end
  end
  for index, line in ipairs(lines) do
    if index == 1 then
      push('# ' .. line)
    elseif line == 'Arguments' then
      separate()
      push('## Arguments')
      section = 'arguments'
    elseif line == 'Examples' or line == 'examples:' then
      separate()
      push('## Examples')
      section = 'examples'
    elseif line:find('^source:', 1) then
      separate()
      push(line)
      section = nil
    elseif line:find('^Returns ', 1) then
      if section == 'arguments' then
        separate()
      end
      push(line)
      section = nil
    elseif line:find('^Synonyms: ', 1) then
      push(line)
      separate()
      section = nil
    elseif line == 'params:' then
      separate()
      push('## Params')
      section = 'params'
    elseif line:find('^aliases:', 1) then
      separate()
      push('## Aliases')
      push((line:gsub('^aliases: ', '  ')))
      section = nil
    elseif line == '' then
      push('')
    elseif section == 'examples' then
      push('  ' .. line)
    else
      push(line)
    end
  end
  return formatted
end

--- Build the shared context block for a derived family folder and its handles.
--
-- Both the subfolder row and the handles inside it show the same family
-- context: a short description, voice roles derived from the offline handle
-- names, and one `## Example` call highlighted as Strudel. When `handle` is
-- given, its own `s("<handle>")` call is the example. No acoustic claim is
-- invented beyond the dataset.
---@param detail table Descriptor from `sound_voices.family_detail`.
---@param handle string|nil Inner voice handle to lead with.
---@return string[] Lines for the hover float.
---@private
function M._family_detail_lines(detail, handle)
  local info = type(detail) == 'table' and detail or {}
  local roles = info.suffixes or {}
  local lines = { '# ' .. tostring(info.id or '') }
  lines[#lines + 1] = ''
  if info.note then
    lines[#lines + 1] = info.note
  else
    lines[#lines + 1] = 'Instrument family ' .. tostring(info.id or '')
      .. ' in ' .. tostring(info.category or '') .. ' ('
      .. tostring(info.count or 0) .. ' handles).'
  end
  if #roles > 0 then
    local shown = {}
    for index = 1, math.min(#roles, 12) do
      shown[#shown + 1] = roles[index]
    end
    lines[#lines + 1] = 'Voices: ' .. table.concat(shown, ', ')
      .. (#roles > 12 and ', …' or '')
  end
  local example = handle or info.example
    or (roles[1] and (tostring(info.id) .. '_' .. roles[1]) or nil)
  if example then
    lines[#lines + 1] = ''
    lines[#lines + 1] = '## Example'
    lines[#lines + 1] = '  s("' .. example .. '")'
  end
  return lines
end

--- Build hover lines for a derived family folder node.
---
---@param node table Node metadata from `node_at`.
---@return string[]|nil Family context lines, or nil for other nodes.
---@private
function M._node_detail_lines(node)
  local info = type(node) == 'table' and node or {}
  if not info.family then
    return nil
  end
  local detail = sound_voices.family_detail(info.family,
    tostring(info.category or ''))
  return detail and M._family_detail_lines(detail) or nil
end

--- Build the compact detail float for one offline voice handle.
--
-- Delegates to `M._family_detail_lines` when the handle belongs to a derived
-- family, otherwise shows a short description and one highlighted `## Example`
-- call. Everything comes from the offline name-only dataset; nothing is
-- fetched or evaluated.
---@param name string Voice handle name.
---@param meta table Voice metadata from `sound_meta_at`.
---@return string[] Lines for the hover float.
---@private
function M._voice_detail_lines(name, meta)
  local info = type(meta) == 'table' and meta or {}
  local family = tostring(name):match('^([^_]+)_')
  local category = tostring(info.category or '')
  if family and category ~= 'soundfont'
    and category ~= 'todepond-bank-aliases'
    and sound_voices.family_view(category).grouped then
    local detail = sound_voices.family_detail(family, category)
    if detail and detail.count > 1 then
      return M._family_detail_lines(detail, name)
    end
  end
  local note = sound_voices.instrument_note(name, tostring(info.category or ''))
    or ('Offline name-only voice handle in ' .. tostring(info.category or '')
      .. ' (' .. tostring(info.origin or '') .. ').')
  return {
    '# ' .. name,
    '',
    note,
    '',
    '## Example',
    '  s("' .. name .. '")',
  }
end

--- Build hover content for a sidebar row.
--
-- Resolves tab labels, reference entries, resources, pattern files (including
-- up to 12 source lines), sounds, toggles, settings and live status rows. Falls
-- back to the current section's description. Reading a pattern file is local
-- and does not evaluate it.
---@param line number|nil Row to describe.
---@return string[]|nil Hover lines, or nil when there is nothing to show.
---@return string|nil Category label for the hover title.
---@private
local function hover_lines_for(line)
  if type(line) ~= 'number' then
    return nil
  end
  if is_tab_row(line) then
    local _, column = unpack(vim.api.nvim_win_get_cursor(active_sidebar_win() or state.winid))
    local span = tab_span_at(line, column, true)
    if span then
      return { '# ' .. span.section, '', SECTION_INFO[span.section] or '' }, span.section
    end
    return nil
  end
  local node = M._node_at_cursor(line)
  if node and node.family then
    return M._node_detail_lines(node), 'Sound'
  end
  local entry = entry_at_cursor(line)
  if entry then
    local name = entry.name or ''
    return reference_detail_lines(name)
      or { tostring(name), '', tostring(entry.description or '') }, name
  end
  local resource = state.resource_at[line]
  if resource then
    return {
      '# ' .. resource.label,
      '',
      resource.command and ('Command: :' .. resource.command) or 'Opens an in-Neovim guide.',
      '',
      'Enter activates this resource; nothing is evaluated automatically.',
    }, resource.label
  end
  local path = state.file_at[line]
  if path then
    local lines = {
      '# ' .. (vim.fs.basename(path) or path),
      '',
      'Path: ' .. path,
      '',
      'Enter opens this file without evaluating it.',
    }
    local handle = io.open(path)
    if handle then
      for index = 1, 12 do
        local text = handle:lines()()
        if not text then
          break
        end
        lines[#lines + 1] = text
      end
      handle:close()
    end
    return lines, 'Pattern'
  end
  local sound, meta = M._sound_at_cursor(line)
  if sound then
    local kind = type(meta) == 'table' and meta.kind or 'synth'
    local description
    if kind == 'map' then
      local origin = meta.custom and 'Custom sample map (session-only)' or 'Network sample map registered by the hidden page (ADR-0031)'
      description = origin .. '. Hover, K or Enter opens a focusable float with a copyable samples() call; mouse-select or y copies it. The sidebar never fetches it.'
    elseif kind == 'local' then
      description = 'Local sample file (' .. tostring(meta.reference or sound) .. '). Enter inserts a snippet in the code window.'
    elseif kind == 'voice' then
      return M._voice_detail_lines(sound, meta), 'Sound'
    else
      description = 'Offline synth voice. Hover or K shows its waveform, alias and example in a float; Enter inserts a playable pattern in the code window.'
    end
    return {
      '# ' .. sound,
      '',
      description,
      '',
      'The sidebar stays open. Nothing is evaluated or fetched here.',
    }, 'Sound'
  end
  local toggle = state.toggle_at[line]
  if toggle then
    return {
      '# ' .. toggle.label,
      '',
      toggle.detail or 'Applies an existing safe toggle. Does not write config.',
      '',
      'Enter applies this toggle.',
    }, 'Toggle'
  end
  local setting = state.setting_at[line]
  if setting then
    local detail = { '# ' .. (setting.label or 'Setting'), '' }
    if setting.detail then
      detail[#detail + 1] = setting.detail
      detail[#detail + 1] = ''
    end
    if setting.path then
      detail[#detail + 1] = 'Config path: ' .. setting.path
      if setting.kind then
        detail[#detail + 1] = 'Type: ' .. setting.kind
      end
      local value = config_value(setting.path)
      if value ~= nil then
        local shown = value
        if setting.kind == 'device' and (value == false or value == '') then
          shown = 'default'
        end
        detail[#detail + 1] = 'Current: ' .. tostring(shown)
      end
      detail[#detail + 1] = ''
    end
    if setting.read_only then
      detail[#detail + 1] = 'Display-only here; set it in setup() or .strdl/config.json.'
    elseif setting.path then
      detail[#detail + 1] = 'Enter edits this session-only value; validation matches setup().'
    elseif setting.repl then
      detail[#detail + 1] = 'Enter applies this web REPL setting.'
    else
      detail[#detail + 1] = 'This row is display-only.'
    end
    return detail, 'Setting'
  end
  local console = state.console_at[line]
  if console then
    local detail = { '# ' .. (console.label or 'Runtime'), '' }
    if console.detail then
      detail[#detail + 1] = console.detail
      detail[#detail + 1] = ''
    end
    detail[#detail + 1] = 'Read-only; R refreshes this section.'
    return detail, 'Runtime'
  end
  return {
    '# ' .. state.section,
    '',
    SECTION_INFO[state.section] or '',
  }, state.section
end

--- Compute a non-focusing float geometry beside the sidebar.
--
-- Widths and heights are clamped to the screen and the float is anchored to
-- the sidebar cursor row.
---@param lines string[] Lines to size the float for.
---@return table Editor-relative float configuration.
---@private
local function hover_placement(lines)
  local screen = vim.fn.win_screenpos(state.winid)
  local sidebar_col = type(screen) == 'table' and type(screen[2]) == 'number' and screen[2] or 0
  local sidebar_row = type(screen) == 'table' and type(screen[1]) == 'number' and screen[1] or 1
  local width = math.min(60, math.max(20, sidebar_col - 2))
  local height = math.min(#lines, 30, math.max(4, vim.o.lines - 2))
  local cursor = vim.api.nvim_win_get_cursor(active_sidebar_win() or state.winid)
  local row = sidebar_row - 1 + (type(cursor[1]) == 'number' and cursor[1] - 1 or 0)
  row = math.max(0, math.min(row, math.max(0, vim.o.lines - height - 1)))
  return {
    relative = 'editor',
    row = row,
    -- Leave two columns clear of the sidebar so wrapped sidebar rows cannot
    -- sit under the float's right edge.
    col = math.max(0, sidebar_col - width - 3),
    width = width,
    height = height,
    border = 'rounded',
    focusable = false,
  }
end

--- Render documentation lines into a non-focusing preview float.
--
-- Wraps and highlights the lines in a `nofile`, non-modifiable markdown buffer,
-- then opens it with the supplied geometry. Wrapping grows the float upward so
-- its anchor stays put. A `code_first` source row highlights the wrapped source
-- range from the buffer's own lines, so long or merged header rows cannot shift
-- the Strudel captures onto prose.
---@param lines string[] Lines to display.
---@param placement table Editor-relative float configuration.
---@param code_first number|nil 1-based source line where Strudel code starts.
---@return number Window id of the preview.
---@private
local function open_preview(lines, placement, code_first)
  placement = vim.deepcopy(placement)
  local width = math.max(8, placement.width - 2)
  local header_lines, tags = merge_title_tags(lines, width)
  local wrapped, source_at = wrap_float_lines_indexed(header_lines, width)
  -- Wrapping can add screen lines; grow upward so the float keeps its anchor.
  local bottom = placement.row + placement.height
  placement.height = math.min(#wrapped, math.max(4, vim.o.lines - 2))
  placement.row = math.max(0, bottom - placement.height)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, wrapped)
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].modifiable = false
  vim.bo[bufnr].filetype = 'markdown'
  apply_float_highlights(bufnr, wrapped)
  apply_tag_highlights(bufnr, wrapped, tags)
  local skip = {}
  local first, last = example_line_range(wrapped)
  apply_example_highlights(bufnr, wrapped, first, last)
  skip[#skip + 1] = { first, last }
  first, last = argument_line_range(wrapped)
  apply_argument_highlights(bufnr, wrapped, first, last)
  skip[#skip + 1] = { first, last }
  apply_return_highlights(bufnr, wrapped)
  apply_key_value_highlights(bufnr, wrapped, skip)
  if type(code_first) == 'number' and code_first > 1 and code_first <= #header_lines then
    -- Count the wrapped header rows before the source begins: wrapping a long
    -- path or merging a title shifts code down from its source row.
    local header_wrapped = wrap_float_lines(vim.list_slice(header_lines, 1, code_first - 1), width)
    local wrapped_first = #header_wrapped + 1
    -- Track which wrapped rows came from comment source lines: wrapping drops
    -- the `//` prefix from continuation rows, so they need a comment override.
    local comment_rows = {}
    for row = wrapped_first, #wrapped do
      local source = header_lines[source_at[row]] or ''
      if source:match('^%s*//') then
        comment_rows[row - 1] = true
      end
    end
    M.highlight_code(bufnr, wrapped_first, #wrapped, comment_rows)
  end
  local winid = vim.api.nvim_open_win(bufnr, false, placement)
  vim.wo[winid].number = false
  vim.wo[winid].relativenumber = false
  vim.wo[winid].statuscolumn = ''
  vim.wo[winid].signcolumn = 'no'
  vim.wo[winid].wrap = true
  vim.wo[winid].linebreak = true
  return winid
end

--- Open documentation lines as a hover float beside the sidebar.
--
---@param lines string[] Lines to display.
---@return number Window id of the hover float.
---@private
local function open_hover_float(lines)
  return open_preview(lines, hover_placement(lines))
end

--- Replace the current hover float with new lines.
--
-- Closes any existing hover first. A nil line list closes the hover and
-- returns false.
---@param lines string[]|nil Lines to display, or nil to close.
---@return boolean True when a hover float opened.
---@private
local function open_hover(lines)
  if not lines then
    close_hover()
    return false
  end
  close_hover()
  state.hover_win = open_hover_float(lines)
  return true
end

--- Show details for the row under the sidebar cursor.
--
-- Map rows open a focusable copyable float, synth rows a synth float, and all
-- other rows the shared hover float. Read-only; nothing is evaluated or
-- fetched. Hover is viewport-neutral: it never scrolls to move a row out from
-- under a pinned overlay, which used to fight wheel scrolling.
---@return boolean True when a float opened.
function M.hover()
  -- K is the explicit signal to show a float dismissed with q again.
  state.float_dismissed = false
  local line = current_line()
  local node = M._node_at_cursor(line)
  if node and node.family then
    return open_hover(M._node_detail_lines(node))
  end
  local sound, meta = M._sound_at_cursor(line)
  if type(meta) == 'table' and meta.kind == 'map' then
    return show_sound_float(meta.name or sound, meta.url, meta.custom)
  end
  local synth = sound and SYNTH_INFO[sound] or nil
  if synth then
    return show_synth_float(sound, synth)
  end
  local lines, _ = hover_lines_for(line)
  return open_hover(lines)
end

--- Close the sound-copy float and clear its state.
--
-- Validity-checked and protected; clears `state.sound_win`.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
close_sound_float = function()
  if type(state.sound_win) == 'number' and vim.api.nvim_win_is_valid(state.sound_win) then
    pcall(vim.api.nvim_win_close, state.sound_win, true)
  end
  state.sound_win = nil
end

-- Sound rows open a float instead of stealing a code window. It appears beside
-- the sidebar like a hover, stays focusable so its text can be selected with
-- the mouse, and never fetches or evaluates anything itself.
--- Open a focusable float whose text can be copied with `y`.
--
-- Closes hover and prior sound floats, opens the documentation beside the
-- sidebar and installs `q`/`<Esc>` close mappings. `y` writes `copy_value` to
-- the clipboard registers with an unnamed-register fallback and notifies.
-- Nothing is fetched or evaluated.
---@param lines string[] Lines to display.
---@param copy_value string Text placed in a register by `y`.
---@param kind string Name used in the buffer name and mapping descriptions.
---@param desc string Human-readable description used in notices.
---@return boolean True when the float opened.
---@private
local function open_copy_float(lines, copy_value, kind, desc)
  close_hover()
  close_sound_float()
  local placement = hover_placement(lines)
  placement.focusable = true
  local winid = open_preview(lines, placement)
  if type(winid) ~= 'number' or not vim.api.nvim_win_is_valid(winid) then
    return false
  end
  state.sound_win = winid
  local bufnr = vim.api.nvim_win_get_buf(winid)
  pcall(vim.api.nvim_buf_set_name, bufnr, 'strdl://sidebar/sound/' .. kind)
  highlight_float_keys(bufnr, { 'q', '<Esc>', 'y' })
  --- Close the sound-copy float.
  --
  ---@note Takes no parameters; delegates to `close_sound_float`.
  ---@private
  local function close()
    close_sound_float()
  end
  for _, key in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', key, close,
      { buffer = bufnr, silent = true, nowait = true, desc = 'Close ' .. kind .. ' float' })
  end
  vim.keymap.set('n', 'y', function()
    --- Copy a value into a register and verify it survived.
    --
    -- Some headless builds report success but drop the value without a
    -- clipboard provider, so the register is read back before returning.
    ---@param register string Register name such as `+` or `*`.
    ---@return boolean True when the register holds the copied value.
    ---@private
    local function to_register(register)
      local ok, result = pcall(vim.fn.setreg, register, copy_value)
      if not ok or result == -1 then
        return false
      end
      -- Some headless builds return success but drop the value when no
      -- clipboard provider is available; verify before claiming a copy.
      local read_ok, current = pcall(vim.fn.getreg, register)
      return read_ok and current == copy_value
    end
    -- A headless Neovim without a clipboard provider cannot write + or *;
    -- keep the copy useful by falling back to the unnamed register.
    if not to_register('+') and not to_register('*') then
      pcall(vim.fn.setreg, '"', copy_value)
    end
    vim.notify('strdl.nvim: copied ' .. copy_value, vim.log.levels.INFO,
      { title = 'strdl.nvim' })
  end, { buffer = bufnr, silent = true, nowait = true, desc = 'Copy ' .. desc })
  return true
end

--- Open a sample-map float with a copyable `samples()` call.
--
-- Shows whether the map is built-in or session-only custom, a short example
-- and copy/close instructions. The sidebar never fetches the map or evaluates
-- the call.
---@param name string Map display name.
---@param url string Sample map URL.
---@param custom boolean|nil True for a session-only custom map.
---@return boolean True when the float opened.
---@private
show_sound_float = function(name, url, custom)
  local call = "samples('" .. url .. "')"
  local lines = {
    '# ' .. name,
    '',
    custom and 'Custom map (session-only)'
      or 'Network sample map (ADR-0031)',
    '',
    '## Example',
    '  ' .. call,
    '',
    'The sidebar never fetches it. Evaluating samples() is your explicit action.',
    'q/<Esc> closes; y copies the call; mouse-select also works.',
  }
  return open_copy_float(lines, call, 'map', 'sample map call')
end

--- Open an offline synth float with a copyable example.
--
-- Shows waveform, alias and example from the curated synth table and notes
-- that no sample file or network access is needed.
---@param name string Synth voice name.
---@param info table Curated waveform, alias and example fields.
---@return boolean True when the float opened.
---@private
show_synth_float = function(name, info)
  local lines = {
    '# ' .. name,
    '',
    'Offline synth voice',
    '',
    'Waveform: ' .. info.waveform,
    'Alias: ' .. info.aliases,
    'No sample files or network needed; grant audio with :StrdlEnableAudio.',
    '',
    '## Example',
    '  ' .. info.example,
    '',
    'Related reference: s, note, partials, phases',
    'q/<Esc> closes; y copies the example; mouse-select also works.',
  }
  return open_copy_float(lines, info.example, 'synth', 'synth example')
end

--- Build small-float preview lines for one sound row.
---
--- Used by `p/P` on sound rows so previews stay in a compact float instead of
--- taking over the code buffer. Voice handles include their offline provenance.
---@param value string Sound name.
---@param meta table|nil Sound metadata.
---@return string[] Preview lines.
---@private
local function sound_preview_lines(value, meta)
  local info = type(meta) == 'table' and meta or {}
  if info.kind == 'voice' then
    return M._voice_detail_lines(value, info)
  end
  local snippet = sound_example_lines(value, info)[1]
    or ('s("' .. value .. '")')
  return {
    '# ' .. value,
    '',
    info.kind == 'map' and 'Network sample map (ADR-0031)'
      or (info.kind == 'local' and 'Local sample file' or 'Offline synth voice'),
    '',
    '## Example',
    '  ' .. snippet,
    '',
    'p/P toggles this preview; i inserts the snippet.',
  }
end

--- Show a sound's snippet in a small copyable float.
---
--- Replaces the old scratch Strudel buffer: map and synth rows keep their
--- dedicated copy floats, while voice and local rows use `open_copy_float`.
--- Nothing is evaluated, fetched or inserted automatically.
---@param value string Sound name.
---@param meta table|nil Sound metadata.
---@return boolean True when the float opened.
---@private
local function show_sound_preview(value, meta)
  local info = type(meta) == 'table' and meta or {}
  local kind = info.kind or 'synth'
  if kind == 'map' then
    return show_sound_float(info.name or value, info.url, info.custom)
  end
  if kind == 'synth' and SYNTH_INFO[tostring(value)] then
    return show_synth_float(value, SYNTH_INFO[tostring(value)])
  end
  local snippet = sound_example_lines(value, info)[1]
    or ('s("' .. value .. '")')
  return open_copy_float(sound_preview_lines(value, info), snippet,
    kind == 'voice' and 'voice' or 'sound', 'sound snippet')
end

-- p/P preview: a non-focusing float, so arrows keep moving the real sidebar
-- cursor and the preview follows it from one file row to the next.
--- Build preview lines from a pattern file.
--
-- Shows the path and a short header followed by up to `LIMITS.preview_lines`
-- source lines. Read failures and empty files are represented with a message
-- rather than an error.
---@param path string Pattern file path.
---@return string[] Preview lines.
---@private
local function file_preview_lines(path)
  local lines = {
    '# ' .. (vim.fs.basename(path) or path),
    'Path: ' .. path,
    '',
    'p/P toggles this preview; arrows keep moving the sidebar. Enter opens the file.',
    '',
  }
  local handle = io.open(path, 'r')
  if not handle then
    lines[#lines + 1] = 'File could not be read.'
    return lines
  end
  for line in handle:lines() do
    if #lines >= LIMITS.preview_lines then
      break
    end
    lines[#lines + 1] = line
  end
  handle:close()
  if #lines == 5 then
    lines[#lines + 1] = '(empty file)'
  end
  return lines
end

--- Show a non-focusing preview of a pattern file.
--
-- Replaces any existing preview and hover, records the window, buffer and path
-- in module state and returns false when no float could be opened.
---@param path string Pattern file path.
---@return boolean True when the preview opened.
---@private
local function open_file_preview(path)
  close_preview()
  close_hover()
  local lines = file_preview_lines(path)
  -- Source begins at line 6 of `file_preview_lines`; open_preview maps that
  -- source row onto the wrapped float buffer before applying the captures.
  local winid = open_preview(lines, hover_placement(lines), 6)
  if not winid then
    return false
  end
  state.preview_win = winid
  state.preview_buf = vim.api.nvim_win_get_buf(winid)
  state.preview_path = path
  highlight_float_keys(state.preview_buf, { 'p/P', 'Enter' })
  return true
end

--- Toggle the small-float preview for the row under the cursor.
--
-- Pattern-file rows preview their source; sound rows preview their snippet
-- without taking over the code buffer. Re-previewing the same item closes it.
---@return boolean True when a preview opened; false when closed or unavailable.
function M.preview()
  local line = current_line()
  local path = line and state.file_at[line] or nil
  if path then
    if state.preview_path == path then
      close_preview()
      return false
    end
    return open_file_preview(path)
  end
  local node = M._node_at_cursor(line)
  if node and node.family then
    local key = 'family:' .. node.id
    if state.preview_sound == key then
      close_preview()
      return false
    end
    close_preview()
    close_hover()
    close_sound_float()
    local lines = M._node_detail_lines(node)
    local winid = lines and open_preview(lines, hover_placement(lines))
    if not winid then
      return false
    end
    state.preview_win = winid
    state.preview_buf = vim.api.nvim_win_get_buf(winid)
    state.preview_sound = key
    highlight_float_keys(state.preview_buf, { 'p/P', 'i' })
    return true
  end
  local sound, meta = M._sound_at_cursor(line)
  if sound then
    if state.preview_sound == sound then
      close_preview()
      return false
    end
    close_preview()
    close_hover()
    close_sound_float()
    local lines = sound_preview_lines(sound, meta)
    local winid = open_preview(lines, hover_placement(lines))
    if not winid then
      return false
    end
    state.preview_win = winid
    state.preview_buf = vim.api.nvim_win_get_buf(winid)
    state.preview_sound = sound
    highlight_float_keys(state.preview_buf, { 'p/P', 'i' })
    return true
  end
  return false
end

-- Cursor-driven hover covers reference rows, sound/map rows, every settings
-- row and every live status row. K still shows the same row details via M.hover().
--- Show cursor-driven hover for the current row.
--
-- Covers map and synth rows, settings rows, live status rows and reference entries,
-- closing any previous sound or reference hover when the row has no match.
-- Read-only and viewport-neutral: it never re-centers the window, which made
-- wheel scrolling loop over a few rows.
---@return boolean True when a float opened.
---@private
hover_reference_only = function()
  local line = current_line()
  local node = M._node_at_cursor(line)
  if node and node.family then
    return open_hover(M._node_detail_lines(node))
  end
  local sound, meta = M._sound_at_cursor(line)
  if type(meta) == 'table' and meta.kind == 'map' then
    return show_sound_float(meta.name or sound, meta.url, meta.custom)
  end
  local synth = sound and SYNTH_INFO[sound] or nil
  if synth then
    return show_synth_float(sound, synth)
  end
  if type(meta) == 'table' and meta.kind == 'voice' then
    return open_hover(M._voice_detail_lines(sound, meta))
  end
  close_sound_float()
  local setting = line and state.setting_at[line] or nil
  if setting then
    return open_hover(hover_lines_for(line))
  end
  local console = line and state.console_at[line] or nil
  if console then
    return open_hover(hover_lines_for(line))
  end
  local entry = line and entry_at_cursor(line) or nil
  if not entry then
    close_hover()
    return false
  end
  local name = entry.name or ''
  return open_hover(reference_detail_lines(name)
    or { tostring(name), '', tostring(entry.description or '') })
end

-- Public hook for the cursor-driven hover path, also used by tests.
--- Public hook for the cursor-driven hover path.
--
-- Delegates to `hover_reference_only`; also used by tests.
---@return boolean True when a hover float opened.
function M.hover_cursor()
  return hover_reference_only()
end

--- Compute the bottom-right geometry for a compact word popup.
--
---@param lines string[] Lines to size the popup for.
---@return table Editor-relative float configuration.
---@private
local function word_placement(lines)
  local width = math.min(50, math.max(24, vim.o.columns - 4))
  local height = math.min(#lines, 12, math.max(4, vim.o.lines - 4))
  return {
    relative = 'editor',
    row = math.max(0, vim.o.lines - height - 2),
    col = math.max(0, vim.o.columns - width - 2),
    width = width,
    height = height,
    border = 'rounded',
    focusable = false,
  }
end

--- Keys mapped on the calling buffer so the non-focusing popup can be
--- dismissed from the code window. The popup's own buffer is never focused, so
--- its buffer-local mappings cannot receive these keys.
local WORD_CLOSE_KEYS = { 'q', '<Esc>', '<CR>' }

--- Remove the temporary close mappings installed on the word popup caller.
--
-- Validity-checked and protected; safe to call when nothing was mapped or the
-- caller buffer was wiped. Only mappings installed by this module are removed,
-- so existing user mappings are preserved.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function unmap_word_close_keys()
  local bufnr = state.word_close_buf
  state.word_close_buf = nil
  local keys = state.word_mapped_keys
  state.word_mapped_keys = nil
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  for _, key in ipairs(keys or {}) do
    pcall(vim.keymap.del, 'n', key, { buffer = bufnr })
  end
end

--- Close the compact reference popup and remove its autocmd group.
--
-- Validity-checked and protected; safe to call when nothing is open.
---@note Takes no parameters and returns nothing.
---@return nil Nothing; the function acts through side effects.
function M.close_word()
  unmap_word_close_keys()
  if state.word_augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.word_augroup)
    state.word_augroup = nil
  end
  if type(state.word_win) == 'number' and vim.api.nvim_win_is_valid(state.word_win) then
    pcall(vim.api.nvim_win_close, state.word_win, true)
  end
  state.word_win = nil
end

--- Map close keys on the buffer that invoked the word popup.
--
-- The popup is non-focusing and keeps the cursor in the code window, so keys
-- pressed there never reach the popup's own buffer-local mappings. Install
-- temporary mappings on the calling buffer for keys without an existing
-- mapping; `M.close_word` removes only the keys installed here.
---@param bufnr number|nil Buffer that was current when the popup opened.
---@note Takes no other parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function map_word_close_keys(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  local existing = {}
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    existing[mapping.lhs] = true
  end
  state.word_close_buf = bufnr
  state.word_mapped_keys = {}
  local opts = { buffer = bufnr, silent = true, nowait = true }
  for _, key in ipairs(WORD_CLOSE_KEYS) do
    if not existing[key] then
      vim.keymap.set('n', key, M.close_word,
        vim.tbl_extend('force', opts, { desc = 'Close Strudel reference popup' }))
      state.word_mapped_keys[#state.word_mapped_keys + 1] = key
    end
  end
end

-- :StrdlReference <word> shows only a compact reference popup in the bottom
-- right. The full sidebar is not opened or focused.
--- Show a compact offline reference popup for a word.
--
-- Used by `:StrdlReference`; it does not open or focus the sidebar. Closes any
-- previous popup, emits a WARN for unknown words, maps close keys on the
-- calling buffer and installs one-shot `CursorMoved`/`WinLeave` autocmds to
-- dismiss the popup.
---@param word string|nil Word to describe.
---@return boolean True when the popup opened.
function M.show_word(word)
  local caller = vim.api.nvim_get_current_buf()
  M.close_word()
  local lines = reference_detail_lines(word)
  if not lines then
    vim.notify('strdl.nvim: no reference entry for ' .. tostring(word),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  state.word_win = open_preview(lines, word_placement(lines))
  local bufnr = vim.api.nvim_win_get_buf(state.word_win)
  local opts = { buffer = bufnr, silent = true, nowait = true }
  for _, key in ipairs(WORD_CLOSE_KEYS) do
    vim.keymap.set('n', key, M.close_word,
      vim.tbl_extend('force', opts, { desc = 'Close Strudel reference popup' }))
  end
  map_word_close_keys(caller)
  state.word_augroup = vim.api.nvim_create_augroup('strdl_sidebar_word', { clear = true })
  vim.api.nvim_create_autocmd('CursorMoved', {
    group = state.word_augroup, once = true, callback = M.close_word,
  })
  vim.api.nvim_create_autocmd('WinLeave', {
    group = state.word_augroup, once = true, callback = M.close_word,
  })
  return true
end

-- The shared list picker also serves fixed choices: no Default row, no typed
-- values, and the current value highlighted when it opens.
--- Open a bounded choice picker for a setting.
--
-- Uses the audio-device picker with no Default row, no typed values and the
-- current value highlighted. Read-only settings show a display-only note.
---@param setting table Setting descriptor with `choices` and optional `path`.
---@param on_select callback|nil Callback receiving the chosen value or nil.
---@return any The underlying picker's result.
---@private
local function open_choice_picker(setting, on_select)
  return audio_devices.pick({
    items = setting.choices or {},
    include_default = false,
    allow_typed = false,
    current = setting.path and config_value(setting.path) or setting.value,
    title = setting.label,
    name = 'strdl://sidebar/choice',
    note = setting.read_only and 'Display-only - no alternative target.' or nil,
    empty_text = 'No choices available',
  }, on_select or function() end)
end

--- Apply a validated session-only settings edit.
--
-- Handles booleans, device pickers, choice pickers and typed numeric or string
-- input. Applies related live effects (visuals, source highlight, follow
-- cursor, icons, relative numbers, width) and refreshes. Validation failures
-- emit a WARN notice; nothing is written to a config file.
---@param setting table Editable setting descriptor.
---@note Edits are session-only; persistent changes belong in setup() or project config.
---@private
---@return nil Nothing; the function acts through side effects.
local function change_setting(setting)
  local value = config_value(setting.path)
  if setting.kind == 'boolean' then
    local ok, err = config.set(setting.path, not value)
    if not ok then
      vim.notify('strdl.nvim: cannot set ' .. setting.path .. ': '
        .. (type(err) == 'table' and table.concat(err, '; ') or tostring(err)),
        vim.log.levels.WARN, { title = 'strdl.nvim' })
      return
    end
    if setting.path == 'visual.enable' then
      require('strdl.visual').set_enabled(not value)
    elseif setting.path == 'visual.source_highlight.enable' then
      require('strdl.visual.source_highlight').set_enabled(not value)
    elseif setting.path == 'reference.sidebar.follow_cursor' then
      state.follow_cursor = not value
    elseif setting.path == 'reference.sidebar.icons' then
      state.icons = not value
    elseif setting.path == 'reference.sidebar.relative_numbers' then
      apply_number_options()
    end
    M.refresh()
    return
  end
  if setting.kind == 'device' then
    audio_devices.available({}, function(items)
      audio_devices.pick({ items = items, title = setting.label }, function(name)
        if name == nil then
          return
        end
        local ok, err = config.set(setting.path, name)
        if not ok then
          vim.notify('strdl.nvim: cannot set ' .. setting.path .. ': '
            .. (type(err) == 'table' and table.concat(err, '; ') or tostring(err)),
            vim.log.levels.WARN, { title = 'strdl.nvim' })
          return
        end
        M.refresh()
      end)
    end)
    return
  end
  if setting.kind == 'choice' then
    open_choice_picker(setting, function(chosen)
      if chosen == nil then
        return
      end
      local ok, err = config.set(setting.path, chosen)
      if not ok then
        vim.notify('strdl.nvim: cannot set ' .. setting.path .. ': '
          .. (type(err) == 'table' and table.concat(err, '; ') or tostring(err)),
          vim.log.levels.WARN, { title = 'strdl.nvim' })
        return
      end
      M.refresh()
    end)
    return
  end
  open_input_float({
    title = setting.label .. ' (' .. setting.kind .. ')',
    default = tostring(value),
  }, function(input)
    if input == nil or input == '' then
      return
    end
    local parsed = input
    if setting.kind == 'number' then
      parsed = tonumber(input)
      if parsed == nil then
        vim.notify('strdl.nvim: ' .. setting.path .. ' expects a number',
          vim.log.levels.WARN, { title = 'strdl.nvim' })
        return
      end
    end
    local ok, err = config.set(setting.path, parsed)
    if not ok then
      vim.notify('strdl.nvim: cannot set ' .. setting.path .. ': '
        .. (type(err) == 'table' and table.concat(err, '; ') or tostring(err)),
        vim.log.levels.WARN, { title = 'strdl.nvim' })
      return
    end
    if setting.path == 'reference.sidebar.width' then
      M.resize(parsed)
    end
    M.refresh()
  end)
end

-- Reset only the session-only paths the sidebar can edit. Project config and
-- setup() still win on reload; nothing is written to a config file.
--- Restore sidebar-editable settings to setup() defaults.
--
-- Resets only paths listed by `config.settable`, plus sidebar UI flags and
-- width, through `config.set`. Project config and setup() still win on reload;
-- no config file is written.
---@note Takes no parameters; refreshes the sidebar on completion.
---@private
---@return nil Nothing; the function acts through side effects.
local function reset_session_settings()
  local defaults = config.defaults()
  for _, path in ipairs(config.settable()) do
    local value = defaults
    for _, key in ipairs(vim.split(path, '.', { plain = true })) do
      if type(value) ~= 'table' then
        value = nil
        break
      end
      value = value[key]
    end
    if value ~= nil then
      local ok, err = config.set(path, value)
      if not ok then
        vim.notify('strdl.nvim: could not reset ' .. path .. ': ' .. tostring(err),
          vim.log.levels.WARN, { title = 'strdl.nvim' })
      end
    end
  end
  local cfg = config.get() or defaults
  state.follow_cursor = cfg.reference.sidebar.follow_cursor
  state.icons = cfg.reference.sidebar.icons
  apply_number_options()
  state.repl_expanded = false
  state.repl_hide_actions = false
  state.repl_zen = false
  M.resize(cfg.reference.sidebar.width)
  local visual_ok, visual_err = pcall(function()
    require('strdl.visual').set_enabled(cfg.visual.enable)
  end)
  if not visual_ok then
    vim.notify('strdl.nvim: could not restore visuals after reset: ' .. tostring(visual_err),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
  end
  local source_ok, source_err = pcall(function()
    require('strdl.visual.source_highlight').set_enabled(cfg.visual.source_highlight.enable)
  end)
  if not source_ok then
    vim.notify('strdl.nvim: could not restore source highlight after reset: '
      .. tostring(source_err), vim.log.levels.WARN, { title = 'strdl.nvim' })
  end
  M.refresh()
end

--- Apply a web REPL setting row's Enter action.
--
-- Toggles the advanced fold and UI display fields, resets session settings,
-- opens choice pickers, delegates editable paths to `change_setting`, and
-- explains browser-only rows in a local float without changing config.
---@param setting table REPL setting descriptor.
---@private
---@return nil Nothing; the function acts through side effects.
local function change_repl_setting(setting)
  if setting.kind == 'expander' then
    state.repl_expanded = not state.repl_expanded
    M.refresh()
    return
  end
  if setting.ui_field then
    state[setting.ui_field] = not state[setting.ui_field]
    M.refresh()
    return
  end
  if setting.kind == 'reset' then
    reset_session_settings()
    return
  end
  if setting.kind == 'choice' and not setting.path then
    open_choice_picker(setting)
    return
  end
  if setting.path then
    change_setting(setting)
    return
  end
  -- Browser-only settings have no live target here: explain the equivalent in
  -- a local float instead of pretending a value can be changed.
  open_float({
    '# ' .. setting.label,
    '',
    setting.detail or 'This browser setting has no Neovim equivalent.',
    '',
    'No configuration was changed.',
  }, nil, 'strdl://sidebar/web-setting', sidebar_left_placement, sidebar_available_width())
end

-- The rows above the Reference catalogue are headings and status lines; the
-- first category folder is the useful landing spot below the pinned header.
--- Find the first visible reference category folder row.
--
-- Used as a sensible landing cursor row when focusing the reference section;
-- returns nil outside that section or when no folder is recorded.
---@return number|nil 1-based row of the first category folder.
---@private
local function first_reference_folder()
  if state.section ~= 'reference' then
    return nil
  end
  local first = nil
  for row, node in pairs(state.node_at or {}) do
    if node and node.reference_category and (not first or row < first) then
      first = row
    end
  end
  return first
end

-- A row is worth stopping on when it carries something the user can act on or
-- read. Blank lines, the header separator and '## ' titles are layout only.
--- Test whether a row is a meaningful navigation stop.
--
-- Blank lines, separate headings, the header separator and rows flagged
-- `skip_nav` are layout only; any row carrying action metadata is useful.
---@param row number 1-based row number.
---@return boolean True when `<Down>`/`<Up>` should stop there.
---@private
function M.useful_row(row)
  if type(row) ~= 'number' or row < 1 then
    return false
  end
  if is_tab_row(row) then
    return true
  end
  local key_meta = state.key_at and state.key_at[row]
  if key_meta and key_meta.skip_nav then
    return false
  end
  for _, map in ipairs({
    state.entry_at, state.method_cells, state.resource_at, state.file_at,
    state.sound_at, state.toggle_at, state.setting_at, state.node_at, state.key_at,
  }) do
    if map and map[row] ~= nil then
      return true
    end
  end
  return false
end

--- Format a sidebar number that counts only navigable rows.
--
-- Called from the window's `statuscolumn` expression for each drawn line.
-- Layout-only rows are blank; the cursor row shows its navigable ordinal and
-- other rows show their distance from it, so a counted `5j` lands on the row
-- labelled 5. No editor state is changed.
---@param lnum number 1-based buffer line being drawn.
---@return string Number text, or an empty string for a layout row.
function M.status_number(lnum)
  if type(lnum) ~= 'number' or not state.useful_index then
    return ''
  end
  local ordinal = state.useful_index[lnum]
  if not ordinal then
    return ''
  end
  local win = state.winid
  if type(win) ~= 'number' or not vim.api.nvim_win_is_valid(win) then
    return tostring(ordinal)
  end
  local cursor_row = vim.api.nvim_win_get_cursor(win)[1]
  local cursor_ordinal = state.useful_index[cursor_row]
  if not cursor_ordinal then
    -- A mouse click can land on a layout row; number from the nearest stop.
    local distance
    for row, index in pairs(state.useful_index) do
      local candidate = math.abs(row - cursor_row)
      if not distance or candidate < distance then
        distance, cursor_ordinal = candidate, index
      end
    end
  end
  if lnum == cursor_row then
    return tostring(ordinal)
  end
  return tostring(math.abs(ordinal - (cursor_ordinal or ordinal)))
end

-- The footer covers the window's last two rows, so placing the cursor there
-- hides it. Centre a row that close to the end instead of leaving it under the
-- overlay.
--- Focus the sidebar and place the cursor on a row.
--
-- Centers rows near the bottom so the pinned footer overlay does not hide them.
---@param row number 1-based row number.
---@param col number 0-based byte column.
---@private
---@return nil Nothing; the function acts through side effects.
local function reveal_row(row, col)
  if vim.api.nvim_get_current_win() ~= state.winid then
    vim.api.nvim_set_current_win(state.winid)
  end
  vim.api.nvim_win_set_cursor(state.winid, { row, col })
  local height = vim.api.nvim_win_get_height(state.winid)
  local line = vim.fn.winline()
  local header = header_height()
  local footer = footer_ui.row_count()
  if height >= header + footer + 2 and (line > height - footer or line <= header) then
    vim.cmd('normal! zz')
  end
end

-- <Down>/j and <Up>/k land on the next or previous useful row, skipping blank
-- lines and section titles in every sidebar section. The header is a stop, so
-- <Up> from the first item returns there; a typed count moves that many useful
-- rows. No target means no motion.
--- Move the cursor to the next or previous useful row.
--
-- Skips layout rows in every section; the header is a stop. The tab row and
-- tree rows get a sensible starting column. The magnitude is the number of
-- useful rows to advance, so a typed count works with relative numbers.
-- Returns false when no target exists.
---@param delta number Useful rows to move; negative moves up.
---@return boolean True when the cursor moved.
---@private
local function jump_useful_row(delta)
  if not M.is_open() or not vim.api.nvim_buf_is_valid(state.bufnr) or delta == 0 then
    return false
  end
  local line = current_line()
  if not line then
    return false
  end
  local total = vim.api.nvim_buf_line_count(state.bufnr)
  local step = delta < 0 and -1 or 1
  local remaining = math.abs(delta)
  local row = line
  while remaining > 0 do
    row = row + step
    if row < 1 or row > total then
      return false
    end
    if M.useful_row(row) then
      remaining = remaining - 1
    end
  end
  local col = vim.api.nvim_win_get_cursor(state.winid)[2]
  if is_tab_row(row) then
    local tab = state.tab_spans and state.tab_spans[state.tab_index]
    col = tab and tab.row == row and tab.start - 1 or 0
  elseif state.node_at and state.node_at[row] then
    local icon = state.icon_at and state.icon_at[row]
    local first = type(icon) == 'table' and (icon.hl and icon or icon[1])
      or nil
    col = first and first.col + #first.icon + 1 or 0
  end
  reveal_row(row, col)
  return true
end

-- G stops on the last useful row rather than the buffer's final line, which
-- the pinned footer would cover.
--- Move the cursor to the last useful row above the footer.
--
---@return boolean True when the cursor moved.
---@private
local function jump_last_useful()
  if not M.is_open() or not vim.api.nvim_buf_is_valid(state.bufnr) then
    return false
  end
  local count = vim.api.nvim_buf_line_count(state.bufnr)
  for row = count, 1, -1 do
    if M.useful_row(row) then
      reveal_row(row, 0)
      return true
    end
  end
  return false
end

-- Arrow keys on the header row switch tabs immediately; outside that row the
-- arrows keep column motion.
--- Switch the active sidebar section from the top tab row.
--
-- Returns false outside the tab row so the arrows keep their usual column
-- motion. The cursor stays on the new tab so repeated presses keep switching.
---@param delta number Direction, +1 or -1.
---@return boolean True when the section changed.
---@private
local function select_tab(delta)
  if not M.is_open() or not is_tab_row(current_line()) then
    return false
  end
  local index = ((state.tab_index - 1 + delta) % #SECTIONS) + 1
  M.set_section(SECTIONS[index])
  local tab = state.tab_spans and state.tab_spans[state.tab_index]
  local winid = active_sidebar_win()
  if tab and winid then
    vim.api.nvim_win_set_cursor(winid, { tab.row, tab.start - 1 })
  end
  return true
end

-- One arrow press moves between the item columns of a reference or sounds row.
-- On a single-column row (or any other section) the arrows keep normal motion.
--- Move between columns of a multi-column reference or sounds row.
--
-- On a single-column row or another section the arrows keep normal motion and
-- this returns false. Sounds folder and handle rows use the same width-driven
-- grid as Reference method rows.
---@param delta number Direction, +1 or -1.
---@return boolean True when the column selection changed.
---@private
function M._select_column(delta)
  if not M.is_open()
    or vim.api.nvim_get_current_win() ~= state.winid then
    return false
  end
  local line = current_line()
  local cells
  if state.section == 'reference' then
    cells = line and state.method_cells and state.method_cells[line]
  elseif state.section == 'sounds' then
    cells = line and ((state.sound_cells_at and state.sound_cells_at[line])
      or (state.node_cells_at and state.node_cells_at[line]))
  end
  if not cells or #cells < 2 then
    return false
  end
  local column = vim.api.nvim_win_get_cursor(state.winid)[2]
  local current = 1
  for index, cell in ipairs(cells) do
    if column >= cell.col then
      current = index
    end
  end
  local target = current + delta
  if target < 1 or target > #cells then
    return false
  end
  vim.api.nvim_win_set_cursor(state.winid, { line, cells[target].col })
  return true
end

-- Hover, file-preview and sound-copy floats can be open while focus stays in
-- the sidebar. The pinned header/footer overlays share the sidebar buffer and
-- are not dismissible floats, so they are deliberately not counted here.
--- Report whether any dismissible sidebar float is visible.
--
-- Checks hover, file preview, sound, word-popup and filter-prompt floats.
-- Pinned header and footer overlays share the buffer and are deliberately not
-- counted.
---@return boolean True when at least one float is open.
---@private
local function sidebar_float_open()
  if M.is_filter_open() then
    return true
  end
  -- Iterate over keys, not window ids: a nil hover or preview entry would
  -- stop `ipairs` before the later sound and word floats were inspected.
  for _, key in ipairs({ 'hover_win', 'preview_win', 'sound_win', 'word_win' }) do
    local win = state[key]
    if type(win) == 'number' and vim.api.nvim_win_is_valid(win) then
      return true
    end
  end
  return false
end

-- Dismiss the visible float without closing the sidebar, and hold off the
-- cursor-driven hover until a vertical arrow deliberately brings it back.
--- Close all dismissible floats and suppress hover until vertical motion.
--
-- Sets `state.float_dismissed` so cursor movement from other keys does not
-- immediately reopen the hover.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function dismiss_floats()
  close_hover()
  close_preview()
  close_sound_float()
  M.close_word()
  M.close_filter(false)
  state.float_dismissed = true
end

--- Open the pattern or resource under the cursor in a vertical code split.
--
-- Patterns open with `:vsplit`; resources open their named scratch buffer (or
-- the user manual) in a split that never resizes the sidebar. `s` and `S` share
-- this action so both spellings behave identically.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function open_row_split()
  local line = current_line()
  local path = line and state.file_at[line] or nil
  if path then
    open_pattern(path, 'vsplit')
    return
  end
  local resource = line and state.resource_at[line] or nil
  if resource then
    open_resource_split(resource)
  end
end

--- Install the sidebar's buffer-local key mappings.
--
-- Maps section switching, navigation, folds, refresh, resize, hover, preview,
-- filter, help, split-open and row activation. Activation dispatches by row
-- metadata and never evaluates a pattern automatically.
---@note Takes no parameters; does nothing for an invalid buffer.
---@private
---@return nil Nothing; the function acts through side effects.
local function actions()
  if not vim.api.nvim_buf_is_valid(state.bufnr) then
    return
  end
  local opts = { buffer = state.bufnr, silent = true, nowait = true }
  vim.keymap.set('n', 'q', function()
    if sidebar_float_open() then
      dismiss_floats()
      return
    end
    M.close()
  end, vim.tbl_extend('force', opts, { desc = 'Dismiss an open float, then close the Strudel sidebar' }))
  vim.keymap.set('n', '<Esc>', M.close, vim.tbl_extend('force', opts, { desc = 'Close Strudel sidebar' }))
  vim.keymap.set('n', 'K', function()
    M.hover()
  end, vim.tbl_extend('force', opts, { desc = 'Show Strudel hover details' }))
  vim.keymap.set('n', '<LeftMouse>', function()
    local pos = mouse_position()
    -- The pinned overlay shares the buffer but is not an editing window. If a
    -- click still reports it (for example from a synthetic event), route it to
    -- the real split so focus and the cursor never land in two lines.
    if type(pos) == 'table' and pos.winid == state.header_win then
      pos.winid = state.winid
    end
    local section = section_at(pos)
    if section then
      M.set_section(section)
      return
    end
    -- The mapping is looked up in the buffer the cursor is in. With the cursor
    -- in the sidebar, a click in another window lands here; hand it back to
    -- Neovim's default mouse action in that window.
    if forward_click_to_window(pos) then
      return
    end
    -- A click inside the sidebar just places the cursor; re-feeding the same
    -- key would re-enter this mapping and recurse.
    if type(pos) ~= 'table' or not sidebar_win(pos.winid)
      or not mouse_line(pos) or not mouse_column(pos)
      or not vim.api.nvim_buf_is_valid(state.bufnr) then
      return
    end
    local line = math.max(1, mouse_line(pos))
    local text = vim.api.nvim_buf_get_lines(state.bufnr, line - 1, line, false)[1] or ''
    local column = math.min(math.max(0, mouse_column(pos) - 1), math.max(0, #text - 1))
    vim.api.nvim_win_set_cursor(pos.winid, { line, column })
    -- Clicking a reference category (or pattern folder) toggles it, like <CR>.
    local node = M._node_at_cursor(line)
    if node and node.type == 'directory' then
      M.toggle_node(node.id)
      return
    end
    local entry = entry_at_cursor(line)
    if entry then
      open_reference_doc(entry.name)
    end
  end, vim.tbl_extend('force', opts,
    { desc = 'Click a Strudel sidebar tab, directory or reference method' }))
  --- Switch to the next or previous section by wrapping `SECTIONS`.
  --
  ---@param delta number Direction, +1 or -1.
  ---@private
  local function cycle_section(delta)
    for index, section in ipairs(SECTIONS) do
      if section == state.section then
        local target = ((index - 1 + delta) % #SECTIONS) + 1
        M.set_section(SECTIONS[target])
        return
      end
    end
  end
  vim.keymap.set('n', '<Tab>', function()
    cycle_section(1)
  end, vim.tbl_extend('force', opts, { desc = 'Next Strudel sidebar tab' }))
  vim.keymap.set('n', '<S-Tab>', function()
    cycle_section(-1)
  end, vim.tbl_extend('force', opts, { desc = 'Previous Strudel sidebar tab' }))
  vim.keymap.set('n', '>', function()
    cycle_section(1)
  end, vim.tbl_extend('force', opts, { desc = 'Next Strudel sidebar section' }))
  vim.keymap.set('n', '<', function()
    cycle_section(-1)
  end, vim.tbl_extend('force', opts, { desc = 'Previous Strudel sidebar section' }))
  --- Build a horizontal-arrow handler for tabs and method columns.
  --
  -- Falls back to a plain `h`/`l` motion when neither selection applied.
  ---@param delta number Direction, +1 or -1.
  ---@param motion string Fallback normal-mode motion.
  ---@return callback Buffer-local key handler.
  ---@private
  local function arrow_tab(delta, motion)
    return function()
      if not select_tab(delta) and not M._select_column(delta) then
        vim.cmd('normal! ' .. motion)
      end
    end
  end
  vim.keymap.set('n', '<Left>', arrow_tab(-1, 'h'),
    vim.tbl_extend('force', opts, { desc = 'Previous tab or item column' }))
  vim.keymap.set('n', '<Right>', arrow_tab(1, 'l'),
    vim.tbl_extend('force', opts, { desc = 'Next tab or item column' }))
  --- Build a vertical-arrow handler that keeps dismissed hovers hidden.
  --
  -- A typed count multiplies the useful-row distance, so `5j` moves five
  -- useful rows and matches the sidebar's relative line numbers.
  ---@param delta number Direction, +1 or -1.
  ---@return callback Buffer-local key handler.
  ---@private
  local function arrow_vertical(delta)
    return function()
      -- Vertical motion only moves the cursor. A float dismissed with q is
      -- restored explicitly with K, never by ordinary navigation.
      jump_useful_row(delta * vim.v.count1)
    end
  end
  vim.keymap.set('n', '<Down>', arrow_vertical(1),
    vim.tbl_extend('force', opts, { desc = 'Jump to the next useful sidebar row' }))
  vim.keymap.set('n', 'j', arrow_vertical(1),
    vim.tbl_extend('force', opts, { desc = 'Jump to the next useful sidebar row' }))
  vim.keymap.set('n', '<Up>', arrow_vertical(-1),
    vim.tbl_extend('force', opts, { desc = 'Jump to the previous useful sidebar row' }))
  vim.keymap.set('n', 'k', arrow_vertical(-1),
    vim.tbl_extend('force', opts, { desc = 'Jump to the previous useful sidebar row' }))
  vim.keymap.set('n', 'G', function()
    jump_last_useful()
  end, vim.tbl_extend('force', opts, { desc = 'Jump to the last useful sidebar row' }))
  --- Return the directory node under the cursor, if any.
  --
  ---@return table|nil Directory node, or nil for a file or empty row.
  ---@private
  local function tree_node_at_cursor()
    local line = current_line()
    local node = line and state.node_at[line] or nil
    return node and node.type == 'directory' and node or nil
  end
  vim.keymap.set('n', 'o', function()
    local node = tree_node_at_cursor()
    if node then
      M.toggle_node(node.id)
    end
  end, vim.tbl_extend('force', opts, { desc = 'Toggle Strudel sidebar directory' }))
  -- h/l step between reference or sounds item columns when a row has more than one.
  -- Folding is `o`; h/l must not collapse or expand directory rows.
  vim.keymap.set('n', 'h', function()
    M._select_column(-1)
  end, vim.tbl_extend('force', opts, { desc = 'Previous reference or sounds column' }))
  vim.keymap.set('n', 'l', function()
    M._select_column(1)
  end, vim.tbl_extend('force', opts, { desc = 'Next reference or sounds column' }))
  vim.keymap.set('n', 'R', function()
    M.refresh()
  end, vim.tbl_extend('force', opts, { desc = 'Refresh Strudel sidebar' }))
  -- Half the pitch between method column thresholds, so two coarse steps
  -- always advance exactly one reference method column.
  local coarse_step = (MIN_METHOD_COL_WIDTH + METHOD_COL_GAP) / 2
  --- Return the narrowest width that fits `count` reference method columns.
  --
  ---@param count number 1-based number of method columns.
  ---@return number Integer sidebar width in columns.
  ---@private
  local function column_snap_width(count)
    return clamp_width(method_col_display_col(count) + MIN_METHOD_COL_WIDTH)
  end
  vim.keymap.set('n', '+', function()
    M.resize(state.width + 2)
  end, vim.tbl_extend('force', opts, { desc = 'Widen Strudel sidebar' }))
  vim.keymap.set('n', '-', function()
    M.resize(state.width - 2)
  end, vim.tbl_extend('force', opts, { desc = 'Narrow Strudel sidebar' }))
  vim.keymap.set('n', ']', function()
    M.resize(state.width + coarse_step)
  end, vim.tbl_extend('force', opts, { desc = 'Widen Strudel sidebar by a coarse step' }))
  vim.keymap.set('n', '[', function()
    M.resize(state.width - coarse_step)
  end, vim.tbl_extend('force', opts, { desc = 'Narrow Strudel sidebar by a coarse step' }))
  vim.keymap.set('n', 'm', function()
    M.resize(MIN_WIDTH)
  end, vim.tbl_extend('force', opts, { desc = 'Narrow Strudel sidebar to the minimum' }))
  vim.keymap.set('n', 'M', function()
    M.resize(100)
  end, vim.tbl_extend('force', opts, { desc = 'Widen Strudel sidebar to the maximum' }))
  for count = 1, MAX_METHOD_COLS do
    local width = column_snap_width(count)
    vim.keymap.set('n', '<leader>' .. count, function()
      M.resize(width)
    end, vim.tbl_extend('force', opts, {
      desc = 'Snap Strudel sidebar to ' .. count .. ' reference method column(s)',
    }))
  end
  -- Dragging the sidebar's own left edge resizes it, so the mouse works even
  -- when the pointer never reaches the thin separator (right-hand split).
  vim.keymap.set('n', '<LeftDrag>', function()
    local pos = mouse_position()
    if not pos or pos.winid ~= state.winid
      or type(pos.wincol) ~= 'number' or pos.wincol > 2
      or type(pos.screencol) ~= 'number' then
      return
    end
    local screen = vim.fn.win_screenpos(state.winid)
    if type(screen) ~= 'table' or type(screen[2]) ~= 'number' then
      return
    end
    local right_edge = screen[2] + vim.api.nvim_win_get_width(state.winid) - 1
    M.resize(right_edge - pos.screencol + 1)
  end, vim.tbl_extend('force', opts, { desc = 'Resize Strudel sidebar by dragging its left edge' }))
  vim.keymap.set('n', '<CR>', function()
    local line = current_line()
    if not line then
      return
    end
    if is_tab_row(line) then
      local _, column = unpack(vim.api.nvim_win_get_cursor(active_sidebar_win() or state.winid))
      for index, span in ipairs(state.tab_spans or {}) do
        if span.row == line and column + 1 >= span.start and column + 1 <= span.stop then
          state.tab_index = index
          M.set_section(span.section)
          return
        end
      end
      return
    end
    local node = M._node_at_cursor(line)
    if node and node.type == 'directory' then
      M.toggle_node(node.id)
      return
    end
    local entry = entry_at_cursor(line)
    if entry then
      open_reference_doc(entry.name)
      return
    end
    local resource = state.resource_at[line]
    if resource then
      if resource.action then
        -- Local guides are floats now: keep the sidebar current so closing the
        -- float with q lands back here without touching the code window.
        resource.action()
        return
      end
      local target = focus_code_window()
      local before = target and vim.api.nvim_win_is_valid(target)
        and vim.api.nvim_win_get_buf(target) or nil
      vim.cmd(resource.command)
      if target and vim.api.nvim_win_is_valid(target) then
        local after = vim.api.nvim_win_get_buf(target)
        if after ~= before then
          attach_sidebar_return(after)
        end
      end
      return
    end
    local path = state.file_at[line]
    if path then
      open_pattern(path)
      return
    end
    local sound, meta = M._sound_at_cursor(line)
    if sound then
      if type(meta) == 'table' and meta.kind == 'map' then
        show_sound_float(meta.name or sound, meta.url, meta.custom)
      else
        show_sound_preview(sound, meta)
      end
      return
    end
    local toggle = state.toggle_at[line]
    if toggle then
      toggle.action()
      M.refresh()
      return
    end
    local setting = state.setting_at[line]
    if setting then
      -- Overview rows carry metadata for hover only; browser-only REPL rows
      -- still explain their Neovim equivalent through change_repl_setting.
      if setting.read_only and not setting.repl then
        return
      end
      if setting.repl then
        change_repl_setting(setting)
      else
        change_setting(setting)
      end
      return
    end
  end, vim.tbl_extend('force', opts, { desc = 'Open Strudel reference or resource' }))
  vim.keymap.set('n', 'i', function()
    local line = current_line()
    local entry = line and entry_at_cursor(line) or nil
    if entry then
      insert_example(entry.name)
      return
    end
    local sound, meta = M._sound_at_cursor(line)
    if sound then
      insert_sound_example(sound, meta)
    end
  end, vim.tbl_extend('force', opts, { desc = 'Insert Strudel example or sound snippet into the code buffer' }))
  vim.keymap.set('n', 'p', function()
    M.preview()
  end, vim.tbl_extend('force', opts, { desc = 'Preview the Strudel file under the cursor' }))
  vim.keymap.set('n', 'P', function()
    M.preview()
  end, vim.tbl_extend('force', opts, { desc = 'Preview the Strudel file under the cursor' }))
  vim.keymap.set('n', '/', function()
    M.open_filter()
  end, vim.tbl_extend('force', opts, { desc = 'Live-filter Strudel reference' }))
  vim.keymap.set('n', '?', function()
    M.show_keys()
  end, vim.tbl_extend('force', opts, { desc = 'Show StrdlSidebar keybinds' }))
  vim.keymap.set('n', 's', open_row_split,
    vim.tbl_extend('force', opts, { desc = 'Open a pattern or resource in a vertical split' }))
  vim.keymap.set('n', 'S', open_row_split,
    vim.tbl_extend('force', opts, { desc = 'Open a pattern or resource in a vertical split' }))
  vim.keymap.set('n', 'n', function()
    M.create_pattern_entry(false)
  end, vim.tbl_extend('force', opts, { desc = 'Create a new pattern file in the current folder' }))
  vim.keymap.set('n', 'd', function()
    M.create_pattern_entry(true)
  end, vim.tbl_extend('force', opts, { desc = 'Create a new pattern folder in the current folder' }))
  vim.keymap.set('n', 'N', function()
    M.toggle_relative_numbers()
  end, vim.tbl_extend('force', opts, { desc = 'Toggle sidebar relative line numbers' }))
end

--- Report whether the sidebar content window is open and valid.
--
---@return boolean True when `state.winid` holds a live window.
function M.is_open()
  return state.winid ~= nil and vim.api.nvim_win_is_valid(state.winid)
end

--- Resize the open sidebar and reflow its content.
--
-- Clamps the width to the readable minimum (36) and at most 100, applies it to
-- the window and rebuilds so wrapped notes and method columns reflow.
---@param width number Requested width.
---@return boolean True when the sidebar was open and resized.
function M.resize(width)
  if not M.is_open() or type(width) ~= 'number' then
    return false
  end
  state.width = clamp_width(width)
  pcall(set_win_width, state.winid, state.width)
  -- Rebuild so width-sensitive rows (wrapped notes, method columns) reflow.
  apply_lines()
  return true
end

--- Adopt an externally changed sidebar window width.
--
-- Compares the window width to `state.width` and enforces the same clamp as
-- `M.resize`, so a native separator drag or external `:vertical resize` cannot
-- leave the window narrower than the readable minimum. Returns true whenever
-- the stored width or the window itself changed, so the caller can reflow.
---@return boolean True when the stored width or window width changed.
---@private
local function sync_width()
  if not M.is_open() then
    return false
  end
  local width = vim.api.nvim_win_get_width(state.winid)
  if type(width) ~= 'number' then
    return false
  end
  local clamped = clamp_width(width)
  if clamped ~= width then
    -- Native mouse drags bypass the buffer-local <LeftDrag> mapping and can
    -- set any width. Apply the clamp to the window, not just to state.
    pcall(set_win_width, state.winid, clamped)
  end
  if clamped ~= state.width then
    state.width = clamped
    return true
  end
  return clamped ~= width
end

-- open() deliberately leaves the cursor in the calling window. Commands that
-- should land in the sidebar call this explicitly.
--- Focus the sidebar and place the cursor at a useful starting row.
--
-- Prefers the first reference category folder, then the active tab, then row
-- one. `open()` deliberately leaves focus with the caller.
---@return boolean True when the sidebar was focused.
function M.focus()
  if not M.is_open() then
    return false
  end
  vim.api.nvim_set_current_win(state.winid)
  local folder_row = first_reference_folder()
  if folder_row then
    local icon = state.icon_at and state.icon_at[folder_row]
    local col = icon and icon.col + #icon.icon + 1 or 0
    vim.api.nvim_win_set_cursor(state.winid, { folder_row, col })
    return true
  end
  local tab = state.tab_spans and state.tab_spans[state.tab_index]
  if tab then
    vim.api.nvim_win_set_cursor(state.winid, { tab.row, tab.start - 1 })
  else
    vim.api.nvim_win_set_cursor(state.winid, { 1, 0 })
  end
  return true
end

--- Open the sidebar if enabled, or refresh it when already open.
--
-- Creates the scratch buffer with filetype `strdl-sidebar`, opens a
-- resizable right-hand split without taking focus, installs key mappings and
-- window autocmds for resize, scroll, tab enter and cursor-driven hover, and
-- optionally follows the code cursor to pin a reference word. `opts.word`
-- pins an initial word. No pattern is evaluated.
---@param opts table|nil Options: `word` string to pin.
---@return number|boolean Window id, or false when disabled.
function M.open(opts)
  if not ensure_enabled() then
    return false
  end
  opts = type(opts) == 'table' and opts or {}
  if type(opts.word) == 'string' then
    state.pinned = opts.word
  end
  if M.is_open() then
    M.refresh()
    return state.winid
  end

  state.bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, state.bufnr, NAMES.sidebar)
  vim.bo[state.bufnr].buftype = 'nofile'
  vim.bo[state.bufnr].bufhidden = 'wipe'
  vim.bo[state.bufnr].buflisted = false
  vim.bo[state.bufnr].filetype = NAMES.filetype
  apply_lines()

  -- A normal right-hand split is resizable with :vertical resize, <C-w>>/<C-w><,
  -- and mouse drags, while still opening without taking focus.
  state.origin_win = vim.api.nvim_get_current_win()
  vim.cmd('noautocmd botright vsplit')
  state.winid = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(state.winid, state.bufnr)
  set_win_width(state.winid, state.width)
  vim.api.nvim_set_current_win(state.origin_win)
  apply_number_options()
  -- The pinned overlay measures its height in buffer rows. Wrapping content
  -- rows (the number gutter makes them wider than the split) would spill the
  -- Current block below the overlay and show it twice.
  vim.wo[state.winid].wrap = false
  vim.wo[state.winid].winfixwidth = true
  vim.wo[state.winid].signcolumn = 'no'
  actions()
  -- Start on the first scrollable folder rather than on the pinned header.
  if state.section == 'reference' and type(state.reference_first_row) == 'number' then
    vim.api.nvim_win_set_cursor(state.winid, { state.reference_first_row, 0 })
  end
  sync_header()

  state.win_augroup = vim.api.nvim_create_augroup(NAMES.win_augroup, { clear = true })
  vim.api.nvim_create_autocmd('WinClosed', {
    group = state.win_augroup, pattern = tostring(state.winid),
    callback = function() M.close() end,
  })
  vim.api.nvim_create_autocmd('VimResized', {
    group = state.win_augroup, callback = function()
      if M.is_open() and vim.api.nvim_win_get_width(state.winid) > vim.o.columns - 1 then
        M.resize(vim.o.columns - 1)
      end
    end,
  })
  pcall(vim.api.nvim_create_autocmd, 'WinResized', {
    group = state.win_augroup, callback = function()
      if sync_width() then
        apply_lines()
      else
        sync_header()
      end
    end,
  })
  vim.api.nvim_create_autocmd('WinScrolled', {
    group = state.win_augroup, pattern = tostring(state.winid),
    -- Only repaint the pinned overlays. Moving the cursor or re-centering here
    -- feeds the next scroll event and traps the wheel in a small row span.
    callback = sync_header,
  })
  -- A float belongs to its tabpage; restore the overlay when returning to the
  -- tabpage that holds the sidebar.
  vim.api.nvim_create_autocmd('TabEnter', {
    group = state.win_augroup, callback = sync_header,
  })
  vim.api.nvim_create_autocmd('CursorMoved', {
    group = state.win_augroup, buffer = state.bufnr, callback = function()
      sync_header()
      state.hover_timer = stop_timer(state.hover_timer)
      if state.float_dismissed then
        return
      end
      if state.preview_path then
        local line = current_line()
        local path = line and state.file_at[line] or nil
        if path and path ~= state.preview_path then
          open_file_preview(path)
        elseif not path then
          close_preview()
        end
      end
      state.hover_timer = vim.defer_fn(function()
        state.hover_timer = nil
        if not state.preview_path then
          hover_reference_only()
        end
      end, 90)
    end,
  })
  vim.api.nvim_create_autocmd('WinLeave', {
    group = state.win_augroup, buffer = state.bufnr, callback = function()
      close_hover()
      close_sound_float()
      close_preview()
    end,
  })
  if state.follow_cursor then
    vim.api.nvim_create_autocmd('CursorMoved', {
      group = state.win_augroup,
      callback = function()
        if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
          return
        end
        if vim.bo.filetype ~= 'strudel' then
          return
        end
        state.debounce = stop_timer(state.debounce)
        state.debounce = vim.defer_fn(function()
          state.debounce = nil
          local bufnr = vim.api.nvim_get_current_buf()
          local row, col = unpack(vim.api.nvim_win_get_cursor(0))
          local word = reference.word_at(bufnr, row - 1, col)
          local line = vim.api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1] or ''
          -- Plugin-specific calls such as `_pianoroll()` have no offline
          -- reference entry, but they are still methods the performer hovers
          -- over. Pin any identifier used as a call, known or not.
          local is_call = word ~= nil
            and line:find('%f[%w_]' .. vim.pesc(word) .. '%s*%(', 1) ~= nil
          if word and (reference.lookup(word) or is_call) then
            M.pin(word)
          end
        end, 250)
      end,
    })
  end
  return state.winid
end

--- Close the sidebar and tear down all of its UI state.
--
-- Closes the filter, hover, sound, preview, header and footer windows, stops
-- debounce timers, deletes window augroups and the scratch buffer, then
-- restores the originating window.
---@return boolean Always true.
function M.close()
  M.close_filter(false)
  close_hover()
  close_sound_float()
  close_preview()
  state.float_dismissed = false
  state.git_status = nil
  close_header()
  close_footer()
  state.debounce = stop_timer(state.debounce)
  if state.win_augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.win_augroup)
    state.win_augroup = nil
  end
  local closing_win = state.winid
  if closing_win and vim.api.nvim_win_is_valid(closing_win) then
    pcall(vim.api.nvim_win_close, closing_win, true)
  end
  if state.bufnr and vim.api.nvim_buf_is_valid(state.bufnr) then
    vim.api.nvim_buf_delete(state.bufnr, { force = true })
  end
  state.winid, state.bufnr = nil, nil
  if state.origin_win and vim.api.nvim_win_is_valid(state.origin_win)
    and state.origin_win ~= closing_win then
    vim.api.nvim_set_current_win(state.origin_win)
  end
  state.origin_win = nil
  return true
end

--- Toggle the sidebar open or closed.
--
-- With an optional word pins that reference when opening.
---@param word string|nil Word to pin when opening.
---@return boolean True when the sidebar is open after the call.
function M.toggle(word)
  if M.is_open() then
    M.close()
    return false
  end
  M.open({ word = word })
  return M.is_open()
end

--- Toggle relative line numbers in the sidebar.
--
-- Flips the session-only `reference.sidebar.relative_numbers` setting and
-- applies the window options immediately. Nothing is written to a config file;
-- setup() or project config still controls the default on reload.
---@return boolean True when relative numbers are enabled after the call, or
--   false when the edit was rejected or config is not initialized.
function M.toggle_relative_numbers()
  local enabled = config_value('reference.sidebar.relative_numbers') ~= true
  local ok, err = config.set('reference.sidebar.relative_numbers', enabled)
  if not ok then
    vim.notify('strdl.nvim: cannot set reference.sidebar.relative_numbers: '
      .. (type(err) == 'table' and table.concat(err, '; ') or tostring(err)),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  apply_number_options()
  M.refresh()
  return enabled
end

--- Configure and enable or disable the sidebar.
--
-- Shuts down any existing state, applies width, section, follow-cursor,
-- auto-open and icon options, and when enabled registers `VimLeavePre` cleanup,
-- `StrdlStatusChanged` refresh/close, `FileType` auto-open, and trusted-pattern
-- `BufWritePost` refresh autocmds. A stop state closes the sidebar; other states
-- refresh the settings panel and its live status rows.
---@param opts table|nil Options: `enable`, `auto_open`, `width`,
--   `default_section`, `follow_cursor`, `icons`.
---@return boolean The resulting enabled state.
function M.setup(opts)
  M.shutdown()
  opts = type(opts) == 'table' and opts or {}
  state.enabled = opts.enable == true
  state.auto_open = opts.auto_open ~= false
  state.width = type(opts.width) == 'number'
    and clamp_width(opts.width) or 54
  -- Follow-cursor is on by default; only an explicit false disables it.
  state.follow_cursor = opts.follow_cursor ~= false
  state.icons = opts.icons ~= false
  state.section = SECTION_SET[opts.default_section] and opts.default_section or DEFAULT_SECTION
  state.tab_index = section_index(state.section)
  state.pinned = nil
  state.filter = ''
  state.filter_previous = ''
  if state.enabled then
    state.augroup = vim.api.nvim_create_augroup(NAMES.augroup, { clear = true })
    vim.api.nvim_create_autocmd('VimLeavePre', {
      group = state.augroup, callback = function() M.shutdown() end,
    })
    vim.api.nvim_create_autocmd('User', {
      group = state.augroup, pattern = 'StrdlStatusChanged',
      callback = function(args)
        if STOP_STATES[(args.data or {}).state] then
          M.close()
        else
          -- Runtime state, consent and evaluation flags live in the Settings
          -- live status rows; keep them current as the engine changes state.
          M.refresh()
        end
      end,
    })
    -- Open the sidebar when a normal Strudel buffer receives its filetype,
    -- without taking focus. Deferred to keep FileType handlers re-entrant-safe.
    local filetype = (config.get() or config.defaults()).filetype or 'strudel'
    local filetype_pattern = filetype == 'strudel' and 'strudel,strdl' or filetype
    local auto_open_pending = false
    vim.api.nvim_create_autocmd('FileType', {
      group = state.augroup,
      pattern = filetype_pattern,
      callback = function(args)
        if not state.auto_open or auto_open_pending or M.is_open()
          or vim.bo[args.buf].buftype ~= '' then
          return
        end
        auto_open_pending = true
        vim.schedule(function()
          auto_open_pending = false
          if state.auto_open and not M.is_open()
            and vim.api.nvim_buf_is_valid(args.buf)
            and vim.api.nvim_get_current_buf() == args.buf then
            M.open()
          end
        end)
      end,
      desc = 'strdl.nvim open sidebar for Strudel buffers',
    })
    -- Local git and diagnostic markers are derived from current file state;
    -- re-read them after a save so the patterns tree stays current.
    vim.api.nvim_create_autocmd('BufWritePost', {
      group = state.augroup,
      callback = function(args)
        if not M.is_open() or state.section ~= 'patterns' then
          return
        end
        local path = vim.api.nvim_buf_get_name(args.buf)
        if type(path) ~= 'string'
          or not (path:match('%.strudel$') or path:match('%.strdl$')) then
          return
        end
        if workspace.is_trusted(path) then
          state.git_status = nil
          M.refresh()
        end
      end,
    })
  end
  return state.enabled
end

--- Report the sidebar's current configuration and UI state.
--
-- Read-only snapshot of enable, open, section, tab, preview, dismissal, pin,
-- filter, follow-cursor, icons, relative numbers, width, zen/expanded flags and
-- method columns.
---@return table<string,any> Sidebar status fields.
function M.status()
  return {
    enable = state.enabled,
    open = M.is_open(),
    section = state.section,
    tab_index = state.tab_index,
    preview_open = state.preview_win ~= nil,
    float_dismissed = state.float_dismissed,
    pinned = state.pinned,
    filter = state.filter,
    follow_cursor = state.follow_cursor,
    icons = state.icons,
    relative_numbers = config_value('reference.sidebar.relative_numbers') == true,
    width = state.width,
    repl_expanded = state.repl_expanded,
    repl_hide_actions = state.repl_hide_actions,
    repl_zen = state.repl_zen,
    method_columns = method_column_count() > 1,
    method_column_count = method_column_count(),
  }
end

--- Close the sidebar and reset all module state.
--
-- Removes setup autocmds, clears UI state, custom maps, folds, filter and
-- session settings, and disables the module. Used on `VimLeavePre` and reload.
---@note Takes no parameters and returns nothing.
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  M.close()
  M.close_word()
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  state.enabled = false
  state.section = DEFAULT_SECTION
  state.tab_index = section_index(DEFAULT_SECTION)
  state.pinned = nil
  state.filter = ''
  state.filter_previous = ''
  state.lines = {}
  state.entry_at = {}
  state.method_cells = {}
  state.resource_at = {}
  state.file_at = {}
  state.sound_at = {}
  state.sound_meta_at = {}
  state.sound_win = nil
  state.custom_maps = {}
  state.toggle_at = {}
  state.node_at = {}
  state.icon_at = {}
  state.marker_at = {}
  state.key_at = {}
  state.repl_expanded = false
  state.repl_hide_actions = false
  state.repl_zen = false
  state.expanded = {}
  state.origin_win = nil
  state.tab_spans = {}
  state.tab_rows = {}
  state.tab_line = nil
  state.filter_win = nil
  state.filter_buf = nil
  state.filter_augroup = nil
  state.filter_previous = ''
  state.filter_closing = false
  state.filter_edited = false
end

return M
