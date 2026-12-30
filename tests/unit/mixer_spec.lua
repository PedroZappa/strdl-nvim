--- Deterministic specs for global mixer presets over Strudel buses (ADR-0094).
--
-- Exercises preset validation, bounded JSON extension loading, generated
-- bus/send code, marker-block replacement, single-step undo and scaffold
-- validation. Headless Neovim only; no browser or audio device is involved.
---@module 'tests.unit.mixer_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local mixer = require('strdl.mixer')
local scaffold = require('strdl.scaffold')

--- Create a scratch buffer with scaffold lines.
---@param lines string[]|nil Initial buffer lines.
---@return bufnr New scratch buffer.
---@private
local function scratch(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines or scaffold.lines())
  vim.cmd('let &undolevels = &undolevels')
  return bufnr
end

--- Built-in presets validate and resolve to vetted chains.
test.run('built-in mixer presets validate and resolve', function()
  test.ok(#mixer.names() >= 2, 'built-in presets exist')
  for _, name in ipairs(mixer.names()) do
    local resolved, preset, err = mixer.preset(name)
    test.eq(err, nil, name .. ' resolves without error')
    test.eq(resolved, name, name .. ' keeps its name')
    local valid, valid_err = mixer.validate_preset(preset)
    test.eq(valid, true, name .. ' validates: ' .. tostring(valid_err))
  end
  local _, studio, _ = mixer.preset('studio')
  test.eq(studio.buses[1].name, 'delay', 'studio declares a delay bus')
  test.eq(studio.buses[1].chain, 'dub', 'delay bus uses vetted dub chain')
  test.eq(studio.sends.intro.delay, 0.2, 'intro delay send is bounded')
  local _, unknown, unknown_err = mixer.preset('nope', { source = {} })
  test.eq(unknown, nil, 'unknown preset is refused')
  test.ok(unknown_err:find('unknown mixer preset', 1, true) ~= nil,
    'unknown preset reports a clear error')
end)

--- Preset validation rejects arbitrary code, bad levels and oversized sets.
test.run('mixer validation rejects untrusted or malformed presets', function()
  local valid, err = mixer.validate_preset({ buses = {}, sends = {} })
  test.eq(valid, true, 'empty buses are valid for the dry preset')
  test.eq(err, nil, 'empty buses report no error')
  valid, err = mixer.validate_preset({
    buses = { { name = 'fx', chain = 'process("alert(1)")' } }, sends = {},
  })
  test.eq(valid, false, 'arbitrary chain code is refused')
  valid, err = mixer.validate_preset({
    buses = { { name = 'a', chain = 'warm' }, { name = 'a', chain = 'dub' } },
    sends = {},
  })
  test.eq(valid, false, 'duplicate bus names are refused')
  valid, err = mixer.validate_preset({
    buses = { { name = 'a', chain = 'warm' } },
    sends = { intro = { missing = 0.5 } },
  })
  test.eq(valid, false, 'sends to unknown buses are refused')
  valid, err = mixer.validate_preset({
    buses = { { name = 'a', chain = 'warm' } },
    sends = { intro = { a = 1.5 } },
  })
  test.eq(valid, false, 'send levels above 1 are refused')
  valid, err = mixer.validate_preset({
    buses = { { name = 'a', chain = 'warm' } },
    sends = { intro = { a = 0 } },
  })
  test.eq(valid, true, 'zero send level is valid (dry)')
end)

--- Project JSON preset files extend built-ins with bounded schemas.
test.run('mixer loads validated JSON preset files', function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  local path = dir .. '/mixer.json'
  local file = io.open(path, 'wb')
  test.ok(file ~= nil, 'temporary preset file opens')
  file:write(vim.json.encode({ presets = {
    custom = {
      buses = { { name = 'air', chain = 'space', variant = 'sliders' } },
      sends = { intro = { air = 0.4 } },
    },
  } }))
  file:close()
  local name, preset, err = mixer.preset('custom', { file = path })
  test.eq(err, nil, 'custom JSON preset loads: ' .. tostring(err))
  test.eq(name, 'custom', 'custom preset name resolves')
  test.eq(preset.buses[1].variant, 'sliders', 'slider variant is preserved')
  test.eq(preset.sends.intro.air, 0.4, 'send level is preserved')
  local bufnr = scratch(scaffold.lines())
  local result, apply_err = mixer.apply(bufnr, 'custom', { file = path })
  test.eq(apply_err, nil, 'custom preset applies')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local body = table.concat(lines, '\n')
  test.ok(body:find('intro%.gain%(0%.6%)', 1, false) ~= nil,
    'dry stem compensates the send level')
  test.ok(body:find('intro%.bus%(1%)%.busgain%(0%.4%)%.dry%(0%)', 1, false) ~= nil,
    'send uses numeric bus id and dry(0)')
  test.ok(body:find('s%("bus"%)%.n%(1%)%.room%(slider%(', 1, false) ~= nil,
    'bus chain uses s("bus").n(id) with the vetted slider chain')
  test.eq(scaffold.validate(lines), true, 'generated mixer block validates')
  vim.api.nvim_buf_delete(bufnr, { force = true })
  vim.fn.delete(dir, 'rf')
end)

--- Applying, swapping and removing a mixer preset is one bounded undo step.
test.run('mixer apply, swap and off replace one marker block cleanly', function()
  local original = scaffold.lines()
  local bufnr = scratch(original)
  local first, err = mixer.apply(bufnr, 'studio')
  test.eq(err, nil, 'studio preset applies')
  test.eq(first.applied, true, 'mixer is active')
  local after_first = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate(after_first), true, 'studio mixer validates')
  local status = mixer.status(bufnr)
  test.eq(status.active, true, 'status reports active mixer')
  test.eq(status.preset, 'studio', 'status names the active preset')
  test.eq(status.buses, 2, 'status counts bus chains')
  test.ok(status.sends >= 5, 'status counts send stems')

  local again, again_err = mixer.apply(bufnr, 'studio')
  test.eq(again_err, nil, 're-applying is safe')
  test.eq(again.unchanged, true, 're-applying the same preset is a no-op')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n'),
    table.concat(after_first, '\n'),
    'identical preset does not duplicate the block')

  local swapped, swap_err = mixer.apply(bufnr, 'warm')
  test.eq(swap_err, nil, 'swapping presets succeeds')
  test.eq(swapped.name, 'warm', 'warm preset is active')
  local after_swap = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate(after_swap), true, 'swapped mixer validates')
  test.eq(vim.tbl_contains(after_swap, mixer.BEGIN_PREFIX .. 'studio'), false,
    'previous marker is gone')

  local removed, off_err = mixer.apply(bufnr, 'off')
  test.eq(off_err, nil, 'mixer off succeeds')
  test.eq(removed.applied, false, 'mixer reports removed')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n'),
    table.concat(original, '\n'),
    'off restores the exact original buffer')
  test.eq(mixer.status(bufnr).active, false, 'status reports inactive')

  local _, reapply_err = mixer.apply(bufnr, 'studio')
  test.eq(reapply_err, nil, 'mixer can be re-applied')
  vim.api.nvim_buf_delete(bufnr, { force = true })

  local undo_buf = scratch(original)
  local _, undo_apply_err = mixer.apply(undo_buf, 'studio')
  test.eq(undo_apply_err, nil, 'isolated mixer apply succeeds')
  vim.cmd('let &undolevels = &undolevels')
  vim.cmd('silent! undo')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(undo_buf, 0, -1, false), '\n'),
    table.concat(original, '\n'),
    'one undo reverts the whole mixer block')
  vim.api.nvim_buf_delete(undo_buf, { force = true })
