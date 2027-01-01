--- Deterministic unit specs for the voice handle picker and literal edits.
---
--- Covers cursor resolution, insert/swap/preview actions, quote and chain
--- preservation, one undo step, refusal paths and the shared picker contract.
--- No evaluation, browser or network is involved.
---@module 'tests.unit.voices_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local voices = require('strdl.voices')

--- Create a Strudel scratch buffer.
---@param lines string[] Initial lines.
---@return bufnr New buffer number.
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
---@return integer Number of evaluation events.
---@private
local function count_evals(fn)
  local count = 0
  local group = vim.api.nvim_create_augroup('StrdlVoicesSpec', { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = group, pattern = 'StrdlEvalPre',
    callback = function() count = count + 1 end,
  })
  fn()
  vim.api.nvim_del_augroup_by_id(group)
  return count
end

test.run('sound_at_cursor resolves quoted s and sound literals', function()
  local bufnr = scratch({ 's("bd sd").gain(0.8)', 'sound(\'gm_piano\')' })
  local multi = voices.sound_at_cursor(bufnr, 0, 4)
  test.ok(multi ~= nil, 'cursor inside multi-token literal resolves')
  test.eq(multi.quote, '"', 'quote style is recorded')
  test.eq(multi.content, 'bd sd', 'literal content is recorded')
  test.eq(#multi.tokens, 2, 'two mini-notation tokens are found')
  test.eq(multi.token.text, 'bd', 'token under cursor is resolved')

  local single = voices.sound_at_cursor(bufnr, 1, 10)
  test.ok(single ~= nil, 'cursor inside sound literal resolves')
  test.eq(single.quote, "'", 'single quote style is recorded')
  test.eq(single.content, 'gm_piano', 'single handle literal content')
  test.eq(#single.tokens, 1, 'one token is found')

  test.eq(voices.sound_at_cursor(bufnr, 0, 0), nil,
    'cursor before the call does not resolve')
  test.eq(voices.sound_at_cursor(bufnr, 0, 18), nil,
    'cursor in trailing chain does not resolve')

  local comment = scratch({ '// s("bd")' })
  test.eq(voices.sound_at_cursor(comment, 0, 7), nil,
    'commented literal is refused')
end)

test.run('swap preserves quote style, mini tokens and trailing chain in one undo', function()
  local bufnr = scratch({ 's("bd sd").gain(0.8)' })
  local range = voices.sound_at_cursor(bufnr, 0, 4)
  local evals = count_evals(function()
    local ok, err = voices.apply_voice(bufnr, range, 'cp', 'swap')
    test.eq(err, nil, 'swap succeeds')
    test.eq(ok, true, 'swap returns true')
  end)
  test.eq(evals, 0, 'swap never evaluates')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1],
    's("cp sd").gain(0.8)', 'only the token under the cursor changes')
  vim.cmd('undo')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1],
    's("bd sd").gain(0.8)', 'swap is one undo step')

  local single = scratch({ "sound('gm_piano').room(0.4)" })
  local single_range = voices.sound_at_cursor(single, 0, 10)
  local ok, err = voices.apply_voice(single, single_range, 'gm_epiano1', 'swap')
  test.eq(err, nil, 'single-handle swap succeeds')
  test.eq(ok, true, 'single-handle swap returns true')
  test.eq(vim.api.nvim_buf_get_lines(single, 0, 1, false)[1],
    "sound('gm_epiano1').room(0.4)", 'single handle and chain are preserved')
end)

test.run('insert and preview_only actions follow the ADR-0103 contract', function()
  local bufnr = scratch({ 'note("<c4 e4>")' })
  local evals = count_evals(function()
    local ok, err = voices.apply_voice(bufnr, nil, 'bd', 'insert')
    test.eq(err, nil, 'insert succeeds')
    test.eq(ok, true, 'insert returns true')
  end)
  test.eq(evals, 0, 'insert never evaluates')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1],
    's("bd")note("<c4 e4>")', 'insert places s("<voice>") at the cursor')

  local preview = scratch({ 's("bd sd").gain(0.8)' })
  local range = voices.sound_at_cursor(preview, 0, 4)
  local ok, result = voices.apply_voice(preview, range, 'cp', 'preview_only')
  test.eq(ok, true, 'preview_only succeeds')
  test.eq(result.line, 's("cp sd").gain(0.8)', 'preview shows resulting line')
  test.eq(vim.api.nvim_buf_get_lines(preview, 0, 1, false)[1],
    's("bd sd").gain(0.8)', 'preview_only does not edit')
