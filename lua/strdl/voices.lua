--- Voice handle catalogue picker and in-place `s("...")` edit helpers.
--
-- Owns the pure `sound_at_cursor` / `apply_voice` range resolver and opens
-- the built-in rounded fuzzy float picker from `strdl.scaffold_picker` for
-- `:StrdlVoices` (ADR-0103). Browsing never fetches maps, evaluates code or
-- grants audio consent; edits happen in one undo step.
---@module 'strdl.voices'

local M = {}

local notify = require('strdl.notify')
local sound_voices = require('strdl.sound_voices')

M.ACTIONS = {
  { key = '1', action = 'insert', label = 'insert s("<voice>")' },
  { key = '2', action = 'swap', label = 'swap handle at cursor' },
  { key = '3', action = 'preview_only', label = 'preview only' },
}

local ACTION_NAMES = {
  insert = 'insert', insert_at_cursor = 'insert',
  swap = 'swap', preview = 'preview_only', preview_only = 'preview_only',
}

--- Parse an optional leading action keyword and trailing filter from `:StrdlVoices`.
---
--- Action keywords are reserved and case-insensitive: `insert`, `insert_at_cursor`,
--- `swap`, `preview` and `preview_only`. Any other first word belongs to the
--- filter. Returns canonical action names via `M.normalize_action`.
---
---@param args string|nil Raw command-line argument string.
---@return string|nil Canonical action, or nil when absent.
---@return string|nil Remaining filter text, or nil when empty.
function M.parse_args(args)
  local text = vim.trim(tostring(args or ''))
  if text == '' then
    return nil, nil
  end
  local first, rest = text:match('^(%S+)%s*(.-)%s*$')
  local canonical = M.normalize_action(first)
  if canonical then
    local filter = vim.trim(rest or '')
    return canonical, filter ~= '' and filter or nil
  end
  return nil, text
end

--- Resolve the default voice action from the current cursor position.
---
--- A cursor inside a quoted `s("...")` or `sound('...')` literal defaults to
--- `swap`; every other position defaults to `insert`. Shared by `M.pick` and
--- `M.load` so preview and edit always agree.
---
---@param bufnr bufnr Target buffer number.
---@param range table|nil Pre-resolved range from `M.sound_at_cursor`.
---@return string Canonical default action: `'swap'` or `'insert'`.
function M.default_action(bufnr, range)
  local resolved = range ~= nil and range or M.sound_at_cursor(bufnr)
  return resolved and 'swap' or 'insert'
end

--- Normalize one picker action name.
---
---@param action string|nil Action name or alias.
---@return string|nil Canonical action, or nil when unknown.
---@return table|nil Error table `{ code, message }` when unknown.
function M.normalize_action(action)
  local canonical = type(action) == 'string' and ACTION_NAMES[action:lower()] or nil
  if canonical then
    return canonical, nil
  end
  return nil, {
    code = 'invalid_action',
    message = 'voice action must be insert, swap or preview_only',
  }
end

--- Format one catalogue entry for the built-in fuzzy float picker.
---
---@param entry table Catalogue entry.
---@return string Display line.
function M.format_item(entry)
  local name = entry and tostring(entry.name or '') or ''
  local category = entry and tostring(entry.category or '') or ''
  local origin = entry and tostring(entry.origin or '') or ''
  return name .. '  ' .. category .. ' (' .. origin .. ')'
end

--- Format one action descriptor for the action prompt.
---
---@param action table Action descriptor with `action` and `label`.
---@return string Display line.
function M.format_action(action)
  return action and tostring(action.label or action.action or '') or ''
end

--- Return catalogue entries for the built-in fuzzy float picker.
---
---@param opts table|nil Options: `filter` substring.
---@return table[] Matching voice entries.
function M.available(opts)
  return sound_voices.entries({
    filter = type(opts) == 'table' and opts.filter or nil,
  })
end

--- Return preview lines for one voice entry in the float picker.
---
---@param entry table Selected voice entry.
---@return string[]|nil Preview lines, or nil for an invalid entry.
---@return table|nil Error table when invalid.
function M.preview_lines(entry)
  if type(entry) ~= 'table' or type(entry.name) ~= 'string' then
    return nil, { code = 'invalid_entry', message = 'voice entry is missing a name' }
  end
  return {
    's("' .. entry.name .. '")',
    '// ' .. entry.category .. ' · ' .. entry.origin,
    '// ' .. entry.source,
  }, nil
end

