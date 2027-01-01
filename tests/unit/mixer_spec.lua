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
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines or scaffold.generate({ mixer = 'off' }))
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
  test.eq(#studio.buses, 1, 'studio declares one shared effect bus')
  test.eq(studio.buses[1].name, 'fx', 'studio names a shared fx bus')
  test.eq(studio.buses[1].chain, 'studio', 'shared bus uses vetted studio chain')
  test.eq(studio.sends.intro.fx, 0.35, 'intro send is bounded')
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
  local bufnr = scratch(scaffold.generate({ mixer = 'off' }))
  local result, apply_err = mixer.apply(bufnr, 'custom', { file = path })
  test.eq(apply_err, nil, 'custom preset applies')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local body = table.concat(lines, '\n')
  test.ok(body:find('intro%.gain%(slider%(0%.6, 0, 1, 0%.05%)%)', 1, false) ~= nil,
    'dry stem compensates the send level with a slider')
  test.ok(body:find('intro%.bus%(1%)%.busgain%(slider%(0%.4, 0, 1, 0%.05%)%)%.dry%(0%)',
    1, false) ~= nil, 'send uses numeric bus id, dry(0) and a slider')
  test.ok(body:find('s%("bus"%)%.n%(1%)%.room%(slider%(', 1, false) ~= nil,
    'bus chain uses s("bus").n(id) with the vetted slider chain')
  test.eq(scaffold.validate(lines), true, 'generated mixer block validates')
  vim.api.nvim_buf_delete(bufnr, { force = true })
  vim.fn.delete(dir, 'rf')
end)

