--- Local preview of exported PNG frames and WAV audio (R-120).
--
-- PNG previews use the existing `vim.ui.img` backend only (no text fallback);
-- WAV previews play through the hidden runtime and require the same per-session
-- audio consent as any other audio start. Both paths are confined to the
-- configured export directory by `strdl.export`. Nothing is written here and
-- no new dependency or export kind is introduced.
---@module 'strdl.preview'

local M = {}

local export_mod = require('strdl.export')
local native_img = require('strdl.visual.native_img')
local runtime = require('strdl.runtime')
local ui = require('strdl.ui')

--- Build a non-retryable preview error table.
---@param code string Machine-readable error code.
---@param message string Human-readable error message.
---@return table Preview error.
---@private
local function failure(code, message)
  return { code = code, message = message, retryable = false }
end

--- Display an exported PNG inline through `vim.ui.img`.
--
-- Opens a read-only scratch buffer with a one-line header and places the frame
-- below it via `strdl.visual.native_img`. Returns false with an error callback
-- when the image backend is unavailable; there is no text fallback.
---@param path string Confined absolute PNG path.
---@param callback callback|nil Called as `(err, result)`.
---@return boolean|nil False when the backend is unavailable, otherwise the
---   `ui.open_buffer` result.
---@private
function M.preview_png(path, callback)
  local fail = function(err)
    if type(callback) == 'function' then callback(err, nil) end
    return false
  end
  if not native_img.available() then
    return fail(failure('image_backend_unavailable',
      'vim.ui.img is unavailable; PNG preview needs Neovim 0.13+ and a Kitty-protocol terminal.'))
  end
  local name = 'strdl://preview/' .. vim.fs.basename(path)
  local bufnr = ui.open_buffer(name, {
    'PNG preview: ' .. path,
    '',
    'Press q or <Esc> to close.',
  }, 'strdl-preview')
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    return fail(failure('preview_unavailable', 'Could not open the preview buffer.'))
  end
  vim.keymap.set('n', 'q', function()
    if vim.api.nvim_buf_is_valid(bufnr) then
      vim.api.nvim_buf_delete(bufnr, { force = true })
    end
  end, { buffer = bufnr, silent = true, desc = 'Strudel: close preview' })
  vim.keymap.set('n', '<Esc>', function()
    if vim.api.nvim_buf_is_valid(bufnr) then
      vim.api.nvim_buf_delete(bufnr, { force = true })
    end
  end, { buffer = bufnr, silent = true, desc = 'Strudel: close preview' })
  local placed = native_img.render(bufnr, 1, {
    path = path, widget_key = 'preview', widget_type = 'png',
  })
  if not placed then
    vim.api.nvim_buf_delete(bufnr, { force = true })
    return fail(failure('preview_unavailable', 'Could not render the PNG preview.'))
  end
  if type(callback) == 'function' then
    callback(nil, { path = path, kind = 'png', bufnr = bufnr })
  end
  return bufnr
end

--- Play an exported WAV through the hidden runtime's Web Audio context.
--
-- The helper enforces both export-root confinement and per-session audio
-- consent; playback never modifies the Strudel pattern or scheduler state.
---@param path string Confined absolute WAV path.
---@param callback callback|nil Called as `(err, result)`.
---@return any The session control result, or nil on validation failure.
---@private
function M.preview_wav(path, callback)
  local session = runtime.instance()
  if not session then
    if type(callback) == 'function' then
      callback(failure('runtime_unavailable', 'No strdl runtime session is active.'), nil)
    end
    return nil
  end
  return session:control('audio.preview', { { path = path } }, callback)
end

--- Preview a confined exported `.png` or `.wav` file.
--
-- Requires an explicit path inside `runtime.io.export.dir`. PNG previews open
-- inline via `vim.ui.img`; WAV previews require per-session consent.
---@param path string|nil Export path (absolute or relative to the export root).
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any Control result, bufnr, or false/nil on validation failure.
function M.preview(path, callback)
  local target = export_mod.resolve_preview_path(path, callback)
  if not target then
    return nil
  end
  if target.kind == 'png' then
    return M.preview_png(target.path, callback)
  end
  return M.preview_wav(target.path, callback)
end

return M