end)

test.run('swap refuses invalid literals, unknown voices and unmodifiable buffers', function()
  local bufnr = scratch({ 'note("c4")' })
  local ok, err = voices.apply_voice(bufnr, nil, 'bd', 'swap')
  test.eq(ok, false, 'swap outside a literal is refused')
  test.eq(err.code, 'invalid_voice_literal', 'refusal has a structured code')

  local range = voices.sound_at_cursor(bufnr, 0, 0)
  local unknown_ok, unknown_err = voices.apply_voice(bufnr, range,
    'no_such_voice', 'insert')
  test.eq(unknown_ok, false, 'unknown voice is refused')
  test.eq(unknown_err.code, 'unknown_voice', 'unknown voice code is returned')

  local bad_action, bad_err = voices.apply_voice(bufnr, range, 'bd', 'bogus')
  test.eq(bad_action, false, 'unknown action is refused')
  test.eq(bad_err.code, 'invalid_action', 'invalid action code is returned')

  vim.bo[bufnr].modifiable = false
  local locked_ok, locked_err = voices.apply_voice(bufnr, range, 'bd', 'insert')
  test.eq(locked_ok, false, 'unmodifiable buffer is refused')
  test.eq(locked_err.code, 'unmodifiable_buffer', 'unmodifiable code is returned')
end)

test.run('shared picker source exposes identical actions and metadata', function()
  test.eq(#voices.SOURCE.ACTIONS, 3, 'insert, swap and preview_only actions')
  local action, err = voices.SOURCE.normalize_action('insert_at_cursor')
  test.eq(action, 'insert', 'alias normalizes')
  test.eq(err, nil, 'no error for valid action')
  test.eq(voices.SOURCE.normalize_action('bogus'), nil, 'unknown action rejected')
  local entries = voices.SOURCE.available({ filter = 'AJKPercusyn' })
  test.eq(#entries, 5, 'available forwards the substring filter')
  test.eq(entries[1].name, 'AJKPercusyn', 'exact handle sorts first')
  test.ok(voices.SOURCE.format_item(entries[1]):find('AJKPercusyn', 1, true),
    'format_item includes the handle name')
  local lines, preview_err = voices.SOURCE.preview_lines(entries[1])
  test.eq(preview_err, nil, 'preview_lines succeeds')
  test.eq(lines[1], 's("AJKPercusyn")', 'preview shows the handle call')
  test.eq(voices.pick({ action = 'bogus' }), false, 'pick rejects invalid action')
end)

test.run('shared picker parity holds between fallback and Telescope entrypoints', function()
  local snippets = require('strdl.snippets')
  local captured = nil
  local original_select = vim.ui.select
  vim.ui.select = function(items, opts, callback)
    captured = { items = items, opts = opts, callback = callback }
  end
  local opened = snippets.fallback_pick({
    source = voices.SOURCE, filter = 'AJKPercusyn', action = 'preview_only',
    bufnr = vim.api.nvim_get_current_buf(),
  })
  vim.ui.select = original_select
  test.eq(opened, true, 'fallback picker opens for voice entries')
  test.ok(captured ~= nil, 'vim.ui.select received entries')
  local expected = voices.SOURCE.available({ filter = 'AJKPercusyn' })
  test.eq(#captured.items, #expected, 'fallback ordering matches source.available')
  test.eq(captured.opts.format_item(expected[1]),
    voices.SOURCE.format_item(expected[1]), 'format_item parity')
  local module = require('strdl.telescope')
  test.eq(type(module.pick), 'function', 'Telescope entrypoint is present')
  test.eq(module.available(), false, 'Telescope is absent in the deterministic gate')
end)

test.finish()
