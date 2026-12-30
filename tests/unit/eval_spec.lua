--- Deterministic unit spec for the evaluation subsystem of strdl.nvim.
--
-- Exercises explicit-`bufnr` evaluation, scope resolution, safety refusals,
-- the `latest` in-flight policy, bounded history and auto-eval semantics
-- through a fake runtime adapter. No-argument eval means whole `buffer`, and
-- auto-eval is `refresh_only` and never autostarts a set. Runs locally with no
-- real browser, LSP server, network access or telemetry.
---@module 'tests.unit.eval_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local eval = require('strdl.eval')
local ts = require('strdl.ts')
local ui = require('strdl.ui')

--- Build a fake runtime adapter that records evaluation requests.
--
-- Returns an adapter implementing the runtime provider contract with no real
-- helper process. When `deferred` is true, evaluate callbacks are parked in the
-- returned `pending` list instead of completing immediately, so tests can drive
-- in-flight and supersession behaviour deterministically.
---@param deferred boolean|nil Whether to defer evaluate callbacks.
---@return table The fake adapter.
---@return table Request records holding `code` and a deep-copied `meta`.
---@return table Pending deferred callbacks in arrival order.
---@private
local function make_adapter(deferred)
  local requests = {}
  local pending = {}
  local adapter = {
    name = 'fake-eval',
    hello = function(callback)
      callback(nil, {
        helper_version = 'fake-eval',
        protocol_version = 'strdl/1',
        capabilities = {},
      })
    end,
    consent = function(_, callback)
      callback(nil, { granted = true, scope = 'session' })
    end,
    connect = function(_, callback)
      callback(nil, { state = 'ready' })
    end,
    disconnect = function(callback)
      callback(nil, { state = 'disconnected' })
    end,
    evaluate = function(code, meta, callback)
      requests[#requests + 1] = { code = code, meta = vim.deepcopy(meta) }
      if deferred then
        pending[#pending + 1] = callback
      else
        callback(nil, { ok = true, latency_ms = 0 })
      end
    end,
    stop = function(callback) callback(nil, {}) end,
    pause = function(callback) callback(nil, {}) end,
    hush = function(callback) callback(nil, {}) end,
    tempo = function(_, callback) callback(nil, {}) end,
    mute = function(_, callback) callback(nil, {}) end,
    logs = function(callback) callback(nil, { entries = {} }) end,
    status = function() return { state = 'ready' } end,
    subscribe_events = function() return function() end end,
    quit = function(callback) callback(nil, { state = 'absent' }) end,
  }
  return adapter, requests, pending
end

--- Configure config, Tree-sitter, evaluation and a ready fake session.
--
-- Applies `config_version = 1` with a custom provider, optionally applies
-- runtime overrides, resets evaluation state, then starts the fake session and
-- grants explicit autoplay consent before each scenario.
---@param adapter table Fake runtime adapter from `make_adapter`.
---@param runtime_overrides table|nil Extra keys merged into `runtime` config.
---@return table The resolved configuration.
---@return table The ready, consented fake session.
---@private
local function setup_runtime(adapter, runtime_overrides)
  local opts = {
    config_version = 1,
    runtime = { provider = 'custom', adapter = adapter },
  }
  for key, value in pairs(runtime_overrides or {}) do
    opts.runtime[key] = value
  end

  local ok, cfg = config.setup(opts)
  test.eq(ok, true, 'config setup succeeds')
  ts.setup(cfg)
  eval._reset()
  local session = runtime.setup({ config = cfg, adapter = adapter })
  eval.setup(cfg)

  local start_err
  session:start(function(err)
    start_err = err
  end)
  test.eq(start_err, nil, 'fake session reaches ready')

  local consent_err
  session:grant_autoplay(function(err)
    consent_err = err
  end)
  test.eq(consent_err, nil, 'fake session grants explicit consent')
  return cfg, session
end

--- Create a visible scratch buffer containing Strudel source lines.
--
-- Opens a new buffer, sets its filetype to `strudel` and fills it with the
-- supplied lines. The buffer is deliberately visible so line and selection
-- scopes can be resolved against a window.
---@param lines string[] Buffer lines to install.
---@return bufnr The new buffer number.
---@private
local function new_buffer(lines)
  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines)
  return bufnr
end

--- Record `User` autocmd payloads for the named Strdl events.
--
-- Registers one autocmd per name and deep-copies each event's `data` table so
-- later mutations cannot affect the captured snapshot.
---@param names string[] Event names to observe, e.g. `StrdlEvalPre`.
---@return table Map of event name to captured payload arrays.
---@return callback Cleanup closure that deletes all registered autocmds.
---@private
local function capture_events(names)
  local captured = {}
  local ids = {}
  for _, name in ipairs(names) do
    captured[name] = {}
    ids[#ids + 1] = vim.api.nvim_create_autocmd('User', {
      pattern = name,
      callback = function(args)
        captured[name][#captured[name] + 1] = vim.deepcopy(args.data)
      end,
    })
  end
  return captured, function()
    for _, id in ipairs(ids) do
      pcall(vim.api.nvim_del_autocmd, id)
    end
  end
end

--- Complete the oldest deferred provider callback.
--
-- Pops the first callback from `pending` and invokes it with the supplied
-- `(err, result)` pair. Does nothing when the list is empty.
---@param pending table Array of deferred callbacks.
---@param err table|nil Error forwarded to the callback.
---@param result table|nil Result forwarded to the callback.
---@private
---@return nil Nothing; the function acts through side effects.
local function resolve_pending(pending, err, result)
  local callback = table.remove(pending, 1)
  if callback then
    callback(err, result)
  end
end

--- Run a function with `vim.notify` stubbed and collect its messages.
--
-- Replaces `vim.notify` for the duration of `fn`, restores the original even on
-- error and re-raises any error after restoring, so tests can assert non-modal
-- notices without printing them.
---@param fn callback Body to execute with notifications captured.
---@return string[] Messages passed to `vim.notify`, in order.
---@throws Re-raises any error from `fn` after restoring `vim.notify`.
---@private
local function silence(fn)
  local original = vim.notify
  local messages = {}
  rawset(vim, 'notify', function(message)
    messages[#messages + 1] = tostring(message)
  end)
  local ok, err = pcall(fn)
  vim.notify = original
  if not ok then
    error(err)
  end
  return messages
end

--- Run a function with Tree-sitter node lookups replaced by fakes.
--
-- Stubs `ts.node_at_cursor` and the two `vim.treesitter` text/range helpers to
-- describe a synthetic identifier and parent, then restores them after `fn`
-- finishes or raises. This tests node-scope evaluation without a real parser or
-- buffer cursor.
---@param text string Text returned for the parent node.
---@param fn callback Body to execute with the fake nodes in place.
---@param opts table|nil Node text, parent type and start/end row/column overrides.
---@throws Re-raises any error from `fn` after restoring every stub.
---@private
---@return nil Nothing; the function acts through side effects.
local function with_fake_node(text, fn, opts)
  opts = opts or {}
  local original_node = ts.node_at_cursor
  local original_range = vim.treesitter.get_node_range
  local original_text = vim.treesitter.get_node_text
  local start_row = opts.start_row or 1
  local start_col = opts.start_col or 0
  local end_row = opts.end_row or start_row
  local end_col = opts.end_col or 9
  local parent = {
    type = function() return opts.parent_type or 'expression_statement' end,
    range = function() return start_row, start_col, end_row, end_col end,
  }
  local node = {
    type = function() return 'identifier' end,
    parent = function() return parent end,
    range = function() return start_row, start_col, end_row, end_col end,
  }
  rawset(ts, 'node_at_cursor', function() return node end)
  rawset(vim.treesitter, 'get_node_range', function(value) return value:range() end)
  rawset(vim.treesitter, 'get_node_text', function(value)
    if value == parent then
      return text
    end
    if value == node then
      return opts.node_text or 'note("bd")'
    end
    return ''
  end)

  local ok, err = pcall(fn)

  ts.node_at_cursor = original_node
  vim.treesitter.get_node_range = original_range
  vim.treesitter.get_node_text = original_text
  if not ok then
    error(err)
  end
end

--- Build a userdata node with the given Tree-sitter-style methods.
---
--- Real Neovim Tree-sitter nodes are userdata, while older test doubles used
--- plain tables. Using `newproxy` on LuaJIT lets deterministic specs exercise
--- the real userdata path without installing a parser binary.
---@param methods table Method table installed as the node metatable index.
---@return userdata|nil Fake Tree-sitter node, or nil without `newproxy`.
---@private
local function fake_userdata(methods)
  if type(newproxy) ~= 'function' then
    return nil
  end
  local value = newproxy(true)
  getmetatable(value).__index = methods
  return value
end

--- Run `fn` with a userdata Tree-sitter cursor node chain.
---@param chain table[] Outer-to-inner node descriptors with `type` and range.
---@param fn callback Body to run with the stubbed cursor node.
---@return nil Nothing; the function acts through side effects.
---@throws Re-raises any error from `fn` after restoring the stubs.
---@private
local function with_userdata_nodes(chain, fn)
  local original_node = ts.node_at_cursor
  local original_range = vim.treesitter.get_node_range
  local original_text = vim.treesitter.get_node_text
  local built = {}
  for index = 1, #chain do
    local desc = chain[index]
    local parent = built[#built]
    local node = fake_userdata({
      type = function() return desc.kind end,
      range = function() return desc.sr, desc.sc, desc.er, desc.ec end,
      parent = function() return parent end,
    })
    built[#built + 1] = node
    if index == #chain then
      rawset(ts, 'node_at_cursor', function() return node end)
    end
  end
  rawset(vim.treesitter, 'get_node_range', function(value)
    return value:range()
  end)
  rawset(vim.treesitter, 'get_node_text', function()
    return ''
  end)
  local ok, err = pcall(fn)
  ts.node_at_cursor = original_node
  vim.treesitter.get_node_range = original_range
  vim.treesitter.get_node_text = original_text
  if not ok then
    error(err)
  end
end

--- Build a fake mini syntax tree and stub the parser root and node text.
---@param fn callback Body to run with the fake tree.
---@param opts table|nil Node text overrides.
---@throws Re-raises any error from `fn` after restoring the stubs.
---@private
---@return nil Nothing; the function acts through side effects.
local function with_fake_mini_root(fn, opts)
  opts = opts or {}
  local first = {
    kind = 'mini_step', text = opts.first or 'c4',
    sr = 0, sc = 6, er = 0, ec = 8, children = {},
  }
  local second = {
    kind = 'mini_step', text = opts.second or 'e4',
    sr = 0, sc = 9, er = 0, ec = 11, children = {},
  }
  local root = {
    kind = 'string', children = { first, second },
    sr = 0, sc = 5, er = 0, ec = 12,
  }
  for _, value in ipairs({ first, second, root }) do
    value.type = function() return value.kind end
    value.range = function() return value.sr, value.sc, value.er, value.ec end
    value.named_child_count = function() return #value.children end
    value.named_child = function(_, index) return value.children[index + 1] end
  end
  local original_root = ts.root
  local original_text = vim.treesitter.get_node_text
  rawset(ts, 'root', function() return root end)
  rawset(vim.treesitter, 'get_node_text', function(node)
    return type(node.text) == 'string' and node.text or ''
  end)
  local ok, err = pcall(fn)
  ts.root = original_root
  vim.treesitter.get_node_text = original_text
  if not ok then
    error(err)
  end
end

test.run('no-argument eval uses whole buffer with should_hush true', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'const x = 1', 'note("bd")' })
  local captured, cleanup = capture_events({ 'StrdlEvalPre', 'StrdlEvalPost' })

  local err, result
  eval.eval({ bufnr = bufnr }, function(e, r)
    err, result = e, r
  end)
  cleanup()

  test.eq(err, nil, 'eval succeeds')
  test.eq(result.ok, true, 'provider result is forwarded')
  test.eq(#requests, 1, 'one provider request')
  test.eq(requests[1].code, 'const x = 1\nnote("bd")', 'whole buffer sent')
  test.eq(requests[1].meta.scope, 'buffer', 'resolved scope is buffer')
  test.eq(requests[1].meta.should_hush, true, 'buffer eval hushes named patterns')
  test.eq(requests[1].meta.bufnr, bufnr, 'explicit bufnr forwarded')
  test.eq(requests[1].meta.autostart, true, 'explicit eval may autostart')
  test.eq(#captured.StrdlEvalPre, 1, 'one eval pre event')
  test.eq(captured.StrdlEvalPre[1].version, 'strdl/1', 'pre event carries version')
  test.eq(captured.StrdlEvalPre[1].code, requests[1].code, 'pre payload matches sent code')
  test.eq(#captured.StrdlEvalPost, 1, 'one eval post event')
  test.eq(captured.StrdlEvalPost[1].version, 'strdl/1', 'post event carries version')
  test.eq(captured.StrdlEvalPost[1].ok, true, 'post reports success')
  ui.clear_all()
end)

test.run('fragment composition includes definitions and preserves labels', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'const x = 1', '$: note("bd")', 'note(x)' })

  with_fake_node('$: note("bd")', function()
    eval.eval({ scope = 'node', bufnr = bufnr })
  end, { parent_type = 'labeled_statement', end_col = 12 })

  test.eq(#requests, 1, 'one fragment request')
  test.eq(requests[1].code, 'const x = 1\n$: note("bd")', 'definition and label included once')
  test.eq(requests[1].meta.scope, 'node', 'node scope preserved')
  test.eq(requests[1].meta.should_hush, false, 'fragment eval does not hush named patterns')
  test.eq(requests[1].meta.fragment_context, 'definitions', 'fragment context forwarded')
  ui.clear_all()
end)

test.run('mini scope targets one node without mutating the buffer', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'note("c4 e4")' })
  local before = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

  with_fake_mini_root(function()
    eval.eval({ scope = 'mini', mini = { kind = 'step', index = 2 }, bufnr = bufnr })
  end)

  test.eq(#requests, 1, 'one fragment request')
  test.eq(requests[1].code, 'e4', 'the selected step is sent')
  test.eq(requests[1].meta.scope, 'mini', 'mini scope preserved')
  test.eq(requests[1].meta.should_hush, false, 'mini fragment keeps hush policy')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n'),
    table.concat(before, '\n'), 'the buffer text is unchanged')
  ui.clear_all()
end)

test.run('mini scope refuses absent nodes and malformed selectors', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'note("c4 e4")' })

  local absent_err
  with_fake_mini_root(function()
    eval.eval({ scope = 'mini', mini = { kind = 'euclidean' }, bufnr = bufnr },
      function(err) absent_err = err end)
  end)
  test.eq(absent_err and absent_err.code, 'mini_unavailable', 'absent node is refused')
  test.eq(#requests, 0, 'no eval was dispatched for an absent node')

  local invalid_err
  eval.eval({ scope = 'mini', mini = false, bufnr = bufnr },
    function(err) invalid_err = err end)
  test.eq(invalid_err and invalid_err.code, 'mini_invalid', 'malformed selector is refused')
  test.eq(#requests, 0, 'no eval was dispatched for a malformed selector')
  ui.clear_all()
end)

test.run('unsafe fragment falls back to whole buffer and logs a refusal', function()
  local adapter, requests = make_adapter(false)
  local _, session = setup_runtime(adapter)
  local bufnr = new_buffer({ 'const x = {', '  a: 1,', '}', 'note("bd")' })

  local messages = silence(function()
    with_fake_node('note("bd"', function()
      eval.eval({ scope = 'node', bufnr = bufnr, fragment_context = 'none' })
    end)
  end)

  test.eq(#requests, 1, 'one provider request after fallback')
  test.eq(requests[1].code, 'const x = {\n  a: 1,\n}\nnote("bd")', 'unsafe fragment fell back to whole buffer')
  test.eq(requests[1].meta.should_hush, true, 'fallback uses buffer hush policy')
  test.ok(#messages > 0 and messages[1]:find('Unsafe fragment', 1, true), 'non-modal fallback notice emitted')

  local found = false
  for _, entry in ipairs(session:local_logs()) do
    if type(entry.data) == 'table' and entry.data.kind == 'safety_refusal' then
      found = true
    end
  end
  test.eq(found, true, 'structured safety refusal logged')
  ui.clear_all()
end)

test.run('size and parse safety refuse evaluation until overridden', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'const x = (' })

  local err
  silence(function()
    eval.eval({ bufnr = bufnr }, function(e)
      err = e
    end)
  end)
  test.eq(err and err.code, 'parse_unsafe', 'parse refusal code')
  test.eq(#requests, 0, 'unsafe code never reaches provider')

  local override_err
  eval.eval({ bufnr = bufnr, override_safety = true }, function(e)
    override_err = e
  end)
  test.eq(override_err, nil, 'explicit override succeeds')
  test.eq(#requests, 1, 'override reaches provider')
  ui.clear_all()
end)

test.run('latest eval wins without concurrent provider evaluation', function()
  local adapter, requests, pending = make_adapter(true)
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'note("bd")' })

  local first_err, second_err
  eval.eval({ bufnr = bufnr }, function(err)
    first_err = err
  end)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, { 'note("hh")' })
  eval.eval({ bufnr = bufnr }, function(err)
    second_err = err
  end)

  test.eq(#requests, 1, 'second request waits for the first')
  test.eq(first_err and first_err.code, 'eval_superseded', 'older eval superseded once')
  test.eq(second_err, nil, 'second callback not called early')

  local first_provider_callback = pending[1]
  resolve_pending(pending, nil, { ok = true, latency_ms = 1 })
  test.eq(#requests, 2, 'newest request starts after first response')
  test.eq(requests[2].code, 'note("hh")', 'newest code sent')
  first_provider_callback(nil, { ok = true, latency_ms = 99 })
  test.eq(#requests, 2, 'late superseded response is ignored')

  resolve_pending(pending, nil, { ok = true, latency_ms = 2 })
  test.eq(second_err, nil, 'latest eval succeeds')
  local entries = eval.history({})
  test.eq(#entries, 2, 'both attempts recorded')
  test.eq(entries[1].success, false, 'superseded attempt recorded as failed')
  test.eq(entries[2].success, true, 'latest attempt recorded as success')
  ui.clear_all()
end)

test.run('history is bounded and code is gated by debug.include_code', function()
  local adapter = make_adapter(false)
  setup_runtime(adapter, { history = { max_entries = 2 } })
  local bufnr = new_buffer({ 'note("bd")' })

  for index = 1, 3 do
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, { 'note("bd' .. index .. '")' })
    eval.eval({ bufnr = bufnr })
  end

  local entries = eval.history({ limit = 10 })
  test.eq(#entries, 2, 'history capped at configured maximum')
  test.eq(entries[1].code, nil, 'code hidden by default')
  test.eq(entries[1].code_length > 0, true, 'hidden code length retained')
  test.eq(entries[2].code, nil, 'newest entry also hides code')

  config.setup({
    config_version = 1,
    debug = { include_code = true },
    runtime = { provider = 'custom', adapter = adapter, history = { max_entries = 2 } },
  })
  entries = eval.history({ include_code = true })
  test.ok(type(entries[1].code) == 'string', 'debug opt-in exposes code')
  ui.clear_all()
end)

test.run('auto-eval never autostarts and is cancelled on BufLeave and FocusLost', function()
  local adapter, requests, pending = make_adapter(true)
  local cfg = setup_runtime(adapter, { auto_eval = true })
  local bufnr = new_buffer({ 'note("bd")' })
  eval.set_auto_eval(true)

  local notices = silence(function()
    eval.eval({ scope = 'auto', bufnr = bufnr, auto_eval = true })
  end)
  test.eq(requests[1].meta.autostart, false, 'auto-eval explicitly disables autostart')
  test.eq(cfg.runtime.eval.auto_eval_mode, 'refresh_only', 'refresh_only is the default mode')
  test.ok(#notices > 0 and notices[1]:find('refresh_only', 1, true), 'refresh_only skip is non-modal')

  local cancelled
  eval.eval({ scope = 'auto', bufnr = bufnr, auto_eval = true }, function(err)
    cancelled = err
  end)
  vim.api.nvim_exec_autocmds('BufLeave', { buffer = bufnr })
  test.eq(cancelled and cancelled.code, 'eval_cancelled', 'BufLeave cancels pending auto-eval')

  resolve_pending(pending, nil, { ok = true, latency_ms = 1 })
  resolve_pending(pending, nil, { ok = true, latency_ms = 1 })

  eval.eval({ scope = 'auto', bufnr = bufnr, auto_eval = true }, function(err)
    cancelled = err
  end)
  vim.api.nvim_exec_autocmds('FocusLost', {})
  test.eq(cancelled and cancelled.code, 'eval_cancelled', 'FocusLost cancels pending auto-eval')
  resolve_pending(pending, nil, { ok = true, latency_ms = 1 })
  eval.set_auto_eval(false)
  ui.clear_all()
end)

test.run('save eval uses manual semantics and can be disabled', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'note("bd")' })

  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  test.eq(#requests, 1, 'save eval runs with the default config')
  test.eq(requests[1].meta.bufnr, bufnr, 'save eval carries the explicit buffer')
  test.eq(requests[1].meta.scope, 'buffer', 'save eval uses whole-buffer scope')
  test.eq(requests[1].meta.autostart, true, 'save eval keeps consented autostart')

  eval.set_save_eval(false)
  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  test.eq(#requests, 1, 'disabled save eval stops evaluating')
  eval.set_save_eval(true)
  vim.bo[bufnr].filetype = 'lua'
  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  test.eq(#requests, 1, 'non-Strudel buffers are ignored')
  ui.clear_all()
end)

test.run('save eval failures warn instead of raising a Lua callback error', function()
  local adapter, requests = make_adapter(false)
  adapter.evaluate = function(code, meta, callback)
    requests[#requests + 1] = { code = code, meta = vim.deepcopy(meta) }
    callback({ code = 'eval_failed', message = 'hidden engine rejected pattern' })
  end
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'note("bd")' })
  local messages = silence(function()
    vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  end)
  test.eq(#requests, 1, 'save eval dispatched the failing request')
  test.ok(vim.tbl_contains(messages, 'hidden engine rejected pattern'),
    'save eval error is reported as a non-modal warning')
  ui.clear_all()
end)

test.run('config on_save installs the save eval gate', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter, { eval = { on_save = true } })
  local bufnr = new_buffer({ 'note("bd")' })
  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  test.eq(#requests, 1, 'config gate evaluates on save without a manual toggle')
  test.eq(requests[1].meta.bufnr, bufnr, 'config gate uses the saved buffer')
  ui.clear_all()
end)

test.run('save eval refreshes the sidebar like pressing R', function()
  local original_sidebar = package.loaded['strdl.sidebar']
  local refreshed = 0
  package.loaded['strdl.sidebar'] = {
    refresh = function()
      refreshed = refreshed + 1
    end,
  }
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'note("bd")' })

  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  test.eq(#requests, 1, 'save eval still runs')
  test.eq(refreshed, 1, 'the sidebar is refreshed after the save eval')

  eval.set_save_eval(false)
  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  test.eq(refreshed, 1, 'disabled save eval does not refresh the sidebar')
  eval.set_save_eval(true)
  vim.bo[bufnr].filetype = 'lua'
  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  test.eq(refreshed, 1, 'non-Strudel saves do not refresh the sidebar')

  package.loaded['strdl.sidebar'] = original_sidebar
  ui.clear_all()
end)

test.run('save eval resets visuals like :StrdlGo before evaluating', function()
  local original_visual = package.loaded['strdl.visual']
  local order = {}
  package.loaded['strdl.visual'] = {
    reset = function()
      order[#order + 1] = 'reset'
      return true
    end,
  }
  local adapter, requests = make_adapter(false)
  local original_evaluate = adapter.evaluate
  adapter.evaluate = function(code, meta, callback)
    order[#order + 1] = 'eval'
    return original_evaluate(code, meta, callback)
  end
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'note("bd")' })

  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  test.eq(#requests, 1, 'save eval still runs')
  test.eq(table.concat(order, ','), 'reset,eval', 'visuals reset before eval')

  eval.set_save_eval(false)
  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  test.eq(#order, 2, 'disabled save eval does not reset visuals')
  eval.set_save_eval(true)
  vim.bo[bufnr].filetype = 'lua'
  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = bufnr })
  test.eq(#order, 2, 'non-Strudel saves do not reset visuals')

  package.loaded['strdl.visual'] = original_visual
  ui.clear_all()
end)

test.run('explicit line and selection scopes keep the source buffer unchanged', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter)
  local bufnr = new_buffer({ 'note("bd")', 'note("hh")' })
  local before = vim.deepcopy(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true))
  local win = vim.fn.win_findbuf(bufnr)[1]
  test.ok(win ~= nil, 'buffer is visible for line scope')

  vim.api.nvim_win_set_cursor(win, { 2, 0 })
  eval.eval({ scope = 'line', bufnr = bufnr })
  test.eq(requests[1].meta.scope, 'line', 'line scope resolved')
  test.eq(requests[1].code, 'note("hh")', 'line code sent')
  test.eq(requests[1].meta.bufnr, bufnr, 'line eval carries explicit bufnr')

  vim.cmd('normal! gg0v9l' .. string.char(27))
  eval.eval({ scope = 'selection', bufnr = bufnr })
  test.eq(requests[2].meta.scope, 'selection', 'selection scope resolved')
  test.ok(requests[2].code:find('note', 1, true) ~= nil, 'selection code sent')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true), '\n'), table.concat(before, '\n'), 'evaluation never mutates the buffer')
  ui.clear_all()
end)

test.run('autostart auto-eval mode still refuses to start a set', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter, { eval = { auto_eval_mode = 'autostart' } })
  local bufnr = new_buffer({ 'note("bd")' })
  eval.set_auto_eval(true)

  silence(function()
    eval.eval({ scope = 'auto', bufnr = bufnr, auto_eval = true })
  end)
  test.eq(requests[1].meta.autostart, false, 'autostart mode cannot start a set')
  eval.set_auto_eval(false)
  ui.clear_all()
end)

test.run('stop and runtime errors cancel pending evals', function()
  local adapter, _, pending = make_adapter(true)
  local _, session = setup_runtime(adapter)
  local bufnr = new_buffer({ 'note("bd")' })
  eval.set_auto_eval(true)

  local stopped
  eval.eval({ bufnr = bufnr }, function(err)
    stopped = err
  end)
  eval.cancel_auto_eval('stop')
  test.eq(stopped and stopped.code, 'eval_cancelled', 'stop cancels the pending eval')
  test.eq(session:status().evaluating, false, 'no eval remains in flight after stop')
  resolve_pending(pending, nil, { ok = true })

  local errored
  eval.eval({ bufnr = bufnr }, function(err)
    errored = err
  end)
  vim.api.nvim_exec_autocmds('User', { pattern = 'StrdlRuntimeError' })
  test.eq(errored and errored.code, 'eval_cancelled', 'runtime error cancels the pending eval')
  resolve_pending(pending, nil, { ok = true })

  eval.set_auto_eval(false)
  ui.clear_all()
end)

test.run('eval without audio consent downgrades autostart for visual feedback', function()
  local adapter, requests = make_adapter()
  local _, session = setup_runtime(adapter)
  local bufnr = new_buffer({ 'note("c4 e4")._pianoroll()' })
  session.consent = 'not granted'
  vim.g.strdl_autoplay_granted = nil
  eval.eval({ bufnr = bufnr, autostart = true })
  test.eq(requests[#requests].meta.autostart, false,
    'no consent means refresh-only evaluation so visuals still animate')

  session.consent = 'granted'
  eval.eval({ bufnr = bufnr, autostart = true })
  test.eq(requests[#requests].meta.autostart, true,
    'granted sessions still honour explicit autostart')
end)

test.run('manual eval honours the runtime autostart setting', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter, { eval = { autostart = false } })
  local bufnr = new_buffer({ 'note("bd")' })

  eval.eval({ bufnr = bufnr })
  test.eq(requests[1].meta.autostart, false, 'configured autostart=false is forwarded')
  eval.eval({ bufnr = bufnr, autostart = true })
  test.eq(requests[2].meta.autostart, true, 'explicit autostart overrides config')
  ui.clear_all()
end)

test.run('userdata Tree-sitter node scope climbs to the enclosing statement', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter, { eval = { fragment_context = 'none' } })
  local bufnr = new_buffer({
    's("bd*2")',
    '  .gain(0.5)',
    '  .fast(2)',
  })
  local win = vim.fn.win_findbuf(bufnr)[1]
  vim.api.nvim_win_set_cursor(win, { 2, 5 })
  with_userdata_nodes({
    { kind = 'source_file', sr = 0, sc = 0, er = 3, ec = 0 },
    { kind = 'expression_statement', sr = 0, sc = 0, er = 2, ec = 10 },
    { kind = 'call_expression', sr = 0, sc = 0, er = 2, ec = 10 },
    { kind = 'member_expression', sr = 0, sc = 0, er = 2, ec = 7 },
    { kind = 'identifier', sr = 1, sc = 3, er = 1, ec = 7 },
  }, function()
    eval.eval({ bufnr = bufnr, scope = 'node' })
  end)
  test.eq(requests[1].meta.scope, 'node', 'node scope resolved from userdata nodes')
  test.eq(requests[1].code, 's("bd*2")\n  .gain(0.5)\n  .fast(2)',
    'cursor on a chained method resolves the whole expression statement')
  ui.clear_all()
end)

test.run('userdata Tree-sitter node scope stops at import and declaration statements', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter, { eval = { fragment_context = 'none' } })
  local bufnr = new_buffer({
    "import { s } from '@strudel/core'",
    'const loop = s("bd")',
    '$: loop',
  })
  local win = vim.fn.win_findbuf(bufnr)[1]
  vim.api.nvim_win_set_cursor(win, { 1, 9 })
  with_userdata_nodes({
    { kind = 'source_file', sr = 0, sc = 0, er = 3, ec = 0 },
    { kind = 'import_declaration', sr = 0, sc = 0, er = 0, ec = 33 },
    { kind = 'import_specifier', sr = 0, sc = 9, er = 0, ec = 10 },
    { kind = 'identifier', sr = 0, sc = 9, er = 0, ec = 10 },
  }, function()
    eval.eval({ bufnr = bufnr, scope = 'node' })
  end)
  test.eq(requests[1].code, "import { s } from '@strudel/core'",
    'import_declaration is a meaningful node')
  with_userdata_nodes({
    { kind = 'source_file', sr = 0, sc = 0, er = 3, ec = 0 },
    { kind = 'variable_declaration', sr = 1, sc = 0, er = 1, ec = 20 },
    { kind = 'variable_declarator', sr = 1, sc = 6, er = 1, ec = 20 },
    { kind = 'identifier', sr = 1, sc = 6, er = 1, ec = 10 },
  }, function()
    eval.eval({ bufnr = bufnr, scope = 'node' })
  end)
  test.eq(requests[2].code, 'const loop = s("bd")',
    'variable_declaration is a meaningful node')
  ui.clear_all()
end)

