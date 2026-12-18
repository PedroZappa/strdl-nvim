--- Deterministic unit specs for the song-structure scaffold edit.
--
-- Covers the fixed template, structural validation, insertion at the cursor,
-- one-step undo, the absence of evaluation, refusals, and the command/keymap
-- surface. No real browser, LSP server, network or visible window is involved.
---@module 'tests.unit.scaffold_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local scaffold = require('strdl.scaffold')

--- Create a valid Strudel scratch buffer for an edit test.
---@param lines string[] Initial buffer lines.
---@return bufnr The new buffer number, current in a window.
---@private
local function scratch(lines)
  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_name(bufnr, vim.fn.tempname() .. '.strudel')
  vim.bo[bufnr].filetype = 'strudel'
  vim.bo[bufnr].undolevels = 1000
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].undolevels = vim.bo[bufnr].undolevels
  return bufnr
end

--- Count `User StrdlEvalPre` events emitted during a callback.
---@param fn callback Operation under test.
---@return integer Number of evaluation events observed.
---@private
local function count_evals(fn)
  local count = 0
  local group = vim.api.nvim_create_augroup('StrdlScaffoldSpec', { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'StrdlEvalPre',
    callback = function()
      count = count + 1
    end,
  })
  fn()
  vim.api.nvim_del_augroup_by_id(group)
  return count
end

