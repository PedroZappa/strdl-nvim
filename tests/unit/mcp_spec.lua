--- Deterministic specs for the opt-in `strudel-mcp` JSON-RPC client.
--
-- Covers lazy process start, the initialize handshake, read-only lookup and
-- inspect calls, line framing, structured results, protocol and tool errors,
-- timeouts, stop and exit cleanup. A fake transport replaces every job and
-- timer primitive; no Rust binary, network or visible window is involved.
---@module 'tests.unit.mcp_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local mcp = require('strdl.mcp')
local commands = require('strdl.commands')

local notices = {}
--- Overridable `:StrdlMcpDoc` handler for later specs; commands are defined once.
---@type function|nil
local mcp_doc_handler = nil
--- Capture notifications emitted by command wrappers during the spec.
---@param message any Notification text, coerced with `tostring`.
---@param level number|nil Vim log level.
---@param opts table|nil Notification options.
---@return nil Nothing; the notification is only recorded.
---@private
rawset(vim, 'notify', function(message, _level, _opts)
  notices[#notices + 1] = tostring(message)
end)

--- Record a fake `jobstart` invocation and return a synthetic job id.
---@param fake table Fake transport state.
---@param cmd string[] Command argument array.
---@param opts table Job callbacks and options.
---@return number A positive fake job id, or zero when `fail_start` is set.
---@private
local function fake_jobstart(fake, cmd, opts)
  fake.jobstarts[#fake.jobstarts + 1] = { cmd = cmd, opts = opts }
  if fake.fail_start then
    return 0
  end
  return 100 + #fake.jobstarts
end

--- Record a fake `chansend` write of one JSON-RPC line.
---@param fake table Fake transport state.
---@param job number Job id supplied by the client.
---@param data string Newline-terminated JSON line.
---@return boolean True unless `fail_send` is set.
---@private
local function fake_chansend(fake, job, data)
  fake.messages[#fake.messages + 1] = { job = job, data = data }
  return not fake.fail_send
end

--- Record a fake `jobstop` call.
---@param fake table Fake transport state.
---@param job number Job id to stop.
---@return nil Nothing; the call is only recorded.
---@private
local function fake_jobstop(fake, job)
  fake.jobstops[#fake.jobstops + 1] = job
end

--- Record a fake timer without scheduling real callbacks.
---@param fake table Fake transport state.
---@param fn callback Timer callback to invoke manually in tests.
---@param ms number Requested delay in milliseconds.
---@return table Timer record with `fn`, `ms` and `stopped` fields.
---@private
local function fake_defer_fn(fake, fn, ms)
  local timer = { fn = fn, ms = ms, stopped = false }
  fake.timers[#fake.timers + 1] = timer
  return timer
end

--- Mark a fake timer as cancelled.
---@param timer table|nil Timer record returned by `fake_defer_fn`.
---@return nil Nothing; the record is mutated in place.
---@private
local function fake_timer_stop(timer)
  if type(timer) == 'table' then
    timer.stopped = true
  end
end

--- Build a fresh fake transport with captured traffic and controllable failures.
---@return table Fake transport usable as a `mcp.setup` overrides table.
---@private
local function new_fake()
  local fake = { messages = {}, jobstarts = {}, jobstops = {}, timers = {} }
  fake.jobstart = function(cmd, opts) return fake_jobstart(fake, cmd, opts) end
  fake.chansend = function(job, data) return fake_chansend(fake, job, data) end
  fake.jobstop = function(job) return fake_jobstop(fake, job) end
  fake.defer_fn = function(fn, ms) return fake_defer_fn(fake, fn, ms) end
  fake.timer_stop = function(timer) return fake_timer_stop(timer) end
  return fake
end

--- Configure a clean client with the given fake transport.
---@param fake table Fake transport.
---@param opts table|nil Optional `enable`, `command` and `timeout_ms` overrides.
---@return nil Nothing; module state is reset through `mcp.stop`.
---@private
local function setup_client(fake, opts)
  mcp.stop()
  opts = opts or {}
  mcp.setup({
    enable = opts.enable ~= false,
    command = opts.command or '/fake/strudel-mcp',
    timeout_ms = opts.timeout_ms or 1000,
  }, fake)
end

--- Decode a recorded outbound JSON-RPC message.
---@param fake table Fake transport state.
---@param index number One-based message index.
---@return table Decoded message.
---@private
local function sent(fake, index)
  return vim.json.decode(fake.messages[index].data)
end

--- Deliver raw stdout chunks to the most recently started fake job.
---@param fake table Fake transport state.
---@param chunks string[] Chunks as Neovim's `on_stdout` data argument.
---@return nil Nothing; the client's stdout callback is invoked.
---@private
local function deliver(fake, chunks)
  local started = fake.jobstarts[#fake.jobstarts]
  started.opts.on_stdout(started.job or 101, chunks)
end

--- Deliver a JSON-RPC response to the most recently started fake job.
---@param fake table Fake transport state.
---@param id number Request id from the outbound message.
---@param result table|nil Result payload.
---@param error table|nil Error payload instead of a result.
---@return nil Nothing; the client's stdout callback is invoked.
---@private
local function respond(fake, id, result, error)
  local message = { jsonrpc = '2.0', id = id }
  if error then
    message.error = error
  else
    message.result = result
  end
  deliver(fake, { vim.json.encode(message), '' })
end

--- Start a lookup and acknowledge its initialize request.
---@param fake table Fake transport state.
---@param callback callback Callback passed to `mcp.lookup`.
---@return nil Nothing; the handshake messages are recorded in `fake`.
---@private
local function start_lookup(fake, callback)
  mcp.lookup({ query = 'jux', limit = 3 }, callback)
  respond(fake, sent(fake, 1).id, { serverInfo = { name = 'strudel-mcp' } })
end

test.run('setup is inert while the client is disabled', function()
  local fake = new_fake()
  setup_client(fake, { enable = false })
  local received = false
  mcp.lookup({ query = 'jux' }, function(err)
    received = true
    test.eq(err.code, 'mcp_disabled', 'disabled client reports an explicit error')
    test.eq(err.retryable, false, 'disabled is not a transient failure')
  end)
  test.eq(received, true, 'callback is invoked synchronously')
  test.eq(#fake.jobstarts, 0, 'no process is started')
end)

test.run('lookup performs the MCP handshake before the tool call', function()
  local fake = new_fake()
  setup_client(fake)
  local err_result, result = 'unset', nil
  start_lookup(fake, function(err, value)
    err_result, result = err, value
  end)
  test.eq(#fake.jobstarts, 1, 'one process is started lazily')
  test.eq(fake.jobstarts[1].cmd[1], '/fake/strudel-mcp', 'configured command is used verbatim')
  test.eq(sent(fake, 1).method, 'initialize', 'initialize is first')
  test.eq(sent(fake, 1).params.protocolVersion, '2026-07-28',
    'initialize offers the pinned server protocol version')
  test.eq(sent(fake, 2).method, 'notifications/initialized', 'initialized notice follows')
  test.eq(sent(fake, 2).id, nil, 'notifications carry no id')
  local call = sent(fake, 3)
  test.eq(call.method, 'tools/call', 'tool call follows the handshake')
  test.eq(call.params.name, 'strudel_lookup', 'read-only lookup tool is invoked')
  test.eq(call.params.arguments.query, 'jux', 'query is forwarded')
  test.eq(call.params.arguments.limit, 3, 'limit is forwarded')
  local hits = { { id = 'jux', name = 'jux', score = 9 } }
  respond(fake, call.id, { structuredContent = { query = 'jux', results = hits } })
  test.eq(err_result, nil, 'success has no error')
  test.eq(#result.results, 1, 'structured content is returned to the caller')
end)

test.run('a numeric chansend success is accepted', function()
  local fake = new_fake()
  fake.chansend = function(job, data)
    return fake_chansend(fake, job, data) and 1 or 0
  end
  setup_client(fake)
  local err_result = 'unset'
  start_lookup(fake, function(err)
    err_result = err
  end)
  test.eq(sent(fake, 2).method, 'notifications/initialized', 'handshake continues')
  respond(fake, sent(fake, 3).id, { structuredContent = { results = {} } })
  test.eq(err_result, nil, 'tool call completes')
end)

test.run('inspect sends only the read-only parse tool', function()
  local fake = new_fake()
  setup_client(fake)
  local err_result, result = 'unset', nil
  mcp.inspect({ source = 's("bd sd")', include_text = false, max_nodes = 20 }, function(err, value)
    err_result, result = err, value
  end)
  respond(fake, sent(fake, 1).id, { serverInfo = { name = 'strudel-mcp' } })
  local call = sent(fake, 3)
  test.eq(call.params.name, 'strudel_inspect', 'inspect tool is invoked')
  test.eq(call.params.arguments.source, 's("bd sd")', 'source is forwarded')
  test.eq(call.params.arguments.include_text, false, 'include_text is forwarded')
  test.eq(call.params.arguments.max_nodes, 20, 'max_nodes is forwarded')
  respond(fake, call.id, { structuredContent = { root = { kind = 'source_file' } } })
  test.eq(err_result, nil, 'success has no error')
  test.eq(result.root.kind, 'source_file', 'parse outcome is returned')
end)

test.run('tool errors and protocol errors become explicit failures', function()
  local fake = new_fake()
  setup_client(fake)
  local first = 'unset'
  start_lookup(fake, function(err)
    first = err
  end)
  respond(fake, sent(fake, 3).id, {
    isError = true,
    structuredContent = { message = 'bad query' },
  })
  test.eq(first.code, 'mcp_tool_error', 'tool error code is stable')
  test.eq(first.message, 'bad query', 'tool error message is surfaced')

  local second = 'unset'
  mcp.lookup({ query = 'jux' }, function(err)
    second = err
  end)
  respond(fake, sent(fake, 4).id, nil, { code = -32602, message = 'invalid params' })
  test.eq(second.code, 'mcp_protocol_error', 'JSON-RPC error code is stable')
  test.eq(second.message, 'invalid params', 'protocol message is surfaced')
end)

test.run('incomplete stdout lines are reassembled', function()
  local fake = new_fake()
  setup_client(fake)
  local result = nil
  mcp.lookup({ query = 'jux' }, function(_, value)
    result = value
  end)
  local line = vim.json.encode({
    jsonrpc = '2.0',
    id = sent(fake, 1).id,
    result = { serverInfo = { name = 'strudel-mcp' } },
  })
  local middle = math.floor(#line / 2)
  deliver(fake, { line:sub(1, middle) })
  deliver(fake, { line:sub(middle + 1), '' })
  test.eq(sent(fake, 2).method, 'notifications/initialized', 'handshake completes after reassembly')
  respond(fake, sent(fake, 3).id, { structuredContent = { results = {} } })
  test.eq(type(result), 'table', 'tool result arrives after reassembly')
end)

test.run('timeout fails a request and a late response is ignored', function()
  local fake = new_fake()
  setup_client(fake, { timeout_ms = 50 })
  local err_result = 'unset'
  start_lookup(fake, function(err)
    err_result = err
  end)
  local timer = fake.timers[#fake.timers]
  test.eq(timer.ms, 50, 'configured timeout is applied')
  timer.fn()
  test.eq(err_result.code, 'mcp_timeout', 'timeout error is reported')
  local calls = #fake.messages
  respond(fake, sent(fake, 3).id, { structuredContent = { results = {} } })
  test.eq(#fake.messages, calls, 'late response sends no further traffic')
  test.eq(mcp.status().pending, 0, 'pending map is cleared')
end)

test.run('stop fails pending requests and allows a later respawn', function()
  local fake = new_fake()
  setup_client(fake)
  local stopped = 'unset'
  start_lookup(fake, function(err)
    stopped = err
  end)
  mcp.stop()
  test.eq(stopped.code, 'mcp_stopped', 'in-flight request is failed on stop')
  test.eq(#fake.jobstops, 1, 'the child job is stopped')
  test.eq(mcp.status().ready, false, 'client is no longer ready')

  local restarted = 'unset'
  mcp.lookup({ query = 'gain' }, function(err)
    restarted = err
  end)
  test.eq(#fake.jobstarts, 2, 'a later request starts a fresh process')
  test.eq(restarted, 'unset', 'the restarted call waits for its handshake')
  respond(fake, sent(fake, 4).id, { serverInfo = { name = 'strudel-mcp' } })
  test.eq(sent(fake, 6).params.arguments.query, 'gain', 'new lookup uses the new process')
end)

test.run('libuv timeout timers do not break completion or stop', function()
  local fake = new_fake()
  fake.defer_fn = function(fn, _ms)
    local timer = vim.uv.new_timer()
    timer:start(60000, 0, function() fn() end)
    return timer
  end
  setup_client(fake)
  local err_result, result = 'unset', nil
  start_lookup(fake, function(err, value)
    err_result, result = err, value
  end)
  respond(fake, sent(fake, 3).id, { structuredContent = { results = {} } })
  test.eq(err_result, nil, 'a libuv timer does not break completion')
  test.eq(type(result), 'table', 'the structured result still arrives')

  mcp.lookup({ query = 'gain' }, function(err)
    err_result = err
  end)
  mcp.stop()
  test.eq(err_result.code, 'mcp_stopped', 'stop clears a libuv-timed request')
end)

test.run('child exit fails pending calls and permits a respawn', function()
  local fake = new_fake()
  setup_client(fake)
  local failed = 'unset'
  start_lookup(fake, function(err)
    failed = err
  end)
  local started = fake.jobstarts[#fake.jobstarts]
  started.opts.on_exit(101, 1)
  test.eq(failed.code, 'mcp_unavailable', 'exit error is reported')
  test.eq(mcp.status().ready, false, 'readiness is cleared on exit')
  mcp.lookup({ query = 'gain' }, function() end)
  test.eq(#fake.jobstarts, 2, 'a later call respawns the server')
end)

test.run('spawn failure is reported without hanging', function()
  local fake = new_fake()
  fake.fail_start = true
  setup_client(fake)
  local err_result = 'unset'
  mcp.lookup({ query = 'jux' }, function(err)
    err_result = err
  end)
  test.eq(err_result.code, 'mcp_unavailable', 'spawn failure is explicit')
  test.eq(mcp.status().starting, false, 'starting state is cleared')
end)

test.run('a non-executable command becomes a callback error', function()
  local fake = new_fake()
  fake.jobstart = function()
    error('Vim:E475: Invalid value for argument cmd', 0)
  end
  setup_client(fake)
  local err_result = 'unset'
  mcp.lookup({ query = 'jux' }, function(err)
    err_result = err
  end)
  test.eq(err_result.code, 'mcp_unavailable', 'spawn exceptions become explicit errors')
  test.ok(err_result.message:find('Vim:E475', 1, true) ~= nil,
    'the underlying command error is surfaced')
  test.eq(mcp.status().starting, false, 'starting state is cleared after a spawn exception')
end)

test.run('initialize failure fails queued calls and later ones', function()
  local fake = new_fake()
  setup_client(fake)
  local err_result = 'unset'
  mcp.lookup({ query = 'jux' }, function(err)
    err_result = err
  end)
  respond(fake, sent(fake, 1).id, nil, { code = -32603, message = 'init failed' })
  test.eq(err_result.code, 'mcp_protocol_error', 'initialize failure reaches the queued call')
  test.eq(#fake.jobstops, 1, 'the failed server is stopped')
  local later = 'unset'
  mcp.lookup({ query = 'gain' }, function(err)
    later = err
  end)
  test.eq(later.code, 'mcp_protocol_error', 'later calls fail fast without respawning')
  test.eq(#fake.jobstarts, 1, 'no extra process is started')
end)

test.run('retryable initialize timeout allows a later respawn', function()
  local fake = new_fake()
  setup_client(fake)
  local first = 'unset'
  mcp.lookup({ query = 'jux' }, function(err)
    first = err
  end)
  fake.timers[#fake.timers].fn()
  test.eq(first.code, 'mcp_timeout', 'initialize timeout reaches the queued call')
  test.eq(first.retryable, true, 'timeout is retryable')

  local second = 'unset'
  local value = nil
  mcp.lookup({ query = 'gain' }, function(err, result)
    second, value = err, result
  end)
  test.eq(#fake.jobstarts, 2, 'retryable startup failure respawns on a later call')
  respond(fake, sent(fake, 2).id, { serverInfo = { name = 'strudel-mcp' } })
  respond(fake, sent(fake, 4).id, { structuredContent = { results = {} } })
  test.eq(second, nil, 'later call succeeds after respawn')
  test.ok(value ~= nil, 'structured result is delivered')
end)

test.run('invalid inputs are rejected before any traffic', function()
  local fake = new_fake()
  setup_client(fake)
  local err_result = nil
  mcp.lookup({ query = '' }, function(err)
    err_result = err
  end)
  test.eq(err_result.code, 'mcp_invalid_params', 'empty query is rejected')
  mcp.lookup({ query = 'jux', limit = 99 }, function(err)
    err_result = err
  end)
  test.eq(err_result.code, 'mcp_invalid_params', 'out-of-range limit is rejected')
  mcp.inspect({ source = '' }, function(err)
    err_result = err
  end)
  test.eq(err_result.code, 'mcp_invalid_params', 'empty source is rejected')
  test.eq(#fake.jobstarts, 0, 'no process starts for invalid calls')
end)

test.run('commands proxy to the API and show bounded summaries', function()
  local seen = {}
  commands.setup({
    mcp_lookup = function(opts, callback)
      seen.lookup = opts
      callback(nil, {
        query = opts.query,
        returned = 1,
        source = 'strudel-atlas',
        results = { { id = 'jux', name = 'jux', entity_type = 'function', score = 9,
          verification = 'verified' } },
      })
    end,
    mcp_inspect = function(opts, callback)
      seen.inspect = opts
      callback(nil, {
        root = { kind = 'source_file', children = {} },
        diagnostics = {},
        mini_notation = {},
        coverage = { grammar = 'strudel', grammar_version = '2.1.1' },
        truncated = false,
      })
    end,
    mcp_doc = function(target, callback)
      if mcp_doc_handler then
        mcp_doc_handler(target, callback)
      else
        callback({ code = 'mcp_unavailable', message = 'unused in this spec' })
      end
    end,
  })
  vim.cmd('StrdlMcpLookup jux limit=5 package=strudel')
  test.eq(seen.lookup.query, 'jux', 'query is passed through the command')
  test.eq(seen.lookup.limit, 5, 'numeric filter is parsed')
  test.eq(seen.lookup.package, 'strudel', 'string filter is parsed')
  test.ok(notices[#notices]:find('MCP lookup: jux', 1, true) ~= nil,
    'lookup summary is notified')
  vim.cmd('StrdlMcpInspect s("bd sd")')
  test.eq(seen.inspect.source, 's("bd sd")', 'raw source is passed through')
  test.ok(notices[#notices]:find('MCP inspect: root source_file', 1, true) ~= nil,
    'inspect summary is notified')
  local before = #notices
  vim.cmd('StrdlMcpLookup jux bogus=1')
  test.eq(#notices, before + 1, 'a bad argument produces one notice')
  test.ok(notices[#notices]:find('invalid MCP lookup argument', 1, true) ~= nil,
    'bad argument is explained')
end)

test.run('malformed responses warn but do not crash callbacks', function()
  local fake = new_fake()
  setup_client(fake)
  local err_result = 'unset'
  start_lookup(fake, function(err)
    err_result = err
  end)
  deliver(fake, { 'not-json', '' })
  test.eq(err_result, 'unset', 'malformed line does not complete the request')
  respond(fake, sent(fake, 3).id, { structuredContent = { results = {} } })
  test.eq(err_result, nil, 'a valid response still completes the request')
end)

test.run('resources/list and resources/read use the MCP handshake and shape', function()
  local fake = new_fake()
  setup_client(fake)
  local listed, read_err, read_result = 'unset', 'unset', nil
  mcp.list_resources(function(err, value)
    listed = err or value
  end)
  respond(fake, sent(fake, 1).id, { serverInfo = { name = 'strudel-mcp' } })
  local list_call = sent(fake, 3)
  test.eq(list_call.method, 'resources/list', 'resources/list is sent after initialize')
  respond(fake, list_call.id, {
    resources = { { uri = 'strudel://atlas/guides', name = 'Guides' } },
  })
  test.eq(listed.resources[1].uri, 'strudel://atlas/guides', 'resource list reaches the caller')

  mcp.read_resource('strudel://atlas/guides', function(err, value)
    read_err, read_result = err, value
  end)
  local read_call = sent(fake, 4)
  test.eq(read_call.method, 'resources/read', 'resources/read is sent')
  test.eq(read_call.params.uri, 'strudel://atlas/guides', 'URI is forwarded')
  respond(fake, read_call.id, {
    contents = { { uri = 'strudel://atlas/guides', text = '{"dataset_version":"0.2.0"}' } },
  })
  test.eq(read_err, nil, 'resource read succeeds without structuredContent')
  test.eq(read_result.contents[1].text, '{"dataset_version":"0.2.0"}', 'contents reach the caller')
end)

test.run('doc resolves bare ids to entity URIs and bounds parsed text', function()
  local fake = new_fake()
  setup_client(fake)
  local err_result, result = 'unset', nil
  mcp.doc('concept.mini-notation', function(err, value)
    err_result, result = err, value
  end)
  respond(fake, sent(fake, 1).id, { serverInfo = { name = 'strudel-mcp' } })
  local call = sent(fake, 3)
  test.eq(call.method, 'resources/read', 'doc uses resources/read')
  test.eq(call.params.uri, 'strudel://atlas/entities/concept.mini-notation',
    'bare entity id resolves to the atlas entity URI')
  respond(fake, call.id, {
    contents = { {
      uri = 'strudel://atlas/entities/concept.mini-notation',
      mimeType = 'application/json',
      text = vim.json.encode({ id = 'concept.mini-notation', name = 'Mini-Notation' }),
    } },
  })
  test.eq(err_result, nil, 'full document succeeds')
  test.eq(result.entry.name, 'Mini-Notation', 'parsed entry reaches the caller')
  test.eq(result.uri, 'strudel://atlas/entities/concept.mini-notation', 'URI is preserved')

  local full_err = 'unset'
  mcp.doc('strudel://atlas/entities/guide.learn.intro', function(err)
    full_err = err
  end)
  test.eq(sent(fake, 4).params.uri, 'strudel://atlas/entities/guide.learn.intro',
    'full entity URI is accepted verbatim')
  respond(fake, sent(fake, 4).id, { contents = { { text = '{"id":"guide.learn.intro"}' } } })
  test.eq(full_err, nil, 'full URI request succeeds')
end)

test.run('doc rejects invalid URIs and reports resource, JSON and size failures', function()
  local fake = new_fake()
  setup_client(fake)
  local err_result = nil
  for _, bad in ipairs({ '', 'http://example.com/doc', '../escape', string.rep('a', 200) }) do
    mcp.doc(bad, function(err)
      err_result = err
    end)
    test.eq(err_result.code, 'mcp_invalid_uri', 'invalid doc target is rejected')
  end
  local uri_err = nil
  mcp.read_resource('file:///etc/passwd', function(err)
    uri_err = err
  end)
  test.eq(uri_err.code, 'mcp_invalid_uri', 'non-strudel resource URI is rejected')
  test.eq(#fake.jobstarts, 0, 'invalid inputs never spawn a server')

  mcp.doc('guide.missing', function(err)
    err_result = err
  end)
  respond(fake, sent(fake, 1).id, { serverInfo = { name = 'strudel-mcp' } })
  respond(fake, sent(fake, 3).id, nil,
    { code = -32002, message = 'resource_not_found', data = { uri = 'strudel://x' } })
  test.eq(err_result.code, 'resource_not_found', 'missing resource has a stable code')

  mcp.doc('guide.bad', function(err)
    err_result = err
  end)
  respond(fake, sent(fake, 4).id, { contents = { { text = 'not-json' } } })
  test.eq(err_result.code, 'mcp_invalid_doc', 'malformed document JSON is reported')

  mcp.doc('guide.big', function(err)
    err_result = err
  end)
  respond(fake, sent(fake, 5).id, { contents = { { text = string.rep('x', 262145) } } })
  test.eq(err_result.code, 'mcp_doc_too_large', 'oversized document is bounded')

  mcp.doc('guide.slow', function(err)
    err_result = err
  end)
  fake.timers[#fake.timers].fn()
  test.eq(err_result.code, 'mcp_timeout', 'doc request honors the timeout')
end)

test.run('StrdlMcpDoc renders a bounded number-free float with attribution', function()
  local seen = nil
  mcp_doc_handler = function(target, callback)
    seen = target
    callback(nil, {
      uri = 'strudel://atlas/entities/guide.learn.intro',
      mime_type = 'application/json',
      text = '{}',
      entry = {
        id = 'guide.learn.intro',
        name = 'Introduction',
        entity_type = 'tutorial',
        description = 'A short introduction to Strudel.',
        details = {
          detail = 'Detailed guide prose.',
          sources = { { source_id = 'official.learn' } },
          attribution = 'strudel.cc (AGPL-3.0-or-later)',
        },
      },
    })
  end
  local before = vim.api.nvim_tabpage_list_wins(0)
  vim.cmd('StrdlMcpDoc guide.learn.intro')
  test.eq(seen, 'guide.learn.intro', 'document target is passed through the API')
  local float = nil
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if not vim.tbl_contains(before, win) then float = win end
  end
  test.ok(float ~= nil, 'a read-only doc float opened')
  local bufnr = vim.api.nvim_win_get_buf(float)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local text = table.concat(lines, '\n')
  test.ok(text:find('# Introduction', 1, true) ~= nil, 'title is rendered')
  test.ok(text:find('A short introduction to Strudel.', 1, true) ~= nil,
    'description prose is rendered')
  test.ok(text:find('Sources: official.learn', 1, true) ~= nil, 'sources are preserved')
  test.ok(text:find('Attribution: strudel.cc', 1, true) ~= nil, 'attribution is preserved')
  test.eq(vim.wo[float].statuscolumn, '', 'hover float clears relative-number statuscolumn')
  test.eq(vim.wo[float].relativenumber, false, 'hover float has no relative numbers')
  test.eq(vim.bo[bufnr].modifiable, false, 'document float is read-only')

  local count = #notices
  local ok_missing = pcall(vim.cmd, 'StrdlMcpDoc')
  test.eq(ok_missing, false, 'Neovim requires one argument')
  vim.cmd('StrdlMcpDoc ' .. string.rep('x', 600))
  test.eq(#notices, count + 1, 'oversized argument produces an explicit notice')
  test.ok(notices[#notices]:find('expected one guide id', 1, true) ~= nil,
    'bad argument is explained')
  vim.api.nvim_win_close(float, true)
  mcp_doc_handler = nil
end)

test.run('StrdlMcpDoc ignores JSON null fields instead of printing vim.NIL', function()
  mcp_doc_handler = function(_, callback)
    callback(nil, {
      uri = 'strudel://atlas/entities/guide.null',
      entry = {
        id = vim.NIL,
        name = vim.NIL,
        entity_type = vim.NIL,
        description = vim.NIL,
        details = {
          detail = vim.NIL,
          examples = { { code = vim.NIL } },
          sources = { { source_id = vim.NIL } },
          attribution = vim.NIL,
        },
      },
    })
  end
  local before = vim.api.nvim_tabpage_list_wins(0)
  vim.cmd('StrdlMcpDoc guide.null')
  local float = nil
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if not vim.tbl_contains(before, win) then float = win end
  end
  test.ok(float ~= nil, 'doc float opens for an entity with null fields')
  local bufnr = vim.api.nvim_win_get_buf(float)
  local text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
  test.eq(text:find('vim.NIL', 1, true), nil, 'JSON null never leaks into rendered lines')
  test.ok(text:find('# MCP document', 1, true) ~= nil, 'title falls back cleanly')
  vim.api.nvim_win_close(float, true)
  mcp_doc_handler = nil
end)

test.finish()
