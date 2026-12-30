--- Deterministic specs for vetted effect chains and cursor-targeted apply.
--
-- Exercises library bounds, static/slider variants, scaffold and arbitrary
-- pattern resolution, toggle/swap/clear, active-effect extmark tags, hand-edited
-- slider values, one-step undo, zero evaluation and scaffold validation.
-- Headless Neovim only; no browser, runtime or audio device is involved.
---@module 'tests.unit.effects_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local effects = require('strdl.effects')
local apply = require('strdl.effects_apply')
local scaffold = require('strdl.scaffold')

local buffers = {}

--- Create a scratch Strudel buffer for effect assertions.
---@param lines string[]|nil Initial lines.
---@return bufnr New scratch buffer.
---@private
local function scratch(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines or { 'n("<0 2 4 6>").sound("sine")' })
  return bufnr
end

--- Find a zero-based row containing literal text.
---@param bufnr bufnr Buffer to search.
---@param needle string Literal substring.
---@return number Zero-based row, or -1 when absent.
---@private
local function row_of(bufnr, needle)
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if line:find(needle, 1, true) then
      return index - 1
    end
  end
  return -1
end

--- Count evaluations triggered while running a function.
---@param fn callback Callback to run.
---@return number Number of `StrdlEvalPre` events.
---@private
local function count_evals(fn)
  local count = 0
  local group = vim.api.nvim_create_augroup('strdl_effects_eval_probe', { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = group, pattern = 'StrdlEvalPre',
    callback = function() count = count + 1 end,
  })
  fn()
  vim.api.nvim_del_augroup_by_id(group)
  return count
end

--- Library names, suffixes and slider bounds stay vetted.
test.run('effect library is bounded and slider variants are safe', function()
  local names = effects.names()
  test.ok(#names >= 8, 'a quick-use library of chains is shipped')
  local suffixes = effects.suffixes()
  local slider_count = 0
  for _, name in ipairs(names) do
    local entry = effects.get(name)
    test.ok(type(entry.chain) == 'string' and entry.chain:sub(1, 1) == '.',
      name .. ' has a literal dot-chained static suffix')
    test.eq(suffixes[entry.chain], true, name .. ' static suffix is registered')
    if entry.slider_chain then
      slider_count = slider_count + 1
      test.eq(suffixes[entry.slider_chain], true,
        name .. ' slider suffix is registered')
      test.eq(effects.has_sliders(entry.slider_chain), true,
        name .. ' slider variant embeds slider()')
      test.eq(effects.chain(name, true), entry.slider_chain,
        name .. ' resolves its slider variant')
    end
    test.eq(effects.chain(name, false), entry.chain,
      name .. ' resolves its static variant')
    test.eq(effects.chain('unknown', true), nil, 'unknown names are refused')
    local matched, variant, base = effects.effect_of('sound("sine")' .. entry.chain)
    test.eq(matched, name, name .. ' static effect is detected')
    test.eq(variant, 'static', name .. ' static variant is detected')
    test.eq(base, 'sound("sine")', name .. ' base expression is recovered')
  end
  test.ok(slider_count == #names, 'every chain offers an optional slider variant')
  test.ok(effects.tag('dub', 'sliders') == ' ◀ dub*',
    'slider variants mark the tag with an asterisk')
  test.ok(effects.tag('dub', 'static') == ' ◀ dub',
    'static variants mark the tag without an asterisk')
  test.eq(effects.tag(nil, nil), nil, 'no tag without an active effect')
  -- Slider maxima stay in safe audio ranges for gain, feedback and room.
  for _, name in ipairs(names) do
    local chain = effects.get(name).slider_chain
    for min_text, max_text in chain:gmatch('slider%([%d%.]+, ([%d%.]+), ([%d%.]+),') do
      test.ok(tonumber(min_text) <= tonumber(max_text),
        name .. ' slider min is at or below its max')
    end
    for _, control in ipairs({ 'gain', 'delayfeedback', 'room' }) do
      for max_text in chain:gmatch('%.' .. control .. '%(slider%([%d%.]+, [%d%.]+, ([%d%.]+),') do
        test.ok(tonumber(max_text) <= 1, name .. ' ' .. control .. ' stays at or below 1')
      end
    end
  end
end)

--- Applying, toggling and swapping chains works without evaluation.
test.run('effect apply toggles and swaps in one undo step without evaluating', function()
  local bufnr = scratch({ 'n("<0 2 4 6>").sound("sine")' })
  local evals = count_evals(function()
    local result, err = apply.apply(bufnr, 'dub', true)
    test.eq(err, nil, 'apply succeeds')
    test.eq(result.applied, true, 'effect was applied')
    test.eq(result.variant, 'sliders', 'slider variant was selected')
    test.ok(result.line:match('^fx_0 = fx_0%.delay%(slider%(') ~= nil,
      'slider chain is written on its own reassignment line')
    local marks = vim.api.nvim_buf_get_extmarks(bufnr,
      vim.api.nvim_create_namespace(apply.NS), 0, -1, { details = true })
    test.eq(#marks, 1, 'active-effect extmark tag was placed')
    test.eq(marks[1][4].virt_text[1][1], ' ◀ dub*',
      'tag shows the chain and slider variant')

    local swapped, swap_err = apply.apply(bufnr, 'warm', false)
    test.eq(swap_err, nil, 'swap succeeds')
    test.eq(swapped.applied, true, 'swap applied')
    test.eq(swapped.line:find('delay(slider(', 1, true), nil,
      'previous effect was removed before the new one')
    test.ok(swapped.line:find('.lpf(1200).gain(0.85)', 1, true) ~= nil,
      'swapped chain is the static warm suffix')

    local toggled, toggle_err = apply.apply(bufnr, 'warm', false)
    test.eq(toggle_err, nil, 'toggle succeeds')
    test.eq(toggled.applied, false, 'same chain toggles off')
    test.eq(toggled.line, 'n("<0 2 4 6>").sound("sine")',
      'expression returns to its original text')
    test.eq(#vim.api.nvim_buf_get_extmarks(bufnr,
      vim.api.nvim_create_namespace(apply.NS), 0, -1, {}), 0,
      'extmark tag is removed when toggled off')

    local _, clear_err = apply.apply(bufnr, 'clear', nil)
    test.eq(clear_err, nil, 'clear succeeds on plain expression')
  end)
  test.eq(evals, 0, 'applying effects never evaluates Strudel')

  -- One undo restores the original line.
  vim.cmd('let &undolevels = &undolevels')
  local _, err = apply.apply(bufnr, 'pluck', true)
  test.eq(err, nil, 'apply for undo check succeeds')
  vim.cmd('silent! undo')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1],
    'n("<0 2 4 6>").sound("sine")', 'one undo reverts the entire effect edit')
end)