--- Resolve a cursor inside a single-line quoted `s("...")` or `sound('...')`.
---
--- Returns byte offsets (0-based, half-open) for the literal content and,
--- when multiple whitespace-separated mini-notation tokens exist, the token
--- under the cursor. Comments and unmatched quotes are rejected.
---
---@param bufnr bufnr Target buffer number.
---@param row integer|nil Zero-based row; defaults to the current cursor row.
---@param col integer|nil Zero-based byte column; defaults to current column.
---@return table|nil Range descriptor, or nil when the cursor is not on a literal.
function M.sound_at_cursor(bufnr, row, col)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  local line = vim.api.nvim_buf_get_lines(bufnr, row or 0, (row or 0) + 1, false)[1]
  if type(line) ~= 'string' then
    return nil
  end
  if row == nil or col == nil then
    local cursor = vim.api.nvim_win_get_cursor(0)
    row = row or (cursor[1] - 1)
    col = col or cursor[2]
  end
  local position = 1
  while position <= #line do
    local fn_start, fn_end = line:find('(sound)%s*%(', position)
    local s_start, s_end = line:find('s%s*%(', position)
    if not fn_start and not s_start then break end
    local start_pos, arg_pos
    if fn_start and (not s_start or fn_start <= s_start) then
      start_pos, arg_pos = fn_start, fn_end + 1
    else
      start_pos, arg_pos = s_start, s_end + 1
    end
    local prefix = line:sub(1, start_pos - 1)
    if prefix:find('//', 1, true) then
      return nil
    end
    local quote_start = line:find('["\']', arg_pos)
    if not quote_start then break end
    local before_quote = line:sub(arg_pos, quote_start - 1)
    if before_quote:find('//', 1, true) or before_quote:find('[%w_]', 1) then
      position = start_pos + 1
    else
      local quote = line:sub(quote_start, quote_start)
      local content_start = quote_start + 1
      local cursor_pos = content_start
      while cursor_pos <= #line do
        local char = line:sub(cursor_pos, cursor_pos)
        if char == '\\' then
          cursor_pos = cursor_pos + 2
        elseif char == quote then
          break
        else
          cursor_pos = cursor_pos + 1
        end
      end
      if cursor_pos > #line or line:sub(cursor_pos, cursor_pos) ~= quote then
        return nil
      end
      local content_end = cursor_pos - 1
      local content = line:sub(content_start, content_end)
      local literal_start = content_start - 1
      local literal_end = content_end
      -- Byte columns are 0-based; `col` from nvim_win_get_cursor is 0-based.
      if col < literal_start or col > literal_end then
        return nil
      end
      local tokens = {}
      local token_start = 1
      for index = 1, #content + 1 do
        local char = content:sub(index, index)
        if char == '' or char:match('%s') then
          if index > token_start then
            tokens[#tokens + 1] = {
              text = content:sub(token_start, index - 1),
              start = literal_start + token_start - 1,
              stop = literal_start + index - 1,
            }
          end
          token_start = index + 1
        end
      end
      local token
      for _, candidate in ipairs(tokens) do
        if col >= candidate.start and col < candidate.stop then
          token = candidate
          break
        end
      end
      return {
        bufnr = bufnr,
        row = row,
        quote = quote,
        content = content,
        literal_start = literal_start,
        literal_end = literal_end,
        token = token,
        tokens = tokens,
        call_start = start_pos - 1,
      }
    end
  end
  return nil
end

--- Return the refusal error for a swap outside a resolvable voice token.
---
--- Pure contract check shared by `M.apply_voice` and `M.pick`: a swap needs a
--- range in `bufnr` and, for multi-token literals, a token under the cursor.
---
---@param bufnr bufnr Target buffer number.
---@param range table|nil Resolver range from `M.sound_at_cursor`.
---@return table|nil Error table `{ code, message }`, or nil when swappable.
function M.swap_refusal(bufnr, range)
  if not range or range.bufnr ~= bufnr then
    return {
      code = 'invalid_voice_literal',
      message = 'cursor is not inside a quoted s/sound literal',
    }
  end
  if #range.tokens > 1 and not range.token then
    return {
      code = 'invalid_voice_literal',
      message = 'cursor is not on a voice token',
    }
  end
  return nil
end

