local root = vim.env.STRDL_ROOT or vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path
