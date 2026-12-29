--- Opt-in client for the `strudel-mcp` stdio intelligence server.
--
-- Speaks newline-delimited JSON-RPC 2.0 to a locally configured binary. The
-- module records settings in `setup` but never spawns a process there; the
-- first read-only request starts the server lazily, performs an `initialize`
-- handshake and sends the queued request. The `strudel_lookup` and
-- `strudel_inspect` tools and `resources/list` / `resources/read` are exposed;
-- `M.doc` resolves a guide or entity ID to a bounded full-document view.
-- Failures become explicit error tables and non-modal notices; editing, LSP,
-- runtime and visuals are never touched.
-- Tests inject a fake transport through the optional second `setup` argument,
-- so the Rust server is never required by the deterministic gate.
---@module 'strdl.mcp'

local M = {}

local notify = require('strdl.notify')

--- Tool names implemented by the pinned `strudel-mcp` stdio server.
local TOOL_LOOKUP = 'strudel_lookup'
local TOOL_INSPECT = 'strudel_inspect'

--- MCP protocol version offered in the `initialize` handshake.
---
--- `strudel-mcp` negotiates both `2026-07-28` and the older `2025-11-25`;
--- offer the latest spec version supported by the pinned server.
local INIT_PROTOCOL = '2026-07-28'

--- Maximum number of in-flight plus queued requests per client instance.
local MAX_PENDING = 32

--- Bounds for resource URIs, bare entity ids and full document text.
local MAX_URI_BYTES = 512
local MAX_ID_BYTES = 128
local MAX_DOC_BYTES = 262144

local settings = { enable = false, command = false, timeout_ms = 5000 }

--- Replaceable process primitives; tests supply fakes via `setup`.
local transport = {
  jobstart = vim.fn.jobstart,
  chansend = vim.fn.chansend,
  jobstop = vim.fn.jobstop,
  defer_fn = vim.defer_fn,
  timer_stop = vim.fn.timer_stop,
}

local jobid = 0
local next_id = 1
local ready = false
local starting = false
local init_error = nil
local stdout_buf = ''
local pending = {}
local queue = {}

--- Build the error table shape shared by every client failure path.
---@param code string Stable machine-readable error code.
---@param message string Human-readable explanation.
---@param retryable boolean Whether a later identical call may succeed.
---@return table Error with `code`, `message` and `retryable` fields.
---@private
local function fail(code, message, retryable)
  return { code = code, message = message, retryable = retryable }
end

--- Count outstanding requests, including those waiting for initialization.
---@return number Number of queued and in-flight requests.
---@private
local function pending_count()
  local count = #queue
  for _ in pairs(pending) do
    count = count + 1
  end
  return count
end

--- Allocate the next monotonic JSON-RPC request id.
---@return number A fresh positive request id.
---@private
local function request_id()
  local id = next_id
  next_id = next_id + 1
  return id
end

--- Register a request callback with its timeout timer.
---@param id number JSON-RPC request id.
---@param callback callback Invoked as `(err, result)` when the reply arrives.
---@param kind string `'initialize'`, `'tool'` or `'resource'`.
---@note Mutates module-local `pending`.
---@private
---@return nil Nothing; the function acts through side effects.
local function track(id, callback, kind)
  pending[id] = { callback = callback, kind = kind, timer = nil }
  pending[id].timer = transport.defer_fn(function()
    if pending[id] then
      pending[id] = nil
      callback(fail('mcp_timeout', 'MCP request ' .. id .. ' timed out', true), nil)
    end
  end, settings.timeout_ms)
end

--- Cancel a timeout timer without letting cleanup break a request callback.
--
-- `vim.defer_fn` returns a libuv timer object on current Neovim versions, while
-- `vim.fn.timer_stop` expects a numeric id. Injected test timers use the seam.
---@param timer any Timer value returned by `transport.defer_fn`.
---@note Errors from already-closed timers are ignored deliberately.
---@private
---@return nil Nothing; the function acts through side effects.
local function stop_timer(timer)
  if not timer then
    return
  end
  if type(timer) == 'userdata' then
    pcall(function()
      if type(timer.stop) == 'function' then
        timer:stop()
      end
      if type(timer.close) == 'function' then
        timer:close()
      end
    end)
  else
    pcall(transport.timer_stop, timer)
  end
