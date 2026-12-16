--- Picker front end for the offline Strudel method reference.
--
-- Presents the generated, vendored documentation through Telescope when
-- available and through a built-in fuzzy float picker otherwise. Preview and
-- detail views are plain documentation; the insert action only places example
-- text at the cursor and never evaluates it. Reference data is offline.
---@module 'strdl.reference_picker'

local M = {}

local reference = require('strdl.reference')
local sidebar = require('strdl.sidebar')
local notify = require('strdl.notify')

local PICKER_NS = vim.api.nvim_create_namespace('strdl_reference_picker')

--- Define the selection highlight for the built-in fallback picker.
--
-- A dedicated, reverse-video group makes the selected result visible after the
-- query is committed, when the cursor stays on the prompt row. Uses
-- `default = true` so a user theme can override it. Safe to call repeatedly.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_selection_highlight()
  if vim.fn.hlexists('StrdlPickerSelected') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlPickerSelected', {
      bold = true, reverse = true, fg = '#7ec8e3', default = true,
    })
  end
end

M.ACTIONS = {
  { action = 'show', key = '<CR>', label = 'Show reference detail' },
  { action = 'insert_example', key = '<C-i>', label = 'Insert the first example at the cursor' },
}

local ACTION_SET = { show = true, insert_example = true }

--- Normalize a typed picker query to a method name.
--
-- Strips a method-call suffix and a leading dot so `gain()`, `.gain()` and
-- `gain` all match the same offline entry. The sidebar filter applies the same
-- rule; both pickers must agree on what a typed query means.
---@param value any Raw query text.
---@return string Lowercase method name, or an empty string.
---@private
local function normalize_query(value)
  if type(value) ~= 'string' then
    return ''
  end
  local text = value:gsub('%s*%(.*$', ''):gsub('^%.', ''):gsub('%s+$', '')
  return text:lower()
end

--- Normalize a reference pick action name.
--
-- Defaults to `'show'`; accepts only the actions declared in `M.ACTIONS`.
-- Unknown values produce an `invalid_action` error table instead of raising.
---@param action string|nil Action name, or nil for `'show'`.
---@return string|nil Canonical action name, or nil when invalid.
---@return table|nil Error with `code` and `message` on invalid input.
function M.normalize_action(action)
  local name = action or 'show'
  if ACTION_SET[name] then
    return name, nil
  end
  return nil, { code = 'invalid_action', message = 'Unknown reference action: ' .. tostring(action) }
end

--- Format a reference action for display in a picker.
--
-- Accepts either an action table carrying an `action` field or a bare name,
-- and renders its key and label. Unknown actions yield an empty string.
---@param action string|table|nil Action name or action row.
---@return string Picker label such as `'<CR>  Show reference detail'`.
function M.format_action(action)
  local value = type(action) == 'table' and action.action or action
  local name = M.normalize_action(value)
  for _, candidate in ipairs(M.ACTIONS) do
    if candidate.action == name then
      return candidate.key .. '  ' .. candidate.label
    end
  end
  return ''
end

--- Build picker rows from the offline reference dataset.
--
-- Filters entries by a literal, case-insensitive substring across name,
-- synonyms and description. Each row carries a stable id, display fields,
-- examples and a synthetic `reference/...` path.
---@param opts table|nil Options: `filter` string.
---@return table[] Picker items, one per matching reference entry.
---@see strdl.reference.entries
function M.available(opts)
  opts = type(opts) == 'table' and opts or {}
  local filter = normalize_query(opts.filter)
  local out = {}
  for _, entry in ipairs(reference.entries() or {}) do
    local name = tostring(entry.name or '')
    local aliases = type(entry.synonyms) == 'table' and table.concat(entry.synonyms, ' ') or ''
    local haystack = (name .. ' ' .. aliases .. ' ' .. tostring(entry.description or '')):lower()
    if filter == '' or haystack:find(filter, 1, true) then
      out[#out + 1] = {
        id = 'reference:' .. name,
        name = name,
        longname = tostring(entry.longname or name),
        description = tostring(entry.description or ''),
        category = tostring(entry.category or 'Pattern'),
        examples = entry.examples or {},
        params = entry.params or {},
        path = 'reference/' .. name,
      }
    end
  end
  return out