--- The fixed template matches the bounded arrange contract.
test.run('fixed template is valid and bounded', function()
  local lines = scaffold.lines()
  test.eq(#lines, 11, 'the template has eleven lines')
  local ok, err = scaffold.validate(lines)
  test.eq(ok, true, 'the template validates')
  test.eq(err, nil, 'no validation error is reported')

  local joined = table.concat(lines, '\n')
  test.ok(joined:find('arrange(', 1, true) ~= nil, 'template uses arrange')
  for _, name in ipairs({ 'intro', 'verse', 'chorus', 'outro' }) do
    test.ok(joined:find('const ' .. name .. ' =', 1, true) ~= nil,
      'template declares ' .. name)
  end
  test.ok(#joined < 1024, 'template stays under the byte bound')

  local fixture = root .. '/tests/fixtures/scaffold/basic.strudel'
  local handle = io.open(fixture, 'r')
  test.ok(handle ~= nil, 'the real-engine fixture exists')
  if handle then
    test.eq(handle:read('*a'), joined .. '\n', 'the fixture matches the module template')
    handle:close()
  end
end)

--- Validation rejects malformed candidates rather than mutating a buffer.
test.run('validation rejects malformed templates', function()
  test.eq(scaffold.validate({}), false, 'empty lines are rejected')
  test.eq(scaffold.validate({ 'x', 'y' }), false, 'a short template is rejected')

  local bad_section = scaffold.lines()
  bad_section[1] = 'const intro = evil("code")'
  test.eq(scaffold.validate(bad_section), false, 'an unknown section body is rejected')

  local bad_cycles = scaffold.lines()
  bad_cycles[7] = '  [999, intro],'
  test.eq(scaffold.validate(bad_cycles), false, 'an out-of-range cycle count is rejected')

  local bad_tail = scaffold.lines()
  bad_tail[11] = ') -- extra'
  test.eq(scaffold.validate(bad_tail), false, 'a malformed arrange tail is rejected')

  local long = scaffold.lines()
  long[12] = ')'
  test.eq(scaffold.validate(long), false, 'an extra line is rejected')
end)

--- A scaffold is inserted at the cursor as one undoable, non-evaluating edit.
test.run('scaffold inserts at the cursor in one undo step', function()
  local bufnr = scratch({ 'note("bd")', 'setCpm(120)' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local template = scaffold.lines()
  local evals = count_evals(function()
    local result, err = scaffold.apply(bufnr)
    test.eq(err, nil, 'apply succeeds')
    test.eq(result.changed, true, 'result reports a change')
    test.eq(result.inserted_lines, #template, 'all template lines are inserted')
    test.eq(result.row, 1, 'the zero-based cursor row is used')
  end)
  test.eq(evals, 0, 'insertion never evaluates')

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(#lines, 2 + #template, 'original and template lines are both present')
  test.eq(lines[1], 'note("bd")', 'source above the cursor is preserved')
  test.eq(lines[2], template[1], 'template starts at the cursor row')
  test.eq(lines[#lines], 'setCpm(120)', 'source below the cursor is preserved')

  vim.cmd('undo')
  local restored = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(#restored, 2, 'one undo removes the whole template')
  test.eq(restored[2], 'setCpm(120)', 'original source is restored')
end)

--- Refusals are explicit and never mutate the buffer.
test.run('invalid buffers and non-Strudel buffers are refused', function()
  local notify = require('strdl.notify')
  local original = notify.safe
  local warnings = {}
  notify.safe = function(message, level)
    warnings[#warnings + 1] = { message = message, level = level }
  end

  local result, err = scaffold.apply(99999)
  test.eq(result, nil, 'no result for an invalid buffer')
  test.eq(err.code, 'invalid_bufnr', 'invalid buffer error is stable')
  test.eq(#warnings, 1, 'an invalid buffer emits one non-modal warning')
  test.ok(warnings[1].message:find('valid buffer', 1, true) ~= nil,
    'warning names the invalid buffer')
  test.eq(warnings[1].level, vim.log.levels.WARN, 'warning uses WARN level')

  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  vim.bo[bufnr].filetype = 'lua'
  local lua_result, lua_err = scaffold.apply(bufnr)
  notify.safe = original
  test.eq(lua_result, nil, 'no result for a non-Strudel buffer')
  test.eq(lua_err.code, 'not_strudel', 'non-Strudel error is stable')
  test.eq(#warnings, 2, 'a non-Strudel buffer emits one non-modal warning')
  test.ok(warnings[2].message:find('Strudel buffers', 1, true) ~= nil,
    'warning names the Strudel-only requirement')
  test.eq(warnings[2].level, vim.log.levels.WARN, 'warning uses WARN level')
  local unchanged = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(#unchanged, 1, 'buffer is unchanged')
  test.eq(unchanged[1], '', 'the empty buffer line is preserved')
end)

--- The command and shortcut are thin wrappers over the canonical API.
test.run('StrdlScaffold command and leader mapping use the API', function()
  local strdl = require('strdl')
  local api = require('strdl.api')
  test.ok(strdl.setup({
    config_version = 1,
    lsp = { enable = false },
    runtime = { enable = false, provider = 'noop' },
  }), 'setup succeeds with the runtime disabled')

  local bufnr = scratch({ 'note("bd")' })
  strdl.on_filetype(bufnr)
  local commands = vim.api.nvim_get_commands({})
  test.ok(commands.StrdlScaffold ~= nil, 'StrdlScaffold is registered')
  test.eq(tostring(commands.StrdlScaffold.nargs), '0', 'the command takes no arguments')

  local leader = vim.g.mapleader ~= nil and vim.g.mapleader ~= '' and vim.g.mapleader or '\\'
  local found = {}
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    found[mapping.lhs] = mapping
  end
  test.ok(found[leader .. 'sC'] ~= nil, 'leader sC is mapped')
  test.ok(found[leader .. 'sC'].desc:find('scaffold', 1, true) ~= nil,
    'mapping describes the scaffold')
  test.eq(type(api.scaffold), 'function', 'the canonical API exposes scaffold')

  vim.cmd('StrdlScaffold')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[1], scaffold.lines()[1], 'the command routes through the API')
end)

--- A conflicting `<leader>sC` mapping is replaced in a Strudel buffer.
test.run('an occupied leader sC mapping is overridden in the Strudel buffer', function()
  local keymaps = require('strdl.keymaps')
  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  vim.bo[bufnr].filetype = 'strudel'
  local leader = vim.g.mapleader ~= nil and vim.g.mapleader ~= '' and vim.g.mapleader or '\\'
  local lhs = leader .. 'sC'
  vim.api.nvim_buf_set_keymap(bufnr, 'n', lhs, ':echo "mine"<CR>', {})

  local created = keymaps.setup(bufnr, nil)
  local found
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == lhs then
      found = mapping
    end
  end
  test.ok(found ~= nil, 'sC is mapped in the Strudel buffer')
  test.eq(found.desc, 'Strudel: insert song scaffold',
    'the plugin mapping replaces the conflicting one')
  local claimed = false
  for _, record in ipairs(created) do
    if record.lhs == '<leader>sC' then
      claimed = true
    end
  end
  test.eq(claimed, true, 'the plugin claims sC')
end)

test.finish()
