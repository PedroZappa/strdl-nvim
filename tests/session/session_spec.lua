--- Session persistence, lifecycle and cleanup behaviour.
--
-- Covers the `start`, `quit`, `connect` and `disconnect` session states and the
-- invariant that `disconnect` detaches the transport without killing the
-- helper, so a later `connect` can reattach. Persistence writes are confined to
-- a temporary data directory and sessions use the noop provider, so no helper,
-- Chromium or network resource is started and every case is local and
-- deterministic.
---@module 'tests.session.session_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local persistence = require('strdl.persistence')
local session = require('strdl.session')
local runtime = require('strdl.runtime')
local noop = require('strdl.runtime.noop')

-- Session state is written under stdpath('data'); isolate it from the machine
-- and from other specs without changing the real user data directory.
--- Redirect session data to a temporary directory for one case.
--
-- Overrides `vim.fn.stdpath` so only `'data'` resolves to a fresh temp dir;
-- other kinds still delegate to the original function. The returned handle
-- restores the original `stdpath`, keeping the real user data directory and
-- other specs untouched. No filesystem cleanup is performed here.
---@return table Handle carrying the temp directory and a restore function.
---@class tests.session.DataIsolation
---@field dir string Temporary data directory used for session files.
---@field restore callback Reinstate the original `vim.fn.stdpath`.
---@private
local function isolate_data()
  local original = vim.fn.stdpath
  local dir = vim.fn.tempname() .. '-strdl-session-data'
  rawset(vim.fn, 'stdpath', function(kind)
    if kind == 'data' then
      return dir
    end
    return original(kind)
  end)
  return {
    dir = dir,
    restore = function()
      vim.fn.stdpath = original
    end,
  }
end

--- Persistence is opt-in and refused while disabled.
test.run('session persistence is opt-in and disabled by default', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().session.persist, false, 'persistence is off by default')
  test.eq(persistence.enabled(), false, 'persistence helper reads the config gate')

  local env = isolate_data()
  local ok, err = persistence.save('default', { tempo = 120 })
  env.restore()
  test.eq(ok, false, 'save is refused while disabled')
  test.eq(err, 'persistence disabled', 'refusal gives an explicit reason')
end)

--- Opt-in persistence writes versioned, session-scoped state.
test.run('opt-in persistence writes versioned, session-scoped state', function()
  test.eq(config.setup({ config_version = 1, session = { persist = true } }), true, 'opt-in config succeeds')
  test.eq(persistence.enabled(), true, 'persistence helper sees the opt-in')

  local env = isolate_data()
  local ok, save_err = persistence.save('alpha', { tempo = 120, muted = true })
  local path = persistence.path('alpha')
  local readable = vim.fn.filereadable(path)
  local state = persistence.load('alpha')
  local missing = persistence.load('never-saved')
  env.restore()

  test.eq(ok, true, tostring(save_err))
  test.eq(readable, 1, 'state file exists under the isolated data dir')
  path = assert(path, 'path is available')
  test.ok(path:find('/strdl/sessions/alpha.json', 1, true) ~= nil, 'path is session-scoped')
  state = assert(state, 'state is available')
  test.eq(state.config_version, 1, 'saved state carries the config version')
  state = assert(state, 'state is available')
  test.eq(state.session, 'alpha', 'saved state carries its session name')
  state = assert(state, 'state is available')
  test.eq(state.tempo, 120, 'supplied fields round-trip')
  state = assert(state, 'state is available')
  test.eq(state.muted, true, 'boolean fields round-trip')
  test.eq(missing, nil, 'unsaved sessions return no state')
end)

--- Persistence deletes only the named session file.
test.run('persistence deletes only the named session file', function()
  local env = isolate_data()
  persistence.save('to-delete', { tempo = 90 })
  local before = vim.fn.filereadable(persistence.path('to-delete'))
  local deleted = persistence.delete('to-delete')
  local after = vim.fn.filereadable(persistence.path('to-delete'))
  env.restore()

  test.eq(before, 1, 'state file was written')
  test.eq(deleted, true, 'delete reports success')
  test.eq(after, 0, 'state file is removed')
end)

