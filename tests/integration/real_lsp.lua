local root = vim.env.STRDL_ROOT or vim.fn.getcwd()
local fixture = root .. '/tests/fixtures/lsp/smoke.strudel'

local function finish(kind, message)
  print(kind .. ': ' .. message)
  vim.cmd(kind == 'PASS' and 'qa!' or 'cq')
end

local ok, strdl = pcall(require, 'strdl')
if not ok then
  finish('FAIL', 'could not load strdl: ' .. tostring(strdl))
  return
end

local lsp = require('strdl.lsp')
local lsp_bin = vim.env.STRDL_LSP_BIN or 'strudel-lsp-server'
local setup_ok = strdl.setup({
  config_version = 1,
  lsp = { enable = true, cmd = { lsp_bin } },
  runtime = { enable = false },
})
if not setup_ok then
  finish('FAIL', 'strdl.setup() rejected the smoke configuration')
  return
end

vim.cmd.edit(fixture)
vim.bo.filetype = 'strudel'

local function has_only_keys(value, allowed)
  if type(value) ~= 'table' then
    return false
  end
  for key in pairs(value) do
    if not allowed[key] then
      return false
    end
  end
  return true
end

local bufnr = vim.api.nvim_get_current_buf()

local function find_client()
  for _, candidate in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
    if candidate.name == lsp.NAME then
      return candidate
    end
  end
end

local attach_deadline = vim.loop.now() + 20000
local client
while vim.loop.now() < attach_deadline do
  client = find_client()
  if client then
    break
  end
  vim.wait(50)
end
if not client then
  finish('FAIL', 'smoke check timed out waiting for the published-v1 server')
  return
end
local settings = client.config.settings or {}
local strudel_settings = settings.strudelLsp
if not has_only_keys(settings, { strudelLsp = true }) then
  finish('FAIL', 'LSP settings contain an unexpected top-level key')
  return
end
if not has_only_keys(strudel_settings, { diagnostics = true, inlayHints = true }) then
  finish('FAIL', 'strudelLsp settings contain an unexpected key')
  return
end
if not has_only_keys(strudel_settings.diagnostics, { enabled = true, severity = true }) then
  finish('FAIL', 'diagnostics settings contain an unexpected key')
  return
end
if not has_only_keys(strudel_settings.inlayHints, { enabled = true }) then
  finish('FAIL', 'inlayHints settings contain an unexpected key')
  return
end
if type(client.config.cmd) ~= 'table' or not tostring(client.config.cmd[1]):find('strudel-lsp-server', 1, true) then
  finish('FAIL', 'client is not using the published stdio server command')
  return
end

local responded = false
local request_err
client:request('textDocument/documentSymbol', {
  textDocument = vim.lsp.util.make_text_document_params(bufnr),
}, function(err)
  responded = true
  request_err = err
end, bufnr)

local response_deadline = vim.loop.now() + 20000
while not responded and vim.loop.now() < response_deadline do
  vim.wait(50)
end
if not responded then
  finish('FAIL', 'smoke check timed out waiting for documentSymbol')
  return
end
if request_err then
  finish('FAIL', 'documentSymbol request failed: ' .. tostring(request_err.message or request_err))
  return
end
finish('PASS', 'published-v1 server attached with exact settings and answered documentSymbol')
