local root = vim.env.STRDL_ROOT or vim.fn.getcwd()

local function finish(kind, message)
  print(kind .. ': ' .. message)
  vim.cmd(kind == 'PASS' and 'qa!' or 'cq')
end

local telescope_ok, telescope = pcall(require, 'telescope')
if not telescope_ok or type(telescope) ~= 'table' then
  print('SKIP: telescope.nvim is not available to Neovim')
  vim.cmd('qa!')
  return
end

local strdl_ok, strdl = pcall(require, 'strdl')
if not strdl_ok then
  finish('FAIL', 'could not load strdl: ' .. tostring(strdl))
  return
end

local setup_ok = strdl.setup({
  config_version = 1,
  runtime = { enable = false },
  snippets = { dirs = { root .. '/tests/fixtures/snippets' } },
})
if not setup_ok then
  finish('FAIL', 'strdl.setup() rejected the smoke configuration')
  return
end

local loaded, load_err = pcall(telescope.load_extension, 'strdl')
if not loaded then
  finish('FAIL', 'telescope.load_extension("strdl") failed: ' .. tostring(load_err))
  return
end

local extension = telescope.extensions and telescope.extensions.strdl
if type(extension) ~= 'table' or type(extension.snippets) ~= 'function' then
  finish('FAIL', 'strdl extension did not export snippets()')
  return
end

if vim.api.nvim_get_commands({}).Telescope == nil then
  finish('FAIL', ':Telescope command is not defined by the installed telescope.nvim')
  return
end

local entries = strdl.snippets.available()
if #entries == 0 then
  finish('FAIL', 'configured snippet directory produced no entries')
  return
end

local snippets = require('strdl.snippets')
for _, action in ipairs({ 'new_buffer', 'insert_at_cursor', 'preview_only' }) do
  local normalized, err = snippets.normalize_action(action)
  if not normalized or err then
    finish('FAIL', 'action ' .. action .. ' is not available: ' .. tostring(err and err.message or err))
    return
  end
end

local preview = snippets.preview_lines(entries[1])
if type(preview) ~= 'table' or #preview == 0 then
  finish('FAIL', 'snippet preview produced no lines')
  return
end

print('MANUAL: confirm preview highlighting and <CR>/<C-i>/<C-p> actions in an interactive session')
finish('PASS', ':Telescope strdl snippets is registered with all three shared actions')
