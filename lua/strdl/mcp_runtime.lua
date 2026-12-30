--- Opt-in muted runtime grant lifecycle for `strudel-mcp` (ADR-0083).
--
-- Manages a random, session-scoped grant token with absolute expiry in a
-- dedicated `0600` file inside a `0700` directory. Never writes the token to
-- logs, notifications, env vars, argv or the ADR-0082 context snapshot.
-- The dedicated muted helper process is launched and revoked through an
-- injectable seam so deterministic specs need no Chromium or real listener.
---@module 'strdl.mcp_runtime'

local M = {}

local MAX_TTL_MS = 60000
local ENDPOINT_PATTERN = '^127%.0%.0%.1:([1-9]%d*)$'

--- Module-local state and injectable primitives for specs.
---@type table
local state = {
  enabled = false,
  endpoint = false,
  grant_ttl_ms = MAX_TTL_MS,
  runtime_dir = nil,
  grant_file = nil,
  token = nil,
  generation = 0,
  expires_at_ms = 0,
  monotonic_expiry = 0,
  helper = nil,
  last_error = nil,
  uv = vim.uv,
  io = io,
  random = vim.uv.random,
  clock_ms = function()
    local epoch_offset = os.time() * 1000 - math.floor(vim.uv.hrtime() / 1000000)
    return epoch_offset + math.floor(vim.uv.hrtime() / 1000000)
  end,
  monotonic_ms = function()
    return math.floor(vim.uv.hrtime() / 1000000)
  end,
  notify = vim.notify,
  start_helper = nil,
  stop_helper = nil,
  send_revoke = nil,
}

--- Resolve the plugin root from this module's source path.
---@return string Absolute plugin root path.
---@private
local function plugin_root()
  local source = debug.getinfo(1, 'S').source
  local path = source:sub(1, 1) == '@' and source:sub(2) or source
  return vim.fn.fnamemodify(path, ':h:h:h')
end

--- Spawn the dedicated muted runtime listener as a child process.
---@param params table `endpoint`, `grant_file` and `generation`.
---@return boolean True when spawned.
---@return table|string Process handle or an explicit error reason.
---@private
local function default_start_helper(params)
  if vim.fn.executable('node') ~= 1 then
    return false, 'node executable not found'
  end
  local script = plugin_root() .. '/runtime-helper/mcp_runtime.mjs'
  if vim.fn.filereadable(script) ~= 1 then
    return false, 'muted runtime helper missing: ' .. script
  end
  local ok, handle = pcall(vim.system, {
    'node', script,
    '--endpoint', params.endpoint,
    '--grant-file', params.grant_file,
    '--generation', tostring(params.generation),
  }, { text = true })
  if not ok then
    return false, 'cannot spawn muted helper: ' .. tostring(handle)
  end
  return true, handle
end

--- Send the pinned revoke control message and await its acknowledgement.
---@param params table `endpoint` and `generation`.
---@return boolean True on acknowledgement.
---@return string|nil Error reason on failure.
---@private
local function default_send_revoke(params)
  local script = plugin_root() .. '/runtime-helper/mcp_runtime_revoke.mjs'
  if vim.fn.filereadable(script) ~= 1 then
    return false, 'revoke helper missing: ' .. script
  end
  local ok, result = pcall(vim.system, {
    'node', script, params.endpoint, params.grant_file, tostring(params.generation),
  }, { text = true })
  if not ok then
    return false, 'cannot send revoke: ' .. tostring(result)
  end
  local done = result:wait(2000)
  if not done or done.code ~= 0 then
    return false, 'revoke not acknowledged: ' .. tostring(done and done.stderr or 'timeout')
  end
  return true, nil
end

--- Terminate the muted helper process group and confirm exit.
---@param handle table `vim.system` process handle.
---@return boolean True when the helper exited.
---@return string|nil Error reason when still running.
---@private
local function default_stop_helper(handle)
  pcall(function()
    handle:kill('TERM')
  end)
  local done = handle:wait(2000)
  if done and done.code ~= nil then
    return true, nil
  end
  pcall(function()
    handle:kill('KILL')
  end)
  done = handle:wait(1000)
  if done and done.code ~= nil then
    return true, nil
  end
  return false, 'muted helper did not exit'
end

--- Convert 32 raw random bytes into a lowercase hex token.
---@return string 64-character URL-safe hexadecimal token.
---@private
local function generate_token()
  local bytes = state.random(32)
  if type(bytes) ~= 'string' or #bytes ~= 32 then
    error('CSPRNG failed to produce 32 random bytes')
  end
  return (bytes:gsub('.', function(char)
    return string.format('%02x', char:byte())
  end))
end

