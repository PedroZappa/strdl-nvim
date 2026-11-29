local config = require('strdl.config')
local lsp = require('strdl.lsp')

local defaults = config.defaults()

return {
  name = lsp.NAME,
  cmd = vim.deepcopy(defaults.lsp.cmd),
  filetypes = { 'strudel' },
  root_markers = vim.deepcopy(defaults.lsp.root_markers),
  settings = config.lsp_settings(),
  capabilities = lsp.client_capabilities(),
  on_attach = function(client, bufnr)
    lsp.on_attach(client, bufnr)
  end,
}
