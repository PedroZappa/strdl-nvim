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

local deadline = vim.loop.now() + 20000
local finished = false
local requested = false
local timer = vim.loop.new_timer()

local function stop(kind, message)
  if finished then
    return
  end
  finished = true
  timer:stop()
  timer:close()
  finish(kind, message)
end

timer:start(100, 100, vim.schedule_wrap(function()
  if finished then
    return
  end
  if vim.loop.now() >= deadline then
    stop('FAIL', 'smoke check timed out waiting for the published-v1 server')
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  local client
  for _, candidate in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
    if candidate.name == 'strdl_lsp' then
      client = candidate
      break
    end
  end

  if not client then
    return
  end

  local settings = client.config.settings or {}
  local strudel_settings = settings.strudelLsp
  if not has_only_keys(settings, { strudelLsp = true }) then
    stop('FAIL', 'LSP settings contain an unexpected top-level key')
    return
  end
  if not has_only_keys(strudel_settings, { diagnostics = true, inlayHints = true }) then
    stop('FAIL', 'strudelLsp settings contain an unexpected key')
    return
  end
  if not has_only_keys(strudel_settings.diagnostics, { enabled = true, severity = true }) then
    stop('FAIL', 'diagnostics settings contain an unexpected key')
    return
  end
  if not has_only_keys(strudel_settings.inlayHints, { enabled = true }) then
    stop('FAIL', 'inlayHints settings contain an unexpected key')
    return
  end
  if type(client.config.cmd) ~= 'table' or not tostring(client.config.cmd[1]):find('strudel-lsp-server', 1, true) then
    stop('FAIL', 'client is not using the published stdio server command')
    return
  end

  if requested then
    return
  end
  requested = true

  client:request('textDocument/documentSymbol', {
    textDocument = vim.lsp.util.make_text_document_params(bufnr),
  }, function(err)
    if err then
      stop('FAIL', 'documentSymbol request failed: ' .. tostring(err.message or err))
      return
    end
    stop('PASS', 'published-v1 server attached with exact settings and answered documentSymbol')
  end, bufnr)
end))