--- Apply one voice pick action without evaluating or granting consent.
---
--- `insert` places `s("<voice>")` at the code cursor; `swap` replaces the
--- handle under the cursor (or the whole literal for a single handle) using
--- `nvim_buf_set_text` in one undo step; `preview_only` returns the resulting
--- line without editing.
---
---@param bufnr bufnr Target buffer number.
---@param range table|nil Resolver range from `M.sound_at_cursor`.
---@param voice string Voice handle name.
---@param mode string Canonical action: `insert`, `swap` or `preview_only`.
---@return boolean True on success, false on refusal.
---@return table|nil Error table `{ code, message }` on refusal.
---@note Never evaluates or starts a set.
function M.apply_voice(bufnr, range, voice, mode)
  local action, action_err = M.normalize_action(mode)
  if not action then
    return false, action_err
  end
  if type(voice) ~= 'string' or not voice:match('^[%w_%-]+$')
    or not sound_voices.is_voice(voice) then
    return false, { code = 'unknown_voice', message = 'unknown voice handle: ' .. tostring(voice) }
  end
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return false, { code = 'invalid_buffer', message = 'target buffer is invalid' }
  end
  if vim.bo[bufnr].modifiable == false then
    notify.warn('buffer is not modifiable', 'Strdl voices')
    return false, { code = 'unmodifiable_buffer', message = 'buffer is not modifiable' }
  end
  if action == 'insert' then
    local expression = 's("' .. voice .. '")'
    local row = range and range.row or vim.api.nvim_win_get_cursor(0)[1] - 1
    local col = range and range.call_start or vim.api.nvim_win_get_cursor(0)[2]
    if row < 0 or row >= vim.api.nvim_buf_line_count(bufnr) then
      return false, { code = 'invalid_range', message = 'insert row out of bounds' }
    end
    local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
    if col < 0 or col > #line then
      col = #line
    end
    vim.api.nvim_buf_set_text(bufnr, row, col, row, col, { expression })
    return true, nil
  end
  local refusal = M.swap_refusal(bufnr, range)
  if refusal then
    notify.warn(refusal.message, 'Strdl voices')
    return false, refusal
  end
  local start_col = range.token and range.token.start or range.literal_start
  local stop_col = range.token and range.token.stop or range.literal_end
  local replacement = voice
  local line = vim.api.nvim_buf_get_lines(bufnr, range.row, range.row + 1, false)[1] or ''
  if action == 'preview_only' then
    return true, {
      line = line:sub(1, start_col) .. replacement .. line:sub(stop_col + 1),
    }
  end
  vim.api.nvim_buf_set_text(bufnr, range.row, start_col,
    range.row, stop_col, { replacement })
  return true, nil
end

--- Apply a picker selection using the shared source contract.
---
---@param entry table Selected voice entry.
---@param opts table|nil Options: `action` string, `bufnr` target buffer,
---   `range` pre-resolved cursor range.
---@return any Action result or false on validation failure.
---@return table|nil Error or preview result when applicable.
function M.load(entry, opts)
  opts = type(opts) == 'table' and opts or {}
  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  local range = opts.range ~= nil and opts.range or M.sound_at_cursor(bufnr)
  local action = opts.action or M.default_action(bufnr, range)
  return M.apply_voice(bufnr, range, entry and entry.name or '', action)
end

--- Pure catalogue source descriptor for voice entries and actions.
---@type table<string,any>
M.SOURCE = {
  ACTIONS = M.ACTIONS,
  available = M.available,
  normalize_action = M.normalize_action,
  format_item = M.format_item,
  format_action = M.format_action,
  preview_lines = M.preview_lines,
  load = M.load,
}

--- Build float-picker choices and a label-to-entry index for previews.
---
--- `strdl.scaffold_picker` passes the selected choice label to its preview
--- callback, so the index resolves that label back to the catalogue entry.
---
---@param entries table[] Voice catalogue entries from `M.available`.
---@return table[] Choices carrying `label` and `value` fields.
---@return table<string,table> Map from formatted label to catalogue entry.
---@private
local function entry_choices(entries)
  local choices = {}
  local by_label = {}
  for _, entry in ipairs(entries) do
    local label = M.format_item(entry)
    by_label[label] = entry
    choices[#choices + 1] = { label = label, value = entry }
  end
  return choices, by_label
end

--- Build float-picker choices for the three voice actions.
---
---@return table[] Action choices carrying `label` and canonical `value`.
---@private
local function action_choices()
  local choices = {}
  for _, descriptor in ipairs(M.ACTIONS) do
    choices[#choices + 1] = {
      label = M.format_action(descriptor),
      value = descriptor.action,
    }
  end
  return choices
end

--- Derive an initial fuzzy query from the handle under the cursor for swaps.
---
--- When the cursor token matches a known catalogue handle, its source-derived
--- category seeds the picker so a `bd` swap offers drum handles such as `cp`
--- instead of the full catalogue. An explicit filter always wins, and unknown
--- tokens leave the prompt empty.
---
---@param range table|nil Resolver range from `M.sound_at_cursor`.
---@param filter string|nil Caller-supplied filter.
---@return string|nil Initial fuzzy query, or nil for an empty prompt.
function M.swap_seed(range, filter)
  if (type(filter) == 'string' and vim.trim(filter) ~= '') or not range then
    return nil
  end
  local token = range.token and range.token.text or range.content
  local entry = sound_voices.get(vim.trim(tostring(token or '')))
  return entry and type(entry.category) == 'string' and entry.category or nil
end

--- Update the title of the active entry float in place.
---
---@param title string New border title.
---@return nil Nothing; ignores missing or unconfigurable float windows.
---@private
local function set_picker_title(title)
  local name_bufnr = vim.fn.bufnr('strdl://scaffold/picker')
  if name_bufnr <= 0 then
    return
  end
  local win = vim.fn.bufwinid(name_bufnr)
  if win > 0 and vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_win_set_config, win, { title = title })
  end
