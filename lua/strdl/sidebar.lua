local M = {}

local open_float
local close_sound_float
local show_sound_float
local show_synth_float
local show_help_reference
local sidebar_left_placement
local sidebar_available_width

local reference = require('strdl.reference')
local dashboard = require('strdl.dashboard')
local eval_module = require('strdl.eval')
local workspace = require('strdl.workspace')
local samples = require('strdl.samples')
local config = require('strdl.config')
local audio_devices = require('strdl.audio_devices')
local status_module = require('strdl.status')
local logs = require('strdl.logs')
local perf = require('strdl.perf')
local events = require('strdl.events')
local ui = require('strdl.ui')

local NAME = 'strdl://sidebar'
local FILTER_NAME = 'strdl://sidebar/filter'
-- The footer is drawn in a pinned overlay, so it does not depend on the
-- user's statusline settings and does not follow the content when it scrolls.
local FOOTER_TEXT = ' Press ? for help'
local FILETYPE = 'strdl-sidebar'
local FILTER_AUGROUP = 'strdl_sidebar_filter'
local AUGROUP = 'strdl_sidebar'
local WIN_AUGROUP = 'strdl_sidebar_window'
local STOP_STATES = { stopped = true, disconnected = true, absent = true, error = true }
local SECTIONS = { 'patterns', 'sounds', 'reference', 'console', 'settings' }
local SECTION_SET = {}
for _, section in ipairs(SECTIONS) do
  SECTION_SET[section] = true
