--- Deterministic unit specs for the `@strdl` metadata edit.
--
-- Covers insertion, in-place update, prompt cancellation, sanitization,
-- snippet-parser compatibility, one-step undo, the absence of evaluation, and
-- the command/keymap surface. No real browser, LSP server, network or visible
-- window is involved; `vim.ui.input` is stubbed synchronously where needed.
---@module 'tests.unit.metadata_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local metadata = require('strdl.metadata')

--- Create a valid Strudel scratch buffer for an edit test.
--
-- Uses a unique temporary name so repeated calls never collide with a live
-- buffer from an earlier case in the same spec process.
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
  -- Assigning undolevels to itself breaks the undo sequence so the header edit
  -- below is its own undo block, as it is during interactive use.
  vim.bo[bufnr].undolevels = vim.bo[bufnr].undolevels
  return bufnr
end

--- Replace `vim.ui.input` with a synchronous handler and return its restore.
---@param handler callback Handler receiving `(opts, callback)`.
---@return callback Restore closure.
---@private
local function stub_input(handler)
  local original = vim.ui.input
  vim.ui.input = handler
  return function()
    vim.ui.input = original
  end
end

--- Count `User StrdlEvalPre` events emitted during a callback.
---@param fn callback Operation under test.
---@return integer Number of evaluation events observed.
---@private
local function count_evals(fn)
  local count = 0
  local group = vim.api.nvim_create_augroup('StrdlMetadataSpec', { clear = true })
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

--- An applied header is written in the snippet parser's exact dialect.
test.run('inserted header is accepted by the snippet parser', function()
  local bufnr = scratch({ 'note("c e g")', 'setCpm(120)' })
  local result, err = metadata.apply(bufnr, {
    title = 'My Song',
    tags = 'techno,live',
    description = 'a short set',
  })
  test.eq(err, nil, 'apply succeeds')
  test.eq(result.changed, true, 'result reports a change')
  test.eq(result.updated, false, 'a new header is inserted, not updated')
  test.eq(result.header_lines, 3, 'three metadata lines are written')

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[1], '// @strdl title: My Song', 'title uses the canonical dialect')
  test.eq(lines[2], '// @strdl tags: techno,live', 'tags use the canonical dialect')
  test.eq(lines[3], '// @strdl description: a short set', 'description uses the canonical dialect')
  test.eq(lines[4], 'note("c e g")', 'source lines are preserved')
  test.eq(lines[5], 'setCpm(120)', 'all source lines are preserved')

  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  local path = vim.fs.joinpath(dir, 'song.strudel')
  vim.fn.writefile(lines, path)
  local config = require('strdl.config')
  local snippets = require('strdl.snippets')
  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { dirs = { dir }, builtin = false } }),
    'config setup succeeds')
  local entries = snippets.available({})
  test.eq(#entries, 1, 'the header makes the file a valid snippet')
  test.eq(entries[1].name, 'My Song', 'the snippet parser reads the inserted title')
  test.ok(vim.tbl_contains(entries[1].tags, 'techno'), 'the snippet parser reads the tags')
  test.eq(entries[1].description, 'a short set', 'the snippet parser reads the description')
  vim.fn.delete(dir, 'rf')
end)