--- Applying, swapping and removing a mixer preset is one bounded undo step.
test.run('mixer apply, swap and off replace one marker block cleanly', function()
  local original = scaffold.generate({ mixer = 'off' })
  local bufnr = scratch(original)
  local first, err = mixer.apply(bufnr, 'studio')
  test.eq(err, nil, 'studio preset applies')
  test.eq(first.applied, true, 'mixer is active')
  local after_first = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate(after_first), true, 'studio mixer validates')
  local status = mixer.status(bufnr)
  test.eq(status.active, true, 'status reports active mixer')
  test.eq(status.preset, 'studio', 'status names the active preset')
  test.eq(status.buses, 1, 'status counts the shared bus chain')
  test.ok(status.sends >= 4, 'status counts send stems')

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
  local original = scaffold.generate({ mixer = 'off' })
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
    '  intro.bus(1).busgain(slider(0.35, 0, 1, 0.05)).dry(0)'),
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
  local bufnr = scratch(scaffold.generate({ mixer = 'off' }))
  local _, err = mixer.apply(bufnr, 'warm', { variant = 'sliders' })
  test.eq(err, nil, 'warm sliders applies')
  local found = sliders.refresh(bufnr)
  test.eq(#found, 8, 'warm exposes dry strips for all four tracks plus sends and bus sliders')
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
  test.eq(#after, 8, 'restored mixer tracks dry strips, sends and bus sliders')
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

--- Switching between sliders and static variants carries tuned stem and bus
--- slider values in the current buffer (R-148).
test.run('mixer variant switches carry tuned slider values', function()
  local sliders = require('strdl.slider')
  sliders.setup({ enabled = true, mouse = false })
  local bufnr = scratch(scaffold.generate({ mixer = 'off' }))
  local _, err = mixer.apply(bufnr, 'warm', { variant = 'sliders' })
  test.eq(err, nil, 'warm sliders applies')
  local by_effect = {}
  for _, descriptor in ipairs(sliders.refresh(bufnr)) do
    by_effect[descriptor.effect] = by_effect[descriptor.effect] or {}
    local list = by_effect[descriptor.effect]
    list[#list + 1] = descriptor
  end
  local dry, send, bus_lpf, bus_gain =
    by_effect.gain[1], by_effect.busgain[1],
    by_effect.lpf[1], by_effect.gain[5]
  test.eq(sliders.set_value(bufnr, dry.id, 0.45), true, 'dry slider tuned')
  test.eq(sliders.set_value(bufnr, send.id, 0.15), true, 'send slider tuned')
  test.eq(sliders.set_value(bufnr, bus_lpf.id, 1600), true, 'bus lpf tuned')
  test.eq(sliders.set_value(bufnr, bus_gain.id, 0.5), true, 'bus gain tuned')

  local _, static_err = mixer.apply(bufnr, 'warm', { variant = 'static' })
  test.eq(static_err, nil, 'explicit static variant applies')
  local static_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local static_text = table.concat(static_lines, '\n')
  test.eq(static_text:find('slider(', 1, true), nil,
    'static variant removes slider calls')
  test.ok(vim.tbl_contains(static_lines, '  intro.gain(0.45)'),
    'tuned dry stem value carries into static block')
  test.ok(vim.tbl_contains(static_lines,
    '  verse.bus(1).busgain(0.15).dry(0)'),
    'tuned send value carries into static block')
  test.ok(vim.tbl_contains(static_lines, 's("bus").n(1).lpf(1600).gain(0.5)'),
    'tuned bus chain values carry into static block')
  test.eq(scaffold.validate(static_lines), true, 'static buffer validates')

  local _, sliders_err = mixer.apply(bufnr, 'warm', { variant = 'sliders' })
  test.eq(sliders_err, nil, 'sliders variant reapplies')
  local restored = {}
  for _, descriptor in ipairs(sliders.refresh(bufnr)) do
    restored[descriptor.effect] = restored[descriptor.effect] or {}
    local list = restored[descriptor.effect]
    list[#list + 1] = descriptor
  end
  local live = sliders.live_values(bufnr)
  test.ok(math.abs(live[restored.gain[1].id] - 0.45) < 1e-9,
    'tuned dry stem value returns with sliders')
  test.ok(math.abs(live[restored.busgain[1].id] - 0.15) < 1e-9,
    'tuned send value returns with sliders')
  test.ok(math.abs(live[restored.lpf[1].id] - 1600) < 1e-9,
    'tuned bus lpf returns with sliders')
  test.ok(math.abs(live[restored.gain[5].id] - 0.5) < 1e-9,
    'tuned bus gain returns with sliders')
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)),
    true, 'slider buffer validates after variant round trip')

  local _, refresh_err = mixer.apply(bufnr, nil)
  test.eq(refresh_err, nil, 'no-argument refresh succeeds')
  local refreshed = sliders.live_values(bufnr)
  local after = {}
  for _, descriptor in ipairs(sliders.refresh(bufnr)) do
    after[descriptor.effect] = after[descriptor.effect] or {}
    local list = after[descriptor.effect]
    list[#list + 1] = descriptor
  end
  test.ok(math.abs(refreshed[after.lpf[1].id] - 1600) < 1e-9,
    'no-argument refresh keeps tuned bus values')

  local _, static_again = mixer.apply(bufnr, 'warm', { variant = 'static' })
  test.eq(static_again, nil, 'static variant applies again')
  local _, off_err = mixer.apply(bufnr, 'off')
  test.eq(off_err, nil, 'off removes the static mixer')
  local back, toggle_err = mixer.toggle(bufnr)
  test.eq(toggle_err, nil, 'toggle restores the static mixer')
  test.eq(back.name, 'warm', 'toggle restores warm after static off')
  local _, back_sliders = mixer.apply(bufnr, 'warm', { variant = 'sliders' })
  test.eq(back_sliders, nil, 'sliders variant applies after static off/on')
  local back_live = sliders.live_values(bufnr)
  local back_by_effect = {}
  for _, descriptor in ipairs(sliders.refresh(bufnr)) do
    back_by_effect[descriptor.effect] = back_by_effect[descriptor.effect] or {}
    local list = back_by_effect[descriptor.effect]
    list[#list + 1] = descriptor
  end
  test.ok(math.abs(back_live[back_by_effect.lpf[1].id] - 1600) < 1e-9,
    'tuned bus value survives off/on while static')
  test.ok(math.abs(back_live[back_by_effect.gain[1].id] - 0.45) < 1e-9,
    'tuned dry value survives off/on while static')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Variant toggle switches a preset's parent methods between `slider(...)` and
--- fixed literals while keeping the last tuned value on both sides (ADR-0102).
test.run('mixer toggle_variant keeps tuned values in parent methods', function()
  local sliders = require('strdl.slider')
  sliders.setup({ enabled = true, mouse = false })
  local bufnr = scratch(scaffold.generate({ mixer = 'off' }))
  local applied, err = mixer.apply(bufnr, 'studio', { variant = 'sliders' })
  test.eq(err, nil, 'studio sliders applies')
  test.eq(applied.variant, 'sliders', 'apply reports the rendered variant')

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local descriptors = sliders.refresh(bufnr)
  local dry, bus
  for _, descriptor in ipairs(descriptors) do
    local line = lines[descriptor.row + 1] or ''
    if not dry and line:match('^%s*%w+%.gain%(slider%(') then dry = descriptor end
    if not bus and line:match('^s%("bus"%)%.n%(') then bus = descriptor end
  end
  test.ok(dry ~= nil and bus ~= nil, 'dry and bus chain sliders exist')
  local stable = sliders.stable_ids(bufnr)
  local fmt = function(value)
    local text = string.format('%.6f', value):gsub('0+$', ''):gsub('%.$', '')
    return text == '-0' and '0' or text
  end
  local dry_value = 0.42
  local bus_value = bus.min + (bus.max - bus.min) * 0.37
  test.eq(sliders.set_value(bufnr, dry.id, dry_value), true,
    'dry stem slider tuned')
  test.eq(sliders.set_value(bufnr, bus.id, bus_value), true,
    'bus chain slider tuned')

  local static_result, toggle_err = mixer.toggle_variant(bufnr, 'studio')
  test.eq(toggle_err, nil, 'variant toggle to static succeeds')
  test.eq(static_result.variant, 'static', 'variant toggle reports static')
  local static_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local static_text = table.concat(static_lines, '\n')
  test.eq(static_text:find('slider(', 1, true), nil,
    'variant toggle removes slider calls')
  test.ok(vim.tbl_contains(static_lines, '  intro.gain(' .. fmt(dry_value) .. '),'),
    'tuned dry value becomes the parent method literal')
  local bus_line
  for _, line in ipairs(static_lines) do
    if line:match('^s%("bus"%)%.n%(') then bus_line = line; break end
  end
  test.ok(bus_line ~= nil and bus_line:find('(' .. fmt(bus_value) .. ')', 1, true)
    ~= nil, 'tuned bus value becomes the parent method literal')
  test.eq(scaffold.validate(static_lines), true, 'static block validates')

  local slider_result, back_err = mixer.toggle_variant(bufnr, 'studio')
  test.eq(back_err, nil, 'variant toggle back to sliders succeeds')
  test.eq(slider_result.variant, 'sliders', 'variant toggle reports sliders')
  local restored = sliders.refresh(bufnr)
  local restored_stable = sliders.stable_ids(bufnr)
  local live = sliders.live_values(bufnr)
  for _, descriptor in ipairs(restored) do
    local key = restored_stable[descriptor.id]
    if key == stable[dry.id] then
      test.ok(math.abs(live[descriptor.id] - dry_value) < 1e-6,
        'tuned dry value returns on the slider')
    elseif key == stable[bus.id] then
      test.ok(math.abs(live[descriptor.id] - bus_value) < 1e-6,
        'tuned bus value returns on the slider')
    end
  end
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)),
    true, 'slider block validates after variant round trip')

  local _, static_again = mixer.toggle_variant(bufnr, 'studio')
  test.eq(static_again, nil, 'variant toggle to static again succeeds')
  local edited = {}
  for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    edited[#edited + 1] = line:gsub('^  intro%.gain%(0%.42%)',
      '  intro.gain(0.33)', 1)
  end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, edited)
  local handoff, edit_err = mixer.toggle_variant(bufnr, 'studio')
  test.eq(edit_err, nil, 'variant toggle after static edit succeeds')
  test.eq(handoff.variant, 'sliders', 'handoff renders sliders')
  local edited_live = sliders.live_values(bufnr)
  for _, descriptor in ipairs(sliders.refresh(bufnr)) do
    if descriptor.effect == 'gain'
      and vim.api.nvim_buf_get_lines(bufnr, descriptor.row, descriptor.row + 1,
        false)[1]:match('^%s*intro%.gain%(') then
      test.ok(math.abs(edited_live[descriptor.id] - 0.33) < 1e-9,
        'last parent-method value becomes the slider value')
      break
    end
  end
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Per-preset memory and persistent stable slider ids keep tuned values across
--- preset swaps and line insertions above the mixer block (R-148, 1b/1c).
test.run('mixer remembers tuned values per preset via stable slider ids', function()
  local sliders = require('strdl.slider')
  sliders.setup({ enabled = true, mouse = false })
  local bufnr = scratch(scaffold.generate({ mixer = 'off' }))
  local _, warm_err = mixer.apply(bufnr, 'warm', { variant = 'sliders' })
  test.eq(warm_err, nil, 'warm sliders applies')
  local warm_found = sliders.refresh(bufnr)
  local warm_ids = sliders.stable_ids(bufnr)
  local warm_dry = warm_found[1]
  local warm_lpf = nil
  for _, descriptor in ipairs(warm_found) do
    if descriptor.effect == 'lpf' then warm_lpf = descriptor break end
  end
  test.eq(sliders.set_value(bufnr, warm_dry.id, 0.45), true, 'warm dry tuned')
  test.eq(sliders.set_value(bufnr, warm_lpf.id, 1600), true, 'warm bus tuned')

  local _, studio_err = mixer.apply(bufnr, 'studio', { variant = 'sliders' })
  test.eq(studio_err, nil, 'studio sliders applies')
  local studio_found = sliders.refresh(bufnr)
  local studio_lpf = nil
  for _, descriptor in ipairs(studio_found) do
    if descriptor.effect == 'delay' then studio_lpf = descriptor break end
  end
  test.eq(sliders.set_value(bufnr, studio_lpf.id, 0.8), true, 'studio bus tuned')

  local _, back_err = mixer.apply(bufnr, 'warm', { variant = 'sliders' })
  test.eq(back_err, nil, 'warm reapplies after studio')
  local back_found = sliders.refresh(bufnr)
  local back_ids = sliders.stable_ids(bufnr)
  local back_lpf = nil
  for _, descriptor in ipairs(back_found) do
    if descriptor.effect == 'lpf' then back_lpf = descriptor break end
  end
  test.eq(back_ids[back_found[1].id], warm_ids[warm_dry.id],
    'warm dry slider keeps its persistent id across a preset swap')
  test.eq(back_ids[back_lpf.id], warm_ids[warm_lpf.id],
    'warm bus slider keeps its persistent id across a preset swap')
  local back_live = sliders.live_values(bufnr)
  test.ok(math.abs(back_live[back_found[1].id] - 0.45) < 1e-9,
    'warm tuned dry value survives a preset swap')
  test.ok(math.abs(back_live[back_lpf.id] - 1600) < 1e-9,
    'warm tuned bus value survives a preset swap')
  local memory = vim.b[bufnr].strdl_mixer_memory
  test.eq(memory.active, 'warm', 'active preset is warm')
  test.ok(memory.presets.studio ~= nil and memory.presets.warm ~= nil,
    'memory keeps both preset entries')

  vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { '-- inserted above' })
  local _, refresh_err = mixer.apply(bufnr, nil)
  test.eq(refresh_err, nil, 'no-argument refresh succeeds after offset shift')
  local shifted_found = sliders.refresh(bufnr)
  local shifted_lpf = nil
  for _, descriptor in ipairs(shifted_found) do
    if descriptor.effect == 'lpf' then shifted_lpf = descriptor break end
  end
  test.eq(sliders.stable_ids(bufnr)[shifted_lpf.id], warm_ids[warm_lpf.id],
    'persistent id survives line insertions above the mixer')
  local shifted_live = sliders.live_values(bufnr)
  test.ok(math.abs(shifted_live[shifted_found[1].id] - 0.45) < 1e-9,
    'tuned dry value survives line insertions above the mixer')
  test.ok(math.abs(shifted_live[shifted_lpf.id] - 1600) < 1e-9,
    'tuned bus value survives line insertions above the mixer')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Arrange entries route through the generated mix stacks so top-level stems
--- do not play every instrument at once, and one undo restores the buffer.
test.run('mixer arrange rewrite is sequenced and single-step undoable', function()
  local original = scaffold.generate({ mixer = 'off' })
  local bufnr = scratch(original)
  local _, err = mixer.apply(bufnr, 'studio', { variant = 'static' })
  test.eq(err, nil, 'studio applies with arrange rewrite')
  local applied = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate(applied), true, 'rewritten scaffold validates')
  test.ok(vim.tbl_contains(applied, '  [4, introMix],'),
    'intro section routes through introMix')
  test.ok(vim.tbl_contains(applied, '  [8, chorusMix],'),
    'chorus section routes through chorusMix')
  test.ok(vim.tbl_contains(applied, '  outro.bus(1).busgain(0.35).dry(0)'),
    'outro sends to the shared fx bus')
  test.ok(vim.tbl_contains(applied, '  outro.gain(0.65),'),
    'outro dry stem compensates the send')
  test.eq(table.concat(applied, '\n'):find('^intro%.gain%('), nil,
    'no top-level instrument stem plays outside arrange')

  vim.cmd('silent! undo')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n'),
    table.concat(original, '\n'),
    'one undo reverts block and arrange rewrite together')

  local _, swap_err = mixer.apply(bufnr, 'studio', { variant = 'static' })
  test.eq(swap_err, nil, 'studio re-applies after undo')
  local _, warm_err = mixer.apply(bufnr, 'warm', { variant = 'static' })
  test.eq(warm_err, nil, 'warm swaps cleanly')
  local swapped = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(vim.tbl_contains(swapped, '  [4, introMix],'),
    'unsent instrument routes through a dry-only mix strip')
  test.ok(vim.tbl_contains(swapped, '  intro.gain(1)'),
    'unsent instrument strip keeps a dry-only stem')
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