end

--- Resolve a pending request and deliver its result or error exactly once.
---@param id number JSON-RPC request id from the response.
---@param err table|nil Error table on failure.
---@param result any Structured result on success.
---@note Removes the pending entry and stops its timer.
---@private
---@return nil Nothing; the function acts through side effects.
local function finish(id, err, result)
  local entry = pending[id]
  if not entry then
    return
  end
  pending[id] = nil
  stop_timer(entry.timer)
  entry.callback(err, result)
end

--- Write one JSON-RPC message to the child stdin.
---@param message table Message to encode as one newline-terminated line.
---@return boolean True when the write succeeded.
---@note Uses `jobid` from module state.
---@private
local function send(message)
  local ok, encoded = pcall(vim.json.encode, message)
  if not ok then
    return false
  end
  local sent = transport.chansend(jobid, encoded .. '\n')
  return sent == true or (type(sent) == 'number' and sent > 0)
end

--- Deliver an error to every queued request and clear the queue.
---@param err table Error shared by all queued callbacks.
---@note Mutates module-local `queue`.
---@private
---@return nil Nothing; the function acts through side effects.
local function fail_queue(err)
  local queued = queue
  queue = {}
  for _, entry in ipairs(queued) do
    entry.callback(err, nil)
  end
end

--- Deliver an error to every in-flight request and clear the pending map.
---@param err table Error shared by all pending callbacks.
---@note Mutates module-local `pending`.
---@private
---@return nil Nothing; the function acts through side effects.
local function fail_pending(err)
  local entries = pending
  pending = {}
  for _, entry in pairs(entries) do
    stop_timer(entry.timer)
    entry.callback(err, nil)
  end
end

--- Reset all transport state without invoking callbacks.
---@note Mutates module-local connection state.
---@private
---@return nil Nothing; the function acts through side effects.
local function reset_state()
  jobid = 0
  ready = false
  starting = false
  stdout_buf = ''
  pending = {}
end

--- Decode and dispatch one complete stdout line.
---
--- Malformed JSON is reported as a non-modal warning rather than raising from
--- a job callback. Server notifications without an id are ignored.
---@param line string One newline-free JSON-RPC message.
---@note May invoke request callbacks through `finish`.
---@private
---@return nil Nothing; the function acts through side effects.
local function handle_line(line)
  local ok, message = pcall(vim.json.decode, line)
  if not ok or type(message) ~= 'table' then
    notify.safe('strdl.nvim: ignored malformed MCP response', vim.log.levels.WARN, {
      title = 'strdl.nvim',
    })
    return
  end
  if message.id == nil then
    return
  end
  if message.error then
    local detail = type(message.error.message) == 'string' and message.error.message
      or 'MCP request failed'
    local code = 'mcp_protocol_error'
    if message.error.code == -32002 or detail == 'resource_not_found' then
      code = 'resource_not_found'
    end
    finish(message.id, fail(code, detail, false), nil)
    return
  end
  if message.result == nil then
    finish(message.id, fail('mcp_unexpected_response', 'MCP response has no result', false), nil)
    return
  end
  local entry = pending[message.id]
  if entry and entry.kind == 'initialize' then
    finish(message.id, nil, message.result)
    return
  end
  if entry and entry.kind == 'resource' then
    if message.result.isError then
      local detail = type(message.result.content) == 'table'
        and type(message.result.content[1]) == 'table'
        and message.result.content[1].text or 'MCP resource error'
      finish(message.id, fail('mcp_resource_error', tostring(detail), false), nil)
      return
    end
    if type(message.result.contents) ~= 'table' and type(message.result.resources) ~= 'table' then
      finish(message.id, fail('mcp_unexpected_response',
        'MCP resource response has no contents or resources', false), nil)
      return
    end
    finish(message.id, nil, message.result)
    return
  end
  if message.result.isError then
    local structured = message.result.structuredContent or {}
    local detail = structured.message
    if not detail and type(message.result.content) == 'table' then
      local first = message.result.content[1]
      detail = type(first) == 'table' and first.text or nil
    end
    finish(message.id, fail('mcp_tool_error', detail or 'MCP tool reported an error', false), nil)
    return
  end
  if type(message.result.structuredContent) ~= 'table' then
    finish(message.id, fail('mcp_unexpected_response', 'MCP tool result has no structured content', false), nil)
    return
  end
  finish(message.id, nil, message.result.structuredContent)