end

--- Format a reference picker row as a single line.
--
-- Pads the name to a fixed width followed by the category. A nil entry
-- renders as an empty string.
---@param entry table|nil Picker row from `available` or `fuzzy_entries`.
---@return string Formatted picker line.
function M.format_item(entry)
  if not entry then
    return ''
  end
  return string.format('%-24s %s', entry.name, entry.category)
end

-- The Telescope preview is plain reference documentation, not Strudel code.
--- Produce preview lines for a reference picker row.
--
-- Uses the full offline reference detail, replacing its first line with the
-- entry's long name. Falls back to the name, a blank line and the description
-- when no detail exists. The preview is documentation, not Strudel code.
---@param entry table|nil Picker row to preview.
---@return string[]|nil Preview lines, or nil for a nil entry.
---@see strdl.reference.detail
function M.preview_lines(entry)
  if not entry then
    return nil
  end
  local lines = reference.detail(entry.name)
  if not lines then
    return { tostring(entry.name), '', entry.description }
  end
  local copy = vim.deepcopy(lines)
  copy[1] = tostring(entry.longname or entry.name)
  return copy
end

--- Insert an entry's first example into a buffer.
--
-- Splits the example on newlines and inserts it at the target buffer's cursor,
-- moving the cursor to the end of the inserted text. An entry without a
-- documented example uses the sidebar's generated chain call, so `<C-i>` never
-- silently does nothing. Entries with neither an example nor a name emit an
-- INFO notice and fail; invalid buffers fail silently. This only edits text:
-- nothing is evaluated and no audio is started.
---@param entry table|nil Picker row carrying an `examples` list.
---@param bufnr bufnr|nil Target buffer; defaults to the current buffer.
---@return boolean True when text was inserted.
---@note Snippet pick actions never evaluate automatically.
---@private
local function insert_example(entry, bufnr)
  local example = entry and type(entry.examples) == 'table' and entry.examples[1] or nil
  if type(example) ~= 'string' or example == '' then
    example = sidebar.fallback_chain(entry or {})
  end
  if type(example) ~= 'string' or example == '' then
    notify.safe('strdl.nvim: no example is available for ' .. tostring(entry and entry.name),
      vim.log.levels.INFO, { title = 'strdl.nvim' })
    return false
  end
  local target = type(bufnr) == 'number' and bufnr or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(target) then
    return false
  end
  local win = vim.fn.win_findbuf(target)[1]
  local cursor = win and vim.api.nvim_win_get_cursor(win) or nil
  local row = cursor and math.max(0, cursor[1] - 1) or vim.api.nvim_buf_line_count(target)
  local lines = vim.split(example, '\n')
  vim.api.nvim_buf_set_lines(target, row, row, false, lines)
  if win then
    local target_row = math.min(row + #lines - 1, vim.api.nvim_buf_line_count(target) - 1)
    pcall(vim.api.nvim_win_set_cursor, win, { target_row + 1, #lines[#lines] })
  end
  return true
end

--- Apply a reference pick action to the selected entry.
--
-- `'insert_example'` places example text in the target buffer; any other
-- canonical action opens the entry in the sidebar detail view. Invalid actions
-- emit a WARN notice and return false. No action evaluates Strudel code.
---@param entry table|nil Selected picker row.
---@param opts table|nil Options: `action` string, `bufnr` target buffer.
---@return boolean True when the action was applied.
---@note Snippet pick actions never evaluate automatically.
function M.load(entry, opts)
  opts = type(opts) == 'table' and opts or {}
  local action, err = M.normalize_action(opts.action or 'show')
  if not action then
    notify.safe(err and err.message or 'Unknown reference action', vim.log.levels.WARN,
      { title = 'strdl.nvim' })
    return false
  end
  if action == 'insert_example' then
    return insert_example(entry, opts.bufnr)
  end
  return sidebar.show_word(entry and entry.name)
end

-- Built-in fallback: an incremental fuzzy float picker. Telescope stays the
-- preferred UI when installed, but the fallback must also let the user type a
-- query instead of choosing a numbered result.
--- Test a reference entry against a fallback picker query.
--
-- Shares the sidebar's filter contract: a subsequence match against names,
-- synonyms and tags. An empty query matches every entry.
---@param entry table Reference or picker row to test.
---@param query string|nil Case-insensitive query.
---@return boolean True when the entry matches.
function M.matches_query(entry, query)
  local needle = normalize_query(query)
  if needle == '' then
    return true
  end
  -- Same contract as the sidebar filter: names, synonyms and tags.
  return reference.matches(entry, needle)
end

--- Build fallback picker rows for a typed fuzzy query.
--
-- Maps matching offline reference entries to the same row shape used by
-- `available`, so both pickers can share formatting and load actions.
---@param query string|nil Case-insensitive fuzzy query.
---@return table[] Matching picker rows, in dataset order.
function M.fuzzy_entries(query)
  local out = {}
  for _, entry in ipairs(reference.entries() or {}) do
    if M.matches_query(entry, query) then
      out[#out + 1] = {
        id = 'reference:' .. tostring(entry.name),
        name = tostring(entry.name or ''),
        longname = tostring(entry.longname or entry.name),
        description = tostring(entry.description or ''),
        category = tostring(entry.category or 'Pattern'),
        examples = entry.examples or {},
        params = entry.params or {},
        path = 'reference/' .. tostring(entry.name),
      }
    end
  end
  return out
end

--- Tear down the fallback picker's floats, buffers and augroup.
--
-- All closes and deletions are protected with `pcall` and guarded by validity
-- checks so repeated or partial teardown is safe. Mutates no plugin state
-- beyond the supplied Neovim handles.
---@param windows number[]|nil Window ids to close.
---@param buffers bufnr[]|nil Buffer numbers to delete.
---@param group any|nil Augroup id to remove.
---@private
---@return nil Nothing; the function acts through side effects.
local function close_floats(windows, buffers, group)
  if group then
    pcall(vim.api.nvim_del_augroup_by_id, group)
  end
  for _, win in ipairs(windows or {}) do
    if vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
  end
  for _, buf in ipairs(buffers or {}) do
    if vim.api.nvim_buf_is_valid(buf) then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
  end
end

--- Open the built-in incremental fuzzy reference picker.
--
-- Creates a focusable query float and a non-focusable preview beside it,
-- installs buffer-local insert-mode mappings and a TextChanged autocmd, and
-- enters insert mode. The preview shows offline reference documentation.
-- Selecting an entry applies `M.load`; `<Esc>` closes everything. With no
-- matches an INFO notice is emitted and nothing is opened.
---@param opts table|nil Options: `filter` initial query, `bufnr` source buffer,
--   `action` pick action (defaults to `'show'`).
---@return boolean True when the picker opened.
---@note Pick actions never evaluate Strudel code.
---@see strdl.reference_picker.pick
function M.fuzzy_pick(opts)
  opts = type(opts) == 'table' and opts or {}
  local query = type(opts.filter) == 'string' and opts.filter or ''
  local entries = M.fuzzy_entries(query)
  if #entries == 0 then
    notify.safe('strdl.nvim: no reference entries found', vim.log.levels.INFO,
      { title = 'strdl.nvim' })
    return false
  end
  local source_bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  local selected = 1
  local width = math.max(30, math.min(70, math.floor((vim.o.columns - 6) / 2)))
  local height = math.max(8, math.min(20, vim.o.lines - 6))
  local row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1)
  local col = math.max(0, math.floor((vim.o.columns - width * 2 - 2) / 2))

  local picker_buf = vim.api.nvim_create_buf(false, true)
  local preview_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(picker_buf, 'strdl://reference/picker')
  vim.api.nvim_buf_set_name(preview_buf, 'strdl://reference/picker-preview')
  local picker_win = vim.api.nvim_open_win(picker_buf, true, {
    relative = 'editor', row = row, col = col, width = width, height = height,
    border = 'rounded', style = 'minimal', focusable = true,
  })
  local preview_win = vim.api.nvim_open_win(preview_buf, false, {
    relative = 'editor', row = row, col = col + width + 2,
    width = width, height = height,
    border = 'rounded', style = 'minimal', focusable = false,
  })
  -- Line 1 is the user's prompt and is written once. Redraws only rewrite the
  -- result rows below it, so typing never fights a programmatic rewrite of the
  -- line being edited.
  vim.api.nvim_buf_set_lines(picker_buf, 0, -1, false, { '> ' .. query })
  vim.wo[picker_win].wrap = false
  vim.wo[preview_win].wrap = true
  vim.wo[preview_win].linebreak = true
  local windows = { picker_win, preview_win }
  local buffers = { picker_buf, preview_buf }
  local state_group
  -- Changed tick recorded after our own writes, so the autocmd can ignore the
  -- TextChanged events they trigger instead of re-rendering in a loop.
  local render_tick = nil

  --- Dismiss the fallback picker and leave insert mode.
  --
  -- Protected teardown of the two floats, their buffers and the augroup.
  ---@note Takes no parameters and returns nothing.
  ---@private
  local function close()
    if vim.fn.mode():find('i') then
      vim.cmd('stopinsert')
    end
    close_floats(windows, buffers, state_group)
  end

  --- Redraw the result and preview floats for the current selection.
  --
  -- Rewrites the result rows below the prompt, marks the selected row,
  -- reapplies preview labels and highlights, and places the cursor at the end
  -- of the editable query line. The prompt row itself is never rewritten.
  ---@note Takes no parameters and returns nothing.
  ---@private
  local function render()
    local lines = {}
    for _, entry in ipairs(entries) do
      lines[#lines + 1] = M.format_item(entry)
    end
    -- Row 0 is the user's prompt; replace only the result rows below it.
    vim.api.nvim_buf_set_lines(picker_buf, 1, -1, false, lines)
    render_tick = vim.api.nvim_buf_get_changedtick(picker_buf)
    vim.api.nvim_buf_clear_namespace(picker_buf, PICKER_NS, 0, -1)
    ensure_selection_highlight()
    if selected > 0 and lines[selected] then
      vim.api.nvim_buf_set_extmark(picker_buf, PICKER_NS, selected, 0, {
        end_col = #lines[selected], hl_group = 'StrdlPickerSelected', priority = 100,
      })
    end
    local preview_lines = M.preview_lines(entries[selected]) or { 'No reference detail.' }
    vim.bo[preview_buf].modifiable = true
    vim.api.nvim_buf_set_lines(preview_buf, 0, -1, false, preview_lines)
    vim.bo[preview_buf].modifiable = false
    -- The preview is plain reference docs, so give its labels the same key
    -- highlight as the sidebar's float docs. Clear marks first because the
    -- preview buffer is reused as the selection changes.
    vim.api.nvim_buf_clear_namespace(preview_buf, -1, 0, -1)
    local skip = {}
    for index, line in ipairs(preview_lines) do
      if line == 'Examples' or line == 'examples:' then
        skip[#skip + 1] = { index + 1, #preview_lines }
        break
      end
    end
    sidebar.highlight_key_values(preview_buf, preview_lines, skip)
    sidebar.highlight_examples(preview_buf, preview_lines)
    if vim.api.nvim_win_is_valid(picker_win) then
      -- Keep the caret at the end of the prompt without rewriting its text.
      vim.api.nvim_win_set_cursor(picker_win, { 1, math.max(0, #('> ' .. query) - 1) })
    end
  end

  local opts_map = { buffer = picker_buf, silent = true, nowait = true }
  --- Close the picker and apply an action to the selected entry.
  --
  -- Always closes the floats first; an absent selection is a no-op returning
  -- false. Otherwise delegates to `M.load` with the source buffer.
  ---@param action string|nil Action to apply, defaults to the configured one.
  ---@return boolean True when the action succeeded.
  ---@private
  local function finish(action)
    local entry = entries[selected]
    close()
    if not entry then
      return false
    end
    local result = M.load(entry, { action = action, bufnr = source_bufnr })
    return result ~= false
  end
  --- Finish typing the query without closing the picker.
  --
  -- Leaves insert mode so the result list can be scrolled and an action applied
  -- from normal mode. Typing can still be resumed by editing the prompt line.
  ---@note Takes no parameters and returns nothing.
  ---@private
  local function commit_query()
    if vim.fn.mode():find('i') then
      vim.cmd('stopinsert')
    end
  end
  vim.keymap.set('i', '<CR>', commit_query,
    vim.tbl_extend('force', opts_map, { desc = 'Finish filtering the reference list' }))
  --- Move the selection by a wrapped offset and redraw.
  --
  -- With no entries this is a no-op; otherwise selection wraps around the
  -- result list before `render` is called.
  ---@param delta number Number of entries to move, positive or negative.
  ---@private
  local function move(delta)
    if #entries == 0 then
      return
    end
    selected = ((selected - 1 + delta) % #entries) + 1
    render()
  end
  -- Result navigation works in both modes; actions are normal-mode mappings so
  -- `<C-i>` is no longer swallowed as literal input in the filter prompt.
  for _, key in ipairs({ '<Down>', '<C-j>', 'j' }) do
    vim.keymap.set('i', key, function() move(1) end,
      vim.tbl_extend('force', opts_map, { desc = 'Next reference result' }))
    vim.keymap.set('n', key, function() move(1) end,
      vim.tbl_extend('force', opts_map, { desc = 'Next reference result' }))
  end
  for _, key in ipairs({ '<Up>', '<C-k>', 'k' }) do
    vim.keymap.set('i', key, function() move(-1) end,
      vim.tbl_extend('force', opts_map, { desc = 'Previous reference result' }))
    vim.keymap.set('n', key, function() move(-1) end,
      vim.tbl_extend('force', opts_map, { desc = 'Previous reference result' }))
  end
  vim.keymap.set('n', '<CR>', function() finish(opts.action or 'show') end,
    vim.tbl_extend('force', opts_map, { desc = 'Show the selected reference entry' }))
  vim.keymap.set('n', '<C-i>', function() finish('insert_example') end,
    vim.tbl_extend('force', opts_map, { desc = 'Insert the selected example' }))
  -- The insert action must not depend on having committed the filter first:
  -- <C-i> works while the query prompt still has focus as well.
  vim.keymap.set('i', '<C-i>', function() finish('insert_example') end,
    vim.tbl_extend('force', opts_map, { desc = 'Insert the selected example' }))
  vim.keymap.set('i', '<Esc>', function()
    close()
    return false
  end, vim.tbl_extend('force', opts_map, { nowait = false, desc = 'Close the reference picker' }))
  vim.keymap.set('n', 'q', close,
    vim.tbl_extend('force', opts_map, { desc = 'Close the reference picker' }))
  vim.keymap.set('n', '<Esc>', close,
    vim.tbl_extend('force', opts_map, { desc = 'Close the reference picker' }))

  state_group = vim.api.nvim_create_augroup('strdl_reference_picker', { clear = true })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = state_group, buffer = picker_buf,
    callback = function()
      -- Rendering writes this buffer, which fires TextChanged/TextChangedI in
      -- turn. Ignore those self-inflicted events; otherwise each rewrite
      -- schedules another render and the typed query is lost.
      if vim.api.nvim_buf_get_changedtick(picker_buf) == render_tick then
        return
      end
      -- The first keystroke can land before the prompt prefix. Accept both
      -- `> query` and an unspaced prefix, and trim padding from either end.
      local line = vim.api.nvim_buf_get_lines(picker_buf, 0, 1, false)[1] or ''
      query = (line:gsub('^>', ''):gsub('^%s+', ''):gsub('%s+$', ''))
      entries = M.fuzzy_entries(query)
      selected = #entries > 0 and 1 or 0
      render()
    end,
  })
  vim.cmd('startinsert')
  render()
  return true
end

--- Open the reference picker, preferring Telescope.
--
-- Delegates to the Telescope integration when it is available, otherwise to
-- the built-in fuzzy float picker. Options pass through unchanged; results
-- follow the chosen picker's contract.
---@param opts table|nil Options: `filter`, `bufnr`, `action`.
---@return any The chosen picker's result.
---@see strdl.reference_picker.fuzzy_pick
function M.pick(opts)
  opts = type(opts) == 'table' and opts or {}
  local telescope = require('strdl.telescope')
  if telescope.available() then
    return telescope.reference_pick(opts)
  end
  return M.fuzzy_pick(opts)
end

return M
