--- Opt-in probe for the live editor context writer manual walk.
--
-- Driven by `STRDL_MCP_CONTEXT_MODE` (`status`, `write`, `stale`, `cleanup`)
-- and `STRUDEL_MCP_CONTEXT_FILE`, printing bounded `CTX_WALK` lines for an
-- operator to verify. No MCP server is spawned here and nothing is installed.
---@module 'tests.integration.context_probe'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local writer = require('strdl.context_writer')

--- Emit one bounded machine-readable probe line.
---@param parts string[] Key=value fields to print after the `CTX_WALK` prefix.
---@return nil Nothing; the line is printed to stdout.
---@private
local function emit(parts)
  print('CTX_WALK ' .. table.concat(parts, ' '))
end

--- Prepare the writer with the configured snapshot path.
---@param enable boolean Whether the writer is enabled.
---@return string|false Snapshot path used by the probe.
---@private
local function setup_writer(enable)
  local path = os.getenv('STRUDEL_MCP_CONTEXT_FILE') or ''
  if path == '' then
    path = vim.fn.stdpath('run') .. '/strdl-mcp-context.json'
  end
  writer.setup({ enable = enable, path = path })
  return path
end

--- Report the default-off status without writing a snapshot.
---@return nil Nothing; the result is printed as a CTX_WALK line.
---@private
local function probe_status()
  local path = setup_writer(false)
  local status = writer.status()
  emit({
    'mode=status',
    'enabled=' .. tostring(status.enabled),
    'path=' .. tostring(path),
    'exists=' .. tostring(vim.uv.fs_stat(path) ~= nil),
  })
end

--- Start the allow-listed context writer on the active Strudel buffer.
--- Starts the 15-second heartbeat and autocmds so the snapshot stays fresh
--- during interactive wizard cases, and removes it on VimLeavePre.
---@return nil Nothing; the result is printed as a CTX_WALK line.
---@private
local function probe_write()
  local path = setup_writer(true)
  local bufnr = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_option(bufnr, 'filetype', 'strudel')
  local cursor = vim.api.nvim_win_get_cursor(0)
  if cursor[1] == 1 and cursor[2] == 0 then
    vim.api.nvim_win_set_cursor(0, { 1, 2 })
  end
  local ok, err = writer.start()
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = vim.api.nvim_create_augroup('strdl_mcp_context_probe_cleanup', { clear = true }),
    callback = function()
      writer.stop()
    end,
  })
  if ok then
    ok, err = writer.write_now(bufnr)
  end
  local stats = vim.uv.fs_stat(path)
  local snap = nil
  if ok then
    local file = io.open(path, 'rb')
    if file then
      snap = vim.json.decode(file:read('*a'))
      file:close()
    end
  end
  emit({
    'mode=write',
    'ok=' .. tostring(ok),
    'err=' .. tostring(err or 'nil'),
    'path=' .. tostring(path),
    'mode_bits=' .. tostring(stats and stats.mode or 'none'),
    'cursor_line=' .. tostring(snap and snap.cursor.line or 'none'),
    'cursor_utf16=' .. tostring(snap and snap.cursor.utf16_column or 'none'),
  })
end

--- Write a deliberately stale snapshot to exercise explicit server errors.
---@return nil Nothing; the result is printed as a CTX_WALK line.
---@private
local function probe_stale()
  local path = setup_writer(false)
  local payload = vim.json.encode({
    uri = 'file:///stale.strdl',
    version = 1,
    language_id = 'strudel',
    cursor = { line = 0, utf16_column = 0 },
    pattern_excerpt = 's("bd")',
    diagnostics = {},
    captured_at_ms = os.time() * 1000 - 60000,
  })
  local file = assert(io.open(path, 'wb'))
  file:write(payload)
  file:close()
  emit({ 'mode=stale', 'ok=true', 'age_seconds=60', 'path=' .. tostring(path) })
end

--- Stop the writer and confirm the snapshot was removed.
---@return nil Nothing; the result is printed as a CTX_WALK line.
---@private
local function probe_cleanup()
  local path = setup_writer(true)
  writer.stop()
  emit({ 'mode=cleanup', 'ok=true', 'exists=' .. tostring(vim.uv.fs_stat(path) ~= nil) })
end

local mode = os.getenv('STRDL_MCP_CONTEXT_MODE') or 'status'
if mode == 'status' then
  probe_status()
elseif mode == 'write' then
  probe_write()
elseif mode == 'stale' then
  probe_stale()
elseif mode == 'cleanup' then
  probe_cleanup()
else
  error('unknown STRDL_MCP_CONTEXT_MODE: ' .. tostring(mode))
end