--- A second invocation replaces the existing header without duplicating it.
test.run('update replaces an existing header in place', function()
  local bufnr = scratch({
    '-- @strdl title: Old',
    '-- @strdl tags: old',
    'note("bd")',
    'setCpm(90)',
  })
  local result, err = metadata.apply(bufnr, { title = 'New', tags = 'new', description = 'now' })
  test.eq(err, nil, 'update succeeds')
  test.eq(result.updated, true, 'the existing header is updated')

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(#lines, 5, 'the buffer does not grow on update')
  test.eq(lines[1], '// @strdl title: New', 'title is replaced')
  test.eq(lines[2], '// @strdl tags: new', 'tags are replaced')
  test.eq(lines[3], '// @strdl description: now', 'description is added')
  test.eq(lines[4], 'note("bd")', 'source line is preserved')
  test.eq(lines[5], 'setCpm(90)', 'second source line is preserved')

  local _, err2 = metadata.apply(bufnr, { title = 'New', tags = 'new', description = 'now' })
  test.eq(err2, nil, 'reapplying the same values still succeeds')
  local again = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(#again, #lines, 'reapplying does not duplicate the header')
end)

--- Cancelling any prompt must leave the buffer exactly as it was.
test.run('cancelling a prompt changes nothing', function()
  local bufnr = scratch({ 'note("bd")' })
  local prompts = {}
  local restore = stub_input(function(opts, callback)
    prompts[#prompts + 1] = opts
    callback(nil)
  end)
  local result, err
  local started = metadata.prompt({ bufnr = bufnr }, function(callback_err, callback_result)
    err, result = callback_err, callback_result
  end)
  restore()

  test.eq(started, true, 'prompting started')
  test.eq(#prompts, 1, 'the cancel stops further prompts')
  test.eq(err, nil, 'cancellation is not an error')
  test.eq(result.cancelled, true, 'result reports cancellation')
  test.eq(result.changed, false, 'result reports no change')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(#lines, 1, 'buffer line count is unchanged')
  test.eq(lines[1], 'note("bd")', 'buffer content is unchanged')
end)

--- Interactive prompts offer existing values as defaults and apply in order.
test.run('prompts use existing values as defaults', function()
  local bufnr = scratch({
    '// @strdl title: Existing',
    '// @strdl tags: old',
    'note("bd")',
  })
  local prompts = {}
  local answers = { 'Existing title', 'new', 'live' }
  local index = 0
  local restore = stub_input(function(opts, callback)
    index = index + 1
    prompts[index] = opts
    callback(answers[index])
  end)
  local result, err
  metadata.prompt({ bufnr = bufnr }, function(callback_err, callback_result)
    err, result = callback_err, callback_result
  end)
  restore()

  test.eq(err, nil, 'prompt path applies without error')
  test.eq(result.changed, true, 'prompt path reports a change')
  test.eq(#prompts, 3, 'title, tags and description are prompted in order')
  test.eq(prompts[1].default, 'Existing', 'title default comes from the header')
  test.eq(prompts[2].default, 'old', 'tags default comes from the header')
  test.eq(prompts[3].default, '', 'description default is empty when absent')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[1], '// @strdl title: Existing title', 'prompted title is written')
  test.eq(lines[2], '// @strdl tags: new', 'prompted tags are written')
  test.eq(lines[3], '// @strdl description: live', 'prompted description is written')
  test.eq(lines[4], 'note("bd")', 'source is preserved through the prompt path')
end)

--- Unsafe, oversized and context-invalid edits are refused without mutation.
test.run('invalid values and buffers are refused without mutation', function()
  local bufnr = scratch({ 'note("bd")' })
  local before = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

  local result, err = metadata.apply(bufnr, { title = 'bad\nvalue' })
  test.eq(result, nil, 'a newline value is refused')
  test.eq(err.code, 'invalid_value', 'newline value has a stable code')

  result, err = metadata.apply(bufnr, { title = string.rep('x', 201) })
  test.eq(result, nil, 'an oversized value is refused')
  test.eq(err.code, 'value_too_long', 'oversized value has a stable code')

  result, err = metadata.apply(bufnr, { title = '' })
  test.eq(result, nil, 'an empty title is refused')
  test.eq(err.code, 'invalid_title', 'empty title has a stable code')

  local other = vim.api.nvim_create_buf(true, false)
  vim.bo[other].filetype = 'lua'
  result, err = metadata.apply(other, { title = 'Nope' })
  test.eq(result, nil, 'a non-Strudel buffer is refused')
  test.eq(err.code, 'not_strudel', 'non-Strudel refusal has a stable code')
  vim.api.nvim_buf_delete(other, { force = true })

  local split = scratch({
    '// @strdl title: First',
    'note("bd")',
    '-- @strdl tags: later',
  })
  result, err = metadata.apply(split, { title = 'Joined' })
  test.eq(result, nil, 'a split header is refused')
  test.eq(err.code, 'non_contiguous_header', 'split header has a stable code')
  test.eq(vim.api.nvim_buf_get_lines(split, 0, -1, false)[2], 'note("bd")', 'split header is untouched')

  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[1], before[1], 'refusals do not mutate the buffer')
end)

--- One buffer write means one undo restores the pre-edit buffer.
test.run('the header edit is one undo step and does not evaluate', function()
  local bufnr = scratch({ 'note("bd")', 'setCpm(120)' })
  local evals = count_evals(function()
    local result, err = metadata.apply(bufnr, { title = 'Undo me', tags = 'x' })
    test.eq(err, nil, 'apply succeeds inside the count_evals wrapper')
    test.eq(result.changed, true, 'change is reported')
  end)
  test.eq(evals, 0, 'applying metadata emits no eval event')

  vim.cmd('undo')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(#lines, 2, 'undo removes the whole header')
  test.eq(lines[1], 'note("bd")', 'undo restores the first source line')
  test.eq(lines[2], 'setCpm(120)', 'undo restores the second source line')
end)

--- The command and shortcut are thin wrappers over the canonical API.
test.run('StrdlMetadata command and leader mapping use the API', function()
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
  test.ok(commands.StrdlMetadata ~= nil, 'StrdlMetadata is registered')
  test.eq(tostring(commands.StrdlMetadata.nargs), '0', 'the command takes no arguments')

  local leader = vim.g.mapleader ~= nil and vim.g.mapleader ~= '' and vim.g.mapleader or '\\'
  local found = {}
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    found[mapping.lhs] = mapping
  end
  test.ok(found[leader .. 'sM'] ~= nil, 'leader sM is mapped')
  test.ok(found[leader .. 'sM'].desc:find('metadata', 1, true) ~= nil, 'mapping describes metadata')
  test.eq(api.metadata ~= nil, true, 'the canonical API exposes metadata')

  local answers = { 'Command Song', 'tags', 'via command' }
  local answer_index = 0
  local restore = stub_input(function(_, callback)
    answer_index = answer_index + 1
    callback(answers[answer_index])
  end)
  vim.cmd('StrdlMetadata')
  restore()
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[1], '// @strdl title: Command Song', 'the command routes through the API')
end)

--- A conflicting `<leader>sM` mapping is replaced in a Strudel buffer.
test.run('an occupied leader sM mapping is overridden in the Strudel buffer', function()
  local keymaps = require('strdl.keymaps')
  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  vim.bo[bufnr].filetype = 'strudel'
  local leader = vim.g.mapleader ~= nil and vim.g.mapleader ~= '' and vim.g.mapleader or '\\'
  local lhs = leader .. 'sM'
  vim.api.nvim_buf_set_keymap(bufnr, 'n', lhs, ':echo "mine"<CR>', {})

  local created = keymaps.setup(bufnr, nil)
  local found
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == lhs then
      found = mapping
    end
  end
  test.ok(found ~= nil, 'sM is mapped in the Strudel buffer')
  test.eq(found.desc, 'Strudel: add or update @strdl metadata',
    'the plugin mapping replaces the conflicting one')
  local claimed = false
  for _, record in ipairs(created) do
    if record.lhs == '<leader>sM' then
      claimed = true
    end
  end
  test.eq(claimed, true, 'the plugin claims sM')
end)

test.finish()
