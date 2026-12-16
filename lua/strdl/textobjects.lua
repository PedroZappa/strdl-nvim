--- Line-based text objects for Strudel composition fragments.
--
-- Provides inner and around bounds for the blank-line-delimited fragment at
-- the cursor and installs `ic`/`ac` mappings in visual and operator-pending
-- modes. Mappings are opt-in and never override existing Neovim mappings.
-- Detection is read-only; selecting a fragment only moves the cursor and
-- enters visual mode.
---@module 'strdl.textobjects'

local M = {}

local config = require('strdl.config')

--- Resolve the effective configuration table.
---@return table The active configuration or plugin defaults.
---@private
local function cfg()
  return config.get() or config.defaults()
end

--- Compute the line bounds of the composition fragment at the cursor.
--
-- Scans outward from the cursor row to the nearest blank lines. With
-- `around`, extends the result by one line on each side where available.
-- Returns nil for an invalid buffer and a zero-length range for an empty
-- buffer; out-of-range cursor rows are clamped. The cursor is read from
-- window 0 even when an explicit `bufnr` is supplied.
---@param bufnr bufnr|nil Buffer to inspect; defaults to the current buffer.
---@param around boolean True to include the surrounding blank lines.
---@return table|nil Table with zero-based `start_row` and `end_row`, or nil.
---@private
local function fragment_bounds(bufnr, around)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row = cursor[1] - 1
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  local n = #lines
  if n == 0 then
    return { start_row = 0, end_row = 0 }
  end
  if row < 0 or row >= n then
    row = math.max(0, math.min(n - 1, row))
  end
  if lines[row + 1] == nil then
    lines[row + 1] = ''
  end

  local start_row = row
  while start_row > 0 and lines[start_row] ~= '' do
    start_row = start_row - 1
  end
  if lines[start_row] == '' and start_row < row then
    start_row = start_row + 1
  end

  local end_row = row
  while end_row < n - 1 and lines[end_row + 2] ~= '' do
    end_row = end_row + 1
  end

  if around then
    if start_row > 0 then
      start_row = start_row - 1
    end
    if end_row < n - 1 then
      end_row = end_row + 1
    end
  end

  if start_row > end_row then
    start_row = end_row
  end

  return { start_row = start_row, end_row = end_row }
end

--- Return inner bounds of the fragment at the cursor.
---@param bufnr bufnr|nil Buffer to inspect; defaults to the current buffer.
---@return table|nil Zero-based `start_row`/`end_row` bounds, or nil.
---@see strdl.textobjects.fragment_bounds
function M.inner(bufnr)
  return fragment_bounds(bufnr, false)
end

--- Return around bounds of the fragment at the cursor.
---@param bufnr bufnr|nil Buffer to inspect; defaults to the current buffer.
---@return table|nil Zero-based `start_row`/`end_row` bounds, or nil.
function M.around(bufnr)
  return fragment_bounds(bufnr, true)
end

--- Select a fragment in visual line mode.
--
-- Moves the cursor to the fragment's first line, enters linewise visual mode
-- and extends the selection to the last line. Any `kind` other than
-- `'around'` selects the inner fragment. Returns false without touching the
-- cursor when bounds cannot be computed.
---@param kind string `'inner'` or `'around'`.
---@param bufnr bufnr|nil Buffer to inspect; defaults to the current buffer.
---@return boolean True when a visual selection was made, false otherwise.
---@note Mutates the cursor position and visual selection state.
function M.select(kind, bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local bounds = kind == 'around' and M.around(bufnr) or M.inner(bufnr)
  if not bounds then
    return false
  end
  vim.api.nvim_win_set_cursor(0, { bounds.start_row + 1, 0 })
  vim.cmd('normal! V')
  vim.api.nvim_win_set_cursor(0, { bounds.end_row + 1, 0 })
  return true
end

--- Install text-object mappings when enabled.
--
-- Enables mappings when `opts.enable` is true, or, when nil, when
-- `keymaps.textobjects` is true in the effective config. Maps `ic` and `ac`
-- in visual and operator-pending modes to `M.select`. Existing mappings in
-- either mode are left untouched.
---@param opts table|nil Options: `enable` boolean override.
---@return string[] List of lhs values that were created, empty when disabled.
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  local enabled = opts.enable
  if enabled == nil then
    enabled = (cfg().keymaps or {}).textobjects == true
  end
  if not enabled then
    return {}
  end
  local created = {}
  --- Create one text-object mapping if neither mode already maps it.
  --
  -- The callback selects the fragment in the current buffer via `M.select`.
  ---@param lhs string Left-hand side to map (`ic` or `ac`).
  ---@param kind string Fragment kind passed to `M.select`.
  ---@return nil No value is returned.
  ---@note Skips an lhs already mapped in visual or operator-pending mode.
  ---@private
  local function map(lhs, kind)
    if vim.fn.maparg(lhs, 'x') ~= '' or vim.fn.maparg(lhs, 'o') ~= '' then
      return
    end
    vim.keymap.set({ 'x', 'o' }, lhs, function()
      M.select(kind, vim.api.nvim_get_current_buf())
    end, { silent = true, desc = 'Strudel ' .. kind .. ' composition fragment' })
    created[#created + 1] = lhs
  end
  map('ic', 'inner')
  map('ac', 'around')
  return created
end

return M