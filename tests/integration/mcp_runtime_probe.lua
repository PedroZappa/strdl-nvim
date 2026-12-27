--- Opt-in probe for the muted runtime grant manual walk.
--
-- Driven by `STRDL_MCP_RUNTIME_MODE` (`status`, `grant`, `revoke`) and
-- `STRUDEL_MCP_RUNTIME_ENDPOINT`, printing bounded `RT_WALK` lines for an
-- operator. Never prints the grant token and never starts audio.
---@module 'tests.integration.mcp_runtime_probe'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local runtime = require('strdl.mcp_runtime')

--- Emit one bounded machine-readable probe line.
---@param parts string[] Key=value fields.
---@return nil Nothing; the line is printed to stdout.
---@private
local function emit(parts)
  print('RT_WALK ' .. table.concat(parts, ' '))
end

--- Resolve the runtime config for the probe.
---@return table Config table with `enable`, `endpoint` and `grant_ttl_ms`.
---@private
local function probe_config()
  local endpoint = os.getenv('STRUDEL_MCP_RUNTIME_ENDPOINT') or false
  return {
    enable = endpoint ~= false,
    endpoint = endpoint,
    grant_ttl_ms = 60000,
  }
end

--- Report default-off status without issuing a grant.
---@return nil Nothing; the result is printed as an RT_WALK line.
---@private
local function probe_status()
  runtime.setup({ enable = false, endpoint = false })
  local status = runtime.status()
  emit({
    'mode=status', 'enabled=' .. tostring(status.enabled),
    'granted=' .. tostring(status.granted),
    'generation=' .. tostring(status.generation),
  })
end

--- Issue a muted runtime grant at the configured endpoint.
---@return nil Nothing; the result is printed as an RT_WALK line.
---@private
local function probe_grant()
  local cfg = probe_config()
  runtime.setup(cfg)
  local ok, result = runtime.grant()
  if ok then
    emit({
      'mode=grant', 'ok=true', 'endpoint=' .. tostring(cfg.endpoint),
      'generation=' .. tostring(result.generation),
      'expires_at_ms=' .. tostring(result.expires_at_ms),
    })
  else
    emit({ 'mode=grant', 'ok=false', 'err=' .. tostring(result) })
  end
end

--- Revoke the active runtime grant and stop its helper.
---@return nil Nothing; the result is printed as an RT_WALK line.
---@private
local function probe_revoke()
  runtime.setup(probe_config())
  local ok, reason = runtime.revoke()
  emit({ 'mode=revoke', 'ok=' .. tostring(ok),
    'err=' .. tostring(reason or 'nil') })
end

local mode = os.getenv('STRDL_MCP_RUNTIME_MODE') or 'status'
if mode == 'status' then
  probe_status()
elseif mode == 'grant' then
  probe_grant()
elseif mode == 'revoke' then
  probe_revoke()
else
  error('unknown STRDL_MCP_RUNTIME_MODE: ' .. tostring(mode))
end
