--- Static strudel_lsp client configuration for Neovim's built-in `vim.lsp`.
--
-- Exports a plain client-config table assembled from `strdl.config` defaults
-- and `strdl.lsp` helpers. Kept as a standalone file so the client can be
-- declared outside the plugin's runtime setup while sharing the exact command,
-- root markers, settings, capabilities and attach handler.
---@module 'lsp.strudel_lsp'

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
  --- Attach the Strudel LSP client to a buffer.
  --
  -- Forwards the attach event to `strdl.lsp.on_attach`, which configures
  -- diagnostics, completion, folding, semantic tokens and keymaps for the
  -- buffer. See the delegated function for the full set of side effects.
  ---@param client client The attaching LSP client.
  ---@param bufnr bufnr The buffer the client attached to.
  ---@see strdl.lsp.on_attach
  on_attach = function(client, bufnr)
    lsp.on_attach(client, bufnr)
  end,
}