end)

--- Inserting a mixer block must never consume the `arrange(` line when no blank
--- line separates it from the preceding code.
test.run('mixer apply preserves arrange( without a preceding blank line', function()
  local original = {
    'const intro = n("<0 2>").scale("c:major").sound("sine")',
    'arrange(',
    '  [4, intro]',
    ')',
  }
  local bufnr = scratch(original)
  local _, err = mixer.apply(bufnr, 'studio')
  test.eq(err, nil, 'studio preset applies without blank separator')
  local after = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local arrange_count = 0
  for _, line in ipairs(after) do
    if line == 'arrange(' then
      arrange_count = arrange_count + 1
    end
  end
  test.eq(arrange_count, 1, 'arrange( survives the insertion')
  test.eq(mixer.status(bufnr).active, true, 'mixer block is active')
  test.ok(vim.tbl_contains(after, mixer.BEGIN_PREFIX .. 'studio'),
    'generated block names the preset')
  test.ok(vim.tbl_contains(after, mixer.END_MARK),
    'generated block is marker-delimited')

  local _, off_err = mixer.apply(bufnr, 'off')
  test.eq(off_err, nil, 'mixer off succeeds without blank separator')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n'),
    table.concat(original, '\n'),
    'off restores the exact original buffer')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Generated stems follow buffer declaration order, and a nil preset name