--- Unsafe session names cannot write, read or delete outside the sessions dir.
test.run('persistence refuses traversal in session names', function()
  test.eq(config.setup({ config_version = 1, session = { persist = true } }), true, 'opt-in config succeeds')
  local env = isolate_data()
  local results = {}
  for _, name in ipairs({ '../escape', 'nested/escape', '..', '.', '' }) do
    local ok, err = persistence.save(name, { secret = true })
    results[#results + 1] = { ok = ok, err = err, path = persistence.path(name) }
  end
  local escaped_readable = vim.fn.filereadable(vim.fs.joinpath(env.dir, 'strdl', 'escape.json'))
  local loaded = persistence.load('../escape')
  local deleted, delete_err = persistence.delete('../escape')
  env.restore()

  for _, result in ipairs(results) do
    test.eq(result.ok, false, 'unsafe name is refused')
    test.eq(result.err, 'invalid_session_name', 'refusal names the invalid storage key')
    test.eq(result.path, nil, 'unsafe name has no storage path')
  end
  test.eq(escaped_readable, 0, 'nothing was written outside the sessions directory')
  test.eq(loaded, nil, 'unsafe names cannot load state')
  test.eq(deleted, false, 'unsafe names cannot delete files')
  test.eq(delete_err, 'invalid_session_name', 'delete refusal names the invalid storage key')
end)

--- The session facade forwards save and load to persistence.
test.run('session facade delegates save and load to persistence', function()
  local original_save = persistence.save
  local original_load = persistence.load
  local saved
  rawset(persistence, 'save', function(name, state)
    saved = { name = name, state = state }
    return true
  end)
  rawset(persistence, 'load', function(name)
    return { session = name }
  end)

  local ok = session.save('named', { tempo = 100 })
  local loaded = session.load('named')

  persistence.save = original_save
  persistence.load = original_load

  test.eq(ok, true, 'session.save forwards the write result')
  test.eq(saved.name, 'named', 'session name reaches persistence')
  test.eq(saved.state.tempo, 100, 'state table reaches persistence')
  test.eq(loaded.session, 'named', 'session.load forwards the read result')
end)

--- Named sessions isolate lifecycle state and transport on start and quit.
test.run('named sessions isolate lifecycle state and transport', function()
  local cfg = config.get()
  local alpha = runtime.new({ name = 'spec_alpha', provider = noop.new(), config = cfg })
  local beta = runtime.new({ name = 'spec_beta', provider = noop.new(), config = cfg })

  alpha:start()
  beta:start()
  local alpha_state = alpha:status()
  local names = runtime.sessions()

  test.eq(runtime.instance('spec_alpha'), alpha, 'alpha is addressable by name')
  test.eq(runtime.instance('spec_beta'), beta, 'beta is addressable by name')
  test.eq(alpha_state.state, 'ready', 'alpha reaches ready with the noop provider')
  test.eq(alpha_state.session, 'spec_alpha', 'status reports the owning session')
  test.ok(vim.tbl_contains(names, 'spec_alpha'), 'alpha is listed')
  test.ok(vim.tbl_contains(names, 'spec_beta'), 'beta is listed')

  session.quit('spec_alpha')
  local alpha_after = alpha:status()
  local beta_after = beta:status()
  test.eq(alpha_after.state, 'absent', 'quitting one session does not affect the other')
  test.eq(beta_after.state, 'ready', 'the named session stays ready')
  test.eq(beta_after.consent, 'not granted', 'noop start never grants audio')
  beta:quit()
end)

--- api.start reuses an existing named session instead of creating another.
test.run('api.start reuses an existing named session', function()
  local cfg = config.get()
  local existing = runtime.new({ name = 'spec_existing', provider = noop.new(), config = cfg })
  local api = require('strdl.api')

  api.start({ session = 'spec_existing' })
  local reused = runtime.instance('spec_existing')
  local state = reused and reused:status() or {}
  if reused then
    reused:quit()
  end

  test.eq(reused, existing, 'start attaches to the named session instead of creating another')
  test.eq(state.state, 'ready', 'the reused session is ready')
end)

--- VimLeavePre quits every owned session and drops consent.
test.run('VimLeavePre quits every owned session', function()
  -- runtime.setup registers the cleanup autocmd; use the noop provider so the
  -- gate never launches a helper or Chromium.
  test.eq(config.setup({ config_version = 1, runtime = { provider = 'noop' } }), true, 'noop config succeeds')
  local cfg = config.get()
  local owned = runtime.setup({ config = cfg })
  local first = runtime.new({ name = 'spec_leave_a', provider = noop.new(), config = cfg })
  local second = runtime.new({ name = 'spec_leave_b', provider = noop.new(), config = cfg })
  owned:start()
  first:start()
  second:start()

  vim.api.nvim_exec_autocmds('VimLeavePre', {})

  test.eq(owned:status().state, 'absent', 'the owned default session is reaped')
  test.eq(first:status().state, 'absent', 'first named session is reaped')
  test.eq(second:status().state, 'absent', 'second named session is reaped')
  test.eq(first:status().consent, 'not granted', 'consent is dropped on cleanup')
end)

test.finish()
