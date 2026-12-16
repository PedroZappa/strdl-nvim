--- Headless Neovim bootstrap used by the strdl.nvim test runner.
--
-- Prepends `STRDL_ROOT` (or the current working directory) to the runtime
-- path and to `package.path` so the plugin's `strdl.*` modules and the
-- `tests.*` harness are importable without installing the plugin. Loaded with
-- `nvim -u` before any spec; it performs no plugin setup itself.
---@module 'tests.minimal_init'

local root = vim.env.STRDL_ROOT or vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path
