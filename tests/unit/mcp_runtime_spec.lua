--- Deterministic specs for the opt-in muted runtime grant lifecycle.
--
-- Covers config validation, 256-bit token generation, `0600` grant in a
-- `0700` directory, absolute TTL, revocation with helper teardown and token
-- secrecy. A fake helper replaces the dedicated muted Chromium process; no
-- browser, listener, network or MCP binary is involved.
---@module 'tests.unit.mcp_runtime_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.mcp_runtime')

local notices = {}
--- Capture warnings emitted by the grant manager during specs.
---@param message any Notification text.
---@param _level number|nil Vim log level.
---@param _opts table|nil Notification options.
---@return nil Nothing; the notification is only recorded.
---@private
rawset(vim, 'notify', function(message, _level, _opts)
  notices[#notices + 1] = tostring(message)
end)

--- Build fake helper seams that record starts, stops and revocations.
---@return table Captured call log for assertions.
---@return table Seams that replace start, stop and revoke primitives.
---@private
local function fake_helper()
  local log = { starts = {}, stops = {}, revokes = {}, fail_start = false }
  return log, {
    start_helper = function(params)
      log.starts[#log.starts + 1] = params
      if log.fail_start then
        return false, 'fake spawn failure'
      end
      return true, { pid = 4242 }
    end,
    stop_helper = function(handle)
      log.stops[#log.stops + 1] = handle
      return true, nil
    end,
    send_revoke = function(params)
      log.revokes[#log.revokes + 1] = params
      return true, nil
    end,
  }
end

--- Read and JSON-decode the private grant file.
---@param path string Grant file path from `runtime.status()`.
---@return table Decoded grant payload.
---@private
local function read_grant(path)
  local fd = assert(vim.uv.fs_open(path, 'r', 0))
  local content = vim.uv.fs_read(fd, 4096)
  vim.uv.fs_close(fd)
  return vim.json.decode(content)
end

--- Configuration defaults and validation for `editor.mcp.runtime_eval`.
test.run('runtime_eval config is default-off and strictly validated', function()
  local ok, cfg = config.setup({ config_version = 1 })
  test.ok(ok, 'default config passes')
  test.eq(cfg.editor.mcp.runtime_eval.enable, false, 'runtime eval off by default')
  test.eq(cfg.editor.mcp.runtime_eval.endpoint, false, 'endpoint off by default')
  test.eq(cfg.editor.mcp.runtime_eval.grant_ttl_ms, 60000, 'absolute TTL bound')

  local valid, errs = config.setup({
    config_version = 1,
    editor = { mcp = { runtime_eval = {
      enable = true, endpoint = '127.0.0.1:43210', grant_ttl_ms = 30000,
      max_events = 100, max_ms = 1500,
    } } },
  })
  test.ok(valid, 'valid runtime_eval config: ' .. table.concat(errs or {}, '; '))

  local invalid, bad = config.setup({
    config_version = 1,
    editor = { mcp = { runtime_eval = {
      endpoint = 'http://localhost:43210', grant_ttl_ms = 120000,
      max_events = 500, max_ms = 9000,
    } } },
  })
  test.eq(invalid, false, 'invalid runtime_eval config rejected')
  test.ok(vim.tbl_contains(bad, 'editor.mcp.runtime_eval.endpoint must be 127.0.0.1:<port>'),
    'endpoint grammar error listed')
  test.ok(vim.tbl_contains(bad, 'editor.mcp.runtime_eval.grant_ttl_ms must be 1..60000'),
    'TTL error listed')
  test.ok(vim.tbl_contains(bad, 'editor.mcp.runtime_eval.max_events must be 1..200'),
    'event cap error listed')
  test.ok(vim.tbl_contains(bad, 'editor.mcp.runtime_eval.max_ms must be 1..5000'),
    'timeout cap error listed')
end)

--- Grant creation, private file permissions, absolute TTL and revocation.
test.run('grant issues a private 256-bit token and revoke clears it', function()
  local log, seams = fake_helper()
  notices = {}
  runtime.setup({
    enable = true, endpoint = '127.0.0.1:43210', grant_ttl_ms = 60000,
  }, seams)
  test.eq(runtime.status().granted, false, 'no grant before command')

  local ok, status = runtime.grant()
  test.eq(ok, true, 'grant issued')
  test.eq(status.granted, true, 'status reports granted')
  test.eq(status.endpoint, '127.0.0.1:43210', 'endpoint reported')
  test.eq(#log.starts, 1, 'helper started once')
  test.eq(status.token, nil, 'status never exposes token')
  local grant_path = status.expires_at_ms and vim.fn.stdpath('run')
    .. '/strdl-mcp-runtime/grant.json'
  test.ok(grant_path, 'grant path derived')
  local payload = read_grant(grant_path)
  test.eq(#payload.token, 64, '256-bit hex token')
  test.ok(payload.token:match('^[0-9a-f]+$') ~= nil, 'token is hex')
  test.eq(payload.generation, 1, 'generation epoch starts at 1')
  test.eq(payload.expires_at_ms - status.expires_at_ms, 0, 'absolute expiry recorded')
  test.eq(vim.uv.fs_stat(grant_path).mode % 512, 384, 'grant mode is 0600')
  local dir = vim.fn.stdpath('run') .. '/strdl-mcp-runtime'
  test.eq(vim.uv.fs_stat(dir).mode % 512, 448, 'grant dir mode is 0700')

  local revoked, reason = runtime.revoke()
  test.eq(revoked, true, 'revoke succeeded: ' .. tostring(reason))
  test.eq(#log.revokes, 1, 'revoke control sent')
  test.eq(#log.stops, 1, 'helper stopped')
  test.eq(read_grant(grant_path).token, nil, 'token cleared from file')
  test.eq(runtime.status().generation, 2, 'generation advanced')
  test.eq(#notices, 0, 'no warnings on success')
end)

--- Failure paths must be explicit, never silent.
test.run('disabled config and helper failure refuse grants loudly', function()
  local log, seams = fake_helper()
  notices = {}
  runtime.setup({ enable = false, endpoint = false }, seams)
  local ok, reason = runtime.grant()
  test.eq(ok, false, 'disabled grant refused')
  test.ok(tostring(reason):find('required', 1, true), 'explicit disabled reason')

  runtime.setup({ enable = true, endpoint = '127.0.0.1:43211' }, seams)
  log.fail_start = true
  ok, reason = runtime.grant()
  test.eq(ok, false, 'helper failure refused')
  test.ok(tostring(reason):find('fake spawn failure', 1, true), 'explicit spawn reason')
  test.eq(runtime.status().granted, false, 'no dangling grant')
  test.ok(#notices >= 1, 'failure notified')
end)

--- Revocation must authenticate before the grant file is cleared, and the
--- absolute expiry must stay within the accepted 60 s bound.
test.run('revoke authenticates against a live grant and TTL is subsecond-accurate', function()
  local log, seams = fake_helper()
  local grant_path = vim.fn.stdpath('run') .. '/strdl-mcp-runtime/grant.json'
  local seen_at_revoke = nil
  seams.send_revoke = function(params)
    seen_at_revoke = read_grant(grant_path)
    log.revokes[#log.revokes + 1] = params
    return true, nil
  end
  notices = {}
  runtime.setup({ enable = true, endpoint = '127.0.0.1:43212',
    grant_ttl_ms = 60000 }, seams)
  local before = os.time() * 1000
  local ok, status = runtime.grant()
  test.eq(ok, true, 'grant issued')
  local ttl = status.expires_at_ms - before
  test.ok(ttl <= 60000, 'absolute TTL within 60000 ms: ' .. tostring(ttl))
  test.ok(ttl > 58000, 'TTL not prematurely clipped: ' .. tostring(ttl))

  local revoked, reason = runtime.revoke()
  test.eq(revoked, true, 'revoke succeeded: ' .. tostring(reason))
  test.eq(seen_at_revoke and #seen_at_revoke.token, 64,
    'grant token still present when revoke control is sent')
  test.eq(seen_at_revoke and seen_at_revoke.generation, 1,
    'pre-revoke generation authenticated')
  test.eq(read_grant(grant_path).token, nil, 'token cleared after revoke')
end)

--- Strict endpoint grammar rejects port 0, ports above 65535 and leading zeros.
test.run('runtime_eval rejects malformed loopback ports', function()
  local invalid, bad = config.setup({
    config_version = 1,
    editor = { mcp = { runtime_eval = {
      enable = true, endpoint = '127.0.0.1:0',
    } } },
  })
  test.eq(invalid, false, 'port 0 rejected')
  test.ok(vim.tbl_contains(bad or {},
    'editor.mcp.runtime_eval.endpoint must be 127.0.0.1:<port>'), 'port 0 error listed')
  local invalid2 = config.setup({
    config_version = 1,
    editor = { mcp = { runtime_eval = {
      enable = true, endpoint = '127.0.0.1:99999',
    } } },
  })
  test.eq(invalid2, false, 'port 99999 rejected')
end)

--- Automatic TTL expiry must skip the listener revoke control (which would
--- reject the expired grant) while still clearing state and stopping the helper
--- without emitting a spurious revocation warning.
test.run('automatic TTL expiry cleans up without a spurious revoke failure', function()
  local log, seams = fake_helper()
  seams.send_revoke = function(params)
    log.revokes[#log.revokes + 1] = params
    return false, 'token_expired'
  end
  notices = {}
  runtime.setup({ enable = true, endpoint = '127.0.0.1:43213',
    grant_ttl_ms = 20 }, seams)
  local ok = runtime.grant()
  test.eq(ok, true, 'short-lived grant issued')
  vim.uv.sleep(40)
  local status = runtime.status()
  test.eq(status.granted, false, 'expired grant cleared')
  test.eq(status.last_error, nil, 'no expiry error recorded')
  test.eq(#log.revokes, 0, 'no revoke control sent after expiry')
  test.eq(#log.stops, 1, 'helper stopped on expiry')
  for _, message in ipairs(notices) do
    test.ok(not message:find('revocation failed', 1, true),
      'no spurious revocation warning: ' .. message)
  end
end)

--- Direct renewal after TTL expiry must rotate the stale listener before
--- starting a new one; otherwise start_helper fails with EADDRINUSE.
test.run('direct grant after TTL expiry rotates the stale listener', function()
  local log, seams = fake_helper()
  local grant_path = vim.fn.stdpath('run') .. '/strdl-mcp-runtime/grant.json'
  notices = {}
  runtime.setup({ enable = true, endpoint = '127.0.0.1:43214',
    grant_ttl_ms = 20 }, seams)
  local ok = runtime.grant()
  test.eq(ok, true, 'initial short-lived grant issued')
  local first = read_grant(grant_path)
  vim.uv.sleep(40)
  local renewed, status = runtime.grant()
  test.eq(renewed, true, 'direct renewal succeeds without status()')
  test.eq(#log.stops, 1, 'stale helper stopped before renewal')
  test.eq(#log.starts, 2, 'new helper started')
  test.ok(status.generation > first.generation, 'generation advanced')
  test.ok(read_grant(grant_path).token ~= first.token, 'token rotated')
  test.eq(#notices, 0, 'no warnings on renewal')
end)

test.finish()
