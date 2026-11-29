local root = vim.env.STRDL_ROOT or vim.fn.getcwd()

local function finish(kind, message)
  print(kind .. ': ' .. message)
  vim.cmd(kind == 'PASS' and 'qa!' or kind == 'SKIP' and 'qa!' or 'cq')
end

local config = require('strdl.config')
local expected_abi = config.defaults().parser.abi

if type(vim.treesitter.language.version) ~= 'function' then
  finish('SKIP', 'this Neovim build does not expose vim.treesitter.language.version()')
  return
end

local actual_abi = vim.treesitter.language.version()
if actual_abi ~= expected_abi then
  finish('FAIL', 'Tree-sitter ABI ' .. tostring(actual_abi) .. ' does not match pinned ABI ' .. expected_abi)
  return
end

local added, add_err = pcall(vim.treesitter.language.add, 'strudel')
if not added then
  finish('SKIP', 'strudel parser is not installed: ' .. tostring(add_err))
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

finish('PASS', 'ABI ' .. actual_abi .. ' matches the pin and both official queries parse')
