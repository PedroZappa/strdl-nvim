--- Deterministic specs for local PNG/WAV export preview (R-120).
--
-- Covers export-root confinement (including dangling symlinks), extension
-- validation, the vim.ui.img-only PNG path, and consent-gated WAV preview
-- forwarding. Uses a fake helper and temporary files only; no real browser,
-- audio device or network access is involved.
---@module 'tests.io.preview_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local fake_runtime = require('tests.harness.fake_runtime')
local export_mod = require('strdl.export')
local preview = require('strdl.preview')
local native_img = require('strdl.visual.native_img')

--- Return the first item matching an attribute, or nil.
---@param list table[] Attribute list.
---@param key string Attribute key.
---@return any Attribute value, or nil.
---@private
local function attr(list, key)
  for _, item in ipairs(list) do
    if item[1] == key then return item[2] end
  end
  return nil
end

test.run('preview paths are confined to the export directory', function()
  local dir = vim.fn.tempname() .. '-export'
  vim.fn.mkdir(dir, 'p')
  local outside = vim.fn.tempname() .. '-outside'
  vim.fn.mkdir(outside, 'p')
  local png = dir .. '/frame.png'
  local wav = dir .. '/set.wav'
  local jsonl = dir .. '/events.jsonl'
  vim.fn.writefile({ 'PNG' }, png)
  vim.fn.writefile({ 'RIFF' }, wav)
  vim.fn.writefile({ '{}' }, jsonl)

  local ok, cfg = config.setup({ config_version = 1, runtime = {
    timeout_ms = 1000, io = { export = { dir = dir, wav = true, png = true } },
  } })
  test.eq(ok, true, 'config setup succeeds')
  local responder = function(envelope)
    if envelope.method == 'hello' then
      return { helper_version = 'fake', protocol_version = 'strdl/1',
        strudel_packages = {}, chromium_version = 'fake', capabilities = {} }
    end
    if envelope.method == 'connect' then
      return { state = 'ready' }
    end
    return {}
  end
  local helper = fake_runtime.new({ auto_responder = responder })
  runtime.setup({ config = cfg, provider = 'headless',
    transport_factory = function() return helper.transport end })
  local session = assert(runtime.instance())
  session:start()

  local resolved, err = export_mod.resolve_preview_path('frame.png')
  test.eq(err, nil, 'relative filename resolves')
  test.eq(resolved.path, vim.fs.normalize(png), 'resolved path is inside export root')
  test.eq(resolved.kind, 'png', 'kind is png')
  resolved, err = export_mod.resolve_preview_path(wav)
  test.eq(err, nil, 'WAV file resolves')
  test.eq(resolved.kind, 'wav', 'kind is wav')

  resolved, err = nil, nil
  export_mod.resolve_preview_path(outside .. '/frame.png', function(e) err = e end)
  test.eq(resolved, nil, 'outside path refused')
  test.eq(err.code, 'path_outside_export_dir', 'outside path error code')
  resolved, err = nil, nil
  export_mod.resolve_preview_path(jsonl, function(e) err = e end)
  test.eq(resolved, nil, 'unsupported extension refused')
  test.eq(err.code, 'invalid_params', 'unsupported extension error code')
  resolved, err = nil, nil
  export_mod.resolve_preview_path(dir .. '/missing.png', function(e) err = e end)
  test.eq(resolved, nil, 'missing file refused')
  test.eq(err.code, 'file_not_found', 'missing file error code')

  if vim.uv.fs_symlink then
    local link = dir .. '/escape.png'
    vim.uv.fs_symlink(outside .. '/target.png', link)
    resolved, err = nil, nil
    export_mod.resolve_preview_path(link, function(e) err = e end)
    test.eq(resolved, nil, 'dangling symlink refused')
    test.eq(err.code, 'path_outside_export_dir', 'dangling symlink error code')
  end

  session:quit(function() end)
  vim.fn.delete(dir, 'rf')
  vim.fn.delete(outside, 'rf')
end)

test.run('preview uses vim.ui.img only and forwards WAV controls', function()
  local dir = vim.fn.tempname() .. '-export'
  vim.fn.mkdir(dir, 'p')
  local png = dir .. '/frame.png'
  local wav = dir .. '/set.wav'
  vim.fn.writefile({ 'PNG' }, png)
  vim.fn.writefile({ 'RIFF' }, wav)

  local ok, cfg = config.setup({ config_version = 1, runtime = {
    timeout_ms = 1000, io = { export = { dir = dir, wav = true, png = true } },
  } })
  test.eq(ok, true, 'config setup succeeds')
  local seen = {}
  local responder = function(envelope)
    if envelope.method == 'hello' then
      return { helper_version = 'fake', protocol_version = 'strdl/1',
        strudel_packages = {}, chromium_version = 'fake', capabilities = {} }
    end
    if envelope.method == 'connect' then
      return { state = 'ready' }
    end
    if envelope.method == 'audio.preview' then
      seen[#seen + 1] = envelope.params
      return { path = envelope.params.path, bytes = 44, duration_ms = 500 }
    end
    return {}
  end
  local helper = fake_runtime.new({ auto_responder = responder })
  runtime.setup({ config = cfg, provider = 'headless',
    transport_factory = function() return helper.transport end })
  local session = assert(runtime.instance())
  session:start()

  local orig_available, orig_render = native_img.available, native_img.render
  local render_ok = false
  local render_calls = 0
  native_img.available = function() return false end
  local err, result
  preview.preview(png, function(e, r) err, result = e, r end)
  test.ok(err ~= nil, 'PNG preview without vim.ui.img reports an error')
  test.eq(err.code, 'image_backend_unavailable', 'no text fallback is used')
  test.eq(result, nil, 'no result on failed PNG preview')

  native_img.available = function() return true end
  native_img.render = function(_, _, _)
    render_calls = render_calls + 1
    return render_ok
  end
  err, result = nil, nil
  local failed_bufnr = preview.preview(png, function(e, r) err, result = e, r end)
  test.eq(err.code, 'preview_unavailable', 'render failure reports preview_unavailable')
  test.eq(result, nil, 'no result on render failure')
  test.eq(failed_bufnr, false, 'failed preview returns false')
  test.eq(render_calls, 1, 'native_img.render called once')

  render_ok = true
  err, result = nil, nil
  local bufnr = preview.preview(png, function(e, r) err, result = e, r end)
  test.eq(err, nil, 'PNG preview succeeds when backend accepts')
  test.eq(result.kind, 'png', 'PNG result kind')
  test.ok(vim.api.nvim_buf_is_valid(bufnr), 'preview buffer created')
  vim.api.nvim_buf_delete(bufnr, { force = true })
  err, result = nil, nil
  bufnr = preview.preview(png, function(e, r) err, result = e, r end)
  test.eq(err, nil, 'PNG preview succeeds with vim.ui.img')
  test.eq(result.bufnr, bufnr, 'result carries the preview buffer')
  vim.api.nvim_buf_delete(bufnr, { force = true })
  native_img.available, native_img.render = orig_available, orig_render

  local wav_result, wav_err
  local control = preview.preview(wav, function(e, r) wav_err, wav_result = e, r end)
  test.eq(control, nil, 'control completes through callback')
  test.eq(wav_err, nil, 'WAV preview forwards cleanly')
  test.eq(wav_result.duration_ms, 500, 'duration from helper is returned')
  test.eq(#seen, 1, 'one audio.preview control sent')
  test.eq(seen[1].path, vim.fs.normalize(wav), 'confined WAV path forwarded')

  session:quit(function() end)
  vim.fn.delete(dir, 'rf')
end)

test.finish()
