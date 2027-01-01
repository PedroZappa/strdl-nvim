--- Voice handle catalogue picker and in-place `s("...")` edit helpers.
--
-- Owns the pure `sound_at_cursor` / `apply_voice` range resolver and the
-- shared `telescope.pick` + `snippets.fallback_pick` source contract from
-- ADR-0103. Browsing never fetches maps, evaluates code or grants audio
-- consent; edits happen in one undo step.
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

--- Format one catalogue entry for `vim.ui.select` and Telescope.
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

--- Return catalogue entries for the shared picker contract.
---
---@param opts table|nil Options: `filter` substring.
---@return table[] Matching voice entries.
function M.available(opts)
  return sound_voices.entries({
    filter = type(opts) == 'table' and opts.filter or nil,
  })
end

--- Return preview lines for one voice entry in the shared picker.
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
  if not range or range.bufnr ~= bufnr then
    notify.warn('cursor is not inside a quoted s("...") or sound(\'...\') literal',
      'Strdl voices')
    return false, {
      code = 'invalid_voice_literal',
      message = 'cursor is not inside a quoted s/sound literal',
    }
  end
  local start_col, stop_col, replacement
  if #range.tokens > 1 then
    if not range.token then
      notify.warn('cursor is not on a voice token', 'Strdl voices')
      return false, { code = 'invalid_voice_literal',
        message = 'cursor is not on a voice token' }
    end
    start_col, stop_col = range.token.start, range.token.stop
    replacement = voice
  else
    start_col, stop_col = range.literal_start, range.literal_end
    replacement = voice
  end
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
---@param opts table|nil Options: `action` string, `bufnr` target buffer.
---@return any Action result or false on validation failure.
---@return table|nil Error when the result is false.
function M.load(entry, opts)
  opts = type(opts) == 'table' and opts or {}
  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  local range = M.sound_at_cursor(bufnr)
  local action = opts.action or (range and 'swap' or 'insert')
  return M.apply_voice(bufnr, range, entry and entry.name or '', action)
end

--- Shared picker source used by both Telescope and the `vim.ui.select` fallback.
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

--- Open the shared-contract voice picker.
---
--- Prefers Telescope when installed and falls back to `vim.ui.select` with
--- identical ordering, entries and actions. No action evaluates or fetches.
---@param opts table|nil Options: `filter`, `action`, `bufnr`, `prompt`,
---   `record_recent` (always false; voice picks are not workspace recents).
---@return any The chosen picker result, or false on invalid options.
function M.pick(opts)
  opts = type(opts) == 'table' and opts or {}
  local pick_opts = {
    source = M.SOURCE,
    filter = opts.filter,
    action = opts.action,
    bufnr = opts.bufnr or vim.api.nvim_get_current_buf(),
    prompt = opts.prompt or 'Strdl voices',
    record_recent = false,
  }
  if opts.action then
    local _, err = M.normalize_action(opts.action)
    if err then
      vim.notify(err.message, vim.log.levels.WARN, { title = 'strdl.nvim' })
      return false
    end
  end
  return require('strdl.telescope').pick(pick_opts)
end

return M
