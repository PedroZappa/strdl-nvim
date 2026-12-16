--- Filetype plugin bootstrap for Strudel buffers.
--
-- Runs when a buffer with the `strudel` filetype is opened. Delegates full
-- editor setup to `strdl.on_filetype(0)` when the plugin is available;
-- otherwise applies a minimal fallback that sets the buffer comment string and
-- enables incremental selection for plain-text editing.
---@module 'ftplugin.strudel'

local ok, strdl = pcall(require, 'strdl')
if ok then
  strdl.on_filetype(0)
else
  vim.bo.commentstring = '//%s'
  vim.b.strdl_incremental_selection = true
end
