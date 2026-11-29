local root = vim.env.STRDL_ROOT or vim.fn.getcwd()

local function finish(kind, message)
  print(kind .. ': ' .. message)
  vim.cmd(kind == 'PASS' and 'qa!' or kind == 'SKIP' and 'qa!' or 'cq')
end

local function runtime_abi()
  local language = vim.treesitter.language
  if type(language) == 'table' and type(language.version) == 'function' then
    return language.version()
  end
  if type(vim.treesitter.language_version) == 'function' then
    return vim.treesitter.language_version()
  end
  if type(vim.treesitter.language_version) == 'number' then
    return vim.treesitter.language_version
  end
  return nil
end

local strdl_ok, strdl = pcall(require, 'strdl')
if not strdl_ok then
  finish('FAIL', 'could not load strdl: ' .. tostring(strdl))
  return
end

local config = require('strdl.config')
local ts = require('strdl.ts')
local expected_abi = config.defaults().parser.abi
local actual_abi = runtime_abi()

if not actual_abi then
  finish('SKIP', 'this Neovim build does not expose Tree-sitter ABI information')
  return
end

if actual_abi ~= expected_abi then
  finish('FAIL', 'Tree-sitter ABI ' .. tostring(actual_abi) .. ' does not match pinned ABI ' .. expected_abi)
  return
end

local setup_ok = strdl.setup({
  config_version = 1,
  lsp = { enable = false },
  runtime = { enable = false, provider = 'noop' },
})
if not setup_ok then
  finish('SKIP', 'pinned parser is not installed: ' .. tostring(ts.status().error))
  return
end

local status = ts.status()
if not status.ready then
  finish('SKIP', 'pinned parser is not installed: ' .. tostring(status.error))
  return
end
if status.abi_mismatch then
  finish('FAIL', 'parser is not usable: ' .. tostring(status.error))
  return
end
if status.abi ~= expected_abi then
  finish('FAIL', 'plugin ABI ' .. tostring(status.abi) .. ' does not match pinned ABI ' .. expected_abi)
  return
end
if not status.parser_version_ok then
  finish('FAIL', 'parser version is ' .. tostring(status.parser_version) .. ', expected ' .. status.pin)
  return
end

for _, name in ipairs({ 'highlights', 'locals' }) do
  local path = root .. '/queries/strudel/' .. name .. '.scm'
  local file = io.open(path, 'r')
  if not file then
    finish('FAIL', 'missing query file: ' .. path)
    return
  end
  local source = file:read('*a')
  file:close()

  local parsed, parse_err = pcall(vim.treesitter.query.parse, 'strudel', source)
  if not parsed then
    finish('FAIL', name .. '.scm did not parse: ' .. tostring(parse_err))
    return
  end
end

vim.cmd('enew!')
local bufnr = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
  '// wp6 active highlight',
  'const pulse = note("c3 e3 g3").slow(2)',
})
vim.bo[bufnr].filetype = 'strudel'

local started, start_err = ts.start(bufnr)
if not started then
  finish('FAIL', 'Tree-sitter highlighting did not start: ' .. tostring(start_err))
  return
end
if vim.treesitter.highlighter.active[bufnr] == nil then
  finish('FAIL', 'Tree-sitter highlighter is not active on the Strudel buffer')
  return
end

local parser = vim.treesitter.get_parser(bufnr, 'strudel')
if not parser then
  finish('FAIL', 'no active Strudel parser for the buffer')
  return
end
local tree = parser:parse()[1]
if not tree then
  finish('FAIL', 'Strudel parser produced no syntax tree')
  return
end

local highlight_file = assert(io.open(root .. '/queries/strudel/highlights.scm', 'r'))
local highlight_source = highlight_file:read('*a')
highlight_file:close()
local parsed, query = pcall(vim.treesitter.query.parse, 'strudel', highlight_source)
if not parsed or not query then
  finish('FAIL', 'highlights.scm did not produce a query: ' .. tostring(query))
  return
end

local captures = 0
for _ in query:iter_captures(tree:root(), bufnr) do
  captures = captures + 1
end
if captures == 0 then
  finish('FAIL', 'official highlights.scm produced no captures for active Strudel code')
  return
end

finish('PASS', 'ABI ' .. actual_abi .. ', pinned parser ' .. status.parser_version ..
  ', both official queries parse, and ' .. captures .. ' highlight captures are active')
