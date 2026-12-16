--- Telescope extension registration entry point for strdl.nvim.
--
-- Loads the Telescope integration only when Telescope is importable; otherwise
-- the module resolves to an empty table so the optional dependency is harmless.
-- The picker and action surface comes from `strdl.telescope.extension()` and is
-- registered under the `strdl` extension namespace.
---@module 'telescope._extensions.strdl'

local ok, telescope = pcall(require, 'telescope')
if not ok then
  return {}
end

return telescope.register_extension(require('strdl.telescope').extension())