--- Atomically write a `0600` temp file and rename it over the grant path.
---@param path string Destination path inside the `0700` runtime directory.
---@param payload string JSON payload.
---@return boolean True on success.
---@return string|nil Error description on failure.
---@private
local function atomic_write(path, payload)
  local tmp = path .. '.tmp.' .. tostring(vim.fn.getpid()) .. '.'
    .. tostring(state.random(6):gsub('.', function(char)
      return string.format('%02x', char:byte())
    end))
  local fd, open_err = state.uv.fs_open(tmp, 'wx', 384)
  if not fd then
    return false, 'cannot open grant temp file: ' .. tostring(open_err)
  end
  local written, write_err = state.uv.fs_write(fd, payload)
  local closed = state.uv.fs_close(fd)
  if not written or written ~= #payload or not closed then
    pcall(state.uv.fs_unlink, tmp)
    return false, 'cannot write grant temp file: ' .. tostring(write_err)
  end
  local ok, chmod_err = state.uv.fs_chmod(tmp, 384)
  if not ok then
    pcall(state.uv.fs_unlink, tmp)
    return false, 'cannot restrict grant permissions: ' .. tostring(chmod_err)
  end
  local renamed, rename_err = state.uv.fs_rename(tmp, path)
  if not renamed then
    pcall(state.uv.fs_unlink, tmp)
    return false, 'cannot replace grant file: ' .. tostring(rename_err)
  end
  return true, nil
end

--- Clear the grant file via unlink plus an atomic empty placeholder.
---@return boolean True on success.
---@return string|nil Error description on failure.
---@private
local function clear_grant_file()
  if not state.grant_file then
    return true, nil
  end
  local ok, err = pcall(state.uv.fs_unlink, state.grant_file)
  if not ok then
    return false, 'cannot unlink grant file: ' .. tostring(err)
  end
  return atomic_write(state.grant_file, '{}')
end

--- Configure the grant manager without granting or spawning a helper.
---@param cfg table|nil The `editor.mcp.runtime_eval` config subtree.
---@param overrides table|nil Replacement primitives (`uv`, `io`, `random`,
--   `clock_ms`, `monotonic_ms`, `notify`, `start_helper`, `stop_helper`,
--   `send_revoke`) for deterministic specs.
---@note Mutates module-local state and revokes any active grant on re-setup.
---@return nil Nothing; the function acts through side effects.
function M.setup(cfg, overrides)
  if state.token then
    M.revoke()
  end
  cfg = type(cfg) == 'table' and cfg or {}
  state.enabled = cfg.enable == true
  local port = type(cfg.endpoint) == 'string'
    and cfg.endpoint:match(ENDPOINT_PATTERN) or nil
  state.endpoint = port and tonumber(port) <= 65535 and cfg.endpoint or false
  state.grant_ttl_ms = math.min(
    type(cfg.grant_ttl_ms) == 'number' and cfg.grant_ttl_ms > 0
      and cfg.grant_ttl_ms or MAX_TTL_MS,
    MAX_TTL_MS
  )
  state.runtime_dir = vim.fn.stdpath('run') .. '/strdl-mcp-runtime'
  state.grant_file = state.runtime_dir .. '/grant.json'
  state.token = nil
  state.generation = 0
  state.expires_at_ms = 0
  state.monotonic_expiry = 0
  state.last_error = nil
  state.uv = vim.uv
  state.io = io
  state.random = vim.uv.random
  state.clock_ms = function()
    local epoch_offset = os.time() * 1000 - math.floor(vim.uv.hrtime() / 1000000)
    return epoch_offset + math.floor(vim.uv.hrtime() / 1000000)
  end
  state.monotonic_ms = function()
    return math.floor(vim.uv.hrtime() / 1000000)
  end
  state.notify = vim.notify
  state.start_helper = default_start_helper
  state.stop_helper = default_stop_helper
  state.send_revoke = default_send_revoke
  if type(overrides) == 'table' then
    for _, key in ipairs({ 'uv', 'io', 'random', 'clock_ms', 'monotonic_ms', 'notify',
      'start_helper', 'stop_helper', 'send_revoke' }) do
      if overrides[key] ~= nil then
        state[key] = overrides[key]
      end
    end
  end
  if state.enabled then
    local _, mkdir_err = pcall(state.uv.fs_mkdir, state.runtime_dir, 448)
    if not mkdir_err or tostring(mkdir_err):find('EEXIST', 1, true) then
      pcall(state.uv.fs_chmod, state.runtime_dir, 448)
    end
  end
end