end

--- Open the built-in fuzzy float voice picker.
--
-- Uses the same two-float rounded layout as `:StrdlScaffoldWizard` with a
-- live preview float and no Telescope or `vim.ui.select` dependency. The
-- default action comes from the cursor via `M.default_action` unless an
-- explicit `action` or `args` keyword overrides it; `<Tab>` cycles actions
-- inside the float and `prompt_action = true` forces the action float. No
-- action evaluates, fetches or grants audio consent.
---@param opts table|nil Options: `args` raw command string, `filter`,
---   `action`, `bufnr`, `prompt`, `prompt_action`.
---@return boolean True when the float picker opened, false on bad input or
---   an empty catalogue.
function M.pick(opts)
  opts = type(opts) == 'table' and opts or {}
  local action = opts.action
  local filter = opts.filter
  if type(opts.args) == 'string' then
    local parsed_action, parsed_filter = M.parse_args(opts.args)
    action = action or parsed_action
    filter = filter or parsed_filter
  end
  if action ~= nil then
    local canonical, err = M.normalize_action(action)
    if err then
      notify.warn(err.message, 'Strdl voices')
      return false
    end
    action = canonical
  end
  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  local target_win = vim.fn.bufwinid(bufnr)
  local cursor_row, cursor_col
  if target_win > 0 and vim.api.nvim_win_is_valid(target_win) then
    local pos = vim.api.nvim_win_get_cursor(target_win)
    cursor_row, cursor_col = pos[1] - 1, pos[2]
  end
  local cursor_range = M.sound_at_cursor(bufnr, cursor_row, cursor_col)
  local entries = M.available({ filter = filter })
  if #entries == 0 then
    vim.notify('strdl.nvim: no voice handles found', vim.log.levels.INFO,
      { title = 'strdl.nvim' })
    return false
  end
  local picker = require('strdl.scaffold_picker')
  local choices, by_label = entry_choices(entries)
  local effective_action = action or M.default_action(bufnr, cursor_range)
  local seed = effective_action == 'swap' and opts.prompt_action ~= true
    and M.swap_seed(cursor_range, filter) or nil

  --- Open the entry float for one active action.
  ---
  --- `<Tab>` cycles actions without leaving the float; the title and preview
  --- follow the active action before `<CR>` commits.
  ---@param chosen_action string Canonical action name.
  ---@return boolean True when the entry float opened.
  local function open_entries(chosen_action)
    if chosen_action == 'swap' then
      local refusal = M.swap_refusal(bufnr, cursor_range)
      if refusal then
        notify.warn(refusal.message, 'Strdl voices')
        return false
      end
    end
    local active_action = chosen_action
    local title = function()
      return opts.prompt or (' Strdl voices · ' .. active_action .. ' ')
    end
    local cycle_action = function()
      for index, descriptor in ipairs(M.ACTIONS) do
        if descriptor.action == active_action then
          active_action = M.ACTIONS[(index % #M.ACTIONS) + 1].action
          break
        end
      end
      local refusal = active_action == 'swap'
        and M.swap_refusal(bufnr, cursor_range) or nil
      if refusal then
        notify.warn(refusal.message, 'Strdl voices')
      end
      set_picker_title(title())
    end
    return picker.open({
      title = title(),
      choices = choices,
      initial = filter or seed,
      on_toggle = cycle_action,
      preview = function(label)
        local entry = by_label[tostring(label)]
        local lines = M.preview_lines(entry)
        if type(lines) ~= 'table' then
          return { 'No preview.' }
        end
        local out = { 'Action: ' .. active_action }
        for _, line in ipairs(lines) do
          out[#out + 1] = line
        end
        if cursor_range then
          local ok, result = M.apply_voice(bufnr, cursor_range, entry.name, 'preview_only')
          if ok and type(result) == 'table' and type(result.line) == 'string' then
            out[#out + 1] = 'Result: ' .. result.line
          end
        end
        return out
      end,
      on_choice = function(entry)
        local ok, err = M.load(entry, {
          action = active_action, bufnr = bufnr, range = cursor_range,
        })
        if ok and active_action == 'preview_only' and type(err) == 'table'
          and type(err.line) == 'string' then
          vim.notify('strdl.nvim voice preview: ' .. err.line, vim.log.levels.INFO,
            { title = 'strdl.nvim' })
        end
      end,
    })
  end

  if opts.prompt_action == true then
    return picker.open({
      title = ' Strdl voices action ',
      choices = action_choices(),
      initial = action,
      preview = function(value)
        return { 'Action: ' .. tostring(value) }
      end,
      on_choice = open_entries,
    })
  end
  return open_entries(effective_action)
end

return M