end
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
  sounds = 'Local samples, offline synths, and display-only network maps: hover or K shows details for maps and synths, Enter opens a map float or a snippet, i inserts the snippet at the code cursor. The bottom row adds a session-only custom map.',
  reference = 'Current word, categorized method catalogue, and resource links. Enter opens detail, i copies an example, / live-filters by name, synonym or tag.',
  console = 'Runtime status, live set, bounded recent logs, advisory counters, and event schemas. R refreshes this section.',
  settings = 'Read-only configuration values and existing safe toggles. No config write or persistence occurs here.',
}
local KEY_HELP = {
  { '1-5', 'open Patterns, Sounds, Reference, Console, or Settings' },
  { '<Tab>', 'next section' },
  { '<S-Tab>', 'previous section' },
  { '<', 'previous section' },
  { '>', 'next section' },
  { '<Left>/<Right>', 'move between tabs on the top row or between reference method columns' },
  { '<Down>/j', 'jump to the next useful row, skipping blanks and titles' },
  { '<Up>/k', 'jump to the previous useful row' },
  { 'G', 'jump to the last useful row above the footer' },
  { '<CR>', 'confirm the selected tab or open the current row' },
  { 'K', 'show details for the current row' },
  { '?', 'show this key list' },
  { '/', 'live-filter the catalogue by name, synonym or tag' },
  { 'i', 'insert an example or sound snippet at the code cursor' },
  { 'p/P', 'preview the file under the cursor (arrows keep moving)' },
  { 'o', 'toggle a pattern folder or reference category' },
  { 'h', 'collapse a pattern folder or reference category' },
  { 'l', 'expand a pattern folder or reference category' },
  { 'S', 'open a pattern in a vertical split' },
  { 'R', 'refresh the current section' },
  { '+', 'widen the sidebar' },
  { '-', 'narrow the sidebar' },
  { '<LeftDrag>', 'resize by dragging the left edge' },
  { 'q', 'dismiss an open float, then close the sidebar' },
  { '<Esc>', 'close the sidebar' },
  { '<LeftMouse>', 'click a section tab or toggle a folder/category' },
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
-- ADR-0031. Displayed here only; the plugin never fetches them itself.
local SAMPLE_MAPS = {
  { name = 'tidal-drum-machines', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/tidal-drum-machines.json' },
  { name = 'Dirt-Samples', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/Dirt-Samples.json' },
  { name = 'piano', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/piano.json' },
  { name = 'vcsl', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/vcsl.json' },
  { name = 'mridangam', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/mridangam.json' },
  { name = 'uzu-drumkit', url = 'https://raw.githubusercontent.com/tidalcycles/uzu-drumkit/main/strudel.json' },
  { name = 'tidal-drum-machines-alias', url = 'https://raw.githubusercontent.com/todepond/samples/main/tidal-drum-machines-alias.json' },
}
local MAX_RECENT_EVALS = 3
local MAX_SOUNDS = 32
local MAX_CUSTOM_MAPS = 16
local MAX_LOG_LINES = 6
local MAX_TREE_LINES = 80
local MAX_PREVIEW_LINES = 60
-- Reference methods use as many columns as stay readable in the sidebar, up
-- to four; a narrow sidebar falls back to a single column with full names.
local METHOD_LEFT_COL = 4
local MIN_METHOD_COL_WIDTH = 22
local METHOD_COL_GAP = 2
local MAX_METHOD_COLS = 4
local GLYPHS = {
  dir_open = '▾', dir_closed = '▸', folder = '󰉋', file = '🌀', separator = '─',
}
local ASCII_GLYPHS = {
  dir_open = '-', dir_closed = '+', folder = '[+]', file = '*', separator = '-',
}
local HOVER_NS = vim.api.nvim_create_namespace('strdl_sidebar_hover')
local CODE_NS = vim.api.nvim_create_namespace('strdl_sidebar_code')
local FIELD_NS = vim.api.nvim_create_namespace('strdl_sidebar_fields')
local ICON_NS = vim.api.nvim_create_namespace('strdl_sidebar_icons')
local GIT_HL = { M = 'StrdlGitModified', A = 'StrdlGitAdded', ['?'] = 'StrdlGitUntracked' }
local function ensure_git_highlight()
  for name, color in pairs({
    StrdlGitModified = '#e5c07b', StrdlGitAdded = '#98c379', StrdlGitUntracked = '#61afef',
  }) do
    if vim.fn.hlexists(name) == 0 then
      vim.api.nvim_set_hl(0, name, { fg = color, bold = true, default = true })
    end
  end
end

local function glyph(name)
  local set = vim.o.encoding == 'utf-8' and GLYPHS or ASCII_GLYPHS
  return set[name] or name
end

local function ensure_hover_highlight()
  if vim.fn.hlexists('StrdlHoverTitle') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlHoverTitle', {
      bold = true,
      fg = '#7ec8e3',
      default = true,
    })
  end
end

local function ensure_ui_highlight()
  if vim.fn.hlexists('StrdlSidebarHeader') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlSidebarHeader', {
      bold = true,
      fg = '#7ec8e3',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlSidebarTab') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlSidebarTab', {
      bold = true,
      underline = true,
      fg = '#7ec8e3',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlSidebarFolder') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlSidebarFolder', {
      fg = '#98c379',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlSidebarFilter') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlSidebarFilter', {
      fg = '#e5c07b',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlSidebarFold') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlSidebarFold', {
      bold = true,
      underline = true,
      fg = '#e5c07b',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlSidebarReset') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlSidebarReset', {
      bold = true,
      fg = '#e06c75',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlFloatHeader') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlFloatHeader', {
      bold = true,
      fg = '#98c379',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlFloatArgKey') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlFloatArgKey', {
      bold = true,
      fg = '#d19a66',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlFloatArgType') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlFloatArgType', {
      italic = true,
      fg = '#c678dd',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlFloatTag') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlFloatTag', {
      italic = true,
      fg = '#56b6c2',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlConsoleKey') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlConsoleKey', {
      bold = true,
      fg = '#d19a66',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlConsoleSubKey') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlConsoleSubKey', {
      fg = '#56b6c2',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlSidebarFooter') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlSidebarFooter', {
      fg = '#e5c07b',
      default = true,
    })
  end
end

-- Titles and sub-headings share the same treatment in every float, whether it
-- is a hover preview (markdown) or a detail/help/example buffer (plain text).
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
      vim.api.nvim_buf_set_extmark(bufnr, HOVER_NS, index - 1, 0, {
        end_col = #line, hl_group = group,
      })
    end
  end
end

-- Examples are Strudel code even when they sit inside a prose float. Parse
-- just those lines in a scratch buffer with the pinned parser, then replay the
-- query captures as extmarks on the displayed lines. Without a parser the text
-- stays plain, exactly like a normal .strudel buffer.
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

local function apply_example_highlights(bufnr, lines, first, last)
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
              pcall(vim.api.nvim_buf_set_extmark, bufnr, CODE_NS, srow + first - 1, scol, {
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
  vim.api.nvim_buf_delete(scratch, { force = true })
end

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
        vim.api.nvim_buf_set_extmark(bufnr, FIELD_NS, row - 1, key_start, {
          end_col = key_start + #key, hl_group = 'StrdlFloatArgKey',
        })
        vim.api.nvim_buf_set_extmark(bufnr, FIELD_NS, row - 1, type_start - 1, {
          end_col = type_start - 1 + #type_text, hl_group = 'StrdlFloatArgType',
        })
      end
    end
  end
end

-- Put the entry's tags on the title line, right-aligned to the float's inner
-- width. If they cannot fit, the original two lines are kept.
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
  vim.api.nvim_buf_set_extmark(bufnr, FIELD_NS, 0, start - 1, {
    end_col = #line, hl_group = 'StrdlFloatTag', priority = 300,
  })
end

local function apply_return_highlights(bufnr, lines)
  ensure_ui_highlight()
  for index, line in ipairs(lines) do
    local value = line:match('^Returns (.+)$')
    if value then
      vim.api.nvim_buf_set_extmark(bufnr, FIELD_NS, index - 1, 0, {
        end_col = #line - #value - 1, hl_group = 'StrdlFloatArgKey',
      })
      vim.api.nvim_buf_set_extmark(bufnr, FIELD_NS, index - 1, #line - #value, {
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
        vim.api.nvim_buf_set_extmark(bufnr, FIELD_NS, index - 1, start, {
          end_col = start + #key, hl_group = 'StrdlConsoleKey',
        })
      end
    end
  end
end

-- Shared with the reference picker preview so the same documentation reads
-- the same way in every float.
M.highlight_key_values = apply_key_value_highlights

local function show_image_help()
  open_float({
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
end

local function show_visual_help()
  open_float({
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
end

local RESOURCES = {
  { label = 'Tutorial', command = 'StrdlTutorial' },
  { label = 'Dashboard', command = 'Strdl' },
  { label = 'Snippets', command = 'StrdlSnippets' },
  { label = 'Samples', command = 'StrdlSamples' },
  { label = 'Inline visuals', action = show_visual_help },
  { label = 'Info and health', command = 'StrdlInfo' },
  { label = 'Image backend setup', action = show_image_help },
  { label = 'Help reference', action = function() show_help_reference() end },
}

local state = {
  enabled = false,
  width = 52,
  follow_cursor = false,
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
  sound_win = nil,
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
  tab_line = nil,
  tab_index = 1,
  hover_win = nil,
  hover_timer = nil,
  preview_win = nil,
  preview_buf = nil,
  preview_path = nil,
  word_win = nil,
  word_augroup = nil,
  debounce = nil,
  filter_win = nil,
  filter_buf = nil,
  filter_augroup = nil,
  filter_previous = '',
  filter_closing = false,
  filter_edited = false,
}

-- Resource guides open left of the sidebar so the sidebar stays visible while
-- they are focused. The width is capped at the code area beside the sidebar.
local function sidebar_screen_col()
  local screen = vim.fn.win_screenpos(state.winid)
  return type(screen) == 'table' and type(screen[2]) == 'number'
    and screen[2] or vim.o.columns
end

sidebar_available_width = function()
  return math.max(20, sidebar_screen_col() - 2)
end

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

local function close_preview()
  if type(state.preview_win) == 'number' and vim.api.nvim_win_is_valid(state.preview_win) then
    pcall(vim.api.nvim_win_close, state.preview_win, true)
  end
  state.preview_win = nil
  state.preview_buf = nil
  state.preview_path = nil
end

-- Optional nvim-web-devicons integration: never installed or required by the
-- plugin. Any lookup failure keeps the built-in glyph so rendering stays local.
local function devicon(name, extension, default, fallback)
  if state.icons == false then
    return fallback, nil
  end
  local ok, devicons = pcall(require, 'nvim-web-devicons')
  if not ok or type(devicons) ~= 'table' or type(devicons.get_icon) ~= 'function' then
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

local function file_icon(name, extension)
  -- Strict lookup: devicons has no strudel entry, so its generic default file
  -- icon would otherwise hide the built-in swirl. A real user override wins.
  return devicon(name, extension, false, glyph('file'))
end

-- devicons has no standard folder entry, so a user override is looked up
-- strictly; otherwise the built-in folder glyph is used.
local function folder_icon()
  return devicon('folder', nil, false, glyph('folder'))
end

local function ensure_enabled()
  if not state.enabled then
    vim.notify('strdl.nvim: enable reference.sidebar.enable to use the sidebar',
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  return true
end

-- vim.defer_fn can return a uv timer handle rather than a numeric timer id.
local function stop_timer(handle)
  if type(handle) == 'number' then
    pcall(vim.fn.timer_stop, handle)
  elseif type(handle) == 'userdata' and type(handle.stop) == 'function' then
    pcall(handle.stop, handle)
    if type(handle.close) == 'function' then
      pcall(handle.close, handle)
    end
  end
  return nil
end

local function first_line(value, width)
  local text = tostring(value or ''):gsub('\n', ' ')
  return #text > width and (text:sub(1, width - 1) .. '…') or text
end

local function method_col_display_col(index)
  return METHOD_LEFT_COL + (index - 1) * (MIN_METHOD_COL_WIDTH + METHOD_COL_GAP)
end

local function method_column_count()
  local count = 1
  while count < MAX_METHOD_COLS
    and method_col_display_col(count + 1) + MIN_METHOD_COL_WIDTH <= state.width do
    count = count + 1
  end
  return count
end

local function display_width(text)
  return vim.fn.strdisplaywidth(tostring(text))
end

-- Truncate by displayed cells: an ellipsis is one cell but three bytes, and
-- devicons can be double-width, so byte slicing would misalign the columns.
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

local function pad_to_display(text, col)
  local width = display_width(text)
  return width >= col and text or (text .. string.rep(' ', col - width))
end

local function add_tab_row(lines)
  local text = ''
  local spans = {}
  for _, section in ipairs(SECTIONS) do
    if #spans > 0 then
      text = text .. '|'
    end
    local name = section:sub(1, 1):upper() .. section:sub(2)
    local label = section == state.section and ('[' .. name .. ']') or (' ' .. name .. ' ')
    local start_col = #text + 1
    text = text .. label
    spans[#spans + 1] = { start = start_col, stop = #text, section = section }
  end
  local width = math.max(state.width, display_width(text))
  local pad = math.floor((width - display_width(text)) / 2)
  lines[#lines + 1] = string.rep(' ', pad) .. text
  for _, span in ipairs(spans) do
    span.start = span.start + pad
    span.stop = span.stop + pad
  end
  state.tab_spans = spans
  state.tab_line = #lines
  lines[#lines + 1] = string.rep(glyph('separator'), width)
end

local function footer_width()
  return math.max(state.width, #FOOTER_TEXT)
end

local function footer_text()
  return string.rep(' ', footer_width() - #FOOTER_TEXT) .. FOOTER_TEXT
end

-- A small overlay pins the buffer's own first two lines above the scrolling
-- content: the tab row with its selected-tab extmark and the ─ separator.
-- Because it is the same buffer, the header never changes appearance when
-- scrolling. Mouse events pass through to the real split: focusing this two-line
-- window would let it scroll away from the tab row while the sidebar froze.
local function close_header()
  if type(state.header_win) == 'number' and vim.api.nvim_win_is_valid(state.header_win) then
    pcall(vim.api.nvim_win_close, state.header_win, true)
  end
  state.header_win = nil
end

local function header_float_config()
  local screen = vim.fn.win_screenpos(state.winid)
  if type(screen) ~= 'table' or type(screen[1]) ~= 'number'
    or type(screen[2]) ~= 'number' or screen[1] < 1 or screen[2] < 1 then
    return nil
  end
  return {
    relative = 'editor', row = screen[1] - 1, col = screen[2] - 1,
    width = vim.api.nvim_win_get_width(state.winid), height = 2,
    zindex = 10, style = 'minimal', focusable = false, mouse = false,
  }
end

-- The footer is pinned to the bottom of the sidebar window with a small
-- non-focusable float, so it stays visible while the catalogue scrolls. Its
-- own scratch buffer keeps cursor and mouse handling in the sidebar buffer.
local function close_footer()
  if type(state.footer_win) == 'number' and vim.api.nvim_win_is_valid(state.footer_win) then
    pcall(vim.api.nvim_win_close, state.footer_win, true)
  end
  if type(state.footer_buf) == 'number' and vim.api.nvim_buf_is_valid(state.footer_buf) then
    vim.api.nvim_buf_delete(state.footer_buf, { force = true })
  end
  state.footer_win, state.footer_buf = nil, nil
end

local function footer_float_config()
  local screen = vim.fn.win_screenpos(state.winid)
  if type(screen) ~= 'table' or type(screen[1]) ~= 'number'
    or type(screen[2]) ~= 'number' or screen[1] < 1 or screen[2] < 1 then
    return nil
  end
  local height = vim.api.nvim_win_get_height(state.winid)
  return {
    relative = 'editor',
    row = math.max(0, screen[1] - 1 + math.max(0, height - 2)),
    col = screen[2] - 1,
    width = vim.api.nvim_win_get_width(state.winid), height = 2,
    zindex = 10, style = 'minimal', focusable = false,
  }
end

local function footer_lines()
  return {
    string.rep(glyph('separator'), footer_width()),
    footer_text(),
  }
end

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
  local lines = footer_lines()
  local existing = vim.api.nvim_buf_get_lines(state.footer_buf, 0, -1, false)
  if existing[1] ~= lines[1] or existing[2] ~= lines[2] then
    vim.api.nvim_buf_set_lines(state.footer_buf, 0, -1, false, lines)
    ensure_ui_highlight()
    vim.api.nvim_buf_set_extmark(state.footer_buf, ICON_NS, 1,
      footer_width() - #FOOTER_TEXT, {
        end_col = footer_width(), hl_group = 'StrdlSidebarFooter',
      })
  end
end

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

local function render_reference(lines, add, section, entry_at, resource_at, node_at, icon_at, method_cells, key_at)
  section('Reference')
  if state.filter ~= '' then
    local text = '  filter: ' .. state.filter
    add(text)
    key_at[#lines] = { col = 2, len = #text - 2, hl = 'StrdlSidebarFilter' }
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
  for _, category in ipairs(reference.categories()) do
    local name = category.name
    local id = 'reference/' .. name
    -- Categories start expanded; make that explicit so a single 'o' collapses
    -- them instead of first writing the same default state back.
    if state.expanded[id] == nil then
      state.expanded[id] = true
    end
    local expanded = state.expanded[id] ~= false
    local fold = glyph(expanded and 'dir_open' or 'dir_closed')
    local folder = folder_icon()
    local prefix = '  ' .. fold .. ' '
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

  section('Resources')
  for _, resource in ipairs(RESOURCES) do
    add('  ' .. resource.label .. '  ' .. (resource.command and (':' .. resource.command) or '(guide)'))
    key_at[#lines] = { col = 2, len = #resource.label }
    resource_at[#lines] = resource
  end
end

-- One local subprocess per refresh; any git failure yields no markers.
local function git_status_map(root)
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
  return result
end

-- Diagnostics exist only for buffers that are open; unopened files have none.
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

local function count_visible(nodes)
  local total = 0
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
  local function render_nodes(list, depth)
    for _, node in ipairs(list) do
      if visible >= MAX_TREE_LINES then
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

local function render_sounds(lines, add, section, sound_at, sound_meta_at, key_at, resource_at)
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
    if shown >= MAX_SOUNDS then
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

  section('Network Sample Maps')
  for _, map in ipairs(SAMPLE_MAPS) do
    add('    ' .. map.name .. '  ' .. first_line(map.url, 36))
    sound_at[#lines] = map.name
    sound_meta_at[#lines] = { kind = 'map', name = map.name, url = map.url }
    key_at[#lines] = { col = 4, len = #map.name }
  end
  add('  registered by the hidden page (ADR-0031); not fetched by the sidebar')

  section('Custom Sample Maps (Session-Only)')
  local custom = state.custom_maps or {}
  for index, map in ipairs(custom) do
    if index > MAX_CUSTOM_MAPS then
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
end

local function render_console(lines, add, section, key_at)
  local function add_key(name, value)
    add('  ' .. name .. ': ' .. tostring(value))
    key_at[#lines] = { col = 2, len = #name }
  end
  section('Console')
  local ok_status, live = pcall(status_module.build, {})
  if ok_status then
    add_key('state', live.state)
    add_key('provider', live.provider)
    add_key('consent', live.consent)
    add_key('session', live.session)
    add_key('evaluating', live.evaluating)
    add_key('pending', live.pending_eval)
    add_key('logs', live.log_count)
  else
    add('  status unavailable')
  end

  section('Live Set')
  local function add_live_key(name, value)
    add('  ' .. name .. (value ~= nil and (': ' .. tostring(value)) or ':'))
    key_at[#lines] = { col = 2, len = #name }
  end
  local ok_live, live = pcall(function()
    return dashboard.state() or {}
  end)
  if ok_live then
    add_live_key('state', live.state)
    add_live_key('provider', live.provider)
    add_live_key('consent', live.consent)
    add_live_key('session', live.session)
    add_live_key('attached', tostring(live.attached == true))
    add_live_key('evaluating', tostring(live.evaluating == true))
    add_live_key('auto-eval', tostring(eval_module.auto_eval_enabled()))
    local visual_ok, visual = pcall(function()
      return require('strdl.visual').status()
    end)
    add_live_key('visuals', visual_ok and tostring(visual.enable == true) or 'unavailable')
    local api_ok, api = pcall(require, 'strdl.api')
    add_live_key('muted', api_ok and tostring(api.muted()) or 'unavailable')
  else
    add('  unavailable')
  end
  add_live_key('recent evaluations')
  local recent = eval_module.history({ limit = MAX_RECENT_EVALS }) or {}
  if #recent == 0 then
    add('    none')
  end
  for _, entry in ipairs(recent) do
    add('    ' .. tostring(entry.scope or 'buffer') .. ' buf=' .. tostring(entry.bufnr or '?')
      .. ' ' .. (entry.success and 'ok' or 'error'))
  end

  section('Recent Logs')
  local ok_logs, entries = pcall(logs.entries, { limit = MAX_LOG_LINES })
  if ok_logs and type(entries) == 'table' then
    if #entries == 0 then
      add('  none')
    end
    for _, entry in ipairs(entries) do
      local level = tostring(entry.level or 'info')
      add('  ' .. level .. ' ' .. first_line(entry.message, 36))
      key_at[#lines] = { col = 2, len = #level }
    end
  else
    add('  unavailable')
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
  local names = {}
  for name in pairs(events.schemas() or {}) do
    names[#names + 1] = name
  end
  table.sort(names)
  for _, name in ipairs(names) do
    add('  ' .. name)
    key_at[#lines] = { col = 2, len = #name }
  end
  add('  R refreshes this section')
end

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

-- Short, local explanations used by the settings hover float. They mirror the
-- user manual and doc/strdl.txt; nothing here reads a file or fetches docs.
local SETTING_DETAIL = {
  ['reference.sidebar.enable'] = 'Master switch for the native tabbed sidebar. Enabled by default; set false in setup() to hide it.',
  ['reference.sidebar.width'] = 'Sidebar width in columns (20-100). Use +/- or drag the left edge; the session-only edit applies immediately.',
  ['reference.sidebar.default_section'] = 'Section shown when the sidebar opens: patterns, sounds, reference, console or settings. Enter opens a float picker of those five sections.',
  ['reference.sidebar.follow_cursor'] = 'When enabled, moving the code cursor updates the Current reference row after a short debounce.',
  ['reference.sidebar.icons'] = 'Use nvim-web-devicons for pattern file icons when available; false keeps the built-in text icons.',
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
  ['runtime.history.max_entries'] = 'Bounded number of retained evaluation history entries shown in the console Live set.',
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

-- Web REPL settings mirrored in the sidebar. A `path` is a live, validated,
-- session-only edit through config.set; every other row is display-only and
-- says which Neovim facility replaces the browser setting. Audio knobs reach
-- the hidden engine only on the next hello/connect (ADR-0029 packet contract).
local REPL_GROUPS = { 'Audio', 'Editor', 'Behaviour' }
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

  { group = 'Editor', label = 'Enable bracket matching', value = 'Neovim', read_only = true, advanced = true,
    detail = 'Handled by Neovim (matchparen or your matching plugin), not by a browser editor.' },
  { group = 'Editor', label = 'Auto close brackets', value = 'Neovim', read_only = true, advanced = true,
    detail = 'Handled by Neovim autoindent/auto-pairs configuration, not by a browser editor.' },
  { group = 'Editor', label = 'Display line numbers', value = 'Neovim "number"', read_only = true, advanced = true,
    detail = 'Set the Neovim "number" option for Strudel buffers. The sidebar itself stays numberless.' },
  { group = 'Editor', label = 'Highlight active line', value = 'Neovim "cursorline"', read_only = true, advanced = true,
    detail = 'Set the Neovim "cursorline" option. strdl does not alter it.' },
  { group = 'Editor', label = 'Highlight events in code', path = 'visual.source_highlight.enable', kind = 'boolean', advanced = true,
    detail = 'Toggles the current-note source highlight on Strudel code lines. This is strdl\'s equivalent of event highlighting; it does not edit the buffer.' },
  { group = 'Editor', label = 'Enable auto-completion', path = 'lsp.completion.autotrigger', kind = 'boolean', advanced = true,
    detail = 'Toggles built-in LSP completion auto-triggering for Strudel buffers.' },
  { group = 'Editor', label = 'Enable tooltips on Ctrl and hover', value = 'Neovim LSP', read_only = true, advanced = true,
    detail = 'Use K for hover and <leader>si for signature help; mappings are gated on server capabilities. The CodeMirror tooltip switch does not apply here.' },
  { group = 'Editor', label = 'Enable line wrapping', value = 'Neovim "wrap"', read_only = true, advanced = true,
    detail = 'Set the Neovim "wrap" option for Strudel buffers. strdl floats wrap independently.' },
  { group = 'Editor', label = 'Enable Tab indentation', value = 'Neovim "expandtab"', read_only = true, advanced = true,
    detail = 'Set Neovim "expandtab", "tabstop" and "shiftwidth". strdl does not change indentation options.' },
  { group = 'Editor', label = 'Enable Multi-Cursor (Cmd/Ctrl+Click)', value = 'not available', read_only = true, advanced = true,
    detail = 'CodeMirror multi-cursor is a browser-editor feature. Neovim has no native equivalent exposed by this plugin.' },

  { group = 'Behaviour', label = 'Enable flashing on evaluation', path = 'ui.eval_marks', kind = 'boolean', advanced = true,
    detail = 'Toggles the short-lived eval mark on the evaluated source lines. It is visual feedback only; audio consent is unaffected.' },
  { group = 'Behaviour', label = 'Sync across Browser Tabs / Windows', value = 'per session', read_only = true, advanced = true,
    detail = 'No browser tab state is read or written. strdl.sync clock groups share a clock across explicit Neovim sessions through a separate API.' },
  { group = 'Behaviour', label = 'Hide action buttons', ui_field = 'repl_hide_actions', kind = 'ui', advanced = true,
    detail = 'Hides this section\'s Actions subsection. It is a sidebar-only display choice and is never persisted.' },
  { group = 'Behaviour', label = 'Disable CSS Animations', value = 'not applicable', read_only = true, advanced = true,
    detail = 'There is no browser CSS in Neovim. Inline frame pacing is controlled separately by visual.image.fps.' },
  { group = 'Behaviour', label = 'Auto-start pattern on pattern change', path = 'runtime.eval.auto_eval_mode', kind = 'choice',
    choices = { 'refresh_only', 'autostart' }, advanced = true,
    detail = 'Enter accepts refresh_only or autostart. Auto-eval never starts a set: it can only refresh an already running one. Manual and save-triggered eval use runtime.eval.autostart with explicit consent.' },
  { group = 'Behaviour', label = 'Zen Mode', ui_field = 'repl_zen', kind = 'ui', advanced = true,
    detail = 'Shows only the Web REPL settings and the More Settings control, hiding the config overview, plugin-only settings and actions.' },
}

local REPL_ADVANCED_COUNT = 0
for _, setting in ipairs(REPL_SETTINGS) do
  if setting.advanced then
    REPL_ADVANCED_COUNT = REPL_ADVANCED_COUNT + 1
  end
end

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

local function add_repl_setting(lines, add, setting_at, setting)
  local line = '  ' .. setting.label .. ': ' .. repl_value(setting)
  if setting.read_only then
    line = line .. ' (read-only)'
  end
  add(line, { setting.label })
  setting_at[#lines] = vim.tbl_extend('force', { repl = true }, setting)
end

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
          add_repl_setting(lines, add, setting_at, setting)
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
local function wrap_note(text, width)
  local indent = text:match('^(%s*)') or ''
  local room = math.max(1, width - #indent - 1)
  local out, current = {}, nil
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

local function render_settings(lines, add, section, toggle_at, setting_at, key_at)
  local function add_pair(indent, key, value, hl, path)
    add(indent .. key .. ': ' .. tostring(value))
    key_at[#lines] = { col = #indent, len = #key, hl = hl }
    if path then
      setting_at[#lines] = {
        label = path, path = path, read_only = true, detail = SETTING_DETAIL[path],
      }
    end
  end
  local function add_group(indent, key)
    add(indent .. key .. ':')
    -- Group labels are visual separators, not stops for <Down>/<Up>.
    key_at[#lines] = { col = #indent, len = #key, skip_nav = true }
  end
  -- Web REPL rows arrive as a full line plus their label; mark the label as a
  -- key so it keeps the same colour as the other settings keys.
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
  local function add_reset_row()
    add('')
    local label = 'Reset Settings'
    local col = math.max(0, state.width - #label)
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
    add_pair('    ', setting.label, config_value(setting.path))
    setting_at[#lines] = setting
  end
  for _, part in ipairs(wrap_note('  session-only; width and inline visuals apply immediately', state.width)) do
    add(part)
  end
  for _, part in ipairs(wrap_note('  persistent changes belong in setup() or .strdl/config.json', state.width)) do
    add(part)
  end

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
    toggle_at[#lines] = toggle
  end
  add_reset_row()
end

function M.build()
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
  local function add(value)
    lines[#lines + 1] = tostring(value)
  end
  local function section(title)
    add('')
    add('## ' .. title)
  end

  add_tab_row(lines)
  if state.section == 'patterns' then
    render_patterns(lines, add, section, file_at, node_at, icon_at, marker_at)
  elseif state.section == 'sounds' then
    render_sounds(lines, add, section, sound_at, sound_meta_at, key_at, resource_at)
  elseif state.section == 'console' then
    render_console(lines, add, section, key_at)
  elseif state.section == 'settings' then
    render_settings(lines, add, section, toggle_at, setting_at, key_at)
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
  return lines, entry_at, resource_at
end

local function apply_lines()
  if type(state.bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(state.bufnr) then
    return
  end
  local lines = M.build()
  state.lines = lines
  vim.api.nvim_buf_clear_namespace(state.bufnr, ICON_NS, 0, -1)
  vim.bo[state.bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(state.bufnr, 0, -1, true, lines)
  vim.bo[state.bufnr].modifiable = false
  ensure_ui_highlight()
  for index, line in ipairs(lines) do
    if line:match('^## ') then
      vim.api.nvim_buf_set_extmark(state.bufnr, ICON_NS, index - 1, 0, {
        end_col = #line, hl_group = 'StrdlSidebarHeader',
      })
    end
  end
  local tab = state.tab_spans and state.tab_spans[state.tab_index]
  if tab and type(state.tab_line) == 'number' then
    vim.api.nvim_buf_set_extmark(state.bufnr, ICON_NS, state.tab_line - 1,
      tab.start - 1, { end_col = tab.stop, hl_group = 'StrdlSidebarTab' })
  end
  for row, meta in pairs(state.icon_at or {}) do
    if meta then
      -- A multi-column method row carries one icon per column.
      local metas = meta.hl and { meta } or meta
      for _, cell in ipairs(metas) do
        if cell and cell.hl then
          vim.api.nvim_buf_set_extmark(state.bufnr, ICON_NS, row - 1, cell.col, {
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
        vim.api.nvim_buf_set_extmark(state.bufnr, ICON_NS, row - 1, meta.col, {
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
        vim.api.nvim_buf_set_extmark(state.bufnr, ICON_NS, row - 1, mark.col, {
          end_col = mark.col + mark.len, hl_group = mark.hl or 'StrdlConsoleKey',
        })
      end
    end
  end
  sync_header()
end

function M.refresh()
  apply_lines()
  return state.lines
end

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
  -- the previous section happened to be scrolled to.
  if M.is_open() then
    local tab = state.tab_spans and state.tab_spans[state.tab_index]
    local col = tab and tab.start - 1 or 0
    vim.api.nvim_win_set_cursor(state.winid,
      { type(state.tab_line) == 'number' and state.tab_line or 1, col })
  end
  return true
end

-- One-line input float for settings values and custom maps. The plugin owns
-- the window, so <Esc> and <C-c> always cancel regardless of the user's
-- vim.ui.input provider, and closing it never leaves a stale prompt behind.
local INPUT_NAME = 'strdl://sidebar/input'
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
  vim.wo[winid].signcolumn = 'no'
  local group = vim.api.nvim_create_augroup('strdl_sidebar_input', { clear = true })
  local closed = false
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
    on_confirm(value)
  end
  local function apply()
    finish(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or '')
  end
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
  vim.cmd('startinsert')
  return winid
end

-- Session-only custom sample maps. The sidebar asks for a URL, derives a
-- display name, and lists the result; it never fetches or registers the map
-- itself. Evaluating samples('<url>') in a code buffer remains the user's call.
function M.add_custom_map()
  if #(state.custom_maps or {}) >= MAX_CUSTOM_MAPS then
    vim.notify('strdl.nvim: at most ' .. MAX_CUSTOM_MAPS .. ' custom sample maps per session',
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  open_input_float({ title = 'Sample map URL (https:// or github:)' }, function(url_raw)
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
    local function known(name, candidate)
      for _, map in ipairs(SAMPLE_MAPS) do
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

function M.toggle_node(id)
  if type(id) ~= 'string' or id == '' then
    return false
  end
  state.expanded[id] = not state.expanded[id]
  M.refresh()
  return state.expanded[id]
end

function M.expand_node(id)
  if type(id) ~= 'string' or id == '' then
    return false
  end
  state.expanded[id] = true
  M.refresh()
  return true
end

function M.collapse_node(id)
  if type(id) ~= 'string' or id == '' then
    return false
  end
  -- false is explicit: pattern folders default to collapsed (nil), while
  -- reference categories default to expanded.
  state.expanded[id] = false
  M.refresh()
  return true
end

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
        atoms[#atoms + 1] = { text = line:sub(start, open), code = true }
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

local function wrap_float_line(line, width)
  if #line <= width then
    return { line }
  end
  local prefix = line:match('^(%s*)') or ''
  local room = math.max(8, width - #prefix)
  local out, current = {}, prefix
  local function push()
    if current ~= prefix then
      out[#out + 1] = current
      current = prefix
    end
  end
  for _, atom in ipairs(split_float_atoms(line)) do
    local word = atom.text
    -- Plain long words may still be split; a call stays whole even when it is
    -- wider than the float, leaving visual wrap to the window's wrap options.
    if #word > room and not atom.code then
      push()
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
  return #out > 0 and out or { line:sub(1, width) }
end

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

function M.show_keys()
  local winid = open_float(key_help_lines(), nil, 'strdl://sidebar/keys')
  if type(winid) ~= 'number' or not vim.api.nvim_win_is_valid(winid) then
    return false
  end
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local group = vim.api.nvim_create_augroup('strdl_sidebar_keys', { clear = true })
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

function M.detail(word)
  local lines = reference_detail_lines(word or state.pinned)
  if not lines then
    return false
  end
  open_float(lines, nil, 'strdl://reference/detail')
  return true
end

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
local function normalize_filter(value)
  local text = type(value) == 'string' and value or ''
  text = text:gsub('^%s+', ''):gsub('%s+$', '')
  text = text:gsub('^%.+', '')
  -- Strip the call form at any point while it is being typed: gain(, gain()
  -- and gain(0.2) all normalize to gain so the list never blanks mid-query.
  text = text:gsub('%s*%(.*$', '')
  return text
end

function M.filter(value)
  state.filter = normalize_filter(value)
  M.refresh()
  if M.is_open() then
    hover_reference_only()
  end
end

function M.is_filter_open()
  return state.filter_win ~= nil and vim.api.nvim_win_is_valid(state.filter_win)
end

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
-- Esc or <C-c> restores the filter that was active when the prompt opened.
function M.open_filter()
  if not ensure_enabled() or not M.is_open() then
    return false
  end
  if M.is_filter_open() then
    return state.filter_win
  end
  state.filter_previous = state.filter
  state.filter_edited = false
  local bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, bufnr, FILTER_NAME)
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
  })
  state.filter_buf, state.filter_win = bufnr, winid
  vim.wo[winid].number = false
  vim.wo[winid].relativenumber = false
  vim.wo[winid].signcolumn = 'no'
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
  state.filter_augroup = vim.api.nvim_create_augroup(FILTER_AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = state.filter_augroup, buffer = bufnr,
    callback = function()
      if state.filter_closing then
        return
      end
      state.filter_edited = true
      local line = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or ''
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
local function sidebar_win(winid)
  return winid == state.winid or winid == state.header_win or winid == state.footer_win
end

local function active_sidebar_win()
  local winid = vim.api.nvim_get_current_win()
  return M.is_open() and sidebar_win(winid) and winid or nil
end

local function current_line()
  local winid = active_sidebar_win()
  if not winid then
    return nil
  end
  return vim.api.nvim_win_get_cursor(winid)[1]
end

-- Resolve the method under the cursor. A multi-column reference row holds one
-- entry per column; every other row keeps the original line-to-entry mapping.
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
local function mouse_line(pos)
  if type(pos) ~= 'table' then
    return nil
  end
  local value = pos.line or pos.lnum
  return type(value) == 'number' and value or nil
end

local function mouse_column(pos)
  if type(pos) ~= 'table' then
    return nil
  end
  local value = pos.column or pos.col
  return type(value) == 'number' and value or nil
end

local function section_at(pos)
  if not M.is_open() or type(state.tab_line) ~= 'number' or type(pos) ~= 'table' then
    return nil
  end
  if type(pos.winid) ~= 'number' or not sidebar_win(pos.winid) then
    return nil
  end
  local line, column = mouse_line(pos), mouse_column(pos)
  if not line or not column or line ~= state.tab_line then
    return nil
  end
  for _, span in ipairs(state.tab_spans or {}) do
    if column >= span.start and column <= span.stop then
      return span.section
    end
  end
  return nil
end

local function clicked_tab()
  return section_at(mouse_position())
end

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

local function attach_sidebar_return(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == 'q' then
      return
    end
  end
  local function back_to_sidebar()
    if vim.api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].buftype == 'nofile' then
      vim.api.nvim_buf_delete(bufnr, { force = true })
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
show_help_reference = function()
  local found = vim.api.nvim_get_runtime_file('doc/strdl.txt', false)
  local path = type(found) == 'table' and found[1] or nil
  if type(path) ~= 'string' or path == '' then
    vim.notify('strdl.nvim: doc/strdl.txt is not on the runtime path',
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  pcall(vim.cmd, 'helptags ' .. vim.fn.fnameescape(vim.fn.fnamemodify(path, ':h')))
  local target = focus_code_window()
  local before = target and vim.api.nvim_win_is_valid(target)
    and vim.api.nvim_win_get_buf(target) or nil
  local ok = pcall(vim.cmd, 'help strdl.txt')
  if not ok then
    vim.cmd('edit ' .. vim.fn.fnameescape(path))
    vim.bo.buftype = 'help'
    vim.bo.filetype = 'help'
  end
  if target and vim.api.nvim_win_is_valid(target) then
    local after = vim.api.nvim_win_get_buf(target)
    if after ~= before then
      attach_sidebar_return(after)
    end
  end
  return true
end

local function open_pattern(path, command)
  if type(path) ~= 'string' or path == '' then
    return false
  end
  close_hover()
  if not focus_code_window() then
    return false
  end
  vim.cmd((command or 'edit') .. ' ' .. vim.fn.fnameescape(path))
  return true
end

local function open_reference_doc(word)
  local detail = reference.detail(word)
  if not detail then
    return false
  end
  close_hover()
  if not focus_code_window() then
    return false
  end
  local bufnr = ui.open_buffer('strdl://reference/detail', detail, nil)
  if type(bufnr) == 'number' then
    attach_sidebar_return(bufnr)
  end
  return true
end

-- Methods without a documented example still get a usable chain call: build
-- one from the declared argument types so `i` never silently does nothing.
local function fallback_chain(entry)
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

local function insert_example(word)
  local entry = reference.lookup(word)
  if not entry then
    return false
  end
  close_hover()
  if not focus_code_window() or not vim.bo.modifiable then
    return false
  end
  if type(entry.examples) == 'table' and #entry.examples > 0 then
    local lines = vim.split(tostring(entry.examples[1]), '\n')
    vim.api.nvim_put(lines, 'l', true, true)
    return true
  end
  local chain = fallback_chain(entry)
  if not chain then
    return false
  end
  append_chain(chain)
  return true
end

-- 'i' on a sound row inserts the snippet at the cursor of the code window the
-- sidebar was opened from, using the same put semantics as reference examples.
local function sound_example_lines(value, meta)
  local kind = type(meta) == 'table' and meta.kind or 'synth'
  if kind == 'map' then
    return { "samples('" .. tostring(meta.url) .. "')" }
  end
  if kind == 'local' then
    return { 's("' .. tostring(value) .. '")' }
  end
  local info = SYNTH_INFO[tostring(value)]
  return { info and info.example or ('s("' .. tostring(value) .. '")') }
end

local function insert_sound_example(value, meta)
  close_hover()
  if not focus_code_window() or not vim.bo.modifiable then
    return false
  end
  vim.api.nvim_put(sound_example_lines(value, meta), 'l', true, true)
  return true
end

local SOUND_SCRATCH_HINT = '-- Nothing was evaluated. q returns to the sidebar; <leader>se evaluates this buffer.'

local function sound_snippet(value, meta)
  local name = tostring(value)
  if type(meta) == 'table' and meta.kind == 'map' then
    return {
      '-- ' .. name .. ': network sample map (already registered by the hidden runtime; ADR-0031)',
      '-- The sidebar never fetches it. Add s("<name from map>") to play one.',
      "samples('" .. tostring(meta.url) .. "')",
      SOUND_SCRATCH_HINT,
    }
  end
  if type(meta) == 'table' and meta.kind == 'local' then
    return {
      '-- Local sample: ' .. tostring(meta.reference or name),
      '-- Register the file with Strudel before playing it by name.',
      's("' .. name .. '")',
      SOUND_SCRATCH_HINT,
    }
  end
  return {
    '-- Offline synth: ' .. name,
    '-- Grant audio with :StrdlEnableAudio if needed.',
    'note("<c4 e4 g4 e4>").s("' .. name .. '")',
    SOUND_SCRATCH_HINT,
  }
end

local function insert_sound(value, meta)
  close_hover()
  close_sound_float()
  if not focus_code_window() then
    return false
  end
  local bufnr = ui.open_buffer('strdl://sidebar/sound', sound_snippet(value, meta), 'strudel')
  if type(bufnr) == 'number' then
    attach_sidebar_return(bufnr)
  end
  return true
end

close_hover = function()
  state.hover_timer = stop_timer(state.hover_timer)
  if type(state.hover_win) == 'number' and vim.api.nvim_win_is_valid(state.hover_win) then
    pcall(vim.api.nvim_win_close, state.hover_win, true)
  end
  state.hover_win = nil
end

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
  local function push(value)
    formatted[#formatted + 1] = value
  end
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

local function hover_lines_for(line)
  if type(line) ~= 'number' then
    return nil
  end
  if line == state.tab_line then
    local _, column = unpack(vim.api.nvim_win_get_cursor(active_sidebar_win() or state.winid))
    for _, span in ipairs(state.tab_spans or {}) do
      if column + 1 >= span.start and column + 1 <= span.stop then
        return { '# ' .. span.section, '', SECTION_INFO[span.section] or '' }, span.section
      end
    end
    return nil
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
  local sound = state.sound_at[line]
  if sound then
    local meta = state.sound_meta_at[line]
    local kind = type(meta) == 'table' and meta.kind or 'synth'
    local description
    if kind == 'map' then
      local origin = meta.custom and 'Custom sample map (session-only)' or 'Network sample map registered by the hidden page (ADR-0031)'
      description = origin .. '. Hover, K or Enter opens a focusable float with a copyable samples() call; mouse-select or y copies it. The sidebar never fetches it.'
    elseif kind == 'local' then
      description = 'Local sample file (' .. tostring(meta.reference or sound) .. '). Enter inserts a snippet in the code window.'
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
  return {
    '# ' .. state.section,
    '',
    SECTION_INFO[state.section] or '',
  }, state.section
end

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
    col = math.max(0, sidebar_col - width - 1),
    width = width,
    height = height,
    border = 'rounded',
    focusable = false,
  }
end

local function open_preview(lines, placement)
  placement = vim.deepcopy(placement)
  local width = math.max(8, placement.width - 2)
  local header_lines, tags = merge_title_tags(lines, width)
  local wrapped = wrap_float_lines(header_lines, width)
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
  local winid = vim.api.nvim_open_win(bufnr, false, placement)
  vim.wo[winid].number = false
  vim.wo[winid].relativenumber = false
  vim.wo[winid].signcolumn = 'no'
  vim.wo[winid].wrap = true
  vim.wo[winid].linebreak = true
  return winid
end

local function open_hover_float(lines)
  return open_preview(lines, hover_placement(lines))
end

local function open_hover(lines)
  if not lines then
    close_hover()
    return false
  end
  close_hover()
  state.hover_win = open_hover_float(lines)
  return true
end

function M.hover()
  local line = current_line()
  local meta = line and state.sound_meta_at[line] or nil
  if type(meta) == 'table' and meta.kind == 'map' then
    return show_sound_float(meta.name or state.sound_at[line], meta.url, meta.custom)
  end
  local sound = line and state.sound_at[line] or nil
  local synth = sound and SYNTH_INFO[sound] or nil
  if synth then
    return show_synth_float(sound, synth)
  end
  local lines, _ = hover_lines_for(line)
  return open_hover(lines)
end

close_sound_float = function()
  if type(state.sound_win) == 'number' and vim.api.nvim_win_is_valid(state.sound_win) then
    pcall(vim.api.nvim_win_close, state.sound_win, true)
  end
  state.sound_win = nil
end

-- Sound rows open a float instead of stealing a code window. It appears beside
-- the sidebar like a hover, stays focusable so its text can be selected with
-- the mouse, and never fetches or evaluates anything itself.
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
  local function close()
    close_sound_float()
  end
  for _, key in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', key, close,
      { buffer = bufnr, silent = true, nowait = true, desc = 'Close ' .. kind .. ' float' })
  end
  vim.keymap.set('n', 'y', function()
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

-- p/P preview: a non-focusing float, so arrows keep moving the real sidebar
-- cursor and the preview follows it from one file row to the next.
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
    if #lines >= MAX_PREVIEW_LINES then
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

local function open_file_preview(path)
  close_preview()
  close_hover()
  local lines = file_preview_lines(path)
  local winid = open_preview(lines, hover_placement(lines))
  if not winid then
    return false
  end
  state.preview_win = winid
  state.preview_buf = vim.api.nvim_win_get_buf(winid)
  state.preview_path = path
  return true
end

function M.preview()
  local line = current_line()
  local path = line and state.file_at[line] or nil
  if not path then
    return false
  end
  if state.preview_path == path then
    close_preview()
    return false
  end
  return open_file_preview(path)
end

-- Cursor-driven hover covers reference rows, sound/map rows and every settings
-- row. K still shows the same row details through M.hover().
hover_reference_only = function()
  local line = current_line()
  local meta = line and state.sound_meta_at[line] or nil
  if type(meta) == 'table' and meta.kind == 'map' then
    return show_sound_float(meta.name or state.sound_at[line], meta.url, meta.custom)
  end
  local sound = line and state.sound_at[line] or nil
  local synth = sound and SYNTH_INFO[sound] or nil
  if synth then
    return show_synth_float(sound, synth)
  end
  close_sound_float()
  local setting = line and state.setting_at[line] or nil
  if setting then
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
function M.hover_cursor()
  return hover_reference_only()
end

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

function M.close_word()
  if state.word_augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.word_augroup)
    state.word_augroup = nil
  end
  if type(state.word_win) == 'number' and vim.api.nvim_win_is_valid(state.word_win) then
    pcall(vim.api.nvim_win_close, state.word_win, true)
  end
  state.word_win = nil
end

-- :StrdlReference <word> shows only a compact reference popup in the bottom
-- right. The full sidebar is not opened or focused.
function M.show_word(word)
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
  for _, key in ipairs({ 'q', '<Esc>', '<CR>' }) do
    vim.keymap.set('n', key, M.close_word,
      vim.tbl_extend('force', opts, { desc = 'Close Strudel reference popup' }))
  end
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
      pcall(config.set, path, value)
    end
  end
  local cfg = config.get() or defaults
  state.follow_cursor = cfg.reference.sidebar.follow_cursor
  state.icons = cfg.reference.sidebar.icons
  state.repl_expanded = false
  state.repl_hide_actions = false
  state.repl_zen = false
  M.resize(cfg.reference.sidebar.width)
  pcall(function() require('strdl.visual').set_enabled(cfg.visual.enable) end)
  pcall(function()
    require('strdl.visual.source_highlight').set_enabled(cfg.visual.source_highlight.enable)
  end)
  M.refresh()
end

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
local function useful_row(row)
  if type(row) ~= 'number' or row < 1 then
    return false
  end
  if type(state.tab_line) == 'number' and row == state.tab_line then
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

-- The footer covers the window's last two rows, so placing the cursor there
-- hides it. Centre a row that close to the end instead of leaving it under the
-- overlay.
local function reveal_row(row, col)
  if vim.api.nvim_get_current_win() ~= state.winid then
    vim.api.nvim_set_current_win(state.winid)
  end
  vim.api.nvim_win_set_cursor(state.winid, { row, col })
  if row > vim.api.nvim_buf_line_count(state.bufnr) - 2 then
    vim.cmd('normal! zz')
  end
end

-- <Down>/j and <Up>/k land on the next or previous useful row, skipping blank
-- lines and section titles in every sidebar section. The header is a stop, so
-- <Up> from the first item returns there. No target means no motion.
local function jump_useful_row(delta)
  if not M.is_open() then
    return false
  end
  local line = current_line()
  if not line or not vim.api.nvim_buf_is_valid(state.bufnr) then
    return false
  end
  local count = vim.api.nvim_buf_line_count(state.bufnr)
  local row = line + delta
  while row >= 1 and row <= count do
    if useful_row(row) then
      local col = vim.api.nvim_win_get_cursor(state.winid)[2]
      if row == state.tab_line then
        local tab = state.tab_spans and state.tab_spans[state.tab_index]
        col = tab and tab.start - 1 or 0
      elseif state.node_at and state.node_at[row] then
        local icon = state.icon_at and state.icon_at[row]
        col = icon and icon.col + #icon.icon + 1 or 0
      end
      reveal_row(row, col)
      return true
    end
    row = row + delta
  end
  return false
end

-- G stops on the last useful row rather than the buffer's final line, which
-- the pinned footer would cover.
local function jump_last_useful()
  if not M.is_open() or not vim.api.nvim_buf_is_valid(state.bufnr) then
    return false
  end
  local count = vim.api.nvim_buf_line_count(state.bufnr)
  for row = count, 1, -1 do
    if useful_row(row) then
      reveal_row(row, 0)
      return true
    end
  end
  return false
end

-- Move the highlighted tab on the top row without switching sections; <CR>
-- confirms the selection. Outside that row the arrows keep their usual motion.
local function select_tab(delta)
  if not M.is_open() or current_line() ~= state.tab_line
    or type(state.tab_line) ~= 'number' then
    return false
  end
  state.tab_index = ((state.tab_index - 1 + delta) % #SECTIONS) + 1
  M.refresh()
  local tab = state.tab_spans and state.tab_spans[state.tab_index]
  local winid = active_sidebar_win()
  if tab and winid then
    vim.api.nvim_win_set_cursor(winid, { state.tab_line, tab.start - 1 })
  end
  return true
end

-- One arrow press moves between the method columns of a reference row.
-- On a single-column row (or any other section) the arrows keep normal motion.
local function select_reference_column(delta)
  if state.section ~= 'reference' or not M.is_open()
    or vim.api.nvim_get_current_win() ~= state.winid then
    return false
  end
  local line = current_line()
  local cells = line and state.method_cells and state.method_cells[line]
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
local function sidebar_float_open()
  for _, win in ipairs({ state.hover_win, state.preview_win, state.sound_win }) do
    if type(win) == 'number' and vim.api.nvim_win_is_valid(win) then
      return true
    end
  end
  return false
end

-- Dismiss the visible float without closing the sidebar, and hold off the
-- cursor-driven hover until a vertical arrow deliberately brings it back.
local function dismiss_floats()
  close_hover()
  close_preview()
  close_sound_float()
  state.float_dismissed = true
end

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
    local node = state.node_at[line]
    if node and node.type == 'directory' then
      M.toggle_node(node.id)
    end
  end, vim.tbl_extend('force', opts, { desc = 'Click a Strudel sidebar tab or directory' }))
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
  local function arrow_tab(delta, motion)
    return function()
      if not select_tab(delta) and not select_reference_column(delta) then
        vim.cmd('normal! ' .. motion)
      end
    end
  end
  vim.keymap.set('n', '<Left>', arrow_tab(-1, 'h'),
    vim.tbl_extend('force', opts, { desc = 'Previous tab or reference method column' }))
  vim.keymap.set('n', '<Right>', arrow_tab(1, 'l'),
    vim.tbl_extend('force', opts, { desc = 'Next tab or reference method column' }))
  local function arrow_vertical(delta)
    return function()
      -- Moving with <Up>/<Down> (or j/k) is the deliberate signal to show a
      -- float dismissed with q again; other cursor motion keeps it hidden.
      state.float_dismissed = false
      jump_useful_row(delta)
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
  for index, section in ipairs(SECTIONS) do
    vim.keymap.set('n', tostring(index), function()
      M.set_section(section)
    end, vim.tbl_extend('force', opts, { desc = 'Open Strudel sidebar ' .. section }))
  end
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
  vim.keymap.set('n', 'h', function()
    local node = tree_node_at_cursor()
    if node then
      M.collapse_node(node.id)
    end
  end, vim.tbl_extend('force', opts, { desc = 'Collapse Strudel sidebar directory' }))
  vim.keymap.set('n', 'l', function()
    local node = tree_node_at_cursor()
    if node then
      M.expand_node(node.id)
    end
  end, vim.tbl_extend('force', opts, { desc = 'Expand Strudel sidebar directory' }))
  vim.keymap.set('n', 'R', function()
    M.refresh()
  end, vim.tbl_extend('force', opts, { desc = 'Refresh Strudel sidebar' }))
  vim.keymap.set('n', '+', function()
    M.resize(state.width + 2)
  end, vim.tbl_extend('force', opts, { desc = 'Widen Strudel sidebar' }))
  vim.keymap.set('n', '-', function()
    M.resize(state.width - 2)
  end, vim.tbl_extend('force', opts, { desc = 'Narrow Strudel sidebar' }))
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
    if line == state.tab_line then
      local _, column = unpack(vim.api.nvim_win_get_cursor(active_sidebar_win() or state.winid))
      for index, span in ipairs(state.tab_spans or {}) do
        if column + 1 >= span.start and column + 1 <= span.stop then
          state.tab_index = index
          M.set_section(span.section)
          return
        end
      end
      return
    end
    local node = state.node_at[line]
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
    local sound = state.sound_at[line]
    if sound then
      local meta = state.sound_meta_at[line]
      if type(meta) == 'table' and meta.kind == 'map' then
        show_sound_float(meta.name or sound, meta.url, meta.custom)
      else
        insert_sound(sound, meta)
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
    local sound = line and state.sound_at[line] or nil
    if sound then
      insert_sound_example(sound, state.sound_meta_at[line])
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
  vim.keymap.set('n', 'S', function()
    local line = current_line()
    local path = line and state.file_at[line] or nil
    if path then
      open_pattern(path, 'vsplit')
    end
  end, vim.tbl_extend('force', opts, { desc = 'Open pattern in a vertical split' }))
end

local function clamp_width(width)
  return math.max(20, math.min(100, math.floor(width)))
end

function M.is_open()
  return state.winid ~= nil and vim.api.nvim_win_is_valid(state.winid)
end

function M.resize(width)
  if not M.is_open() or type(width) ~= 'number' then
    return false
  end
  state.width = clamp_width(width)
  pcall(vim.api.nvim_win_set_width, state.winid, state.width)
  -- Rebuild so width-sensitive rows (wrapped notes, method columns) reflow.
  apply_lines()
  return true
end

local function sync_width()
  if not M.is_open() then
    return false
  end
  local width = vim.api.nvim_win_get_width(state.winid)
  if type(width) == 'number' then
    local clamped = clamp_width(width)
    if clamped ~= state.width then
      state.width = clamped
      return true
    end
  end
  return false
end

-- open() deliberately leaves the cursor in the calling window. Commands that
-- should land in the sidebar call this explicitly.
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
  if tab and type(state.tab_line) == 'number' then
    vim.api.nvim_win_set_cursor(state.winid, { state.tab_line, tab.start - 1 })
  else
    vim.api.nvim_win_set_cursor(state.winid, { 1, 0 })
  end
  return true
end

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
  pcall(vim.api.nvim_buf_set_name, state.bufnr, NAME)
  vim.bo[state.bufnr].buftype = 'nofile'
  vim.bo[state.bufnr].bufhidden = 'wipe'
  vim.bo[state.bufnr].buflisted = false
  vim.bo[state.bufnr].filetype = FILETYPE
  apply_lines()

  -- A normal right-hand split is resizable with :vertical resize, <C-w>>/<C-w><,
  -- and mouse drags, while still opening without taking focus.
  state.origin_win = vim.api.nvim_get_current_win()
  vim.cmd('noautocmd botright vsplit')
  state.winid = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(state.winid, state.bufnr)
  vim.api.nvim_win_set_width(state.winid, state.width)
  vim.api.nvim_set_current_win(state.origin_win)
  vim.wo[state.winid].number = false
  vim.wo[state.winid].winfixwidth = true
  vim.wo[state.winid].relativenumber = false
  vim.wo[state.winid].signcolumn = 'no'
  actions()
  sync_header()

  state.win_augroup = vim.api.nvim_create_augroup(WIN_AUGROUP, { clear = true })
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
          if word and reference.lookup(word) then
            M.pin(word)
          end
        end, 250)
      end,
    })
  end
  return state.winid
end

function M.close()
  M.close_filter(false)
  close_hover()
  close_sound_float()
  close_preview()
  state.float_dismissed = false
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

function M.toggle(word)
  if M.is_open() then
    M.close()
    return false
  end
  M.open({ word = word })
  return M.is_open()
end

function M.setup(opts)
  M.shutdown()
  opts = type(opts) == 'table' and opts or {}
  state.enabled = opts.enable == true
  state.width = type(opts.width) == 'number' and math.max(20, math.min(100, math.floor(opts.width))) or 52
  state.follow_cursor = opts.follow_cursor == true
  state.icons = opts.icons ~= false
  state.section = SECTION_SET[opts.default_section] and opts.default_section or DEFAULT_SECTION
  state.tab_index = section_index(state.section)
  state.pinned = nil
  state.filter = ''
  if state.enabled then
    state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
    vim.api.nvim_create_autocmd('VimLeavePre', {
      group = state.augroup, callback = function() M.shutdown() end,
    })
    vim.api.nvim_create_autocmd('User', {
      group = state.augroup, pattern = 'StrdlStatusChanged',
      callback = function(args)
        if STOP_STATES[(args.data or {}).state] then
          M.close()
        else
          -- Runtime state, consent and evaluation flags all live in the panel;
          -- keep it current as the engine moves through its states.
          M.refresh()
        end
      end,
    })
  end
  return state.enabled
end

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
    width = state.width,
    repl_expanded = state.repl_expanded,
    repl_hide_actions = state.repl_hide_actions,
    repl_zen = state.repl_zen,
    method_columns = method_column_count() > 1,
    method_column_count = method_column_count(),
  }
end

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
  state.tab_line = nil
  state.filter_win = nil
  state.filter_buf = nil
  state.filter_augroup = nil
  state.filter_previous = ''
  state.filter_closing = false
  state.filter_edited = false
end

return M
