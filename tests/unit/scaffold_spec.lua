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

--- The default template decouples motifs, voices and sections.
test.run('default template is valid and bounded', function()
  local lines = scaffold.lines()
  test.eq(#lines, 52, 'the default template has fifty-two lines')
  local ok, err = scaffold.validate(lines)
  test.eq(ok, true, 'the template validates')
  test.eq(err, nil, 'no validation error is reported')

  local joined = table.concat(lines, '\n')
  test.ok(joined:find('const SCALE = "c:major"', 1, true) ~= nil,
    'template exposes the scale constant')
  test.ok(joined:find('const BPM = 120', 1, true) ~= nil,
    'template exposes the BPM constant')
  test.ok(joined:find('setcpm(BPM/BEATS)', 1, true) ~= nil, 'template sets default tempo')
  test.ok(joined:find('arrange(', 1, true) ~= nil, 'template uses arrange')
  test.ok(joined:find('// @strdl mixer: begin studio', 1, true) ~= nil,
    'template includes the built-in studio mixer')
  test.ok(joined:find('// @strdl mixer: end', 1, true) ~= nil,
    'template closes the mixer block')
  local effects = require('strdl.effects')
  test.ok(joined:find('s("bus").n(1)' .. effects.chain('studio', true),
    1, true) ~= nil,
    'studio mixer renders one vetted slider delay-and-hall bus chain')
  for _, name in ipairs({ 'intro', 'verse', 'chorus', 'outro' }) do
    test.ok(joined:find('const ' .. name .. 'Notes =', 1, true) ~= nil,
      'template exposes ' .. name .. ' mini-notation separately')
    test.ok(joined:find('const ' .. name .. 'Voice =', 1, true) ~= nil,
      'template exposes ' .. name .. ' instrument separately')
    test.ok(joined:find('const ' .. name .. ' = n(' .. name
      .. 'Notes).scale(SCALE).sound(' .. name .. 'Voice)', 1, true) ~= nil,
      'template binds ' .. name .. ' from its motif and voice')
    test.ok(joined:find('const ' .. name .. 'Mix = stack(', 1, true) ~= nil,
      'studio mixer declares a ' .. name .. ' mix strip')
    test.ok(joined:find(name .. '%.bus%(1%)%.busgain%(', 1, false) ~= nil,
      'studio mixer sends ' .. name .. ' to the shared fx bus')
    test.ok(joined:find('%[' .. ((name == 'intro' or name == 'outro') and 4 or 8)
      .. ', ' .. name .. 'Mix%]', 1, false) ~= nil,
      'arrange routes ' .. name .. ' through its mix strip')
  end
  test.ok(joined:find('intro.gain(slider(0.65, 0, 1, 0.05))', 1, true) ~= nil,
    'dry stem compensates the studio send levels with a slider')
  test.ok(#joined < 4096, 'template stays under the byte bound')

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

  local bad_header = scaffold.lines()
  bad_header[1] = '// wrong header'
  test.eq(scaffold.validate(bad_header), false, 'a bad metadata header is rejected')

  local bad_tempo = scaffold.lines()
  bad_tempo[5] = 'const BPM = 999'
  test.eq(scaffold.validate(bad_tempo), false, 'an out-of-range tempo is rejected')

  local bad_motif = scaffold.lines()
  bad_motif[10] = 'const introNotes = "os.execute(\'rm\')"'
  test.eq(scaffold.validate(bad_motif), false, 'an unsafe motif literal is rejected')

  local bad_section = scaffold.lines()
  bad_section[22] = 'const intro = evil("code")'
  test.eq(scaffold.validate(bad_section), false, 'an unknown section body is rejected')

  local bad_order = scaffold.lines()
  bad_order[10], bad_order[11] = bad_order[11], bad_order[10]
  test.eq(scaffold.validate(bad_order), false, 'motif order is enforced')

  local bad_cycles = scaffold.lines()
  for index, line in ipairs(bad_cycles) do
    if line == '  [4, introMix],' then
      bad_cycles[index] = '  [999, introMix],'
      break
    end
  end
  test.eq(scaffold.validate(bad_cycles), false, 'an out-of-range cycle count is rejected')

  local bad_tail = scaffold.lines()
  bad_tail[#bad_tail] = ') -- extra'
  test.eq(scaffold.validate(bad_tail), false, 'a malformed arrange tail is rejected')

  local bad_mixer = scaffold.lines()
  for index, line in ipairs(bad_mixer) do
    if line == '  intro.bus(1).busgain(slider(0.35, 0, 1, 0.05)).dry(0)' then
      bad_mixer[index] = '  intro.bus(1).busgain(os.execute("id")).dry(0),'
      break
    end
  end
  test.eq(scaffold.validate(bad_mixer), false, 'an unsafe mixer stem is rejected')

  local bad_bus = scaffold.lines()
  for index, line in ipairs(bad_bus) do
    if line:find('^s%("bus"%)%.n%(1%)') then
      bad_bus[index] = 's("bus").n(1).evil("code")'
      break
    end
  end
  test.eq(scaffold.validate(bad_bus), false, 'an unvetted bus chain is rejected')

  local long = scaffold.lines()
  long[#long + 1] = ')'
  test.eq(scaffold.validate(long), false, 'an extra line is rejected')
end)

--- Commented instrument stacks are checked strictly, not just accepted blindly.
test.run('validation rejects malformed instrument comments and stack blocks', function()
  local layered = scaffold.generate({
    layers = { drums = true, bass = true }, mixer = 'off',
  })
  test.eq(scaffold.validate(layered), true, 'commented layered scaffold validates')

  local bad_comment = { unpack(layered) }
  for index, line in ipairs(bad_comment) do
    if line == '// drums' then
      bad_comment[index] = '// unexpected'
      break
    end
  end
  test.eq(scaffold.validate(bad_comment), false, 'unknown instrument comment is rejected')

  local bad_lead = { unpack(layered) }
  for index, line in ipairs(bad_lead) do
    if line:find(', // lead', 1, true) then
      bad_lead[index] = '  evil(), // lead'
      break
    end
  end
  test.eq(scaffold.validate(bad_lead), false, 'malformed lead expression is rejected')

  local bad_comma = { unpack(layered) }
  for index, line in ipairs(bad_comma) do
    if line == '  drums, // drums' then
      bad_comma[index] = '  drums // drums'
      break
    end
  end
  test.eq(scaffold.validate(bad_comma), false, 'missing comma before last layer is rejected')

  local single_line = scaffold.generate({ layers = { drums = true }, mixer = 'off' })
  for index, line in ipairs(single_line) do
    if line == '  drums // drums' then
      single_line[index] = '  drums, // drums'
      break
    end
  end
  test.eq(scaffold.validate(single_line), false, 'comma on the last layer is rejected')

  -- Hand-edited single-line stack expressions remain accepted for compatibility.
  local hand_edited = {}
  local in_block = false
  for _, line in ipairs(layered) do
    if in_block then
      if line == ')' then
        in_block = false
      end
    elseif line:match('^const (%w+) = stack%($') then
      local section = line:match('^const (%w+) = stack%($')
      local gain = section == 'chorus' and '.gain(0.6)'
        or (section == 'outro' and '.gain(0.7)' or '')
      hand_edited[#hand_edited + 1] = 'const ' .. section .. ' = stack('
        .. 'n(' .. section .. 'Notes).scale(SCALE).sound(' .. section .. 'Voice)'
        .. gain .. ', drums, bass)'
      in_block = true
    else
      hand_edited[#hand_edited + 1] = line
    end
  end
  test.eq(scaffold.validate(hand_edited), true,
    'single-line stack expressions from hand edits still validate')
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
  test.ok(found[leader .. 'sW'] ~= nil, 'leader sW is mapped')
  test.ok(commands.StrdlScaffoldWizard ~= nil, 'StrdlScaffoldWizard is registered')
  test.eq(tostring(commands.StrdlScaffoldWizard.nargs), '0',
    'the setup wizard takes no arguments')
  test.eq(type(api.scaffold), 'function', 'the canonical API exposes scaffold')
  test.eq(type(api.scaffold_wizard), 'function', 'the API exposes scaffold_wizard')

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

--- Generated options stay bounded and musically useful.
test.run('generate supports key, tempo, meter, instruments and optional layers', function()
  local lines, err = scaffold.generate({
    root = 'd', mode = 'minor', bpm = 124, beats_per_cycle = 4,
    cycles = { 4, 4, 8, 4 },
    instruments = { intro = 'square', verse = 'sine', chorus = 'sawtooth',
      outro = 'triangle' },
    layers = { drums = true, bass = true, synth = true },
  })
  test.eq(err, nil, 'generation succeeds')
  local joined = table.concat(lines, '\n')
  test.ok(joined:find('const SCALE = "d:minor"', 1, true) ~= nil,
    'key and mode constants are emitted')
  test.ok(joined:find('const BPM = 124', 1, true) ~= nil, 'tempo constant is emitted')
  test.ok(joined:find('setcpm(BPM/BEATS)', 1, true) ~= nil, 'tempo and meter are applied')
  test.ok(joined:find('const introNotes = "<0 2 4 6>"', 1, true) ~= nil,
    'intro motif is decoupled')
  test.ok(joined:find('const verseNotes = "<0 2 4 2>*2"', 1, true) ~= nil,
    'verse motif is decoupled')
  test.ok(joined:find('const chorusNotes = "<4 6 7 9>"', 1, true) ~= nil,
    'chorus motif is decoupled')
  test.ok(joined:find('const outroNotes = "<4 2 1 0>"', 1, true) ~= nil,
    'outro motif is decoupled')
  test.ok(joined:find('const introVoice = "square"', 1, true) ~= nil,
    'per-section instrument is decoupled')
  test.ok(joined:find('const drumsNotes = "<bd ~ sd ~>"', 1, true) ~= nil,
    'drums motif is decoupled')
  test.ok(joined:find('const drums = s(drumsNotes)', 1, true) ~= nil,
    'drums layer is emitted')
  test.ok(joined:find('const bassNotes = "<0 0 4 2>"', 1, true) ~= nil,
    'bass motif is decoupled')
  test.ok(joined:find('.transpose(-12)', 1, true) ~= nil, 'bass uses one SCALE constant')
  test.ok(joined:find('const synthNotes = "<0 4 7>"', 1, true) ~= nil,
    'synth motif is decoupled')
  test.ok(joined:find('stack(', 1, true) ~= nil, 'layers are stacked into sections')
  test.ok(joined:find('// drums', 1, true) ~= nil
    and joined:find('drums, // drums', 1, true) ~= nil,
    'drums are labelled with an instrument comment')
  test.ok(joined:find('// bass', 1, true) ~= nil
    and joined:find('bass, // bass', 1, true) ~= nil,
    'bass are labelled with an instrument comment')
  test.ok(joined:find('// lead', 1, true) ~= nil,
    'the section lead is labelled with a comment')
  test.ok(joined:find('[4, introMix],', 1, true) ~= nil, 'custom cycle length is emitted')
  local ok, validation_err = scaffold.validate(lines)
  test.eq(ok, true, 'generated layered template validates')
  test.eq(validation_err, nil, 'no validation error')

  local sync, sync_err = scaffold.generate({ motifs = 'syncopated' })
  test.eq(sync_err, nil, 'syncopated preset generates')
  test.ok(table.concat(sync, '\n'):find('const introNotes = "<0 ~ 2 [4 6] ~>"',
    1, true) ~= nil, 'syncopated motifs use rests and subdivision')
  local poly, poly_err = scaffold.generate({ motifs = 'polyrhythmic' })
  test.eq(poly_err, nil, 'polyrhythmic preset generates')
  test.ok(table.concat(poly, '\n'):find('const introNotes = "0(3,8)"',
    1, true) ~= nil, 'polyrhythmic motifs use euclidean rhythm')
  test.eq(scaffold.validate(poly), true, 'polyrhythmic template validates')

  local build = scaffold.generate({
    arc = 'build', layers = { drums = true, bass = true, synth = true },
  })
  local built = table.concat(build, '\n')
  test.ok(built:find('const intro = n(introNotes)', 1, true) ~= nil,
    'build arc starts with lead only')
  test.ok(built:find('const verse = stack(', 1, true) ~= nil
    and built:find('bass // bass', 1, true) ~= nil,
    'build arc adds bass in verse')
  test.ok(built:find('sound(chorusVoice).gain(0.6), // lead', 1, true) ~= nil
    and built:find('  bass, // bass', 1, true) ~= nil
    and built:find('  synth // synth', 1, true) ~= nil,
    'build arc stacks all layers in chorus with comments')
  test.eq(scaffold.validate(build), true, 'build arc validates')
  test.eq(scaffold.generate({ arc = 'fade' }) == nil, true,
    'unknown arc is refused')

  local defaults = scaffold.defaults()
  test.eq(defaults.root, 'c', 'default root is C')
  test.eq(defaults.bpm, 120, 'default tempo is 120 BPM')
  test.eq(defaults.motifs, 'simple', 'default motif style is simple')
  test.eq(defaults.layers.drums, false, 'drums layer is off by default')
  test.eq(defaults.layers.bass, false, 'bass layer is off by default')
  test.eq(defaults.layers.synth, false, 'synth layer is off by default')
  test.eq(defaults.mixer, 'studio', 'studio mixer is on by default')
  local dry = scaffold.generate({ mixer = 'off' })
  test.eq(scaffold.validate(dry), true, 'mixer opt-out generates a valid scaffold')
  test.ok(table.concat(dry, '\n'):find('mixer: begin', 1, true) == nil,
    'mixer opt-out omits the block')
  test.ok(table.concat(dry, '\n'):find('[4, intro],', 1, true) ~= nil,
    'mixer opt-out keeps bare arrange entries')
  test.eq(scaffold.generate({ mixer = 'disco' }) == nil, true,
    'unknown mixer preset is refused')
  test.eq(scaffold.generate({ root = 'h' }) == nil, true, 'unknown root is refused')
  test.eq(scaffold.generate({ bpm = 500 }) == nil, true, 'out-of-range BPM is refused')
  test.eq(scaffold.generate({ beats_per_cycle = 9 }) == nil, true,
    'out-of-range beats are refused')
  test.eq(scaffold.generate({ cycles = { 1, 2 } }) == nil, true,
    'wrong cycle count is refused')
  test.eq(scaffold.generate({ instruments = { intro = 'kick' } }) == nil, true,
    'unknown instrument is refused')
  test.eq(scaffold.generate({ layers = { guitar = true } }) == nil, true,
    'unknown layer is refused')
  test.eq(scaffold.generate({ motifs = 'fragments' }) == nil, true,
    'unknown motif style is refused')
  test.eq(scaffold.generate({ bogus = 1 }) == nil, true, 'unknown option is refused')
end)

--- The interactive wizard uses injected Neovim prompts and never evaluates.
test.run('configure prompts for key/tempo/instruments/layers and inserts once', function()
  local bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local answers = {
    'custom', '1', 'custom', 'd', 'minor', 'syncopated', 'band', 'build',
    '124', '4', '4', '', '', '', '', '2 4 8 2', 'square', 'sine', 'sawtooth',
    'triangle', 'chords',
    'on', 'Insert',
  }
  local prompts = {}
  local previewed
  local ui = {
    preview = function(lines)
      previewed = lines
      return function() end
    end,
    select = function(choices, opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
    input = function(opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
  }
  local result, err
  local evals = count_evals(function()
    local started = scaffold.configure(bufnr, ui, function(r, e)
      result, err = r, e
    end)
    test.eq(started, true, 'prompt flow started')
  end)
  test.eq(err, nil, 'wizard completed without error')
  test.eq(#previewed, result.inserted_lines, 'preview shows the exact generated lines')
  test.ok(prompts[#prompts]:find('Insert ', 1, true) ~= nil,
    'confirmation prompt is shown after preview')
  test.eq(#prompts, 23,
    'style, presets, sections, density, harmony, hints and options are prompted')
  test.eq(evals, 0, 'wizard never evaluates')
  test.eq(result.inserted_lines, 84,
    'density, harmony, commented layers and studio mixer lines are inserted')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local joined = table.concat(lines, '\n')
  test.ok(joined:find('// @strdl mixer: begin studio', 1, true) ~= nil,
    'wizard inserts the studio mixer for the generated tracks')
  test.ok(joined:find('[2, introMix],', 1, true) ~= nil,
    'wizard routes arrange through the studio mixer strips')
  test.eq(lines[1], 'note("bd")', 'source above the cursor is preserved')
  test.eq(lines[2], '// @strdl title: D minor sketch', 'generated title is inserted')
  test.eq(lines[8], 'setcpm(BPM/BEATS)', 'generated tempo is applied')
  test.ok(joined:find('const introNotes = "<0 ~ 2 [4 6] ~>"', 1, true) ~= nil,
    'chosen motif style is inserted')
  test.ok(joined:find('const introVoice = "square"', 1, true) ~= nil,
    'per-section instrument is inserted')
  test.ok(joined:find('const drumsNotes = "<bd ~ sd ~>"', 1, true) ~= nil,
    'density preset emits drums pattern')
  test.ok(joined:find('const chordsNotes = "<Dm A# F C>"', 1, true) ~= nil,
    'harmony prompt emits key-aware chords')
  test.ok(joined:find('// try: .slow(2)', 1, true) ~= nil,
    'hints prompt emits the transformation line')
  vim.cmd('undo')
  local restored = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(#restored, 2, 'one undo removes the entire generated scaffold')
  test.eq(restored[1], 'note("bd")', 'original source is restored')
end)

--- Cancellation and invalid numeric answers leave the buffer unchanged.
test.run('configure cancellation and invalid input never mutate', function()
  local bufnr = scratch({ 'note("bd")' })
  local cancel_ui = {
    select = function(_, _, callback) callback(nil) end,
    input = function(_, callback) callback('120') end,
  }
  local result, err
  scaffold.configure(bufnr, cancel_ui, function(r, e) result, err = r, e end)
  test.eq(result, nil, 'cancellation returns no result')
  test.eq(err.code, 'cancelled', 'cancellation is explicit')
  test.eq(#vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), 1, 'buffer is unchanged')

  local answers = { 'custom', '1', 'custom', 'd', 'minor', 'simple', 'custom', 'flat',
    '999', '4', '4', '', '', '', '', '4 8 8 4', 'sine', 'sine', 'sine', 'sine',
    'off', 'off', 'off', 'Insert' }
  local bad_ui = {
    preview = function(_) return function() end end,
    select = function(_, _, callback) callback(table.remove(answers, 1)) end,
    input = function(_, callback) callback(table.remove(answers, 1)) end,
  }
  scaffold.configure(bufnr, bad_ui, function(r, e) result, err = r, e end)
  test.eq(result, nil, 'invalid BPM returns no result')
  test.eq(err.code, 'invalid_options', 'invalid input is explicit')
  test.eq(#vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), 1, 'buffer is unchanged')

  local declined = { 'custom', '1', 'custom', 'd', 'minor', 'simple', 'custom', 'flat',
    '120', '4', '4', '', '', '', '', '4 8 8 4', 'sine', 'sine', 'sine', 'sine',
    'off', 'off', 'off', 'Cancel' }
  local decline_ui = {
    preview = function(_) return function() end end,
    select = function(_, _, callback) callback(table.remove(declined, 1)) end,
    input = function(_, callback) callback(table.remove(declined, 1)) end,
  }
  scaffold.configure(bufnr, decline_ui, function(r, e) result, err = r, e end)
  test.eq(result, nil, 'confirm cancel inserts nothing')
  test.eq(err.code, 'cancelled', 'confirm cancel is explicit')
  test.eq(#vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), 1, 'buffer is unchanged')
end)

--- Retune updates only SCALE/BPM/BEATS and preserves hand-edited motifs.
test.run('retune updates key and tempo in place without touching motifs', function()
  local bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  scaffold.apply(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  lines[11] = 'const introNotes = "<5 7 9 11>"'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.cmd('let &undolevels = &undolevels')

  local result, err
  local evals = count_evals(function()
    result, err = scaffold.retune(bufnr, {
      root = 'd', mode = 'minor', bpm = 132, beats_per_cycle = 3,
    })
  end)
  test.eq(err, nil, 'retune succeeds')
  test.eq(result.updated_lines, 3, 'three constants are updated')
  test.eq(evals, 0, 'retune never evaluates')
  local updated = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(updated[5], 'const SCALE = "d:minor"', 'scale is updated')
  test.eq(updated[6], 'const BPM = 132', 'tempo is updated')
  test.eq(updated[7], 'const BEATS = 3', 'meter is updated')
  test.eq(updated[11], 'const introNotes = "<5 7 9 11>"',
    'hand-edited motif is preserved')
  test.eq(scaffold.validate({ unpack(updated, 2, #updated - 1) }), true,
    'retuned scaffold still validates')

  vim.cmd('undo')
  local restored = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(restored[5], 'const SCALE = "c:major"', 'one undo restores the old key')
  test.eq(restored[11], 'const introNotes = "<5 7 9 11>"',
    'one undo keeps the hand edit')

  local plain = scratch({ 'note("bd")' })
  local absent, absent_err = scaffold.retune(plain, { bpm = 100 })
  test.eq(absent, nil, 'no result without a scaffold')
  test.eq(absent_err.code, 'no_scaffold', 'missing scaffold is explicit')
end)

--- Retune mode in configure uses a short prompt sequence.
test.run('configure retune mode prompts only for key and tempo', function()
  local bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  scaffold.apply(bufnr)
  local answers = { 'f', 'dorian', '96', '3', 'Retune' }
  local prompts = {}
  local ui = {
    preview = function(_) return function() end end,
    select = function(_, opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
    input = function(opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
  }
  local result, err
  local started = scaffold.configure(bufnr, ui, function(r, e) result, err = r, e end, 'retune')
  test.eq(started, true, 'retune prompt flow started')
  test.eq(err, nil, 'retune wizard completed')
  test.eq(#prompts, 5, 'four options and confirmation are prompted')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[5], 'const SCALE = "f:dorian"', 'chosen mode is applied')
  test.eq(lines[8], 'setcpm(BPM/BEATS)', 'setcpm stays constant-driven')
  local strdl = require('strdl')
  local commands = vim.api.nvim_get_commands({})
  test.ok(commands.StrdlScaffoldRetune ~= nil, 'StrdlScaffoldRetune is registered')
  test.eq(tostring(commands.StrdlScaffoldRetune.nargs), '0', 'retune command takes no args')
  require('strdl.keymaps').setup(bufnr, nil)
  local leader = vim.g.mapleader ~= nil and vim.g.mapleader ~= '' and vim.g.mapleader or '\\'
  local found = {}
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    found[mapping.lhs] = mapping
  end
  test.ok(found[leader .. 'sU'] ~= nil, 'leader sU is mapped')
end)

--- Bundled styles and density presets reduce prompt count and set patterns.
test.run('configure bundled style uses a six-prompt flow', function()
  local bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local answers = { 'house', '1', 'brass', 'd', 'minor', '124',
    '4', '', '', '', '', 'Insert' }
  local prompts = {}
  local ui = {
    preview = function(_) return function() end end,
    select = function(_, opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
    input = function(opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
  }
  local result, err
  local started = scaffold.configure(bufnr, ui, function(r, e) result, err = r, e end)
  test.eq(started, true, 'bundled flow started')
  test.eq(err, nil, 'bundled flow completed')
  test.eq(#prompts, 12,
    'bundled style prompts count, preset, key, BPM, section count and names')
  test.eq(result.inserted_lines, 89,
    'house style emits a full commented ensemble scaffold with studio mixer')
  local joined = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
  test.ok(joined:find('const introVoice = "gm_tenor_sax"', 1, true) ~= nil,
    'chosen instrument preset overrides the bundled lead voices')
  test.ok(joined:find('.sound("gm_acoustic_bass")', 1, true) ~= nil,
    'chosen instrument preset voices the bass layer')
  test.ok(joined:find('const BPM = 124', 1, true) ~= nil, 'house tempo is applied')
  test.ok(joined:find('const drumsNotes = "bd*4, [- cp]*2, [- hh]*4"', 1, true) ~= nil,
    'house drum groove is applied')
  test.ok(joined:find('const introNotes = "<0 ~ 2 [4 6] ~>"', 1, true) ~= nil,
    'house syncopated motifs are applied')
  test.ok(joined:find('const verse = stack(', 1, true) ~= nil,
    'house build arc is applied')

  local sketch = scaffold.generate({ density = 'sketch' })
  test.ok(table.concat(sketch, '\n'):find('const drumsNotes') == nil,
    'sketch density suppresses all optional layers')
  local overridden = scaffold.generate({ density = 'sketch',
    layers = { drums = true } })
  test.ok(table.concat(overridden, '\n'):find('const drumsNotes', 1, true) ~= nil,
    'explicit layers override a density preset')
  local duo = scaffold.generate({ density = 'duo' })
  local duo_text = table.concat(duo, '\n')
  test.ok(duo_text:find('const drumsNotes', 1, true) ~= nil,
    'duo density adds drums')
  test.ok(duo_text:find('const bassNotes') == nil, 'duo density omits bass')
  local ambient = scaffold.generate({ style = 'ambient' })
  local ambient_text = table.concat(ambient, '\n')
  test.ok(ambient_text:find('const bassNotes = "<0 ~ ~ ~>"', 1, true) ~= nil,
    'ambient bass pattern is applied')
  test.ok(ambient_text:find('const drumsNotes') == nil, 'ambient omits drums')
  test.eq(scaffold.generate({ style = 'disco' }) == nil, true,
    'unknown style is refused')
  test.eq(scaffold.generate({ density = 'orchestra' }) == nil, true,
    'unknown density is refused')
  test.eq(scaffold.generate({ layer_patterns = { drums = 'evil("x")' } }) == nil,
    true, 'unsafe layer pattern is refused')

  local ensemble = scaffold.generate({ density = 'ensemble', root = 'd',
    mode = 'minor', bpm = 112 })
  local ensemble_text = table.concat(ensemble, '\n')
  test.ok(ensemble_text:find('const counterNotes = "<7 6 4 2>"', 1, true) ~= nil,
    'ensemble emits a decoupled counter motif')
  test.ok(ensemble_text:find('const counterVoice = "triangle"', 1, true) ~= nil,
    'ensemble emits a counter instrument binding')
  test.ok(ensemble_text:find(
    'const counter = n(counterNotes).scale(SCALE).sound(counterVoice).gain(0.35).slow(2)',
    1, true) ~= nil, 'counter layer slows and softens the counter-melody')
  test.ok(ensemble_text:find('  drums, // drums', 1, true) ~= nil
    and ensemble_text:find('  bass, // bass', 1, true) ~= nil
    and ensemble_text:find('  synth, // synth', 1, true) ~= nil
    and ensemble_text:find('  counter // counter', 1, true) ~= nil,
    'ensemble stacks all five voices with instrument comments')
  test.eq(scaffold.validate(ensemble), true, 'ensemble template validates')
  local counter_only = scaffold.generate({ layers = { counter = true },
    arc = 'breakdown' })
  local counter_text = table.concat(counter_only, '\n')
  test.ok(counter_text:find('const intro = stack(', 1, true) ~= nil
    and counter_text:find('const verse = n(verseNotes)', 1, true) ~= nil,
    'counter follows the breakdown arc')
  test.eq(scaffold.validate(counter_only), true, 'counter-only template validates')
end)

--- E2: chord-aware harmony and explicit retune preservation.
test.run('chord progressions follow root and mode and validate', function()
  test.eq(scaffold.chord_progression('c', 'major'), '<C Am F G>',
    'major progression uses diatonic triads')
  test.eq(scaffold.chord_progression('d', 'minor'), '<Dm A# F C>',
    'minor progression uses sharp spelling consistently')
  test.eq(scaffold.chord_progression('d', 'dorian'), '<Dm C G Am>',
    'dorian progression is distinct')
  test.eq(scaffold.chord_progression('z', 'major'), nil,
    'invalid root is refused')
  test.eq(scaffold.chord_progression('c', 'blue'), nil,
    'invalid mode is refused')

  local lines = scaffold.generate({ root = 'd', mode = 'minor',
    layers = { chords = true } })
  local joined = table.concat(lines, '\n')
  test.ok(joined:find('const chordsNotes = "<Dm A# F C>"', 1, true) ~= nil,
    'chordsNotes follows root and mode')
  test.ok(joined:find('const chordsVoice = "sine"', 1, true) ~= nil,
    'chordsVoice is decoupled')
  test.ok(joined:find(
    'const chords = chord(chordsNotes).voicing().sound(chordsVoice).gain(0.2).slow(2)',
    1, true) ~= nil, 'harmony uses the verified voicing expression')
  test.eq(scaffold.validate(lines), true, 'harmony template validates')

  local explicit = scaffold.generate({ root = 'd', mode = 'minor',
    layer_patterns = { chords = '<Dm G Bb A7>' },
    layers = { chords = true } })
  test.ok(table.concat(explicit, '\n'):find('const chordsNotes = "<Dm G Bb A7>"',
    1, true) ~= nil, 'explicit chord progression overrides key defaults')
  test.eq(scaffold.validate(explicit), true, 'explicit chords validate')
  test.eq(scaffold.generate({
    layer_patterns = { chords = 'evil("x")' },
  }) == nil, true, 'unsafe chord pattern is refused')
end)

test.run('retune updates key-derived chords and asks before changing hand edits', function()
  local bufnr = scratch(scaffold.generate({ root = 'c', mode = 'major',
    layers = { chords = true } }))
  local first, err = scaffold.retune(bufnr, { root = 'd', mode = 'minor' })
  test.eq(err, nil, 'retune succeeds')
  test.eq(first.chords_kept, false, 'key-derived chords are not hand edits')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local chord_line
  for _, line in ipairs(lines) do
    if line:match('^const chordsNotes = ') then chord_line = line end
  end
  test.eq(chord_line, 'const chordsNotes = "<Dm A# F C>"',
    'chords follow the new key automatically')
  test.eq(scaffold.validate(lines), true, 'retuned harmony validates')

  for index, line in ipairs(lines) do
    if line:match('^const chordsNotes = ') then
      lines[index] = 'const chordsNotes = "<Dm G Bb A7>"'
    end
  end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.cmd('let &undolevels = &undolevels')

  local kept, kept_err = scaffold.retune(bufnr, { root = 'f', mode = 'major' })
  test.eq(kept_err, nil, 'retune with hand-edited chords succeeds')
  test.eq(kept.chords_kept, true, 'hand-edited chords are preserved by default')
  local after_keep = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(table.concat(after_keep, '\n'):find('const chordsNotes = "<Dm G Bb A7>"',
    1, true) ~= nil, 'hand-edited chords remain untouched')

  vim.cmd('let &undolevels = &undolevels')
  local updated, upd_err = scaffold.retune(bufnr, {
    root = 'f', mode = 'major', update_chords = true,
  })
  test.eq(upd_err, nil, 'explicit chord update succeeds')
  test.eq(updated.chords_kept, false, 'chords were updated explicitly')
  local after_update = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(table.concat(after_update, '\n'):find('const chordsNotes = "<F Dm A# C>"',
    1, true) ~= nil, 'chords match the new key after explicit update')

  -- Wizard retune mode adds one prompt for hand-edited chords.
  for index, line in ipairs(after_update) do
    if line:match('^const chordsNotes = ') then
      after_update[index] = 'const chordsNotes = "<Dm G Bb A7>"'
    end
  end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, after_update)
  vim.cmd('let &undolevels = &undolevels')
  local answers = { 'c', 'major', '120', '4', 'Keep', 'Retune' }
  local prompts = {}
  local ui = {
    preview = function(_) return function() end end,
    select = function(_, opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
    input = function(opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
  }
  local result, wiz_err
  scaffold.configure(bufnr, ui, function(r, e) result, wiz_err = r, e end, 'retune')
  test.eq(wiz_err, nil, 'retune wizard with chord prompt succeeds')
  test.eq(#prompts, 6, 'hand-edited chords add one decision prompt')
  test.eq(result.chords_kept, true, 'Keep decision preserves hand-edited chords')
end)

--- E3: style-specific rhythms, harmonies and style-aware retune.
test.run('style bundles carry researched rhythms, tags and harmonies', function()
  local styles = scaffold.options().styles
  test.eq(#styles, 8, 'custom plus seven bundled styles')
  for _, style in ipairs({ 'minimal', 'house', 'techno', 'breakbeat',
    'ambient', 'jazz', 'cinematic' }) do
    local lines, err = scaffold.generate({ style = style, root = 'd',
      mode = 'minor' })
    test.eq(err, nil, style .. ' style generates')
    test.eq(scaffold.validate(lines), true, style .. ' style validates')
    local joined = table.concat(lines, '\n')
    test.ok(joined:find(', ' .. style, 1, true) ~= nil,
      style .. ' is recorded in the @strdl tags line')
  end
  local house = table.concat(scaffold.generate({ style = 'house',
    root = 'd', mode = 'minor' }), '\n')
  test.ok(house:find('const drumsNotes = "bd*4, [- cp]*2, [- hh]*4"',
    1, true) ~= nil, 'house uses the four-on-the-floor guide pattern')
  test.ok(house:find('const chordsNotes = "<Dm7 A#7 F7 C7>"',
    1, true) ~= nil, 'house minor progression uses seventh chords')
  local techno = table.concat(scaffold.generate({ style = 'techno',
    root = 'd', mode = 'minor' }), '\n')
  test.ok(techno:find('const bassNotes = "0(3,8)"', 1, true) ~= nil,
    'techno bass uses an euclidean pulse')
  local breakbeat = table.concat(scaffold.generate({ style = 'breakbeat',
    root = 'd', mode = 'minor' }), '\n')
  test.ok(breakbeat:find(
    'const drumsNotes = "bd ~ [~ bd] ~ [~ ~ bd], ~ sn ~ [~ sn] ~, hh*16"',
    1, true) ~= nil, 'breakbeat uses the syncopated offline-safe drum break')
  local jazz = table.concat(scaffold.generate({ style = 'jazz',
    root = 'c', mode = 'major' }), '\n')
  test.ok(jazz:find('const chordsNotes = "<Dm7 G7 C^7 Am7>"',
    1, true) ~= nil, 'jazz uses a ii-V-I-vi turnaround with ^7 major seventh')
  test.ok(jazz:find('const drumsNotes = "hh*8, [~ hh]*2, cp*2"',
    1, true) ~= nil, 'jazz uses an offline-safe swung hat ride pattern')
  test.ok(jazz:find('const drums = s(drumsNotes).swing(4)',
    1, true) ~= nil, 'jazz applies triplet swing to the drum ride only')
  local _, swing_count = jazz:gsub('%.swing%(4%)', '')
  test.eq(swing_count, 1,
    'only the drum binding carries .swing(4) to keep chord density bounded')
  test.ok(jazz:find('const bassNotes = "<[1 3 5 7] [4 6 1 3] '
    .. '[0 2 4 6] [5 0 2 4]>"', 1, true) ~= nil,
    'jazz bass walks through the ii-V-I-vi chord tones')
  test.ok(jazz:find('const bass = n(bassNotes).scale(SCALE)'
    .. '.transpose(-12).sound("triangle").gain(0.8)',
    1, true) ~= nil, 'jazz bass uses a warm built-in synth voice')
  test.ok(jazz:find('const introVoice = "triangle"', 1, true) ~= nil
    and jazz:find('const chorusVoice = "sine"', 1, true) ~= nil,
    'jazz lead voices use audible built-in synths')
  test.ok(jazz:find('const chordsVoice = "sine"', 1, true) ~= nil
    and jazz:find('const chords = chord(chordsNotes).voicing()'
      .. '.sound(chordsVoice).gain(0.2)', 1, true) ~= nil,
    'jazz comps chords in time with the walking bass')
  local breakbeat = table.concat(scaffold.generate({ style = 'breakbeat',
    root = 'd', mode = 'minor' }), '\n')
  test.ok(breakbeat:find('const BPM = 172', 1, true) ~= nil,
    'breakbeat runs at jungle tempo')
  test.ok(breakbeat:find(
    'const drumsNotes = "bd ~ [~ bd] ~ [~ ~ bd], ~ sn ~ [~ sn] ~, hh*16"',
    1, true) ~= nil, 'breakbeat uses a syncopated offline-safe break')
  test.eq(scaffold.generate({ swing = 'yes' }) == nil, true,
    'non-boolean swing option is refused')
  test.eq(scaffold.generate({ layer_voices = { bass = 'evil' } }) == nil, true,
    'unknown layer voice is refused')
  local ambient = table.concat(scaffold.generate({ style = 'ambient',
    root = 'c', mode = 'major' }), '\n')
  test.ok(ambient:find('const chordsNotes = "<C^7 G^7 Am7 F^7>"',
    1, true) ~= nil, 'ambient uses a lush major-seventh progression')
end)

test.run('retune preserves the bundled style harmony formula', function()
  local bufnr = scratch(scaffold.generate({ style = 'house', root = 'c',
    mode = 'major' }))
  local result, err = scaffold.retune(bufnr, { root = 'd', mode = 'minor',
    bpm = 126 })
  test.eq(err, nil, 'style-aware retune succeeds')
  test.eq(result.chords_kept, false, 'key-derived style chords follow retune')
  local joined = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
  test.ok(joined:find('const chordsNotes = "<Dm7 A#7 F7 C7>"',
    1, true) ~= nil, 'house seventh-chord formula follows the new key')
  test.ok(joined:find('const BPM = 126', 1, true) ~= nil,
    'tempo is updated in the same edit')
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)),
    true, 'retuned style buffer validates')
end)

--- Retune survives hand-edited structures that no longer match the generator.
test.run('retune survives hand edits that break canonical declaration order', function()
  local bufnr = scratch(scaffold.generate({ style = 'house',
    root = 'c', mode = 'major' }))
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  table.insert(lines, 13, 'const fill = n("<4 6>").scale(SCALE).sound("square")')
  table.insert(lines, 14, '// hand-written note about this section')
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  test.eq(scaffold.validate(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)),
    false, 'hand-edited buffer no longer passes the strict generator grammar')

  local result, err = scaffold.retune(bufnr, { root = 'd', mode = 'minor',
    bpm = 130 })
  test.eq(err, nil, 'retune still succeeds on a hand-edited buffer')
  local updated = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(updated[4], 'const SCALE = "d:minor"', 'scale is updated')
  test.eq(updated[5], 'const BPM = 130', 'tempo is updated')
  test.ok(table.concat(updated, '\n'):find(
    'const fill = n("<4 6>").scale(SCALE).sound("square")', 1, true) ~= nil,
    'hand-written line survives retune')
  test.ok(table.concat(updated, '\n'):find(
    'const chordsNotes = "<Dm7 A#7 F7 C7>"', 1, true) ~= nil,
    'style-aware chords still follow the new key')
end)

--- Prompt-free live scaffold edits: tempo, layer mute and harmony cycle.
test.run('set_tempo, toggle_layer and cycle_harmony edit in place', function()
  local bufnr = scratch(scaffold.generate({ style = 'house', root = 'c',
    mode = 'major' }))
  local evals = count_evals(function()
    local result, err = scaffold.set_tempo(bufnr, 130)
    test.eq(err, nil, 'set_tempo succeeds')
    test.eq(result.updated_lines, 1, 'only BPM is rewritten')
    local r1, e1 = scaffold.toggle_layer(bufnr, 'drums')
    test.eq(e1, nil, 'layer mute succeeds')
    test.eq(r1.updated_lines, 1, 'one layer line is rewritten')
    local r2, e2 = scaffold.toggle_layer(bufnr, 'drums', 'off')
    test.eq(r2, nil, 'already muted layer makes no edit')
    test.eq(e2.code, 'no_layer', 'no-op is reported explicitly')
  end)
  test.eq(evals, 0, 'prompt-free edits never evaluate')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local joined = table.concat(lines, '\n')
  test.ok(joined:find('const BPM = 130', 1, true) ~= nil, 'tempo updated')
  test.ok(joined:find('const drums = s(drumsNotes).gain(0)', 1, true) ~= nil,
    'drums muted via trailing gain(0)')
  local unmuted, uerr = scaffold.toggle_layer(bufnr, 'drums', 'on')
  test.eq(uerr, nil, 'unmute succeeds')
  test.eq(unmuted.updated_lines, 1, 'one line restored')
  test.ok(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
    :find('const drums = s(drumsNotes)', 1, true) ~= nil,
    'drums restored without gain(0)')

  local cycled, cerr = scaffold.cycle_harmony(bufnr)
  test.eq(cerr, nil, 'harmony cycle succeeds')
  test.eq(cycled.style, 'cinematic', 'progressions advance in order')
  local after = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
  test.ok(after:find('const chordsNotes = "<C A# G# A#>"', 1, true) ~= nil,
    'chordsNotes follows the cycled style')
  test.ok(after:find(', cinematic', 1, true) ~= nil,
    'style tag is updated for future retunes')

  local bad_tempo, bt_err = scaffold.set_tempo(bufnr, 999)
  test.eq(bad_tempo, nil, 'invalid tempo is refused')
  test.eq(bt_err.code, 'invalid_options', 'invalid tempo is explicit')
  local bad_layer, bl_err = scaffold.toggle_layer(bufnr, 'guitar')
  test.eq(bad_layer, nil, 'unknown layer is refused')
  test.eq(bl_err.code, 'invalid_options', 'unknown layer is explicit')

  local strdl = require('strdl')
  local commands = vim.api.nvim_get_commands({})
  test.ok(commands.StrdlScaffoldTempo ~= nil, 'StrdlScaffoldTempo registered')
  test.ok(commands.StrdlScaffoldLayer ~= nil, 'StrdlScaffoldLayer registered')
  test.ok(commands.StrdlScaffoldHarmony ~= nil, 'StrdlScaffoldHarmony registered')
  require('strdl.keymaps').setup(bufnr, nil)
  local leader = vim.g.mapleader ~= nil and vim.g.mapleader ~= '' and vim.g.mapleader or '\\'
  local found = {}
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    found[mapping.lhs] = mapping
  end
  test.ok(found[leader .. 's1'] ~= nil, 'leader s1 toggles drums')
  test.ok(found[leader .. 's5'] ~= nil, 'leader s5 toggles chords')
end)

--- Per-section motif-style mixing via arcs and explicit section maps.
test.run('motif arcs mix styles across sections', function()
  local lines = assert(scaffold.generate({ motif_arc = 'progressive' }))
  test.eq(scaffold.validate(lines), true, 'progressive arc validates')
  local joined = table.concat(lines, '\n')
  test.ok(joined:find('const introNotes = "<0 2 4 6>"', 1, true) ~= nil,
    'intro stays simple')
  test.ok(joined:find('const verseNotes = "<0 2 ~ 4 [2 4]>*2"',
    1, true) ~= nil, 'verse becomes syncopated')
  test.ok(joined:find('const chorusNotes = "<0 [2,4] 6 7>"',
    1, true) ~= nil, 'chorus becomes polyrhythmic')
  local climax = table.concat(assert(scaffold.generate({ motif_arc = 'climax' })), '\n')
  test.ok(climax:find('const verseNotes = "<0 2 4 2>*2"',
    1, true) ~= nil, 'climax keeps the verse simple')

  local custom = assert(scaffold.generate({ motifs = {
    intro = 'simple', verse = 'polyrhythmic',
    chorus = 'syncopated', outro = 'simple',
  } }))
  test.eq(scaffold.validate(custom), true, 'explicit section motif map validates')
  test.ok(table.concat(custom, '\n'):find('const verseNotes = "<0 2 4>*<1 2>"',
    1, true) ~= nil, 'explicit section motif is applied')
  test.eq(scaffold.generate({ motif_arc = 'chaos' }) == nil, true,
    'unknown motif arc is refused')
  test.eq(scaffold.generate({ motifs = { intro = 'chaos' } }) == nil, true,
    'unknown section motif style is refused')
end)

--- Opt-in live-coding hint comments.
test.run('hints insert a verified transformation line and validate', function()
  local lines = assert(scaffold.generate({ hints = true }))
  local joined = table.concat(lines, '\n')
  test.ok(joined:find('// try: .slow(2)  @0.5  ?0.6  !3  (3,8)  *<1 2>',
    1, true) ~= nil, 'verified hint line is emitted')
  test.eq(scaffold.validate(lines), true, 'hinted template validates')
  test.ok(table.concat(scaffold.lines(), '\n'):find('// try:', 1, true) == nil,
    'hints stay off by default')
  local bad = scaffold.generate({ hints = 'yes' })
  test.eq(bad, nil, 'non-boolean hints are refused')
end)

--- Arrange-timeline lookup for statusline and script use.
test.run('arrange_sections and section_at resolve the active section', function()
  local template = scaffold.lines()
  local bufnr = scratch(template)
  local entries = scaffold.arrange_sections(bufnr)
  test.eq(#entries, 4, 'four arrange sections are parsed')
  test.eq(entries[1].name, 'intro', 'first section is intro')
  test.eq(template[entries[1].row + 1]:find('[4, introMix]', 1, true) ~= nil, true,
    'arrange entries carry the zero-based line row')
  test.eq(entries[2].start, 4, 'verse starts at cycle four')
  test.eq(entries[4].start + entries[4].cycles, 24, 'timeline spans 24 cycles')
  test.eq(scaffold.section_at(bufnr, 0).section, 'intro', 'cycle 0 is intro')
  test.eq(scaffold.section_at(bufnr, 4).section, 'verse', 'cycle 4 is verse')
  test.eq(scaffold.section_at(bufnr, 12).section, 'chorus', 'cycle 12 is chorus')
  test.eq(scaffold.section_at(bufnr, 20).section, 'outro', 'cycle 20 is outro')
  test.eq(scaffold.section_at(bufnr, 20).position, 0, 'position is local to section')
  test.eq(scaffold.section_at(bufnr, 24), nil, 'cycle past the timeline is nil')
  test.eq(scaffold.section_at(bufnr, -1), nil, 'negative cycle is nil')
  local commands = vim.api.nvim_get_commands({})
  test.ok(commands.StrdlScaffoldSection ~= nil, 'StrdlScaffoldSection registered')
  test.eq(tostring(commands.StrdlScaffoldSection.nargs), '?',
    'section command takes an optional cycle')
end)

--- Live section lookup from a transport clock snapshot.
test.run('live_section derives the active arrange section from cps and time', function()
  local bufnr = scratch(scaffold.lines())
  local live = scaffold.live_section(bufnr, { cps = 0.5, time = 10 })
  test.eq(live.cycle, 5, 'time * cps gives the global cycle')
  test.eq(live.section, 'verse', 'cycle 5 is in verse')
  local later = scaffold.live_section(bufnr, { cps = 0.5, time = 26 })
  test.eq(later.section, 'chorus', 'cycle 13 is in chorus')
  test.eq(scaffold.live_section(bufnr, { cps = 0, time = 10 }), nil,
    'unavailable cps returns nil, never a guessed section')
  test.eq(scaffold.live_section(bufnr, {}), nil,
    'empty snapshot returns nil')
  test.eq(require('strdl.api').scaffold_section(''), nil,
    'API live mode with no clock returns nil explicitly')
end)

--- Wizard offers Instrument preset and Motif style early in the custom flow.
test.run('configure keeps early instrument preset and Motif style prompts', function()
  local bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local answers = { 'custom', '1', 'custom', 'd', 'minor', 'syncopated', 'sketch',
    'flat', '120', '4', '4', '', '', '', '', '4 8 8 4', 'sine', 'sine',
    'sine', 'sine', 'off', 'off', 'Insert' }
  local prompts = {}
  local ui = {
    preview = function(_) return function() end end,
    select = function(_, opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
    input = function(opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
  }
  local result, err
  scaffold.configure(bufnr, ui, function(r, e) result, err = r, e end)
  test.eq(err, nil, 'wizard completes')
  test.eq(prompts[3], 'Instrument preset (1/1)',
    'instrument preset prompt follows starting style and count')
  test.eq(prompts[6], 'Motif style', 'motif style appears right after root and mode')
  test.ok(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
    :find('const introNotes = "<0 ~ 2 [4 6] ~>"', 1, true) ~= nil,
    'syncopated choice is applied')
  test.eq(result.changed, true, 'scaffold was inserted')
end)

--- Default wizard goes straight to the fuzzy float without message commands.
test.run('default wizard opens the float picker without echoing messages', function()
  local bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local original_cmd = vim.cmd
  local message_cmds = {}
  rawset(vim, 'cmd', function(arg)
    local text = type(arg) == 'string' and arg or tostring(arg)
    if text:find('messages clear', 1, true) or text:find('echo', 1, true) then
      message_cmds[#message_cmds + 1] = text
    end
    return original_cmd(arg)
  end)
  local started = scaffold.configure(bufnr)
  vim.cmd = original_cmd
  test.eq(started, true, 'default wizard started')
  test.eq(#message_cmds, 0, 'no message-clearing or echo commands: '
    .. vim.inspect(message_cmds))
  local picker_buf = vim.fn.bufnr('strdl://scaffold/picker')
  test.ok(picker_buf > 0, 'fuzzy picker float opened')
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'n')) do
    if vim.trim(mapping.lhs) == '<Esc>' then
      mapping.callback()
      break
    end
  end
end)

--- Live preview lines follow the highlighted choice at every prompt.
test.run('preview_for_step renders provisional generated source', function()
  local style_preview = table.concat(scaffold.preview_for_step('style', 'house', {}), '\n')
  test.ok(style_preview:find('const BPM = 124', 1, true) ~= nil,
    'style preview shows the bundle tempo')
  test.ok(style_preview:find('const chordsNotes = "<C^7 Am7 F^7 G7>"',
    1, true) ~= nil, 'style preview shows the bundle harmony')
  local motif_preview = table.concat(scaffold.preview_for_step('motifs', 'syncopated', {}), '\n')
  test.ok(motif_preview:find('const introNotes = "<0 ~ 2 [4 6] ~>"',
    1, true) ~= nil, 'motif preview shows the chosen mini-notation')
  local preset_preview = table.concat(
    scaffold.preview_for_step('instrument_pick_1', 'brass', { density = 'band' }),
    '\n')
  test.ok(preset_preview:find('const introVoice = "gm_tenor_sax"', 1, true) ~= nil,
    'instrument preset preview shows the preset lead voice')
  test.ok(preset_preview:find('.sound("gm_acoustic_bass")', 1, true) ~= nil,
    'instrument preset preview shows the preset bass voice')
  local bpm_preview = table.concat(scaffold.preview_for_step('bpm', '132', {}), '\n')
  test.ok(bpm_preview:find('const BPM = 132', 1, true) ~= nil,
    'numeric input preview shows the typed tempo')
  local confirm_preview = scaffold.preview_for_step('confirm', nil, {
    style = 'custom', root = 'd', mode = 'minor', motifs = 'simple',
    density = 'sketch', arc = 'flat', bpm = '112', beats_per_cycle = '4',
    cycles = '4 8 8 4', harmony = 'off', hints = 'off',
    instrument_intro = 'sine', instrument_verse = 'triangle',
    instrument_chorus = 'sawtooth', instrument_outro = 'sine',
  })
  test.ok(#confirm_preview > 8, 'confirm preview shows the generated scaffold')
  test.eq(#scaffold.preview_for_step('bpm', '999', {}), 1,
    'invalid numeric choice yields a short explicit preview')
end)

--- Instrument presets cover built-in synths and registered GM soundfonts.
test.run('configure instrument presets apply to bundled and custom flows', function()
  local presets = {
    { name = 'classic', intro = 'sine', verse = 'triangle',
      chorus = 'sawtooth', outro = 'sine', bass = 'sine',
      counter = 'triangle', chords = 'sine' },
    { name = 'warm', intro = 'triangle', verse = 'sine',
      chorus = 'triangle', outro = 'sine', bass = 'sine',
      counter = 'sine', chords = 'triangle' },
    { name = 'bright', intro = 'square', verse = 'sawtooth',
      chorus = 'square', outro = 'sawtooth', bass = 'triangle',
      counter = 'square', chords = 'triangle' },
    { name = 'brass', intro = 'gm_tenor_sax', verse = 'gm_trumpet',
      chorus = 'gm_tenor_sax', outro = 'gm_tenor_sax', bass = 'gm_acoustic_bass',
      counter = 'gm_trumpet', chords = 'gm_electric_piano_1' },
    { name = 'keys', intro = 'gm_electric_piano_1',
      verse = 'gm_electric_piano_1', chorus = 'gm_trumpet',
      outro = 'gm_electric_piano_1', bass = 'gm_acoustic_bass',
      counter = 'gm_tenor_sax', chords = 'gm_electric_piano_1' },
  }
  for _, preset in ipairs(presets) do
    local bufnr = scratch({ 'note("bd")', '' })
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    local answers = { 'house', '1', preset.name, 'd', 'minor', '124',
      '4', '', '', '', '', 'Insert' }
    local prompts = {}
    local ui = {
      preview = function(_) return function() end end,
      select = function(_, opts, callback)
        prompts[#prompts + 1] = opts.prompt
        callback(table.remove(answers, 1))
      end,
      input = function(opts, callback)
        prompts[#prompts + 1] = opts.prompt
        callback(table.remove(answers, 1))
      end,
    }
    local result, err
    scaffold.configure(bufnr, ui, function(r, e) result, err = r, e end)
    test.eq(err, nil, preset.name .. ' preset configures without error')
    test.eq(#prompts, 12, preset.name .. ' keeps the bundled twelve-prompt flow')
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    test.eq(scaffold.validate({ unpack(lines, 2, #lines - 1) }), true,
      preset.name .. ' generates a valid scaffold')
    local joined = table.concat(lines, '\n')
    test.ok(joined:find('const introVoice = "' .. preset.intro .. '"', 1, true)
      ~= nil, preset.name .. ' sets the intro lead voice')
    test.ok(joined:find('const chorusVoice = "' .. preset.chorus .. '"', 1, true)
      ~= nil, preset.name .. ' sets the chorus lead voice')
    test.ok(joined:find('.sound("' .. preset.bass .. '")', 1, true) ~= nil,
      preset.name .. ' voices the bass layer')
    test.ok(joined:find('const counterVoice = "' .. preset.counter .. '"',
      1, true) ~= nil, preset.name .. ' voices the counter layer')
    test.ok(joined:find('const chordsVoice = "' .. preset.chords .. '"',
      1, true) ~= nil, preset.name .. ' voices the chords layer')
  end

  -- A named preset replaces the four per-section prompts; `custom` keeps them.
  local bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local preset_answers = { 'custom', '1', 'keys', 'd', 'minor', 'simple', 'band',
    'flat', '120', '4', '4', '', '', '', '', '4 8 8 4', 'off', 'off', 'Insert' }
  local prompt_names = {}
  local ui = {
    preview = function(_) return function() end end,
    select = function(_, opts, callback)
      prompt_names[#prompt_names + 1] = opts.prompt
      callback(table.remove(preset_answers, 1))
    end,
    input = function(opts, callback)
      prompt_names[#prompt_names + 1] = opts.prompt
      callback(table.remove(preset_answers, 1))
    end,
  }
  local result, err
  scaffold.configure(bufnr, ui, function(r, e) result, err = r, e end)
  test.eq(err, nil, 'custom mode with a named preset completes')
  test.eq(#prompt_names, 19, 'named preset skips the four per-section prompts')
  test.ok(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
    :find('const introVoice = "gm_electric_piano_1"', 1, true) ~= nil,
    'named preset supplies the custom-mode lead voices')

  local custom_answers = { 'custom', '1', 'custom', 'd', 'minor', 'simple', 'sketch',
    'flat', '120', '4', '4', '', '', '', '', '4 8 8 4', 'square', 'sine',
    'sawtooth', 'triangle', 'off', 'off', 'Insert' }
  local custom_prompts = {}
  local custom_ui = {
    preview = function(_) return function() end end,
    select = function(_, opts, callback)
      custom_prompts[#custom_prompts + 1] = opts.prompt
      callback(table.remove(custom_answers, 1))
    end,
    input = function(opts, callback)
      custom_prompts[#custom_prompts + 1] = opts.prompt
      callback(table.remove(custom_answers, 1))
    end,
  }
  local custom_bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local custom_result, custom_err
  scaffold.configure(custom_bufnr, custom_ui,
    function(r, e) custom_result, custom_err = r, e end)
  test.eq(custom_err, nil, 'custom instrument preset completes')
  test.eq(#custom_prompts, 23, 'custom preset asks all four lead voices')
  test.ok(table.concat(vim.api.nvim_buf_get_lines(custom_bufnr, 0, -1, false), '\n')
    :find('const introVoice = "square"', 1, true) ~= nil,
    'manual per-section lead voice is applied')
end)

--- Multiple preset picks assign to successive sections and allow early Done.
test.run('configure collects a preset count and repeatable picks', function()
  local bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local answers = { 'house', '3', 'brass', 'classic', 'warm',
    'd', 'minor', '124', '4', '', '', '', '', 'Insert' }
  local prompts = {}
  local ui = {
    preview = function(_) return function() end end,
    select = function(choices, opts, callback)
      prompts[#prompts + 1] = opts.prompt
      if opts.prompt:find('^Instrument preset', 1, true) then
        local has_done = vim.tbl_contains(choices, 'Done')
        test.eq(has_done, #prompts >= 4, 'Done only offered after one preset pick')
      end
      callback(table.remove(answers, 1))
    end,
    input = function(opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
  }
  local result, err
  scaffold.configure(bufnr, ui, function(r, e) result, err = r, e end)
  test.eq(err, nil, 'three-preset flow completes')
  test.eq(#prompts, 14,
    'style, count, three picks, root, mode, BPM, sections and confirm')
  test.eq(prompts[3], 'Instrument preset (1/3)', 'first pick shows slot 1 of 3')
  test.eq(prompts[5], 'Instrument preset (3/3)', 'third pick shows slot 3 of 3')
  local joined = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
  test.ok(joined:find('const introVoice = "gm_tenor_sax"', 1, true) ~= nil,
    'preset 1 supplies the intro voice')
  test.ok(joined:find('const verseVoice = "triangle"', 1, true) ~= nil,
    'preset 2 supplies the verse voice')
  test.ok(joined:find('const chorusVoice = "triangle"', 1, true) ~= nil,
    'preset 3 supplies the chorus voice')
  test.ok(joined:find('const outroVoice = "gm_tenor_sax"', 1, true) ~= nil,
    'preset 1 cycles back to the outro voice')
  test.ok(joined:find('const chordsVoice = "triangle"', 1, true) ~= nil,
    'layer voices merge in preset order')
  test.eq(result.changed, true, 'three-preset scaffold was inserted')

  local preview = table.concat(scaffold.preview_for_step('instrument_pick_2',
    'warm', { instrument_count = '2', instrument_presets = { 'brass' } }), '\n')
  test.ok(preview:find('const introVoice = "gm_tenor_sax"', 1, true) ~= nil,
    'preview keeps the first chosen preset')
  test.ok(preview:find('const verseVoice = "sine"', 1, true) ~= nil,
    'preview applies the highlighted second preset')

  local done_bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local done_answers = { 'house', '5', 'brass', 'warm', 'Done',
    'd', 'minor', '124', '4', '', '', '', '', 'Insert' }
  local done_prompts = {}
  local done_ui = {
    preview = function(_) return function() end end,
    select = function(_, opts, callback)
      done_prompts[#done_prompts + 1] = opts.prompt
      callback(table.remove(done_answers, 1))
    end,
    input = function(opts, callback)
      done_prompts[#done_prompts + 1] = opts.prompt
      callback(table.remove(done_answers, 1))
    end,
  }
  local done_result, done_err
  scaffold.configure(done_bufnr, done_ui,
    function(r, e) done_result, done_err = r, e end)
  test.eq(done_err, nil, 'early Done flow completes')
  test.eq(#done_prompts, 14, 'Done skips the two unused preset slots')
  test.eq(done_result.changed, true, 'early Done scaffold was inserted')
end)

--- Bundled styles accept section count and names via positional mapping.
test.run('configure bundled style collects section count and names', function()
  local bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local answers = { 'house', '2', 'brass', 'warm', 'd', 'minor', '124',
    '3', 'rise', '', 'drop', 'Insert' }
  local prompts = {}
  local ui = {
    preview = function(_) return function() end end,
    select = function(_, opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
    input = function(opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
  }
  local result, err
  scaffold.configure(bufnr, ui, function(r, e) result, err = r, e end)
  test.eq(err, nil, 'bundled style with named sections completes')
  test.eq(#prompts, 12, 'two picks and three named sections are prompted')
  test.eq(prompts[8], 'How many sections?', 'bundled style asks for section count')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local joined = table.concat(lines, '\n')
  test.ok(joined:find('const riseNotes = "<0 ~ 2 [4 6] ~>"', 1, true) ~= nil,
    'first named section takes the house intro motif slot')
  test.ok(joined:find('const verseNotes = "<0 2 ~ 4 [2 4]>*2"', 1, true) ~= nil,
    'blank name keeps the verse preset name and positional motif')
  test.ok(joined:find('const dropNotes = "<4@2 6 ~ 7 [9 7]>"', 1, true) ~= nil,
    'third named section takes the house chorus motif slot')
  test.ok(joined:find('const riseVoice = "gm_tenor_sax"', 1, true) ~= nil,
    'first preset supplies the first section lead voice')
  test.ok(joined:find('const verseVoice = "sine"', 1, true) ~= nil,
    'second preset supplies the second section lead voice')
  test.ok(joined:find('const drumsNotes = "bd*4, [- cp]*2, [- hh]*4"', 1, true) ~= nil,
    'house drum groove is preserved')
  test.eq(scaffold.validate({ unpack(lines, 2, #lines - 1) }), true,
    'bundled named-section scaffold validates')
  test.eq(result.changed, true, 'bundled named-section scaffold was inserted')
end)

--- Named sections map built-in motif/voice/arc slots by position.
test.run('generate supports custom section counts and names positionally', function()
  local lines, err = scaffold.generate({
    sections = { 'rise', 'peak', 'fall', 'reprise', 'rise1' },
    mixer = 'off',
  })
  test.eq(err, nil, 'five named sections generate without error')
  test.ok(lines ~= nil, 'five-section scaffold is generated')
  local joined = table.concat(lines or {}, '\n')
  test.ok(joined:find('const riseNotes = "<0 2 4 6>"', 1, true) ~= nil,
    'section 1 takes the intro motif slot')
  test.ok(joined:find('const peakVoice = "triangle"', 1, true) ~= nil,
    'section 2 takes the verse voice slot')
  test.ok(joined:find('const fall = n(fallNotes).scale(SCALE).sound(fallVoice).gain(0.6)',
    1, true) ~= nil, 'section 3 takes the chorus gain slot')
  test.ok(joined:find('const reprise = n(repriseNotes).scale(SCALE)'
    .. '.sound(repriseVoice).gain(0.7)', 1, true) ~= nil,
    'section 4 takes the outro gain slot')
  test.ok(joined:find('const rise1Notes = "<0 2 4 6>"', 1, true) ~= nil,
    'section 5 cycles back to the intro motif slot')
  test.ok(joined:find('  [4, rise],\n', 1, true) ~= nil
    and joined:find('  [4, rise1]\n', 1, true) ~= nil,
    'arrange timeline uses the custom section names')
  test.eq(scaffold.validate(lines or {}), true, 'five-section scaffold validates')
  test.eq(scaffold.generate({ sections = { 'intro', 'intro' } }) == nil, true,
    'duplicate section names are refused')
  test.eq(scaffold.generate({ sections = { 'bass' } }) == nil, true,
    'reserved layer names are refused')
  test.eq(scaffold.generate({ sections = {} }) == nil, true,
    'empty section list is refused')
end)

--- Wizard asks for a section count and names, keeping defaults on empty input.
test.run('configure collects section count and names with empty defaults', function()
  local bufnr = scratch({ 'note("bd")', '' })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local answers = { 'custom', '1', 'warm', 'd', 'minor', 'simple', 'sketch',
    'flat', '120', '4', '3', 'rise', '', 'coda', '2 4 6',
    'off', 'off', 'Insert' }
  local prompts = {}
  local ui = {
    preview = function(_) return function() end end,
    select = function(_, opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
    input = function(opts, callback)
      prompts[#prompts + 1] = opts.prompt
      callback(table.remove(answers, 1))
    end,
  }
  local result, err
  scaffold.configure(bufnr, ui, function(r, e) result, err = r, e end)
  test.eq(err, nil, 'three-section wizard completes')
  test.eq(prompts[11], 'How many sections?', 'section count is prompted')
  test.ok(prompts[12]:find('Name for section 1', 1, true) ~= nil
    and prompts[13]:find('blank keeps verse', 1, true) ~= nil
    and prompts[14]:find('Name for section 3', 1, true) ~= nil,
    'one name prompt appears per chosen section')
  test.eq(prompts[15], 'Section cycles (rise verse coda)',
    'cycle prompt lists the chosen section names')
  local joined = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
  test.ok(joined:find('const riseNotes = "<0 2 4 6>"', 1, true) ~= nil,
    'first custom section uses its name and positional motif')
  test.ok(joined:find('const verseNotes = "<0 2 4 2>*2"', 1, true) ~= nil,
    'empty name keeps the preset name and positional motif')
  test.ok(joined:find('const codaNotes = "<4 6 7 9>"', 1, true) ~= nil,
    'third custom section takes the chorus motif slot')
  test.ok(joined:find('const introNotes') == nil,
    'unused default section names are not emitted')
  local inserted = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(scaffold.validate({ unpack(inserted, 2, #inserted - 1) }), true,
    'three-section wizard output validates')
  test.eq(result.changed, true, 'three-section scaffold was inserted')
end)

--- Invalid bus tunes report the vetted range instead of a generic syntax error.
test.run('mixer block validation reports out-of-bounds bus parameters', function()
  local lines = (scaffold.generate({ mixer = 'off' }))
  local ok, err = scaffold.validate(lines)
  test.eq(ok, true, 'baseline scaffold without mixer validates')
  test.eq(err, nil, 'baseline has no error')
  local tuned = {}
  for _, line in ipairs(lines) do tuned[#tuned + 1] = line end
  local mixer = require('strdl.mixer')
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, tuned)
  local result, mixer_err = mixer.apply(bufnr, 'warm', { variant = 'static' })
  test.eq(mixer_err, nil, 'warm static applies')
  test.eq(result.applied, true, 'mixer block was inserted')
  local broken = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  for index, line in ipairs(broken) do
    if line:find('^s%("bus"%)%.n%(1%)%.lpf%(') then
      broken[index] = 's("bus").n(1).lpf(9999).gain(0.85)'
    end
  end
  local valid, validation_err = scaffold.validate(broken)
  test.eq(valid, false, 'out-of-bounds bus chain is refused')
  test.ok(type(validation_err) == 'table' and validation_err.message ~= nil,
    'validation returns a structured error')
  test.ok(validation_err.message:find('outside 200..4000', 1, true) ~= nil,
    'error names the vetted parameter range')
end)

--- Wave 1 genre presets and generated GM voice catalogue (R-154).
test.run('genre preset catalogue is bounded and tagged mechanically', function()
  local presets = scaffold.instrument_presets()
  test.eq(#presets, 23, 'five bundled anchors plus eighteen genre presets')
  local offline = { classic = true, warm = true, bright = true }
  local seen = {}
  for _, preset in ipairs(presets) do
    test.eq(seen[preset.id], nil, 'preset ids are unique')
    seen[preset.id] = true
    test.eq(type(preset.title), 'string', 'preset has a title')
    test.eq(type(preset.tags), 'table', 'preset has genre tags')
    if offline[preset.id] then
      test.eq(preset.network_required, false,
        'built-in synth preset ' .. preset.id .. ' is offline')
    else
      test.eq(preset.network_required, true,
        'GM voice preset ' .. preset.id .. ' is network_required')
    end
    for _, voice in pairs(preset.instruments) do
      test.eq(type(voice), 'string', 'lead voice is a string')
    end
    for _, voice in pairs(preset.layer_voices) do
      test.eq(type(voice), 'string', 'layer voice is a string')
    end
  end
  test.eq(scaffold.preset_network_required('unknown_preset'), nil,
    'unknown preset has no network requirement')
  test.eq(scaffold.options().instrument_presets[#scaffold.options()
    .instrument_presets], 'custom', 'custom remains the final choice')
end)

test.run('every genre preset generates valid scaffold source', function()
  for _, preset in ipairs(scaffold.instrument_presets()) do
    local lines, gen_err = scaffold.generate({
      instruments = preset.instruments,
      layer_voices = preset.layer_voices,
      layers = {
        drums = true, bass = true, synth = true, counter = true,
        chords = true,
      },
    })
    test.eq(gen_err, nil, 'preset ' .. preset.id .. ' generates')
    local valid, err = scaffold.validate(lines)
    test.eq(valid, true, 'preset ' .. preset.id .. ' validates')
    test.eq(err, nil, 'preset ' .. preset.id .. ' has no validation error')
  end
end)

test.finish()