--- Issue a short-lived muted evaluation grant and start the helper listener.
---
--- Generates a fresh 256-bit token, increments the generation epoch, writes
--- the `0600` grant file atomically and starts the dedicated muted runtime
--- helper on the configured loopback endpoint. Failures revoke any partial
--- state and notify non-modally; the token is never returned or logged.
---@return boolean True when the grant and listener are active.
---@return table|string|nil Public status table without token, or an error string.
function M.grant()
  if not state.enabled or not state.endpoint then
    state.last_error = 'editor.mcp.runtime_eval.enable and endpoint are required'
    return false, state.last_error
  end
  if state.token and state.monotonic_ms() < state.monotonic_expiry then
    return true, M.status()
  end
  -- An expired grant still owns its listener and port; rotate it before
  -- issuing a new grant so start_helper cannot fail with EADDRINUSE.
  if state.token then
    local rev_ok, rev_err = M.revoke()
    if not rev_ok then
      return false, rev_err
    end
  end
  local ok_dir, dir_err = state.uv.fs_mkdir(state.runtime_dir, 448)
  if not ok_dir and not tostring(dir_err):find('EEXIST', 1, true) then
    state.last_error = 'cannot create runtime directory: ' .. tostring(dir_err)
    return false, state.last_error
  end
  local token = generate_token()
  local generation = state.generation + 1
  local now = state.clock_ms()
  local expires_at_ms = now + state.grant_ttl_ms
  local monotonic_expiry = state.monotonic_ms() + state.grant_ttl_ms
  local payload = vim.json.encode({
    token = token,
    generation = generation,
    expires_at_ms = expires_at_ms,
    endpoint = state.endpoint,
  })
  local written, write_err = atomic_write(state.grant_file, payload)
  if not written then
    state.last_error = write_err
    state.notify('strdl.nvim muted runtime grant failed: ' .. tostring(write_err),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false, write_err
  end
  if type(state.start_helper) ~= 'function' then
    clear_grant_file()
    state.last_error = 'dedicated muted helper launcher is not available'
    state.notify('strdl.nvim muted runtime grant failed: ' .. state.last_error,
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false, state.last_error
  end
  local started, helper_or_err = state.start_helper({
    endpoint = state.endpoint,
    grant_file = state.grant_file,
    generation = generation,
  })
  if not started then
    clear_grant_file()
    state.last_error = 'muted helper failed: ' .. tostring(helper_or_err)
    state.notify('strdl.nvim muted runtime grant failed: ' .. state.last_error,
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false, state.last_error
  end
  state.helper = helper_or_err
  state.token = token
  state.generation = generation
  state.expires_at_ms = expires_at_ms
  state.monotonic_expiry = monotonic_expiry
  state.last_error = nil
  return true, M.status()
end

--- Revoke the active grant, rotate the listener and kill the muted helper.
---
--- Increments the generation epoch, unlinks and atomically clears the grant
--- file, sends an explicit revoke control message, and stops the helper
--- process before reporting success.
---@return boolean True when revocation completed.
---@return string|nil Reason when revocation failed.
function M.revoke()
  -- Send the authenticated revoke control message while the grant file is
  -- still valid; after absolute TTL expiry the listener would reject it, so
  -- rely on grant clearing, generation rotation and helper teardown instead.
  local rev_ok, rev_err = true, nil
  if state.token and state.monotonic_ms() < state.monotonic_expiry
    and type(state.send_revoke) == 'function' and state.endpoint then
    rev_ok, rev_err = state.send_revoke({
      endpoint = state.endpoint,
      grant_file = state.grant_file,
      generation = state.generation,
    })
  end
  local clear_ok, clear_err = clear_grant_file()
  if not clear_ok and rev_ok then
    rev_ok, rev_err = clear_ok, clear_err
  end
  state.generation = state.generation + 1
  state.token = nil
  state.expires_at_ms = 0
  state.monotonic_expiry = 0
  if type(state.stop_helper) == 'function' and state.helper then
    local ok, stop_err = state.stop_helper(state.helper)
    state.helper = nil
    if not ok and rev_ok then
      rev_ok, rev_err = ok, stop_err
    end
  end
  if not rev_ok then
    state.last_error = tostring(rev_err)
    state.notify('strdl.nvim muted runtime revocation failed: ' .. state.last_error,
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false, state.last_error
  end
  state.last_error = nil
  return true, nil
end

--- Revoke a grant automatically once its absolute TTL has elapsed.
---@return boolean True when a grant was active and expired.
---@private
local function expire_if_needed()
  if state.token and state.monotonic_ms() >= state.monotonic_expiry then
    M.revoke()
    return true
  end
  return false
end

--- Report the observable runtime grant state without exposing the token.
---@return table Snapshot with `enabled`, `endpoint`, `granted`, `generation`,
---   `expires_at_ms` and `last_error`.
function M.status()
  expire_if_needed()
  return {
    enabled = state.enabled,
    endpoint = state.endpoint,
    granted = state.token ~= nil,
    generation = state.generation,
    expires_at_ms = state.expires_at_ms,
    last_error = state.last_error,
  }
end

return M
