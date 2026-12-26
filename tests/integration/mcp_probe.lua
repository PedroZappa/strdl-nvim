--- Human-visible probe for the opt-in `strdl-mcp` client.
--
--- Loaded by the opt-in MCP wizard with `:luafile`. Reads `STRDL_MCP_COMMAND`
--- and `STRDL_MCP_MODE` from the environment, configures only `strdl.mcp` (no
--- full plugin setup), runs one read-only scenario and prints bounded
--- `MCP_WALK` observation lines. No binary is installed, downloaded or built
--- here; the operator supplies a locally available server path.
---@module 'tests.integration.mcp_probe'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local mcp = require('strdl.mcp')

local mode = os.getenv('STRDL_MCP_MODE') or 'status'
local command = os.getenv('STRDL_MCP_COMMAND')
if type(command) ~= 'string' or command == '' then
  print('MCP_WALK mode=' .. mode .. ' ok=false reason=no_command')
  return
end
local bufnr = vim.api.nvim_get_current_buf()
local before_lines = vim.api.nvim_buf_line_count(bufnr)

--- Print one bounded observation line for the operator and result log.
---@param scenario string Scenario name from `STRDL_MCP_MODE`.
---@param fields string[] Preformatted `key=value` fields.
---@return nil Nothing; the function writes one line with `print`.
local function log_line(scenario, fields)
  print('MCP_WALK mode=' .. scenario .. ' ' .. table.concat(fields, ' '))
end

--- Summarise one structured lookup result without dumping raw JSON.
---@param scenario string Scenario name.
---@param err table|nil Error from the client.
---@param result table|nil Structured lookup result.
---@return nil Nothing; the function writes one observation line.
local function report_lookup(scenario, err, result)
  if err then
    log_line(scenario, { 'ok=false', 'err=' .. tostring(err.code), 'reason=' .. tostring(err.message) })
    return
  end
  local hits = type(result.results) == 'table' and result.results or {}
  local first = hits[1] and tostring(hits[1].name) or '-'
  log_line(scenario, {
    'ok=true',
    'returned=' .. tostring(result.returned or #hits),
    'source=' .. tostring(result.source or '-'),
    'first=' .. first,
  })
end

--- Summarise one structured inspect result without evaluating the source.
---@param scenario string Scenario name.
---@param err table|nil Error from the client.
---@param result table|nil Structured parse outcome.
---@return nil Nothing; the function writes one observation line.
local function report_inspect(scenario, err, result)
  if err then
    log_line(scenario, { 'ok=false', 'err=' .. tostring(err.code), 'reason=' .. tostring(err.message) })
    return
  end
  local root = type(result.root) == 'table' and result.root or {}
  local diagnostics = type(result.diagnostics) == 'table' and result.diagnostics or {}
  log_line(scenario, {
    'ok=true',
    'root=' .. tostring(root.kind or '-'),
    'diagnostics=' .. tostring(#diagnostics),
    'truncated=' .. tostring(result.truncated == true),
    'buffer_lines=' .. tostring(before_lines) .. '->'
      .. tostring(vim.api.nvim_buf_line_count(bufnr)),
  })
end

mcp.setup({ enable = true, command = command, timeout_ms = 5000 })

if mode == 'status' then
  local state = mcp.status()
  log_line(mode, {
    'enabled=' .. tostring(state.enabled),
    'ready=' .. tostring(state.ready),
    'pending=' .. tostring(state.pending),
  })
elseif mode == 'lookup' then
  mcp.lookup({ query = 'jux', limit = 3 }, function(err, result)
    report_lookup(mode, err, result)
  end)
elseif mode == 'lookup_filtered' then
  mcp.lookup({ query = 'gain', limit = 2, package = 'core' }, function(err, result)
    report_lookup(mode, err, result)
  end)
elseif mode == 'inspect' then
  mcp.inspect({ source = 'note("c3")' }, function(err, result)
    report_inspect(mode, err, result)
  end)
elseif mode == 'inspect_invalid' then
  -- strudel_inspect is syntax-only: an unknown function name parses cleanly,
  -- while an unclosed call produces a real parser diagnostic.
  mcp.inspect({ source = 'note("c3"' }, function(err, result)
    report_inspect(mode, err, result)
  end)
elseif mode == 'invalid_input' then
  mcp.lookup({ query = '' }, function(err)
    local state = mcp.status()
    log_line(mode, {
      'code=' .. tostring(err and err.code or 'none'),
      'starting=' .. tostring(state.starting),
      'pending=' .. tostring(state.pending),
    })
  end)
elseif mode == 'bad_command' then
  mcp.lookup({ query = 'jux' }, function(err)
    log_line(mode, {
      'code=' .. tostring(err and err.code or 'none'),
      'ready=' .. tostring(mcp.status().ready),
    })
  end)
elseif mode == 'stop' then
  mcp.lookup({ query = 'jux' }, function(err)
    log_line(mode, {
      'callback=' .. tostring(err and err.code or 'none'),
      'ready=' .. tostring(mcp.status().ready),
    })
  end)
  mcp.stop()
  log_line(mode, { 'stopped=true' })
elseif mode == 'doc' then
  mcp.doc('concept.learn.accumulation.echo', function(err, result)
    if err then
      log_line(mode, { 'ok=false', 'err=' .. tostring(err.code),
        'reason=' .. tostring(err.message) })
      return
    end
    local entry = type(result.entry) == 'table' and result.entry or {}
    local details = type(entry.details) == 'table' and entry.details or {}
    local function text(value)
      return type(value) == 'string' and value or '-'
    end
    log_line(mode, {
      'ok=true',
      'id=' .. text(entry.id),
      'name=' .. text(entry.name),
      'sources=' .. tostring(type(details.sources) == 'table' and #details.sources or 0),
      'attribution=' .. tostring(type(details.attribution) == 'string'),
      'buffer_lines=' .. tostring(before_lines) .. '->'
        .. tostring(vim.api.nvim_buf_line_count(bufnr)),
    })
  end)
elseif mode == 'stress' then
  local completed = 0
  local failed = 0
  for index = 1, 3 do
    mcp.lookup({ query = 'jux', limit = index }, function(err)
      completed = completed + 1
      if err then
        failed = failed + 1
      end
      if completed == 3 then
        log_line(mode, {
          'completed=' .. tostring(completed),
          'failed=' .. tostring(failed),
          'pending=' .. tostring(mcp.status().pending),
        })
      end
    end)
  end
else
  log_line(mode, { 'ok=false', 'reason=unknown_mode' })
end