--- refreshes the active preset after tracks are added or removed.
test.run('mixer stems follow declaration order and refresh active preset', function()
  local original = {
    'const verse = n("<0 2>").sound("triangle")',
    'const intro = n("<0 2>").sound("sine")',
    '',
    'arrange(',
    '  [4, intro],',
    '  [8, verse]',
    ')',
  }
  local bufnr = scratch(original)
  local first, err = mixer.apply(bufnr, 'studio')
  test.eq(err, nil, 'studio preset applies')
  local first_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local stems = {}
  for _, line in ipairs(first_lines) do
    if line:match('%.bus%(') then
      local name = line:match('^%s*(%w+)%.')
      if stems[#stems] ~= name then
        stems[#stems + 1] = name
      end
    end
  end
  test.eq(table.concat(stems, ','), 'verse,intro',
    'send stems follow declaration order, not alphabetical order')
  test.ok(vim.tbl_contains(first_lines, 'const verseMix = stack('),
    'sent instrument gets a mix stack definition')
  test.ok(vim.tbl_contains(first_lines, '  [8, verseMix]'),
    'arrange entry references the mix stack')

  local remaining = {}
  for _, line in ipairs(first_lines) do
    if not line:match('^const verse = ') then
      remaining[#remaining + 1] = line
    end
  end
  local edited = {
    'const intro = n("<0 2>").sound("sine")',
    'const chorus = n("<4 6>").sound("sawtooth")',
    '',
    unpack(remaining),
  }
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, edited)
  local refreshed, refresh_err = mixer.apply(bufnr, nil)
  test.eq(refresh_err, nil, 'nil preset name refreshes the active block')
  test.eq(refreshed.name, 'studio', 'refresh keeps the active preset')
  local after = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local begin_count, updated_stems = 0, {}
  for _, line in ipairs(after) do
    if line == mixer.BEGIN_PREFIX .. 'studio' then
      begin_count = begin_count + 1
    elseif line:match('%.bus%(') then
      local name = line:match('^%s*(%w+)%.')
      if updated_stems[#updated_stems] ~= name then
        updated_stems[#updated_stems + 1] = name
      end
    end
  end
  test.eq(begin_count, 1, 'refresh leaves exactly one marker block')
  test.eq(table.concat(updated_stems, ','), 'intro,chorus',
    'refresh reflects added and deleted tracks in declaration order')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, 3, false), '\n'),
    'const intro = n("<0 2>").sound("sine")\n'
    .. 'const chorus = n("<4 6>").sound("sawtooth")\n',
    'refresh preserves buffer code above the block')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Bus chains accept the same static/sliders variant option as effect chains.
test.run('mixer bus variant toggles slider chains safely', function()
  local original = scaffold.lines()
  local bufnr = scratch(original)
  local _, static_err = mixer.apply(bufnr, 'studio', { variant = 'static' })
  test.eq(static_err, nil, 'static variant applies')
  local static_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate(static_lines), true, 'static mixer validates')
  test.eq(table.concat(static_lines, '\n'):find('slider%('), nil,
    'static variant emits no slider calls')

  local _, sliders_err = mixer.apply(bufnr, 'studio', { variant = 'sliders' })
  test.eq(sliders_err, nil, 'sliders variant applies')
  local slider_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate(slider_lines), true, 'sliders mixer validates')
  test.ok(table.concat(slider_lines, '\n'):find('slider(', 1, true) ~= nil,
    'sliders variant emits live slider calls')
  test.ok(vim.tbl_contains(slider_lines,
    '  intro.gain(slider(0.65, 0, 1, 0.05)),'),
    'dry stem gain carries a bounded slider')
  test.ok(vim.tbl_contains(slider_lines,
    '  intro.bus(1).busgain(slider(0.2, 0, 1, 0.05)).dry(0),'),
    'send busgain carries a bounded slider while dry(0) stays fixed')

  local refreshed, refresh_err = mixer.apply(bufnr, nil)
  test.eq(refresh_err, nil, 'nil preset name refreshes slider block')
  test.eq(refreshed.name, 'studio', 'refresh keeps the preset name')
  test.ok(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
    :find('slider(', 1, true) ~= nil,
    'refresh preserves the sliders variant')

  local _, bad_err = mixer.apply(bufnr, 'studio', { variant = 'loud' })
  test.ok(bad_err ~= nil and bad_err:find('variant', 1, true) ~= nil,
    'invalid variant is refused with a readable error')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Toggle removes the active bus block and restores its preset, variant and
--- tuned slider values on the next call.
test.run('mixer toggle remembers preset, variant and live bus slider values', function()
  local sliders = require('strdl.slider')
  sliders.setup({ enabled = true, mouse = false })
  local bufnr = scratch(scaffold.lines())
  local _, err = mixer.apply(bufnr, 'warm', { variant = 'sliders' })
  test.eq(err, nil, 'warm sliders applies')
  local found = sliders.refresh(bufnr)
  test.eq(#found, 6, 'warm exposes dry, send and bus sliders')
  local by_effect = {}
  for _, descriptor in ipairs(found) do
    by_effect[descriptor.effect] = by_effect[descriptor.effect] or {}
    local list = by_effect[descriptor.effect]
    list[#list + 1] = descriptor
  end
  local dry, send, bus = by_effect.gain[1], by_effect.busgain[1], by_effect.lpf[1]
  local tuned_bus = bus.min + 500
  test.eq(sliders.set_value(bufnr, dry.id, 0.45), true, 'dry stem slider is tuned')
  test.eq(sliders.set_value(bufnr, send.id, 0.15), true, 'send gain slider is tuned')
  test.eq(sliders.set_value(bufnr, bus.id, tuned_bus), true,
    'bus chain slider is tuned')

  local removed, off_err = mixer.toggle(bufnr)
  test.eq(off_err, nil, 'toggle removes the mixer')
  test.eq(removed.applied, false, 'toggle reports removal')
  test.eq(removed.remembered, true, 'toggle remembers the setting')
  test.eq(mixer.status(bufnr).active, false, 'no active mixer after toggle')
  test.eq(#sliders.refresh(bufnr), 0, 'bus sliders are cleared')

  local restored, restore_err = mixer.toggle(bufnr)
  test.eq(restore_err, nil, 'toggle restores the mixer')
  test.eq(restored.applied, true, 'toggle re-applies the remembered preset')
  test.eq(restored.name, 'warm', 'remembered preset is warm')
  test.ok(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
    :find('slider(', 1, true) ~= nil,
    'remembered sliders variant is restored')
  local after = sliders.refresh(bufnr)
  test.eq(#after, 6, 'restored mixer tracks dry, send and bus sliders')
  local after_by_effect = {}
  for _, descriptor in ipairs(after) do
    after_by_effect[descriptor.effect] = after_by_effect[descriptor.effect] or {}
    local list = after_by_effect[descriptor.effect]
    list[#list + 1] = descriptor
  end
  local live = sliders.live_values(bufnr)
  test.ok(math.abs(live[after_by_effect.gain[1].id] - 0.45) < 1e-9,
    'tuned dry stem slider survives toggle')
  test.ok(math.abs(live[after_by_effect.busgain[1].id] - 0.15) < 1e-9,
    'tuned send gain slider survives toggle')
  test.ok(math.abs(live[after_by_effect.lpf[1].id] - tuned_bus) < 1e-9,
    'tuned bus slider value survives toggle')
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)),
    true, 'restored buffer validates')

  local _, explicit_off = mixer.apply(bufnr, 'off')
  test.eq(explicit_off, nil, 'explicit off still succeeds')
  local noarg, noarg_err = mixer.apply(bufnr, nil)
  test.eq(noarg_err, nil, 'no-arg apply restores remembered setting')
  test.eq(noarg.name, 'warm', 'no-arg apply uses remembered preset')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Arrange entries route through the generated mix stacks so top-level stems
--- do not play every instrument at once, and one undo restores the buffer.
test.run('mixer arrange rewrite is sequenced and single-step undoable', function()
  local original = scaffold.lines()
  local bufnr = scratch(original)
  local _, err = mixer.apply(bufnr, 'studio')
  test.eq(err, nil, 'studio applies with arrange rewrite')
  local applied = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate(applied), true, 'rewritten scaffold validates')
  test.ok(vim.tbl_contains(applied, '  [4, introMix],'),
    'intro section routes through introMix')
  test.ok(vim.tbl_contains(applied, '  [8, chorusMix],'),
    'chorus section routes through chorusMix')
  test.eq(table.concat(applied, '\n'):find('^intro%.gain%('), nil,
    'no top-level instrument stem plays outside arrange')

  vim.cmd('silent! undo')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n'),
    table.concat(original, '\n'),
    'one undo reverts block and arrange rewrite together')

  local _, swap_err = mixer.apply(bufnr, 'studio')
  test.eq(swap_err, nil, 'studio re-applies after undo')
  local _, warm_err = mixer.apply(bufnr, 'warm')
  test.eq(warm_err, nil, 'warm swaps cleanly')
  local swapped = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(vim.tbl_contains(swapped, '  [4, intro],'),
    'unsent instrument returns to its bare arrange entry')
  test.ok(vim.tbl_contains(swapped, '  [8, verseMix],'),
    'sent instrument routes through its mix stack')
  test.eq(table.concat(swapped, '\n'):find('MixMix'), nil,
    'swap never stacks mix suffixes')
  test.eq(scaffold.validate(swapped), true, 'swapped scaffold validates')

  local _, off_err = mixer.apply(bufnr, 'off')
  test.eq(off_err, nil, 'off succeeds')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n'),
    table.concat(original, '\n'), 'off restores exact original arrange')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.finish()
