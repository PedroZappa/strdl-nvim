--- Smoke-check a real Telescope install against the strdl snippets extension.
--
-- This is an OPT-IN check that requires a real dependency: `telescope.nvim`
-- discoverable by Neovim plus the snippet fixture directory under
-- `tests/fixtures/snippets`. It verifies the extension loads, exports
-- `snippets()`, registers `:Telescope`, and that all three shared snippet
-- actions and a preview resolve. It is NEVER part of `make check` or `make
-- verify`; run it only through the dedicated integration target with a real
-- Telescope install. Interactive key mappings still need manual confirmation.
---@module 'tests.integration.real_telescope'

local root = vim.env.STRDL_ROOT or vim.fn.getcwd()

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

local voices = require('strdl.voices')
local telescope_module = require('strdl.telescope')
local voice_entries = voices.SOURCE.available({ filter = 'AJKPercusyn' })
if #voice_entries == 0 then
  finish('FAIL', 'voice picker source produced no entries for AJKPercusyn')
  return
end
for _, action in ipairs({ 'insert', 'swap', 'preview_only' }) do
  local normalized, err = voices.SOURCE.normalize_action(action)
  if not normalized or err then
    finish('FAIL', 'voice action ' .. action .. ' is not available: '
      .. tostring(err and err.message or err))
    return
  end
end
local voice_preview = voices.SOURCE.preview_lines(voice_entries[1])
if type(voice_preview) ~= 'table' or #voice_preview == 0 then
  finish('FAIL', 'voice preview produced no lines')
  return
end
if type(telescope_module.pick) ~= 'function' then
  finish('FAIL', 'strdl.telescope.pick is missing')
  return
end

print('MANUAL: confirm preview highlighting and <CR>/<C-i>/<C-p> actions for snippets and voices')
finish('PASS', ':Telescope strdl snippets is registered; voice source parity with all three actions verified')