end

--- Reassemble stdout chunks into lines and dispatch each complete line.
---@param _job number Child job id supplied by Neovim; unused.
---@param lines string[] stdout chunks from the child.
---@note Mutates module-local `stdout_buf` and may invoke callbacks.
---@private
---@return nil Nothing; the function acts through side effects.
local function on_stdout(_job, lines)
  for index, chunk in ipairs(lines) do
    stdout_buf = stdout_buf .. chunk
    if index < #lines then
      handle_line(stdout_buf)
      stdout_buf = ''
    end
  end
end

--- Send every queued JSON-RPC request once the handshake has completed.
---@note Clears module-local `queue`; each request gets a timeout and id.
---@private
---@return nil Nothing; the function acts through side effects.
local function flush_queue()
  if not ready then
    return
  end
  local queued = queue
  queue = {}
  for _, entry in ipairs(queued) do
    local id = request_id()
    local sent = send({
      jsonrpc = '2.0',
      id = id,
      method = entry.method,
      params = entry.params,
    })
    if not sent then
      entry.callback(fail('mcp_send_failed', 'could not send the MCP request', true), nil)
    else
      track(id, entry.callback, entry.kind)
    end
  end
end

--- Handle completion of the `initialize` request.
---@param err table|nil Initialization error.
---@param _result any Initialize result; unused beyond success detection.
---@note Mutates module-local `ready`, `starting`, `init_error` and `queue`.
---@private
---@return nil Nothing; the function acts through side effects.
local function on_initialized(err, _result)
  if err then
    -- Only non-retryable protocol rejections latch the client for this
    -- session. Retryable startup failures (timeout, send failure, early
    -- child exit) must allow a later call to spawn a fresh process.
    if err.retryable ~= true then
      init_error = err
    end
    fail_queue(err)
    transport.jobstop(jobid)
    reset_state()
    return
  end
  ready = true
  starting = false
  if not send({ jsonrpc = '2.0', method = 'notifications/initialized' }) then
    local failure = fail('mcp_send_failed', 'could not initialize the MCP server', true)
    fail_queue(failure)
    transport.jobstop(jobid)
    reset_state()
    init_error = failure
    return
  end
  flush_queue()
end

--- Fail all in-flight requests when the child exits and allow a later respawn.
---@param _job number Child job id supplied by Neovim; unused.
---@param code number Exit code supplied by Neovim; unused.
---@note Mutates module-local connection state and invokes callbacks.
---@private
---@return nil Nothing; the function acts through side effects.
local function on_exit(_job, code)
  local remaining = stdout_buf
  stdout_buf = ''
  if remaining ~= '' then
    handle_line(remaining)
  end
  fail_pending(fail('mcp_unavailable', 'MCP server exited with code ' .. tostring(code), true))
  fail_queue(fail('mcp_unavailable', 'MCP server exited with code ' .. tostring(code), true))
  reset_state()
end

