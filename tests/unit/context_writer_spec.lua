--- Deterministic specs for the opt-in live editor context writer.
--
-- Covers the allow-listed snapshot schema, UTF-16 cursor conversion, bounded
-- excerpt and diagnostics, `0600` atomic replace, throttled event scheduling,
-- cleanup and explicit failure reporting. Uses a temporary file and an
-- injected clock/defer seam; no MCP binary, network or visible window.
---@module 'tests.unit.context_writer_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local writer = require('strdl.context_writer')

--- Build a temporary snapshot path for one spec case.
---@return string Absolute path inside the system temp directory.
---@private
local function temp_path()
  return vim.fn.tempname()
end

--- Create a named Strudel scratch buffer and display it in the current window.
---@param path string Absolute file name for the buffer.
---@param lines string[] Initial buffer lines.
---@return number Buffer number.
---@private
local function scratch_buffer(path, lines)
  local bufnr = vim.api.nvim_create_buf(false, false)
  vim.api.nvim_buf_set_name(bufnr, path)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_set_current_buf(bufnr)
  return bufnr
end

--- Read and JSON-decode a snapshot written by the context writer.
---@param path string Snapshot path.
---@return table Decoded snapshot.
---@private
local function read_snapshot(path)
  local file = assert(io.open(path, 'rb'))
  local text = file:read('*a')
  file:close()
  return vim.json.decode(text)
end

--- Configuration defaults and validation for `editor.mcp.context`.
test.run('context config is opt-in and validated', function()
  local ok, cfg = config.setup({ config_version = 1 })
  test.ok(ok, 'default config passes')
  test.eq(cfg.editor.mcp.context.enable, false, 'context writer off by default')
  test.eq(cfg.editor.mcp.context.path, false, 'context path unset by default')
  test.eq(cfg.editor.mcp.context.throttle_ms, 250, 'default throttle')
  test.eq(cfg.editor.mcp.context.max_excerpt_bytes, 16384, 'default excerpt bound')

  local valid, errs = config.setup({
    config_version = 1,
    editor = { mcp = { context = { enable = true, path = '/tmp/strdl.json',
      throttle_ms = 100, max_excerpt_bytes = 4096 } } },
  })
  test.ok(valid, 'valid context config: ' .. table.concat(errs or {}, '; '))

  local invalid, bad = config.setup({
    config_version = 1,
    editor = { mcp = { context = { throttle_ms = 0, max_excerpt_bytes = 99999 } } },
  })
  test.eq(invalid, false, 'invalid context config rejected')
  test.ok(vim.tbl_contains(bad, 'editor.mcp.context.throttle_ms must be positive'),
    'throttle error listed')
  test.ok(vim.tbl_contains(bad, 'editor.mcp.context.max_excerpt_bytes must be 1..16384'),
    'excerpt bound error listed')
end)