--- Added effect buses extend studio with a vetted chain and a 0.25 send from
--- every audio track, with dry stems compensated and memory kept on toggle.
test.run('mixer bus extends studio with vetted chain and universal sends', function()
  local original = scaffold.generate({ mixer = 'off' })
  local bufnr = scratch(original)
  local _, err = mixer.apply(bufnr, 'studio', { variant = 'static' })
  test.eq(err, nil, 'studio applies')
  local added, add_err = mixer.add_bus(bufnr, 'warm')
  test.eq(add_err, nil, 'vetted effect bus is added')
  test.eq(added.name, 'studio', 'base preset stays studio')
  test.eq(added.buses, 2, 'bus count grows to two')
  test.eq(added.bus_id, 2, 'new bus occupies id 2')
  test.eq(added.effect, 'warm', 'result names the added effect')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate(lines), true, 'extended mixer validates')
  test.ok(vim.tbl_contains(lines, 's("bus").n(2).orbit(2).lpf(1200).gain(0.85)'),
    'bus 2 carries the vetted warm chain on its own orbit')
  for _, instrument in ipairs({ 'intro', 'verse', 'chorus', 'outro' }) do
    test.ok(vim.tbl_contains(lines,
      '  ' .. instrument .. '.bus(2).busgain(0.25).dry(0)'),
      instrument .. ' sends 0.25 to the added bus')
  end
  test.ok(vim.tbl_contains(lines, '  intro.gain(0.4),'),
    'intro dry stem compensates both sends')

  local _, off_err = mixer.toggle(bufnr)
  test.eq(off_err, nil, 'toggle removes extended mixer')
  local restored, restore_err = mixer.toggle(bufnr)
  test.eq(restore_err, nil, 'toggle restores extended mixer')
  test.eq(restored.buses, 2, 'added bus survives toggle')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n'),
    table.concat(lines, '\n'), 'toggle restores the exact extended buffer')

  local _, bad_err = mixer.add_bus(bufnr, 'not_a_chain')
  test.ok(bad_err ~= nil and bad_err:find('unknown mixer effect', 1, true) ~= nil,
    'unvetted effect is refused')
  local _, cap_err = mixer.add_bus(bufnr, 'acid')
  test.eq(cap_err, nil, 'a third bus is allowed')
  test.eq(mixer.MAX_BUSES, 16, 'editor-side bus cap is sixteen')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Sixteen vetted effect buses are reachable through `:StrdlMixerBus`, with