--- Spawn the configured server and start the JSON-RPC handshake.
---@note Mutates module-local connection state and may invoke queued callbacks.
---@private
---@return nil Nothing; the function acts through side effects.
local function start()
  starting = true
  local spawned, id_or_error = pcall(transport.jobstart, { settings.command }, {
    on_stdout = on_stdout,
    on_exit = on_exit,
    stdout_buffered = false,
  })
  if not spawned or type(id_or_error) ~= 'number' or id_or_error <= 0 then
    local detail = spawned and 'could not start the MCP server command'
      or ('could not start the MCP server: ' .. tostring(id_or_error))
    local failure = fail('mcp_unavailable', detail, true)
    fail_queue(failure)
    reset_state()
    if failure.retryable ~= true then
      init_error = failure
    end
    return
  end
  jobid = id_or_error
  local id = request_id()
  track(id, on_initialized, 'initialize')
  local sent = send({
    jsonrpc = '2.0',
    id = id,
    method = 'initialize',
    params = {
      protocolVersion = INIT_PROTOCOL,
      -- An empty Lua table encodes as [] rather than {}; MCP requires an object.
      capabilities = vim.empty_dict(),
      clientInfo = { name = 'strdl.nvim', version = '1' },
    },
  })
  if not sent then
    finish(id, fail('mcp_send_failed', 'could not send the MCP initialize request', true), nil)
  end
end

--- Validate a lookup request before it reaches the server.
---@param opts table Options possibly carrying `query`, `limit` and filters.
---@return table|nil Error table when an argument is invalid.
---@private
local function validate_lookup(opts)
  if type(opts.query) ~= 'string' or opts.query == '' or #opts.query > 200 then
    return fail('mcp_invalid_params', 'query must be a string of 1 to 200 bytes', false)
  end
  if opts.limit ~= nil and (type(opts.limit) ~= 'number'
      or opts.limit % 1 ~= 0 or opts.limit < 1 or opts.limit > 50) then
    return fail('mcp_invalid_params', 'limit must be an integer between 1 and 50', false)
  end
  for _, key in ipairs({ 'entity_type', 'category', 'package', 'tag' }) do
    if opts[key] ~= nil and type(opts[key]) ~= 'string' then
      return fail('mcp_invalid_params', key .. ' must be a string', false)
    end
  end
  return nil
end

--- Validate an inspect request before it reaches the server.
---@param opts table Options possibly carrying `source`, `include_text`, `max_nodes`.
---@return table|nil Error table when an argument is invalid.
---@private
local function validate_inspect(opts)
  if type(opts.source) ~= 'string' or opts.source == '' or #opts.source > 65536 then
    return fail('mcp_invalid_params', 'source must be a string of 1 to 65536 bytes', false)
  end
  if opts.include_text ~= nil and type(opts.include_text) ~= 'boolean' then
    return fail('mcp_invalid_params', 'include_text must be a boolean', false)
  end
  if opts.max_nodes ~= nil and (type(opts.max_nodes) ~= 'number'
      or opts.max_nodes % 1 ~= 0 or opts.max_nodes < 1 or opts.max_nodes > 20000) then
    return fail('mcp_invalid_params', 'max_nodes must be an integer between 1 and 20000', false)
  end
  return nil
end

--- Enqueue a read-only JSON-RPC request for the configured MCP server.
---@param method string JSON-RPC method name.
---@param params table JSON-serialisable request parameters.
---@param callback callback Invoked as `(err, result)` on reply, timeout or failure.
---@param kind string `'tool'` or `'resource'` response shape.
---@note Mutates module-local state; spawns the server on first use.
---@private
---@return nil Nothing; the function acts through side effects.
local function enqueue(method, params, callback, kind)
  if not settings.enable or type(settings.command) ~= 'string' then
    callback(fail('mcp_disabled', 'editor.mcp is disabled or has no command', false), nil)
    return
  end
  if init_error then
    callback(init_error, nil)
    return
  end
  if pending_count() >= MAX_PENDING then
    callback(fail('mcp_busy', 'too many outstanding MCP requests', true), nil)
    return
  end
  queue[#queue + 1] = {
    method = method, params = params, callback = callback, kind = kind,
  }
  if not ready and not starting then
    start()
  elseif ready then
    flush_queue()
  end
end