test.run('selection scope uses 0-based rows and excludes unset visual marks', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter, { eval = { fragment_context = 'none' } })
  local bufnr = new_buffer({
    'const k = s("bd")',
    'const h = s("hh")',
    '$: stack(k, h)',
  })
  local win = vim.fn.win_findbuf(bufnr)[1]
  vim.api.nvim_win_set_cursor(win, { 3, 3 })
  eval.eval({ bufnr = bufnr, scope = 'auto' })
  test.ok(requests[1].meta.scope ~= 'selection',
    'unset visual marks never create a bogus selection')

  vim.api.nvim_win_set_cursor(win, { 1, 0 })
  vim.cmd('normal! v16l' .. string.char(27))
  eval.eval({ bufnr = bufnr, scope = 'selection', fragment_context = 'none' })
  test.eq(requests[2].code, 'const k = s("bd")',
    'visual marks on row 1 map to buffer row 0')
  ui.clear_all()
end)

test.run('two-line selection keeps both lines and respects UTF-8 boundaries', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter, { eval = { fragment_context = 'none' } })
  local bufnr = new_buffer({ 's("é")', 's("bd")' })
  local win = vim.fn.win_findbuf(bufnr)[1]
  vim.api.nvim_win_set_cursor(win, { 1, 0 })
  vim.cmd('normal! vG$' .. string.char(27))
  eval.eval({ bufnr = bufnr, scope = 'selection' })
  test.eq(requests[1].code, 's("é")\ns("bd")',
    'adjacent-line selection keeps both lines')
  ui.clear_all()