--- send and block bounds large enough for generated code (ADR-0098).
test.run('mixer allows sixteen buses and rejects a seventeenth', function()
  local bufnr = scratch(scaffold.generate({ mixer = 'off' }))
  local _, err = mixer.apply(bufnr, 'studio', { variant = 'static' })
  test.eq(err, nil, 'studio applies')
  local vetted = { 'dub', 'space', 'warm', 'acid', 'lofi', 'panned', 'pluck',
    'pulse', 'tape' }
  local last
  for index = 1, mixer.MAX_BUSES - 1 do
    last, err = mixer.add_bus(bufnr, vetted[(index - 1) % #vetted + 1])
    test.eq(err, nil, 'bus ' .. tostring(index + 1) .. ' is added')
  end
  test.eq(last.buses, 16, 'sixteenth bus is reached')
  test.eq(last.bus_id, 16, 'sixteenth bus occupies id 16')
  test.eq(mixer.status(bufnr).buses, 16, 'status counts sixteen bus chains')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local effects = require('strdl.effects')
  test.ok(vim.tbl_contains(lines,
    's("bus").n(16).orbit(16)' .. effects.chain('panned')),
    'bus 16 carries a vetted effect chain on its own orbit')
  test.eq(scaffold.validate(lines), true, 'sixteen-bus block validates')
  local _, over_err = mixer.add_bus(bufnr, 'warm')
  test.ok(over_err ~= nil and over_err:find('bus cap', 1, true) ~= nil,
    'bus cap rejects a seventeenth bus')

  local buses, sends = {}, {}
  for index = 1, 16 do
    buses[index] = { name = 'b' .. tostring(index), chain = 'space' }
  end
  for index = 1, 8 do
    local instrument = 'track' .. tostring(index)
    sends[instrument] = {}
    for _, bus in ipairs(buses) do
      sends[instrument][bus.name] = 0.02
    end
  end
  local valid, valid_err = mixer.validate_preset({ buses = buses, sends = sends })
  test.eq(valid, true, '16 buses x 8 instruments x 16 sends validate')
  buses[17] = { name = 'b17', chain = 'space' }
  local over, over_preset_err = mixer.validate_preset({ buses = buses, sends = sends })
  test.eq(over, false, 'seventeenth bus in a preset is rejected')
  test.ok(over_preset_err ~= nil
    and over_preset_err:find('0 to 16', 1, true) ~= nil,
    'preset error states the sixteen-bus cap')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Added buses inherit the active variant and can create the default mixer.
test.run('mixer bus inherits sliders variant and creates default mixer', function()
  local bufnr = scratch(scaffold.generate({ mixer = 'off' }))
  local _, apply_err = mixer.apply(bufnr, 'studio', { variant = 'sliders' })
  test.eq(apply_err, nil, 'studio sliders applies')
  local added, err = mixer.add_bus(bufnr, 'acid')
  test.eq(err, nil, 'vetted bus is added to sliders mixer')
  test.eq(added.buses, 2, 'studio bus plus added bus')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(table.concat(lines, '\n'):find('s("bus").n(2).orbit(2).lpf(slider(',
    1, true) ~= nil,
    'added bus inherits sliders variant from the active block')
  test.ok(table.concat(lines, '\n'):find('busgain(slider(0.25, 0, 1, 0.05))',
    1, true) ~= nil,
    'universal send carries a slider under sliders variant')
  test.eq(scaffold.validate(lines), true, 'slider extended mixer validates')

  local fresh = scratch(scaffold.generate({ mixer = 'off' }))
  local created, create_err = mixer.add_bus(fresh, 'warm')
  test.eq(create_err, nil, 'adding a bus with no active mixer creates studio first')
  test.eq(created.name, 'studio', 'default preset is studio')
  test.eq(created.buses, 2, 'default studio plus added bus')
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(fresh, 0, -1, false)),
    true, 'created mixer validates')
  vim.api.nvim_buf_delete(fresh, { force = true })
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- An added bus must wire every audio instrument even when the active preset
--- rewrote arrange entries through generated `<name>Mix` strips (ADR-0095).
test.run('mixer bus wires every track after dry-only strips rewrite arrange', function()
  local bufnr = scratch(scaffold.generate({ mixer = 'off' }))
  local _, dry_err = mixer.apply(bufnr, 'dry', { variant = 'static' })
  test.eq(dry_err, nil, 'dry preset applies')
  local added, add_err = mixer.add_bus(bufnr, 'warm')
  test.eq(add_err, nil, 'vetted bus is added to a dry mixer')
  test.eq(added.buses, 1, 'one bus exists')
  test.eq(added.sends, 4, 'every track receives the added bus send')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  for _, instrument in ipairs({ 'intro', 'verse', 'chorus', 'outro' }) do
    test.ok(vim.tbl_contains(lines,
      '  ' .. instrument .. '.bus(1).busgain(0.25).dry(0)'),
      instrument .. ' sends 0.25 to the added bus')
    test.ok(vim.tbl_contains(lines, '  ' .. instrument .. '.gain(0.75),'),
      instrument .. ' dry stem compensates the added send')
  end
  test.eq(scaffold.validate(lines), true, 'extended dry mixer validates')

  local custom = scratch(scaffold.generate({ mixer = 'off' }))
  local preset = {
    buses = { { name = 'delay', chain = 'dub' } },
    sends = { intro = { delay = 0.2 } },
  }
  local _, custom_err = mixer.apply(custom, 'intro_only',
    { source = { intro_only = preset }, variant = 'static' })
  test.eq(custom_err, nil, 'custom single-send preset applies')
  local extended, ext_err = mixer.add_bus(custom, 'acid',
    { source = { intro_only = preset } })
  test.eq(ext_err, nil, 'added bus applies to a custom preset')
  test.eq(extended.sends, 5, 'all four tracks receive the added bus send')
  local custom_lines = vim.api.nvim_buf_get_lines(custom, 0, -1, false)
  for _, instrument in ipairs({ 'intro', 'verse', 'chorus', 'outro' }) do
    test.ok(vim.tbl_contains(custom_lines,
      '  ' .. instrument .. '.bus(2).busgain(0.25).dry(0)'),
      instrument .. ' sends 0.25 to bus 2')
  end
  test.ok(vim.tbl_contains(custom_lines, '  intro.gain(0.55),'),
    'intro dry stem compensates both the preset and added send')
  test.eq(scaffold.validate(custom_lines), true, 'extended custom mixer validates')
  vim.api.nvim_buf_delete(custom, { force = true })
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- A scaffold-generated studio mixer matches the shared mixer generator and
--- can be swapped or removed without dangling `<section>Mix` arrange entries.
test.run('scaffold studio mixer uses the shared generator and removes cleanly', function()
  local generated = assert(mixer.generate(scaffold.generate({ mixer = 'off' }),
    'studio', {}))
  local template = scaffold.lines()
  local first, last
  for index, line in ipairs(template) do
    if line:sub(1, #mixer.BEGIN_PREFIX) == mixer.BEGIN_PREFIX then
      first = index
    elseif first and line == mixer.END_MARK then
      last = index
      break
    end
  end
  test.ok(first ~= nil and last ~= nil, 'scaffold contains a marked mixer block')
  test.eq(table.concat(generated.lines, '\n'),
    table.concat(vim.list_slice(template, first, last), '\n'),
    'scaffold embeds the exact shared studio mixer block')
  test.eq(generated.buses, 1, 'studio mixer declares one shared effect bus')
  test.eq(generated.sends, 4, 'four section tracks send to the shared bus')

  local bufnr = scratch(template)
  local status = mixer.status(bufnr)
  test.eq(status.active, true, 'scaffold exposes an active studio mixer')
  test.eq(status.preset, 'studio', 'active preset is studio')
  test.eq(status.buses, 1, 'one shared bus chain is active')
  test.eq(status.sends, 4, 'four send stems are active')
  local sections = scaffold.arrange_sections(bufnr)
  test.eq(sections[1].name, 'intro', 'arrange keeps canonical section names')
  test.eq(sections[4].name, 'outro', 'last arrange name is canonical')

  local swapped, swap_err = mixer.apply(bufnr, 'warm')
  test.eq(swap_err, nil, 'preset swap on a scaffold succeeds')
  test.eq(swapped.name, 'warm', 'warm preset is active')
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)),
    true, 'swapped scaffold validates')

  local removed, off_err = mixer.apply(bufnr, 'off')
  test.eq(off_err, nil, 'mixer off on a scaffold succeeds')
  test.eq(removed.applied, false, 'block is removed')
  local after = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate(after), true, 'removed mixer leaves a valid scaffold')
  test.ok(vim.tbl_contains(after, '  [4, intro],'),
    'off restores bare arrange entries without dangling Mix names')
  test.eq(mixer.status(bufnr).active, false, 'status reports no active mixer')
  vim.api.nvim_buf_delete(bufnr, { force = true })

  local direct = scratch(template)
  local _, direct_err = mixer.apply(direct, 'off')
  test.eq(direct_err, nil, 'off without a prior swap succeeds')
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(direct, 0, -1, false)),
    true, 'direct off leaves a valid scaffold')
  test.ok(vim.tbl_contains(vim.api.nvim_buf_get_lines(direct, 0, -1, false),
    '  [8, chorus],'), 'direct off restores the chorus arrange entry')
  vim.api.nvim_buf_delete(direct, { force = true })
