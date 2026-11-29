local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path
vim.cmd('filetype plugin indent on')

local test = require('tests.testutil')
require('strdl.filetype').detect()

test.run('extensions map to strudel filetype', function()
  for _, name in ipairs({ 'example.strudel', 'example.strdl' }) do
    test.eq(vim.filetype.match({ filename = '/tmp/' .. name }), 'strudel', name)
  end
end)

test.run('ftplugin sets editing options without mutating buffers', function()
  local strdl = require('strdl')
  test.ok(strdl.setup({
    config_version = 1,
    lsp = { enable = false },
    runtime = { enable = false, provider = 'noop' },
  }), 'setup should succeed')

  vim.cmd('enew!')
  vim.api.nvim_buf_set_name(0, '/tmp/wp1-example.strudel')
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'setCpm(120)' })
  vim.bo.filetype = 'strudel'
  strdl.on_filetype(0)

  test.eq(vim.bo.filetype, 'strudel', 'filetype')
  test.eq(vim.bo.commentstring, '//%s', 'commentstring')
  test.eq(vim.b.strdl_incremental_selection, true, 'incremental-selection flag')
  test.eq(vim.wo.foldmethod, 'expr', 'foldmethod')
  test.eq(vim.wo.foldexpr, 'v:lua.vim.treesitter.foldexpr()', 'foldexpr')
  test.eq(vim.api.nvim_buf_get_lines(0, 0, -1, false)[1], 'setCpm(120)', 'buffer unchanged')

  local ts = require('strdl.ts')
  if ts.status().ready then
    test.ok(vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()] ~= nil, 'Tree-sitter highlight active')
  end
end)

test.run('StrdlInfo command is registered', function()
  local commands = vim.api.nvim_get_commands({})
  test.ok(commands.StrdlInfo ~= nil, 'StrdlInfo exists')
end)

test.finish()
