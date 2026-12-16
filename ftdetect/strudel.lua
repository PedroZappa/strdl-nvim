--- Filetype detection bootstrap for Strudel buffers.
--
-- Loaded by Neovim's runtime `ftdetect` mechanism. Uses `strdl.filetype.detect`
-- when the plugin is available, otherwise falls back to a minimal
-- `vim.filetype.add` registration so `.strudel` and `.strdl` files still get
-- the `strudel` filetype during startup or reduced installs.
---@module 'ftdetect.strudel'

local ok, filetype = pcall(require, 'strdl.filetype')
if ok then
  filetype.detect()
else
  vim.filetype.add({
    extension = {
      strudel = 'strudel',
      strdl = 'strudel',
    },
  })
end