--- Atomic allow-listed snapshot write, UTF-16 cursor and file permissions.
test.run('snapshot publishes only allow-listed fields with UTF-16 cursor', function()
  local path = temp_path()
  local notices = {}
  writer.setup({ enable = true, path = path, throttle_ms = 100 }, {
    clock_ms = function() return 1766750000123 end,
    notify = function(message) notices[#notices + 1] = tostring(message) end,
  })
  local bufnr = scratch_buffer(path:gsub('%.[^./]+$', '') .. '.strudel', {
    '😀 s("bd sd")',
    'stack(s("hh"))',
  })
  vim.api.nvim_win_set_cursor(0, { 1, 2 })
  vim.diagnostic.set(vim.api.nvim_create_namespace('strdl_ctx_spec'), bufnr, {
    { lnum = 0, col = 0, severity = vim.diagnostic.severity.WARN,
      code = 'unknown-global', message = 'Unknown Strudel function' },
  })

  local ok, written = writer.write_now(bufnr)
  test.eq(ok, true, 'snapshot written: ' .. tostring(written))
  test.eq(written, path, 'reported path matches')
  local stats = vim.uv.fs_stat(path)
  test.eq(stats.mode % 512, 384, 'snapshot mode is 0600')
  test.eq(#notices, 0, 'no warnings on success')

  local snap = read_snapshot(path)
  local expected_keys = { 'uri', 'version', 'language_id', 'cursor', 'selection',
    'pattern_excerpt', 'diagnostics', 'captured_at_ms' }
  local allowed = {}
  for _, key in ipairs(expected_keys) do
    allowed[key] = true
  end
  test.eq(vim.tbl_count(snap) + (snap.selection == nil and 1 or 0), #expected_keys,
    'exact allow-listed field count')
  for key in pairs(snap) do
    test.ok(allowed[key], 'allow-listed key: ' .. tostring(key))
  end
  test.eq(snap.language_id, 'strudel', 'language id')
  test.eq(snap.cursor.line, 0, 'zero-based line')
  test.eq(snap.cursor.utf16_column, 2, 'emoji counts as two UTF-16 units')
  test.eq(snap.pattern_excerpt, '😀 s("bd sd")', 'active line excerpt only')
  test.eq(#snap.diagnostics, 1, 'diagnostic copied')
  test.eq(snap.diagnostics[1].severity, 'warning', 'severity mapped')
  test.eq(snap.diagnostics[1].code, 'unknown-global', 'diagnostic code')
  test.eq(snap.captured_at_ms, 1766750000123, 'injected clock used')
  test.ok(snap.uri:match('^file://'), 'absolute file URI')

  writer.stop()
  test.eq(vim.uv.fs_stat(path), nil, 'stop removes snapshot')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Failure paths must report errors rather than silently skipping.
test.run('disabled and unnamed buffers report explicit errors', function()
  local path = temp_path()
  writer.setup({ enable = false, path = path })
  local ok, reason = writer.write_now(vim.api.nvim_get_current_buf())
  test.eq(ok, false, 'disabled writer declines')
  test.ok(reason:find('enable is false', 1, true), 'explicit disabled reason')

  writer.setup({ enable = true, path = path })
  local bufnr = vim.api.nvim_create_buf(false, true)
  local written, err = writer.write_now(bufnr)
  test.eq(written, false, 'unnamed buffer declined')
  test.ok(err:find('unnamed buffer', 1, true), 'explicit unnamed reason')
  test.eq(writer.status().last_write_ok, false, 'status records failure')
  writer.stop()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Burst coalescing via the injected defer seam.
test.run('editor events are throttled into one scheduled write', function()
  local path = temp_path()
  local queued = {}
  writer.setup({ enable = true, path = path, throttle_ms = 120 }, {
    defer_fn = function(fn, ms)
      queued[#queued + 1] = { fn = fn, ms = ms }
    end,
  })
  writer.on_event()
  writer.on_event()
  writer.on_event()
  test.eq(#queued, 1, 'only one write scheduled')
  test.eq(queued[1].ms, 120, 'configured throttle used')
  writer.stop()
end)

--- Startup with an unnamed buffer must not emit a spurious warning.
test.run('start is quiet on an unnamed buffer', function()
  local path = temp_path()
  local notices = {}
  writer.setup({ enable = true, path = path }, {
    notify = function(message) notices[#notices + 1] = tostring(message) end,
  })
  local started, reason = writer.start()
  test.eq(started, true, 'writer starts')
  test.eq(reason, nil, 'no start error')
  test.eq(#notices, 0, 'no warning for unnamed startup buffer')
  writer.stop()
end)

--- Default-off configuration writes nothing and installs no editor hooks.
test.run('disabled writer writes nothing and registers no autocmds', function()
  local path = temp_path()
  local queued = {}
  local notices = {}
  writer.setup({ enable = false, path = path }, {
    defer_fn = function(fn, ms) queued[#queued + 1] = { fn = fn, ms = ms } end,
    notify = function(message) notices[#notices + 1] = tostring(message) end,
  })
  writer.on_event()
  writer.on_event()
  test.eq(#queued, 0, 'events ignored while disabled')
  local started, reason = writer.start()
  test.eq(started, false, 'start refuses when disabled')
  test.ok(reason:find('enable is false', 1, true), 'explicit start reason')
  test.eq(vim.uv.fs_stat(path), nil, 'no snapshot while disabled')
  test.eq(vim.fn.exists('#strdl_mcp_context'), 0, 'no autocmds while disabled')
  test.eq(writer.status().enabled, false, 'status reports disabled')
  test.eq(#notices, 0, 'no spurious notices')
  writer.stop()
end)

--- Excerpt, diagnostics and diagnostic messages stay within ADR-0082 bounds.
test.run('payload bounds cap excerpt, diagnostics and message bytes', function()
  local path = temp_path()
  writer.setup({ enable = true, path = path, max_excerpt_bytes = 10 }, {
    clock_ms = function() return 1766750000456 end,
  })
  local bufnr = scratch_buffer(path:gsub('%.[^./]+$', '') .. '.strudel', {
    '😀😀😀😀😀 s("bd")',
  })
  local diagnostics = {}
  for index = 1, 65 do
    diagnostics[#diagnostics + 1] = {
      lnum = 0, col = 0, severity = vim.diagnostic.severity.ERROR,
      code = 'code-' .. index, message = string.rep('x', 600) .. index,
    }
  end
  vim.diagnostic.set(vim.api.nvim_create_namespace('strdl_ctx_bounds'), bufnr,
    diagnostics)
  local ok, written = writer.write_now(bufnr)
  test.eq(ok, true, 'bounded snapshot written: ' .. tostring(written))
  local snap = read_snapshot(path)
  test.eq(snap.pattern_excerpt, '😀😀', 'excerpt truncated at UTF-8 boundary')
  test.eq(#snap.diagnostics, 50, 'diagnostics capped at 50')
  test.ok(#snap.diagnostics[1].message <= 500, 'diagnostic message bounded')
  for key in pairs(snap.diagnostics[1]) do
    test.ok(vim.tbl_contains({ 'severity', 'code', 'message' }, key),
      'allow-listed diagnostic key: ' .. tostring(key))
  end
  writer.stop()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Failed atomic writes remove the temp file, leave no partial target and warn.
test.run('failed atomic replace cleans temp file and reports error', function()
  local path = temp_path()
  local notices = {}
  local unlinked = {}
  writer.setup({ enable = true, path = path }, {
    notify = function(message) notices[#notices + 1] = tostring(message) end,
    uv = {
      fs_open = vim.uv.fs_open,
      fs_write = vim.uv.fs_write,
      fs_close = vim.uv.fs_close,
      fs_rename = function() return nil, 'rename denied' end,
      fs_unlink = function(target)
        unlinked[#unlinked + 1] = target
        return vim.uv.fs_unlink(target)
      end,
    },
  })
  local bufnr = scratch_buffer(path:gsub('%.[^./]+$', '') .. '.strudel', {
    's("bd sd")',
  })
  local ok, reason = writer.write_now(bufnr)
  test.eq(ok, false, 'write fails when rename fails')
  test.ok(reason:find('rename denied', 1, true), 'underlying error propagated')
  test.eq(#notices, 1, 'one warning emitted')
  test.eq(writer.status().last_write_ok, false, 'status records failure')
  test.eq(writer.status().last_error, reason, 'status records reason')
  test.eq(#unlinked, 1, 'temp file unlinked')
  test.ok(unlinked[1]:find(path .. '.tmp.' .. vim.fn.getpid() .. '.', 1, true) ~= nil,
    'temp file carries a random suffix')
  test.eq(vim.uv.fs_stat(unlinked[1]), nil, 'no leftover temp file')
  test.eq(vim.uv.fs_stat(path), nil, 'no partial snapshot at target')
  writer.stop()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Temp snapshot files must be opened exclusively with mode 0600.
test.run('snapshot temp file uses exclusive 0600 creation', function()
  local path = temp_path()
  local flags, mode, renames = nil, nil, 0
  writer.setup({ enable = true, path = path }, {
    uv = {
      fs_open = function(_, open_flags, open_mode)
        flags, mode = open_flags, open_mode
        return nil, 'file exists'
      end,
      fs_rename = function()
        renames = renames + 1
        return true
      end,
    },
  })
  local bufnr = scratch_buffer(path:gsub('%.[^./]+$', '') .. '.strudel', { 's("bd")' })
  local ok, reason = writer.write_now(bufnr)
  test.eq(ok, false, 'exclusive-create failure is reported')
  test.ok(reason:find('file exists', 1, true), 'underlying error propagated')
  test.eq(flags, 'wx', 'O_CREAT|O_EXCL avoids following pre-planted symlinks')
  test.eq(mode, 384, 'mode 0600 is set at creation')
  test.eq(renames, 0, 'rename is never attempted after create failure')
  writer.stop()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Pending events, re-setup and stop must never leave a stale snapshot.
test.run('pending event and re-setup cleanup prevent stale snapshots', function()
  local path = temp_path()
  local queued = {}
  writer.setup({ enable = true, path = path }, {
    defer_fn = function(fn, ms) queued[#queued + 1] = { fn = fn, ms = ms } end,
  })
  writer.on_event()
  writer.stop()
  test.eq(#queued, 1, 'one callback queued before stop')
  queued[1].fn()
  test.eq(vim.uv.fs_stat(path), nil, 'pending callback does not write after stop')

  writer.setup({ enable = true, path = path })
  local bufnr = scratch_buffer(path:gsub('%.[^./]+$', '') .. '.strudel', {
    's("bd")',
  })
  local ok = writer.write_now(bufnr)
  test.eq(ok, true, 'snapshot written after re-enable')
  test.ok(vim.uv.fs_stat(path) ~= nil, 'snapshot present')
  writer.setup({ enable = true, path = path })
  test.eq(vim.uv.fs_stat(path), nil, 're-setup removes previous snapshot')
  writer.stop()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Start installs exactly the five ADR-0082 autocmd events.
test.run('start registers the five ADR-0082 autocmd events', function()
  local path = temp_path()
  writer.setup({ enable = true, path = path })
  local started = writer.start()
  test.eq(started, true, 'writer starts')
  local events = {}
  for _, autocmd in ipairs(vim.api.nvim_get_autocmds({
    group = 'strdl_mcp_context',
  })) do
    events[#events + 1] = autocmd.event
  end
  table.sort(events)
  test.eq(table.concat(events, ','),
    'CursorMoved,CursorMovedI,DiagnosticChanged,TextChanged,TextChangedI',
    'ADR-0082 event set registered')
  test.eq(writer.status().enabled, true, 'status reports enabled')
  writer.stop()
  test.eq(vim.fn.exists('#strdl_mcp_context'), 0, 'stop clears autocmds')
end)

--- The integration probe must preserve an operator-moved cursor (C005).
test.run('write probe preserves the operator cursor and reports it', function()
  local path = temp_path()
  local bufnr = scratch_buffer(path:gsub('%.[^./]+$', '') .. '.strudel', {
    '// Case: C005-live-editing-stress [STRESS]',
    '-- s("bd sd")',
    '-- stack(s("hh"))',
  })
  vim.api.nvim_win_set_cursor(0, { 3, 5 })
  local printed = {}
  local original_print = print
  local prev_mode = vim.env.STRDL_MCP_CONTEXT_MODE
  local prev_file = vim.env.STRUDEL_MCP_CONTEXT_FILE
  print = function(...) printed[#printed + 1] = table.concat({ ... }, ' ') end
  vim.env.STRDL_MCP_CONTEXT_MODE = 'write'
  vim.env.STRUDEL_MCP_CONTEXT_FILE = path
  local ok, err = pcall(dofile, root .. '/tests/integration/context_probe.lua')
  print = original_print
  vim.env.STRDL_MCP_CONTEXT_MODE = prev_mode
  vim.env.STRUDEL_MCP_CONTEXT_FILE = prev_file
  test.ok(ok, 'probe ran: ' .. tostring(err))
  local line = printed[#printed] or ''
  test.ok(line:find('cursor_line=2', 1, true), 'reports moved line: ' .. line)
  test.ok(line:find('cursor_utf16=5', 1, true), 'reports moved column: ' .. line)
  local snap = read_snapshot(path)
  test.eq(snap.cursor.line, 2, 'snapshot has moved line')
  test.eq(snap.cursor.utf16_column, 5, 'snapshot has moved column')
  writer.stop()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Default writer clock must advance within one second (C005 freshness).
test.run('default clock uses millisecond epoch precision', function()
  local path = temp_path()
  writer.setup({ enable = true, path = path })
  local bufnr = scratch_buffer(path:gsub('%.[^./]+$', '') .. '.strudel', {
    's("bd")',
  })
  local ok = writer.write_now(bufnr)
  test.eq(ok, true, 'snapshot written with default clock')
  local snap = read_snapshot(path)
  test.ok(snap.captured_at_ms >= os.time() * 1000 - 1000,
    'epoch timestamp is current')
  local source = assert(io.open(root .. '/lua/strdl/context_writer.lua', 'rb'))
  local text = source:read('*a')
  source:close()
  test.ok(text:find('vim.uv.gettimeofday', 1, true),
    'default clock has sub-second epoch precision')
  writer.stop()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Neovim 0.11 lacks the `vim.uri` module; snapshots must use the legacy API.
test.run('snapshot URI falls back on Neovim 0.11 without vim.uri', function()
  local path = temp_path()
  writer.setup({ enable = true, path = path })
  local bufnr = scratch_buffer(path:gsub('%.[^./]+$', '') .. '.strudel', {
    's("bd")',
  })
  -- `vim.uri` is lazily loaded on newer Neovim; stubbing the raw key with
  -- false reproduces the absent module on 0.11 without changing global state.
  local original_uri = rawget(vim, 'uri')
  rawset(vim, 'uri', false)
  local ok, written
  local status, call_err = pcall(function()
    ok, written = writer.write_now(bufnr)
  end)
  rawset(vim, 'uri', original_uri)
  test.ok(status, 'write did not raise without vim.uri: ' .. tostring(call_err))
  test.eq(ok, true, 'snapshot written on Neovim 0.11: ' .. tostring(written))
  local snap = read_snapshot(path)
  test.ok(type(snap.uri) == 'string' and snap.uri:match('^file://'),
    'legacy URI conversion produces an absolute file URI')
  writer.stop()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.finish()