end)

--- Default mixer and effect presets render live sliders unless static is asked.
test.run('default mixer and effect presets render sliders', function()
  local effects = require('strdl.effects')
  local effects_apply = require('strdl.effects_apply')
  local bufnr = scratch(scaffold.generate({ mixer = 'off' }))
  local _, err = mixer.apply(bufnr, 'studio')
  test.eq(err, nil, 'default studio applies')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(vim.tbl_contains(lines, '  intro.gain(slider(0.65, 0, 1, 0.05)),'),
    'default dry stem carries a slider')
  test.ok(vim.tbl_contains(lines,
    '  intro.bus(1).busgain(slider(0.35, 0, 1, 0.05)).dry(0)'),
    'default send stem carries a slider')
  test.ok(vim.tbl_contains(lines,
    's("bus").n(1)' .. effects.chain('studio', true)),
    'default bus chain carries a slider chain')
  test.eq(scaffold.validate(lines), true, 'default sliders mixer validates')

  local effect_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(effect_buf, 0, -1, false,
    { 'const intro = n("0 2").s("sine")' })
  local applied, effect_err = effects_apply.apply(effect_buf, 'warm', nil, 0)
  test.eq(effect_err, nil, 'default effect preset applies without a variant')
  test.eq(applied.variant, 'sliders', 'effect preset defaults to sliders')
  test.ok(applied.line:find('slider(', 1, true) ~= nil,
    'default effect chain embeds a slider call')
  local removed, static_err = effects_apply.apply(effect_buf, nil, false, 0)
  test.eq(static_err, nil, 'explicit static removes the slider effect')
  test.eq(removed.applied, false, 'slider effect toggles off cleanly')
  local static_applied, again_err = effects_apply.apply(effect_buf, 'warm', false, 0)
  test.eq(again_err, nil, 'explicit static effect applies')
  test.eq(static_applied.variant, 'static', 'explicit static stays numeric')
  test.eq(static_applied.line:find('slider(', 1, true), nil,
    'explicit static effect has no slider call')
  vim.api.nvim_buf_delete(effect_buf, { force = true })
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.finish()