end)

test.run('single-character selection does not split a UTF-8 character', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter, { eval = { fragment_context = 'none' } })
  local bufnr = new_buffer({ 's("é")' })
  local win = vim.fn.win_findbuf(bufnr)[1]
  vim.api.nvim_win_set_cursor(win, { 1, 3 })
  vim.cmd('normal! v' .. string.char(27))
  vim.api.nvim_buf_set_mark(bufnr, '<', 1, 3, {})
  vim.api.nvim_buf_set_mark(bufnr, '>', 1, 4, {})
  eval.eval({ bufnr = bufnr, scope = 'selection' })
  test.eq(requests[1].code, 'é', 'selection ends on a UTF-8 character boundary')
  ui.clear_all()
end)

test.run('parse safety accepts grammar-valid comments, regex and upstream parser gaps', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter)
  local valid = {
    { "-- don't stop", 's("bd")' },
    { '-- (experimental', 's("bd")' },
    { 'const r = /[)]/; note("c4")' },
    { 'note("c! c!! e2!5 a2@2")' },
    { 'note("c(3, -8)").dec(0.5)' },
    { 'const a = 1 % 3;\nconst b = a ?? 0;\ns("bd*2").gain(b)' },
    { 's("bd*2").gain?.(0.5)' },
    { 'const café = "c4 é4 ♫";\nnote(`${café} g4`)' },
  }
  for index, lines in ipairs(valid) do
    local bufnr = new_buffer(vim.split(table.concat(lines, '\n'), '\n', { plain = true }))
    local err
    silence(function()
      eval.eval({ bufnr = bufnr }, function(e)
        err = e
      end)
    end)
    test.eq(err, nil, 'valid syntax case ' .. index .. ' is dispatched')
  end

  local original_parser = vim.treesitter.get_string_parser
  local function with_parse_error(has_error, fn)
    local root = fake_userdata({ has_error = function() return has_error end })
    rawset(vim.treesitter, 'get_string_parser', function()
      return { parse = function()
        return { { root = function() return root end } }
      end }
    end)
    local ok, err = pcall(fn)
    vim.treesitter.get_string_parser = original_parser
    if not ok then
      error(err)
    end
  end

  local invalid = new_buffer({ 'const = ;' })
  local err
  silence(function()
    with_parse_error(true, function()
      eval.eval({ bufnr = invalid }, function(e)
        err = e
      end)
    end)
  end)
  test.eq(err and err.code, 'parse_unsafe', 'userdata parse errors reject broken JS')
  with_parse_error(false, function()
    eval.eval({ bufnr = invalid, override_safety = true })
  end)
  local gap = new_buffer({ 'const r = /[)]/; note("c4")' })
  local gap_err
  silence(function()
    with_parse_error(true, function()
      eval.eval({ bufnr = gap }, function(e)
        gap_err = e
      end)
    end)
  end)
  test.eq(gap_err, nil, 'remaining upstream parser gaps do not trigger false refusal')
  ui.clear_all()
