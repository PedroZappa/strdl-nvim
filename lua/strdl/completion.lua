--- Editor-side completion for widget option keys inside `{ ... }` blocks.
---
--- The pinned `strudel-lsp-server@1.7.0` completes identifiers and mini
--- notation but has no object-literal option context. This module reads the
--- shared `widget-options.json` schema generated from the curated widget
--- reference entries and feeds option keys to Neovim's built-in `complete()`.
--- No buffer text is mutated; no external service or third-party plugin is used.
---@module 'strdl.completion'

local M = {}

local DEFAULT_PATH = 'lua/strdl/data/widget-options.json'
local MAX_LINES = 40

local state = { path = nil, data = nil, error = nil }

--- Locate the bundled widget option schema on the runtime path.
---@return string|nil First matching path, or nil when absent.
---@private
local function default_path()
  local found = vim.api.nvim_get_runtime_file(DEFAULT_PATH, false)
  return found[1]
end

--- Configure the option schema path and clear any cached data.
---@param opts table|nil Options: `path` overrides the bundled schema file.
---@return boolean Always true.
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  state.path = type(opts.path) == 'string' and opts.path or nil
  state.data = nil
  state.error = nil
  return true
end

--- Load and validate the widget option schema once.
---@return table|nil Schema table with an `entries` map, or nil on failure.
---@private
local function load()
  if state.data then return state.data end
  if state.error then return nil end
  local path = state.path or default_path()
  if type(path) ~= 'string' then
    state.error = 'widget option schema not found'
    return nil
  end
  local ok, file = pcall(io.open, path, 'r')
  if not ok or not file then
    state.error = 'cannot open widget option schema'
    return nil
  end
  local content = file:read('*a')
  file:close()
  local decoded_ok, data = pcall(vim.json.decode, content)
  if not decoded_ok or type(data) ~= 'table' or type(data.entries) ~= 'table' then
    state.error = 'invalid widget option schema'
    return nil
  end
  state.data = data
  return data
end

--- Detect the widget option context at a buffer position.
---
--- Scans backwards from the cursor for the nearest unclosed `{`, then for the
--- widget method immediately preceding it. Returns nil outside an options
--- block, inside a string literal, or for an unknown method.
---@param bufnr bufnr Target buffer.
---@param row number Zero-based row.
---@param col number Zero-based byte column.
---@return table|nil `{ method, items, start_col }` when inside an options block.
function M.options_at(bufnr, row, col)
  if not vim.api.nvim_buf_is_valid(bufnr) then return nil end
  local schema = load()
  if not schema then return nil end
  local first_row = math.max(0, row - MAX_LINES)
  local lines = vim.api.nvim_buf_get_lines(bufnr, first_row, row + 1, false)
  local text = table.concat(lines, '\n')
  local offset = #text - (lines[#lines] and #lines[#lines] or 0) + col
  if offset > #text then return nil end
  local prefix = text:sub(1, offset)

  local depth = 0
  local brace = nil
  for index = #prefix, 1, -1 do
    local ch = prefix:sub(index, index)
    if ch == '}' then
      depth = depth + 1
    elseif ch == '{' then
      if depth == 0 then
        brace = index
        break
      end
      depth = depth - 1
    end
  end
  if not brace then return nil end

  local block = prefix:sub(brace + 1)
  local _, quotes = block:gsub('([^\\])"', '%1')
  if quotes % 2 == 1 then return nil end

  local before = prefix:sub(1, brace - 1)
  local method = before:match('([%w_]+)%s*%(%s*$')
  local items = method and schema.entries[method] or nil
  if type(items) ~= 'table' or #items == 0 then return nil end

  local key_start = #prefix
  while key_start > brace + 1 and prefix:sub(key_start - 1, key_start - 1):match('[%w_]') do
    key_start = key_start - 1
  end
  return { method = method, items = items, start_col = key_start - offset + col - 1 }
end

--- Offer widget option keys through Neovim's built-in completion menu.
---@param bufnr bufnr Target buffer.
---@return boolean True when option completion was opened.
function M.complete(bufnr)
  local cursor = vim.api.nvim_win_get_cursor(0)
  local context = M.options_at(bufnr, cursor[1] - 1, cursor[2])
  if not context then return false end
  local items = {}
  for _, option in ipairs(context.items) do
    items[#items + 1] = {
      word = option.label .. ':',
      kind = 'v',
      menu = (option.detail or '') .. ' [widget]',
      info = option.documentation or '',
      icase = true,
    }
  end
  pcall(vim.fn.complete, context.start_col + 1, items)
  return true
end

--- Reset cached schema state after configuration changes.
---@return nil Nothing; clears cached data.
function M.shutdown()
  state.data = nil
  state.error = nil
  return nil
end

return M