--- Scaffold consts, layers and stack lead lines resolve to their binding.
test.run('effect resolution follows scaffold instruments and hand edits', function()
  local lines = (scaffold.generate({ style = 'jazz' }))
  local bufnr = scratch(lines)
  local err
  local result

  local intro_voice = row_of(bufnr, 'const introVoice =')
  result, err = apply.apply(bufnr, 'warm', true, intro_voice)
  test.eq(err, nil, 'introVoice resolves to the intro stack lead')
  test.ok(result.line:match('^introLead = introLead%.lpf%(slider%(') ~= nil,
    'effect lands on its own introLead reassignment line')
  local after = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(vim.tbl_contains(after, 'let introLead = n(introNotes).scale(SCALE).sound(introVoice)'),
    'original lead expression is declared as a let variable')
  test.ok(vim.tbl_contains(after, '  introLead, // lead'),
    'stack lead comment is preserved')
  test.eq(scaffold.validate(after), true,
    'effected multi-line scaffold still validates')

  -- Hand-edit a slider value, then toggle the same effect off via the slot map.
  local edited = result.line:gsub('slider%(1200, 200, 4000, 50%)',
    'slider(900, 200, 4000, 50)')
  vim.api.nvim_buf_set_lines(bufnr, result.row, result.row + 1, false, { edited })
  local toggled, toggle_err = apply.apply(bufnr, 'warm', true, intro_voice)
  test.eq(toggle_err, nil, 'toggling after a hand edit succeeds')
  test.eq(toggled.applied, false, 'hand-edited chain is recognised as the same effect')
  after = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(#vim.tbl_filter(function(l) return l:find('introLead = introLead', 1, true) end, after),
    0, 'hand-edited effect line was removed')
  test.ok(vim.tbl_contains(after,
    '  n(introNotes).scale(SCALE).sound(introVoice), // lead'),
    'inline lead expression was restored')

  local bass_notes = row_of(bufnr, 'const bassNotes =')
  result, err = apply.apply(bufnr, 'tape', false, bass_notes)
  test.eq(err, nil, 'layer *Notes const resolves to its layer binding')
  test.ok(result.line:match('^bass = bass%.') ~= nil
    and result.line:find('.distort(0.4)', 1, true) ~= nil,
    'effect lands on its own bass reassignment line')
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)), true,
    'effected layer binding validates')

  local _, bad_err = apply.apply(bufnr, 'nonexistent', false, bass_notes)
  test.eq(bad_err and bad_err.code, 'invalid_effect',
    'unknown effect names are refused explicitly')
  local _, no_err = apply.apply(bufnr, 'dub', false,
    row_of(bufnr, 'const SCALE ='))
  test.eq(no_err and no_err.code, 'no_instrument',
    'non-instrument constants are refused')
end)

