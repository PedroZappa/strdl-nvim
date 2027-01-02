--- Smoke-check the published `strudel-lsp-server` v1 over a real LSP session.
--
-- This is an OPT-IN check that requires a real dependency: the published
-- `strudel-lsp-server` command on PATH (or via `STRDL_LSP_BIN`) and the smoke
-- fixture at `tests/fixtures/lsp/smoke.strudel`. It attaches the client, checks
-- the exact forwarded settings and stdio command, then issues real
-- `textDocument/documentSymbol`, `textDocument/formatting`,
-- `textDocument/diagnostic` and `textDocument/hover` requests. The formatting
-- check asserts a narrow `TextEdit` (ADR-196); the diagnostics and hover checks
-- assert the Kabelsalat `S` fact (ADR-201). It is NEVER part of
-- `make check` or `make verify`; run it only through the dedicated integration
-- target with the server installed.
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

--- Issue an LSP request and poll for its response while events are delivered.
--
-- Returns an error message instead of exiting so callers can retry cancellable
-- methods. No timer is left alive after `-l` returns.
---@param client table The attached strdl LSP client.
---@param method string LSP method name.
---@param params table Request parameters.
---@param target_bufnr integer Buffer number passed to `client:request`.
---@param label string Label used in failure messages.
---@return table|nil Response result, or nil on timeout or error.
---@return string|nil Failure message when the result is nil.
local function request_sync(client, method, params, target_bufnr, label)
  local responded = false
  local request_err
  local result
  client:request(method, params, function(err, res)
    responded = true
    request_err = err
    result = res
  end, target_bufnr)
  local deadline = vim.loop.now() + 5000
  while not responded and vim.loop.now() < deadline do
    vim.wait(50)
  end
  if not responded then
    return nil, label .. ' timed out'
  end
  if request_err then
    return nil, label .. ' failed: ' .. tostring(request_err.message or request_err)
  end
  return result
end

local format_uri = vim.uri_from_fname(root .. '/tests/fixtures/lsp/format_probe.strudel')
local format_source = 'note("c4 eb3 g3")  .gain(0.5)\n'
client:notify('textDocument/didOpen', {
  textDocument = {
    uri = format_uri,
    languageId = 'strudel',
    version = 1,
    text = format_source,
  },
})
local edits, edits_err = request_sync(client, 'textDocument/formatting', {
  textDocument = { uri = format_uri },
  options = { tabSize = 2, insertSpaces = true },
}, bufnr, 'textDocument/formatting')
if not edits then
  finish('FAIL', edits_err)
  return
end
if type(edits) ~= 'table' or #edits ~= 1 then
  finish('FAIL', 'formatting did not return a single TextEdit')
  return
end
local edit = edits[1]
local start_line = edit.range.start.line
local end_line = edit.range['end'].line
local start_char = edit.range.start.character
local end_char = edit.range['end'].character
if start_line ~= 0 or end_line ~= 0 or (end_char - start_char) >= #format_source then
  finish('FAIL', 'formatting returned a whole-document edit instead of a narrow edit')
  return
end
local formatted = format_source:sub(1, start_char) .. edit.newText
  .. format_source:sub(end_char + 1)
if formatted ~= 'note("c4 eb3 g3").gain(0.5)\n' then
  finish('FAIL', 'formatting result did not remove the extra spaces')
  return
end

local kabel_uri = vim.uri_from_fname(root .. '/tests/fixtures/lsp/kabel_probe.strudel')
local kabel_source =
  'note("c4 eb3 g3").K(() => { const f = S("0 1 2"); saw(f).out(); })\nUnknownHelper(1)\n'
client:notify('textDocument/didOpen', {
  textDocument = {
    uri = kabel_uri,
    languageId = 'strudel',
    version = 1,
    text = kabel_source,
  },
})
local diagnostic_report
local diag_deadline = vim.loop.now() + 20000
repeat
  local report, report_err = request_sync(client, 'textDocument/diagnostic', {
    textDocument = { uri = kabel_uri },
  }, bufnr, 'textDocument/diagnostic')
  if report then
    diagnostic_report = report
    break
  end
  if not tostring(report_err):find('cancelled', 1, true) then
    finish('FAIL', report_err)
    return
  end
  vim.wait(50)
until vim.loop.now() >= diag_deadline
if not diagnostic_report then
  finish('FAIL', 'textDocument/diagnostic remained cancelled')
  return
end
local diagnostics = diagnostic_report.items
if type(diagnostics) ~= 'table' then
  finish('FAIL', 'diagnostic report has no items array')
  return
end
if #diagnostics ~= 1 or diagnostics[1].code ~= 'unknown-global'
    or not tostring(diagnostics[1].message):find('UnknownHelper', 1, true) then
  finish('FAIL', 'K(...) S fact did not suppress the false unknown-global')
  return
end
local s_pos = kabel_source:find('S("0 1 2")', 1, true)
local hover, hover_err = request_sync(client, 'textDocument/hover', {
  textDocument = { uri = kabel_uri },
  position = { line = 0, character = s_pos - 1 },
}, bufnr, 'textDocument/hover')
if not hover then
  finish('FAIL', hover_err)
  return
end
local hover_text = type(hover.contents) == 'table'
  and tostring(hover.contents.value) or tostring(hover.contents)
if not hover_text:find('Kabelsalat', 1, true)
    or not hover_text:find('@strudel/core@1.3.0', 1, true) then
  finish('FAIL', 'S hover lacks Kabelsalat provenance')
  return
end
finish('PASS', 'published-v1 server attached with exact settings, answered documentSymbol, '
  .. 'produced a narrow formatting edit and K(...) S diagnostics with hover')
