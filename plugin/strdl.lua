--- Plugin bootstrap for strdl.nvim.
--
-- Sourced once by Neovim from `plugin/`. Guards on `vim.g.loaded_strdl` to make
-- repeated sourcing idempotent, then delegates all real work to
-- `strdl.setup()`. No other logic lives in this file.
---@module 'plugin.strdl'

if vim.g.loaded_strdl then
  return
end
vim.g.loaded_strdl = 1

require('strdl').setup()