--- Enqueue a read-only `tools/call` request.
---@param tool string Name of the MCP tool to invoke.
---@param arguments table JSON-serialisable tool arguments.
---@param callback callback Invoked as `(err, result)` on reply, timeout or failure.
---@private
---@return nil Nothing; the function acts through side effects.
local function request(tool, arguments, callback)
  enqueue('tools/call', { name = tool, arguments = arguments }, callback, 'tool')
end

--- Configure the client; this never starts a process.
---
--- An optional dependency table lets deterministic tests replace the job and
--- timer primitives. Changing the command stops an existing server; callers
--- should drain their requests before reconfiguring.
---@param mcp table|nil The `editor.mcp` config subtree.
---@param overrides table|nil Replacements for `jobstart`, `chansend`,
--   `jobstop`, `defer_fn` and `timer_stop` (test seam).
---@note Mutates module-local settings; stops a running server on command change.
---@return nil Nothing; the function acts through side effects.
function M.setup(mcp, overrides)
  mcp = type(mcp) == 'table' and mcp or {}
  local next_command = mcp.command
  if type(next_command) ~= 'string' then
    next_command = false
  end
  if jobid > 0 and next_command ~= settings.command then
    M.stop()
  end
  settings = {
    enable = mcp.enable == true,
    command = next_command,
    timeout_ms = type(mcp.timeout_ms) == 'number' and mcp.timeout_ms or 5000,
  }
  if type(overrides) == 'table' then
    for _, key in ipairs({ 'jobstart', 'chansend', 'jobstop', 'defer_fn', 'timer_stop' }) do
      if type(overrides[key]) == 'function' then
        transport[key] = overrides[key]
      end
    end
  end
  init_error = nil
end

--- Look up Strudel documentation entries through `strudel_lookup`.
---@param opts table Options: `query` (required), `limit`, `entity_type`,
--   `category`, `package` and `tag`.
---@param callback callback Invoked as `(err, result)` with structured hits.
---@note Never evaluates code, contacts nvim-lspconfig or mutates a buffer.
---@return nil Nothing; the function acts through side effects.
function M.lookup(opts, callback)
  opts = type(opts) == 'table' and opts or {}
  local invalid = validate_lookup(opts)
  if invalid then
    callback(invalid, nil)
    return
  end
  local arguments = {}
  for _, key in ipairs({ 'query', 'limit', 'entity_type', 'category', 'package', 'tag' }) do
    arguments[key] = opts[key]
  end
  request(TOOL_LOOKUP, arguments, callback)
end

--- Inspect Strudel source through the read-only `strudel_inspect` tool.
---@param opts table Options: `source` (required), `include_text` and
--   `max_nodes`.
---@param callback callback Invoked as `(err, result)` with a parse outcome.
---@note Never evaluates code, writes a buffer or calls the runtime.
---@return nil Nothing; the function acts through side effects.
function M.inspect(opts, callback)
  opts = type(opts) == 'table' and opts or {}
  local invalid = validate_inspect(opts)
  if invalid then
    callback(invalid, nil)
    return
  end
  local arguments = {}
  for _, key in ipairs({ 'source', 'include_text', 'max_nodes' }) do
    arguments[key] = opts[key]
  end
  request(TOOL_INSPECT, arguments, callback)
end

--- Validate a `strudel://` resource URI before sending it.
---@param uri any Candidate URI.
---@return table|nil Error table when the URI is invalid.
---@private
local function validate_resource_uri(uri)
  if type(uri) ~= 'string' or uri == '' or #uri > MAX_URI_BYTES
    or not uri:match('^strudel://[%w_%.%-%/]+$') then
    return fail('mcp_invalid_uri', 'uri must be a strudel:// resource URI', false)
  end
  return nil
end

