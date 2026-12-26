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
  vim.api.nvim_buf_set_option(bufnr, 'filetype', 'strudel')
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

test.finish()