end)

test.run('fragment context retains multiline definitions and avoids duplicate targets', function()
  local adapter, requests = make_adapter(false)
  setup_runtime(adapter)
  local bufnr = new_buffer({
    'import {',
    '  s,',
    '} from "@strudel/core"',
    'const a = s("bd"),',
    '  b = s("hh");',
    'stack(a, b)',
  })
  local original_root = ts.root
  local declarations = {
    { kind = 'import_declaration', sr = 0, sc = 0, er = 2, ec = 21 },
    { kind = 'variable_declaration', sr = 3, sc = 0, er = 4, ec = 13 },
  }
  local nodes = {}
  for _, desc in ipairs(declarations) do
    nodes[#nodes + 1] = fake_userdata({
      type = function() return desc.kind end,
      range = function() return desc.sr, desc.sc, desc.er, desc.ec end,
    })
  end
  rawset(ts, 'root', function() return fake_userdata({
    named_child_count = function() return #nodes end,
    named_child = function(_, index) return nodes[index + 1] end,
  }) end)
  local win = vim.fn.win_findbuf(bufnr)[1]
  vim.api.nvim_win_set_cursor(win, { 6, 0 })
  eval.eval({ bufnr = bufnr, scope = 'line' })
  ts.root = original_root
  test.ok(requests[1].code:find('} from "@strudel/core"', 1, true) ~= nil,
    'multiline import closing line is retained')
  test.ok(requests[1].code:find('b = s("hh");', 1, true) ~= nil,
    'multiline declaration continuation is retained')

  eval.eval({ bufnr = bufnr, scope = 'line', fragment_context = 'full' })
  local _, count = requests[2].code:gsub('stack%(a, b%)', '')
  test.eq(count, 1, 'full context includes the target exactly once')
  ui.clear_all()
end)

test.finish()