--- Resolve a bare entity id or full `strudel://` URI to a resource URI.
---@param value any Candidate id or URI.
---@return table|nil Error table when the value is invalid.
---@return string|nil Normalised resource URI.
---@private
local function resolve_doc_uri(value)
  if type(value) ~= 'string' then
    return fail('mcp_invalid_uri', 'expected a guide id or strudel:// URI', false), nil
  end
  local trimmed = vim.trim(value)
  local entity = trimmed:match('^strudel://atlas/entities/([%w_%.%-]+)$')
  if entity and #entity <= MAX_ID_BYTES then
    return nil, trimmed
  end
  if trimmed:match('^strudel://') then
    return validate_resource_uri(trimmed), trimmed
  end
  if trimmed ~= '' and #trimmed <= MAX_ID_BYTES
    and trimmed:match('^[%w_%.%-]+$') then
    return nil, 'strudel://atlas/entities/' .. trimmed
  end
  return fail('mcp_invalid_uri', 'expected a guide id or strudel:// URI', false), nil
end

--- List the resources advertised by the configured MCP server.
---@param callback callback Invoked as `(err, result)` with `resources`.
---@note Read-only; spawns the server on first use.
---@return nil Nothing; the result is delivered through `callback`.
function M.list_resources(callback)
  enqueue('resources/list', vim.empty_dict(), callback, 'resource')
end

--- Read one MCP resource by URI.
---@param uri string A `strudel://` resource URI.
---@param callback callback Invoked as `(err, result)` with `contents`.
---@note Read-only; never evaluates code or mutates buffers.
---@return nil Nothing; the result is delivered through `callback`.
function M.read_resource(uri, callback)
  local invalid = validate_resource_uri(uri)
  if invalid then
    callback(invalid, nil)
    return
  end
  enqueue('resources/read', { uri = uri }, callback, 'resource')
end

--- Read one full Strudel guide or entity document via `resources/read`.
---
--- Accepts a bare entity id or alias (resolved to
--- `strudel://atlas/entities/<id>`) or a full `strudel://` URI. The returned
--- text is bounded before JSON decoding, and failures carry explicit error
--- codes such as `mcp_invalid_uri`, `resource_not_found`, `mcp_timeout` or
--- `mcp_unavailable`.
---@param id_or_uri string Entity id, alias or `strudel://` resource URI.
---@param callback callback Invoked as `(err, result)` with `uri`, `mime_type`,
--   `text` and parsed `entry`.
---@note Read-only; never evaluates code or mutates buffers.
---@return nil Nothing; the result is delivered through `callback`.
function M.doc(id_or_uri, callback)
  local invalid, uri = resolve_doc_uri(id_or_uri)
  if invalid then
    callback(invalid, nil)
    return
  end
  M.read_resource(uri, function(err, result)
    if err then
      callback(err, nil)
      return
    end
    local contents = type(result.contents) == 'table' and result.contents or {}
    local first = contents[1]
    if type(first) ~= 'table' or type(first.text) ~= 'string' then
      callback(fail('mcp_invalid_doc', 'MCP resource has no text content', false), nil)
      return
    end
    if #first.text > MAX_DOC_BYTES then
      callback(fail('mcp_doc_too_large', 'MCP document exceeds 262144 bytes', false), nil)
      return
    end
    local ok, entry = pcall(vim.json.decode, first.text)
    if not ok or type(entry) ~= 'table' then
      callback(fail('mcp_invalid_doc', 'MCP document is not valid JSON', false), nil)
      return
    end
    callback(nil, {
      uri = first.uri or uri,
      mime_type = first.mimeType,
      text = first.text,
      entry = entry,
    })
  end)
end

--- Stop the server and fail all outstanding requests.
---@note Calls `jobstop`, stops timers and clears module-local state; a later
--   request may start a fresh process.
---@return nil Nothing; the function acts through side effects.
function M.stop()
  fail_queue(fail('mcp_stopped', 'MCP client stopped', true))
  fail_pending(fail('mcp_stopped', 'MCP client stopped', true))
  if jobid > 0 then
    transport.jobstop(jobid)
  end
  reset_state()
  init_error = nil
end

--- Report the client's observable state for health and tests.
---@return table Snapshot with `enabled`, `command`, `ready`, `starting`,
--   `pending` and `queued` fields.
function M.status()
  return {
    enabled = settings.enable,
    command = settings.command,
    ready = ready,
    starting = starting,
    pending = pending_count(),
    queued = #queue,
  }
end

return M