--- Arbitrary pattern expressions outside a scaffold also accept effects.
test.run('effect applies to arbitrary Strudel pattern lines and previews safely', function()
  local bufnr = scratch({
    '// a comment',
    '$: n("<0 2 4>").scale("c:major").s("triangle")',
    '',
  })
  local row = row_of(bufnr, '$: n(')
  local preview = apply.preview(bufnr, 'space', true, row)
  test.eq(#preview, 1, 'preview returns one resulting line')
  test.ok(preview[1]:match('^fx_1 = fx_1%.room%(slider%(') ~= nil,
    'preview shows the slider variant on its own line before writing')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1],
    '$: n("<0 2 4>").scale("c:major").s("triangle")',
    'preview does not mutate the buffer')
  local result, err = apply.apply(bufnr, 'space', true, row)
  test.eq(err, nil, 'arbitrary pattern line accepts an effect')
  test.ok(result.line:find('roomsize(slider(', 1, true) ~= nil,
    'effect was appended to the arbitrary pattern')
  local _, comment_err = apply.apply(bufnr, 'space', true, 0)
  test.eq(comment_err and comment_err.code, 'no_instrument',
    'comment-only lines are refused')
end)

--- Commenting an effect line disables the chain without breaking the buffer.
test.run('commenting an effect line turns effects off cleanly', function()
  local lines = (scaffold.generate({ style = 'house' }))
  local bufnr = scratch(lines)
  local intro_voice = row_of(bufnr, 'const introVoice =')
  local result, err = apply.apply(bufnr, 'warm', true, intro_voice)
  test.eq(err, nil, 'effect applies')
  local current = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(vim.tbl_contains(current, 'let intro = n(introNotes).scale(SCALE).sound(introVoice)'),
    'binding becomes a let declaration')
  test.ok(vim.tbl_contains(current, result.line), 'chain has its own line')
  vim.api.nvim_buf_set_lines(bufnr, result.row, result.row + 1, false,
    { '// ' .. result.line })
  local commented = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate(commented), true,
    'commented-out effect line keeps the scaffold valid')
  test.ok(vim.tbl_contains(commented,
    'arrange(') and vim.tbl_contains(commented, '  [4, intro],'),
    'arrange references stay unchanged')
end)

for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

--- Edge cases introduced by separate effect lines and comment-off support.
test.run('separate-line edge cases restore cleanly', function()
  -- 1. Generic $: pattern toggles back to its original prefix.
  local generic = scratch({ '$: n("<0 2 4>").s("triangle")' })
  local applied, err = apply.apply(generic, 'pluck', true)
  test.eq(err, nil, 'generic apply succeeds')
  test.eq(applied.line:match('^fx_0 = fx_0%.') ~= nil, true,
    'generic effect has its own reassignment line')
  local restored, restore_err = apply.apply(generic, 'pluck', true)
  test.eq(restore_err, nil, 'generic toggle succeeds')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(generic, 0, -1, false), '\n'),
    '$: n("<0 2 4>").s("triangle")',
    'generic expression returns to its original $: line with no fx_ leftovers')

  -- 2. Commenting a stack lead effect line disables it and validates.
  local lines = (scaffold.generate({ style = 'jazz' }))
  local bufnr = scratch(lines)
  local intro_voice = row_of(bufnr, 'const introVoice =')
  local lead_fx, lead_err = apply.apply(bufnr, 'warm', true, intro_voice)
  test.eq(lead_err, nil, 'stack lead apply succeeds')
  local current = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(vim.tbl_contains(current, 'let introLead = n(introNotes).scale(SCALE).sound(introVoice)'),
    'stack lead is declared as a let variable')
  test.ok(vim.tbl_contains(current, '  introLead, // lead'),
    'stack lead slot references the extracted variable')
  vim.api.nvim_buf_set_lines(bufnr, lead_fx.row, lead_fx.row + 1, false,
    { '// ' .. lead_fx.line })
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)), true,
    'commented stack lead effect still validates')
  local lead_toggle, toggle_err = apply.apply(bufnr, 'warm', true, intro_voice)
  test.eq(toggle_err, nil, 'clearing a commented stack lead succeeds')
  test.eq(lead_toggle.applied, false, 'commented effect is treated as inactive for swap/clear')
  test.ok(vim.tbl_contains(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false),
    '  n(introNotes).scale(SCALE).sound(introVoice), // lead'),
    'original inline stack lead expression is restored')

  -- 3. Comment then reapply a chain sharing the same leading control.
  local plain = scratch((scaffold.lines()))
  local row = row_of(plain, 'const introVoice =')
  local warm, warm_err = apply.apply(plain, 'warm', false, row)
  test.eq(warm_err, nil, 'warm apply succeeds')
  vim.api.nvim_buf_set_lines(plain, warm.row, warm.row + 1, false,
    { '// ' .. warm.line })
  local acid, acid_err = apply.apply(plain, 'acid', false, row)
  test.eq(acid_err, nil, 'reapplying after comment succeeds')
  test.eq(acid.line, 'intro = intro.lpf(600).lpq(8).drive(3)',
    'commented warm line is replaced by the active acid line')
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(plain, 0, -1, false)), true,
    'comment-then-reapply keeps the scaffold valid with one active effect')
end)

test.finish()
