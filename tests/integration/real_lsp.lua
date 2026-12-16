--- Smoke-check the published `strudel-lsp-server` v1 over a real LSP session.
--
-- This is an OPT-IN check that requires a real dependency: the published
-- `strudel-lsp-server` command on PATH (or via `STRDL_LSP_BIN`) and the smoke
-- fixture at `tests/fixtures/lsp/smoke.strudel`. It attaches the client, checks
-- the exact forwarded settings and stdio command, then issues a real
-- `textDocument/documentSymbol` request. It is NEVER part of `make check` or
-- `make verify`; run it only through the dedicated integration target with the
-- server installed.
---@module 'tests.integration.real_lsp'

local root = vim.env.STRDL_ROOT or vim.fn.getcwd()
local fixture = root .. '/tests/fixtures/lsp/smoke.strudel'

--- Print a labelled result and exit Neovim with a matching status.
--
-- Prints `KIND: MESSAGE`, then exits cleanly with `qa!` on `PASS` or with an
-- error via `cq` on any other kind.
---@param kind string Result label: `'PASS'` or a failure kind.
---@param message string Human-readable detail printed after the label.
---@return nil This function only prints and issues a Neovim quit command.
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

--- Report whether a table contains only keys from an allow-list.
--
-- Returns false for non-tables and for any key absent from `allowed`; missing
-- allowed keys are fine. Used to assert the exact forwardable LSP settings
-- surface with no extra keys leaking from newer server versions.
---@param value any Candidate value; must be a table with only allowed keys.
---@param allowed table<string,boolean> Set of permitted keys.
---@return boolean True when `value` is a table restricted to `allowed` keys.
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

--- Find the strdl LSP client attached to the smoke buffer.
--
-- Scans the clients attached to `bufnr` and returns the first whose name equals
-- `lsp.NAME`. Returns nil while no matching client has attached yet, allowing
-- the caller to poll until its deadline.
---@return client|nil The attached strdl client, or nil when not yet present.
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
