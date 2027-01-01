--- Deterministic specs for editor-side live slider controls (ADR-0070).
---@module 'tests.unit.slider_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local slider = require('strdl.slider')
local highlights = require('strdl.highlights')

slider.setup({ enabled = true })

local NS = vim.api.nvim_create_namespace('strdl_slider')

test.run('slider detection renders extmarks and adjusts values without buffer edits', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local lines = {
    '// slider(0.9, 0, 1)',
    'note("c4 e4").gain(slider(0.5, 0, 1, 0.1))',
  }
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  local found = slider.refresh(bufnr)
  test.eq(#found, 1, 'only the code slider is detected')
  test.eq(found[1].id, 'slider_buf_47', 'buffer-derived id matches hidden-page offsets')
  test.eq(found[1].value, 0.5, 'initial value parsed')
  test.eq(found[1].min, 0, 'min parsed')
  test.eq(found[1].max, 1, 'max parsed')
  test.eq(found[1].step, 0.1, 'step parsed')

  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.eq(#marks, 1, 'one virtual-text extmark rendered')
  test.eq(marks[1][2], 1, 'extmark is on the code line')
  test.ok(marks[1][4].virt_text[1][1]:find('0%.5', 1, false) ~= nil,
    'bar label shows the current value')

  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  test.eq(slider.adjust(bufnr, 1, 1), true, 'adjust succeeds on the slider line')
  test.ok(math.abs(found[1].value - 0.6) < 1e-9, 'value advances by one step')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[2], lines[2],
    'buffer text is never mutated')
  local updated = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.ok(updated[1][4].virt_text[1][1]:find('0%.6', 1, false) ~= nil,
    'bar label updates after adjustment')

  slider.set_enabled(false)
  test.eq(slider.is_enabled(), false, 'slider controls can be disabled')
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, {}), 0,
    'extmarks are removed when disabled')
  slider.set_enabled(true)
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('slider values clamp to [min, max] and unicode prefixes keep ids aligned', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local prefix = '♪ '
  local line = prefix .. 'note("c4").gain(slider(5, 0, 2, 0.5))'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  local found = slider.refresh(bufnr)
  test.eq(#found, 1, 'slider after unicode prefix detected')
  test.eq(found[1].value, 2, 'initial value clamped to [min, max]')
  test.eq(found[1].id, 'slider_buf_25', 'UTF-16 offset matches the hidden page')
  test.eq(found[1].step, 0.5, 'explicit step parsed')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('text changes refresh slider extmarks on strudel buffers', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(bufnr, 'slider-text-changed.strudel')
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    'note("c4").gain(slider(0.25, 0, 1, 0.1))',
  })
  vim.api.nvim_exec_autocmds('TextChanged', { buffer = bufnr })
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, {})
  test.eq(#marks, 1, 'TextChanged renders the slider extmark')

  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("c4")' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, {}), 0,
    'TextChangedI removes stale slider extmarks')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('multi-slider lines choose the nearest column and reject invalid values', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local line = 'note("c4").gain(slider(0.2, 0, 1, 0.1)).lpf(slider(0.8, 0, 1, 0.1))'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  local found = slider.refresh(bufnr)
  test.eq(#found, 2, 'two sliders on one row are tracked')
  test.eq(found[1].effect, 'gain', 'first shared-line slider resolves its effect')
  test.eq(found[2].effect, 'lpf', 'second shared-line slider resolves its effect')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.eq(#marks, 1, 'long shared-line sliders share one virtual row')
  test.ok(marks[1][4].virt_lines ~= nil and #marks[1][4].virt_lines == 1,
    'one aligned virtual row below the definition')
  local labels, offsets = {}, {}
  local offset = 0
  for _, chunk in ipairs(marks[1][4].virt_lines[1]) do
    if chunk[2] == 'StrdlSlider' then
      labels[#labels + 1] = chunk[1]
      offsets[#offsets + 1] = offset
    end
    offset = offset + vim.fn.strdisplaywidth(chunk[1])
  end
  test.eq(offsets[1], vim.fn.strdisplaywidth(line:sub(1, found[1].parent_col)),
    'first bar starts at its parent method name')
  test.eq(offsets[2], vim.fn.strdisplaywidth(line:sub(1, found[2].parent_col)),
    'second bar starts at its parent method name')
  test.ok(labels[1]:find('^%[', 1, false) ~= nil,
    'first aligned bar omits the effect prefix')
  test.ok(labels[2]:find('^%[', 1, false) ~= nil,
    'second aligned bar omits the effect prefix')
  for index, descriptor in ipairs(found) do
    local hit = slider.hit_test_bar(bufnr, 0, offsets[index] + 2, -1)
    test.ok(hit ~= nil and hit.slider.id == descriptor.id,
      'mouse hit test aligns ' .. descriptor.effect .. ' on its virtual row')
    test.eq(slider.hit_test_bar(bufnr, 0, offsets[index] + 2, 0), nil,
      descriptor.effect .. ' ignores the real definition row')
  end
  local first_col, second_col = found[1].col, found[2].col
  test.ok(first_col < second_col, 'descriptors keep source column order')

  test.eq(slider.hit_test(bufnr, 0, first_col).id, found[1].id,
    'hit_test selects the left slider near its column')
  test.eq(slider.hit_test(bufnr, 0, second_col).id, found[2].id,
    'hit_test selects the right slider near its column')
  test.eq(slider.hit_test(bufnr, 0, math.floor((first_col + second_col) / 2)).col,
    first_col, 'equidistant clicks resolve to the leftmost slider')

  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_win_set_cursor(0, { 1, second_col })
  test.eq(slider.adjust(bufnr, 1, 1), true, 'adjust succeeds on a shared line')
  test.ok(math.abs(found[2].value - 0.9) < 1e-9, 'nearest right slider advanced')
  test.ok(math.abs(found[1].value - 0.2) < 1e-9, 'left slider is untouched')
  test.eq(slider.set_value(bufnr, found[1].id, 0 / 0), false,
    'NaN values are rejected without weakening slider.set validation')
  test.eq(slider.set_value(bufnr, found[1].id, math.huge), false,
    'infinite values are rejected')
  test.ok(math.abs(found[1].value - 0.2) < 1e-9, 'invalid values leave state intact')
  test.eq(slider.set_value(bufnr, found[2].id, 0.4), true,
    'named slider accepts a live update')
  marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  local updated_label
  offset = 0
  local second_target = vim.fn.strdisplaywidth(line:sub(1, found[2].parent_col))
  for _, chunk in ipairs(marks[1][4].virt_lines[1]) do
    if chunk[2] == 'StrdlSlider' and offset == second_target then
      updated_label = chunk[1]
    end
    offset = offset + vim.fn.strdisplaywidth(chunk[1])
  end
  test.ok(updated_label ~= nil and updated_label:find('^%[', 1, false) ~= nil
    and updated_label:find('0%.4', 1, false) ~= nil,
    'live update preserves alignment and shows the new value')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('mouse drag operates on the visual bar without buffer edits', function()
  slider.setup({ enabled = true })
  local bufnr_mouse = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr_mouse, 0, -1, false, {
    'note("c4").gain(slider(0.5, 0, 1, 0.1))',
  })
  slider.refresh(bufnr_mouse)
  local mouse_maps = vim.api.nvim_buf_get_keymap(bufnr_mouse, 'n')
  local has_left_mouse = false
  for _, map in ipairs(mouse_maps) do
    if vim.api.nvim_replace_termcodes(map.lhs, true, false, true)
      == vim.api.nvim_replace_termcodes('<LeftMouse>', true, false, true) then
      has_left_mouse = true
    end
  end
  test.eq(has_left_mouse, true,
    'default setup installs mouse drag mappings on slider buffers')
  vim.api.nvim_buf_delete(bufnr_mouse, { force = true })
  local bufnr = vim.api.nvim_create_buf(false, true)
  local line = 'note("c4").gain(slider(0.5, 0, 1, 0.1))'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  local found = slider.refresh(bufnr)
  local bar_col = vim.fn.strdisplaywidth(line) + 1
  local first_col = vim.fn.screenpos(vim.api.nvim_get_current_win(), 1, 1).col
  local original_getmousepos = vim.fn.getmousepos
  local mouse = { line = 1, column = 1, screencol = 1, wincol = 1,
    winid = vim.api.nvim_get_current_win() }
  vim.fn.getmousepos = function() return mouse end
  local set_mouse_col = function(col)
    mouse.column = col + 1
    mouse.screencol = first_col + col
    mouse.wincol = first_col + col
  end
  local bufnr_before = vim.api.nvim_get_current_buf()
  vim.api.nvim_set_current_buf(bufnr)

  set_mouse_col(found[1].col)
  test.eq(slider.mouse_down(bufnr), false,
    'clicking inside the slider() call passes through to native mouse')
  set_mouse_col(bar_col + 10)
  test.eq(slider.mouse_down(bufnr), true, 'mouse_down captures the visual bar')
  test.ok(math.abs(found[1].value - 1) < 1e-9, 'drag right reaches the max')
  set_mouse_col(bar_col + 1)
  test.eq(slider.mouse_drag(bufnr), true, 'mouse_drag updates the active slider')
  test.ok(math.abs(found[1].value - 0.1) < 1e-9, 'drag left moves by quantized steps')
  test.eq(slider.mouse_release(bufnr), true, 'mouse_release ends the drag')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[1], line,
    'mouse dragging never mutates buffer text')
  vim.fn.getmousepos = original_getmousepos
  vim.api.nvim_set_current_buf(bufnr_before)
  vim.api.nvim_buf_delete(bufnr, { force = true })
  slider.setup({ enabled = true, mouse = false })
end)

test.run('saves keep slider arguments while extmark feedback tracks live values', function()
  slider.setup({ enabled = true })
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(bufnr, 'slider-save.strudel')
  vim.bo[bufnr].filetype = 'strudel'
  local line = 'note("c4 e4").gain(slider(0.5, 0, 1, 0.1))'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    '// slider(0.9, 0, 1)',
    line,
  })
  local found = slider.refresh(bufnr)
  local id = found[1].id
  vim.api.nvim_exec_autocmds('BufWritePre', { buffer = bufnr })
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[2], line,
    'a save with no live adjustment leaves the buffer unchanged')

  test.eq(slider.set_value(bufnr, id, 0.9), true, 'live value is set to 0.9')
  vim.api.nvim_exec_autocmds('BufWritePre', { buffer = bufnr })
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[2], line,
    'save never rewrites slider() arguments')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.eq(#marks, 1, 'one extmark bar remains')
  test.ok(marks[1][4].virt_text[1][1]:find('0%.9', 1, false) ~= nil,
    'visual feedback stays synced with the audible live value')
  local refreshed = slider.refresh(bufnr)
  test.eq(refreshed[1].id, id, 'slider id stays stable across save')
  local tracked = slider.hit_test(bufnr, 1, found[1].col)
  test.ok(tracked ~= nil and math.abs(tracked.value - 0.9) < 1e-9,
    'refresh preserves the live value rather than the source default')
  local after_marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.ok(after_marks[1][4].virt_text[1][1]:find('0%.9', 1, false) ~= nil,
    'the bar stays synced with the live value after refresh')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('editing a slider value adopts the new source value on TextChanged', function()
  slider.setup({ enabled = true })
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(bufnr, 'slider-edit.strudel')
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    'note("c4 e4").gain(slider(0.5, 0, 1, 0.1))',
  })
  local found = slider.refresh(bufnr)
  test.eq(slider.set_value(bufnr, found[1].id, 0.9), true, 'live value is 0.9')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.ok(marks[1][4].virt_text[1][1]:find('0%.9', 1, false) ~= nil,
    'bar shows the live value before the edit')

  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    'note("c4 e4").gain(slider(0.8, 0, 1, 0.1))',
  })
  vim.api.nvim_exec_autocmds('TextChanged', { buffer = bufnr })
  local tracked = slider.hit_test(bufnr, 0, found[1].col)
  test.ok(tracked ~= nil and math.abs(tracked.value - 0.8) < 1e-9,
    'TextChanged adopts the edited source value')
  marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.ok(marks[1][4].virt_text[1][1]:find('0%.8', 1, false) ~= nil,
    'bar reflects the edited value')
  vim.api.nvim_exec_autocmds('User', { pattern = 'StrdlEvalPost', data = { bufnr = bufnr } })
  marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.ok(marks[1][4].virt_text[1][1]:find('0%.8', 1, false) ~= nil,
    'save-eval refresh keeps the edited value')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

slider.shutdown()
--- Clicking a rendered dot cell reproduces the value that placed it there.
test.run('mouse drag aligns with the rendered dot on single and named bars', function()
  slider.setup({ enabled = true })
  local sources = {
    'note("c4").gain(slider(0.5, 0, 1, 0.1))',
    'note("c4").gain(slider(0.5, 0, 1, 0.1)).lpf(slider(500, 0, 1000, 100))',
  }
  local original_getmousepos = vim.fn.getmousepos
  for _, source in ipairs(sources) do
    local bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { source })
    local found = slider.refresh(bufnr)
    local first_col = vim.fn.screenpos(vim.api.nvim_get_current_win(), 1, 1).col
    local mouse = { line = 1, column = 1, screencol = 1, wincol = 1,
      winid = vim.api.nvim_get_current_win() }
    vim.fn.getmousepos = function() return mouse end
    local function set_mouse_col(col)
      mouse.column = col + 1
      mouse.screencol = first_col + col
      mouse.wincol = first_col + col
    end
    local bufnr_before = vim.api.nvim_get_current_buf()
    vim.api.nvim_set_current_buf(bufnr)
    for _, descriptor in ipairs(found) do
      local entry
      local below = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1,
        { details = true })[1][4].virt_lines ~= nil
      for col = 0, 160 do
        local candidate = slider.hit_test_bar(bufnr, descriptor.row, col,
          below and -1 or 0)
        if candidate and candidate.slider.id == descriptor.id then
          entry = candidate
          break
        end
      end
      test.ok(entry ~= nil, 'shared bar is hit-testable')
      mouse.line = entry.slider.row + 1
      for cell = 0, 10 do
        local target = descriptor.min
          + (descriptor.max - descriptor.min) * cell / 10
        slider.set_value(bufnr, descriptor.id, target)
        local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1,
          { details = true })
        local label
        for _, mark in ipairs(marks) do
          if mark[1] == entry.extmark then
            if mark[4].virt_text then
              label = mark[4].virt_text[1][1]
            else
              local offset = 0
              for _, chunk in ipairs(mark[4].virt_lines[entry.virt_row or 1]) do
                if chunk[2] == 'StrdlSlider' and offset == entry.label_col then
                  label = chunk[1]
                end
                offset = offset + vim.fn.strdisplaywidth(chunk[1])
              end
            end
          end
        end
        local dot_byte = label:find('●', 1, true)
        local dot_col = entry.label_col
          + vim.fn.strdisplaywidth(label:sub(1, dot_byte - 1))
        set_mouse_col(dot_col)
        test.eq(slider.mouse_down(bufnr, below and -1 or 0), true,
          'dot cell ' .. cell .. ' captures its slider')
        test.ok(math.abs(entry.slider.value - target) < 1e-9,
          'clicking the rendered dot reproduces its value at cell ' .. cell)
        slider.mouse_release(bufnr)
      end
    end
    vim.fn.getmousepos = original_getmousepos
    vim.api.nvim_set_current_buf(bufnr_before)
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end)

--- A sequence of sliders on one long line aligns every bar to its own source
--- column, and mouse dragging reaches each bar rather than only the first.
test.run('three-slider sequence keeps every bar aligned and draggable', function()
  slider.setup({ enabled = true })
  local line = 's("bus").n(1).delay(slider(0.5, 0.1, 1, 0.05))'
    .. '.delayfeedback(slider(0.4, 0, 0.8, 0.05))'
    .. '.room(slider(0.4, 0, 1, 0.05))'
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  local found = slider.refresh(bufnr)
  test.eq(#found, 3, 'three sliders are detected')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.eq(#marks, 1, 'sequence shares one virtual row')
  local chunks = marks[1][4].virt_lines[1]
  local offsets, labels = {}, {}
  local offset = 0
  for _, chunk in ipairs(chunks) do
    if chunk[2] == 'StrdlSlider' then
      offsets[#offsets + 1] = offset
      labels[#labels + 1] = chunk[1]
    end
    offset = offset + vim.fn.strdisplaywidth(chunk[1])
  end
  test.eq(#labels, 3, 'three bars share the aligned row')
  for index, descriptor in ipairs(found) do
    test.eq(offsets[index],
      vim.fn.strdisplaywidth(line:sub(1, descriptor.parent_col)),
      descriptor.effect .. ' bar aligns to its parent method name')
    test.ok(labels[index]:find('^%[', 1, false) ~= nil,
      descriptor.effect .. ' bar omits the effect prefix')
  end

  local first_col = vim.fn.screenpos(vim.api.nvim_get_current_win(), 1, 1).col
  local original_getmousepos = vim.fn.getmousepos
  local mouse = { line = 1, column = 1, screencol = 1, wincol = 1,
    winid = vim.api.nvim_get_current_win() }
  vim.fn.getmousepos = function() return mouse end
  local function set_mouse_col(col)
    mouse.column = col + 1
    mouse.screencol = first_col + col
    mouse.wincol = first_col + col
  end
  local bufnr_before = vim.api.nvim_get_current_buf()
  vim.api.nvim_set_current_buf(bufnr)
  for index, descriptor in ipairs(found) do
    local entry = slider.hit_test_bar(bufnr, 0, offsets[index] + 3, -1)
    test.ok(entry ~= nil and entry.slider.id == descriptor.id,
      descriptor.effect .. ' is hit-tested at its own column')
    set_mouse_col(entry.bar_col)
    test.eq(slider.mouse_down(bufnr, -1), true,
      descriptor.effect .. ' starts a mouse drag')
    test.ok(math.abs(entry.slider.value - descriptor.min) < 1e-9,
      descriptor.effect .. ' drag sets the clicked value')
    slider.mouse_release(bufnr)
  end
  vim.fn.getmousepos = original_getmousepos
  vim.api.nvim_set_current_buf(bufnr_before)
  vim.api.nvim_buf_delete(bufnr, { force = true })
  slider.setup({ enabled = true, mouse = false })
end)

--- Two consecutive long slider lines must not expand each other's mouse hit
--- rows: only the exact virtual row of a bar accepts pointer adjustments.
test.run('consecutive virtual rows accept mouse input only on their own row', function()
  slider.setup({ enabled = true })
  local first_line = 's("bus").n(1).delay(slider(0.5, 0.1, 1, 0.05))'
    .. '.room(slider(0.4, 0, 1, 0.05))'
  local second_line = 's("bus").n(2).lpf(slider(1200, 200, 4000, 50))'
    .. '.gain(slider(0.85, 0.2, 1, 0.05))'
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { first_line, second_line })
  local found = slider.refresh(bufnr)
  test.eq(#found, 4, 'two long lines expose four sliders')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.eq(#marks, 2, 'each line gets its own virtual row')

  --- Collect hit slider ids for one mouse row and virtual-line state.
  ---@param row number 0-based reported row.
  ---@param virtnum number v:virtnum for the click.
  ---@return table<string,boolean> Set of hit slider ids.
  local function hits(row, virtnum)
    local ids = {}
    for col = 0, 140 do
      local entry = slider.hit_test_bar(bufnr, row, col, virtnum)
      if entry then ids[entry.slider.id] = true end
    end
    return ids
  end
  local first_virtual = hits(0, -1)
  local second_virtual = hits(1, -1)
  test.eq(first_virtual[found[1].id], true, 'first line first bar on its virtual row')
  test.eq(first_virtual[found[2].id], true, 'first line second bar on its virtual row')
  test.eq(first_virtual[found[3].id], nil, 'first virtual row ignores second line')
  test.eq(first_virtual[found[4].id], nil, 'first virtual row ignores second line')
  test.eq(second_virtual[found[3].id], true, 'second line first bar on its virtual row')
  test.eq(second_virtual[found[4].id], true, 'second line second bar on its virtual row')
  test.eq(second_virtual[found[1].id], nil, 'second virtual row ignores first line')
  test.eq(next(hits(0, 0)), nil, 'real definition rows do not accept virtual bars')
  test.eq(next(hits(1, 0)), nil, 'real definition rows do not accept virtual bars')
  test.eq(next(hits(2, 0)), nil, 'following line does not accept previous virtual bars')
  test.eq(next(hits(2, -1)), nil, 'following line does not accept previous virtual bars')
  vim.api.nvim_buf_delete(bufnr, { force = true })
  slider.setup({ enabled = true, mouse = false })
end)

--- Collect slider bar highlight groups by zero-based row for one buffer.
---@param bufnr bufnr Target buffer.
---@return table<number,string[]> Highlight groups in render order.
---@private
local function slider_highlights(bufnr)
  local ns = vim.api.nvim_create_namespace('strdl_slider')
  local out = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1,
    { details = true })) do
    local groups = out[mark[2]] or {}
    local chunks = mark[4].virt_text or {}
    for _, chunk in ipairs(chunks) do
      if chunk[2]:find('StrdlSlider', 1, true) then
        groups[#groups + 1] = chunk[2]
      end
    end
    for _, virtual_line in ipairs(mark[4].virt_lines or {}) do
      for _, chunk in ipairs(virtual_line) do
        if chunk[2]:find('StrdlSlider', 1, true) then
          groups[#groups + 1] = chunk[2]
        end
      end
    end
    out[mark[2]] = groups
  end
  return out
end

--- Mixer bus and send sliders carry the colour of their effect type.
test.run('mixer bus sliders use dedicated effect colours', function()
  local mixer = require('strdl.mixer')
  local effects = require('strdl.effects')
  local scaffold = require('strdl.scaffold')
  slider.setup({ enabled = true, mouse = false })
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, scaffold.lines())
  local _, err = mixer.apply(bufnr, 'studio', { variant = 'sliders' })
  test.eq(err, nil, 'studio sliders applies')

  local found = slider.refresh(bufnr)
  test.ok(#found > 0, 'mixer exposes slider controls')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local buses = mixer.bus_effects(lines)
  test.eq(buses[1], 'studio', 'bus 1 resolves studio')
  local grouped = slider_highlights(bufnr)
  local bus_bars, send_bars, dry_bars = 0, 0, 0
  for row, line in ipairs(lines) do
    local groups = grouped[row - 1] or {}
    local bus_id, suffix = line:match('^s%("bus"%)%.n%((%d+)%)(.+)$')
    local send_bus = line:match('^%s*%w+%.bus%((%d+)%)%.busgain%(')
    local dry = line:match('^%s*%w+%.gain%(')
    if bus_id then
      local expected = effects.highlight(effects.effect_of(suffix))
      test.ok(#groups >= 1, 'bus chain row ' .. row .. ' renders bars')
      for _, group in ipairs(groups) do
        test.eq(group, expected, 'bus chain bars share the ' .. expected .. ' colour')
      end
      bus_bars = bus_bars + #groups
    elseif send_bus then
      local expected = effects.highlight(buses[tonumber(send_bus)])
      test.eq(#groups, 1, 'send stem row ' .. row .. ' renders one bar')
      test.eq(groups[1], expected, 'send bar matches its bus effect colour')
      send_bars = send_bars + 1
    elseif dry and #groups > 0 then
      test.eq(groups[1], 'StrdlSliderWarm', 'dry stem gain uses the warm colour')
      dry_bars = dry_bars + 1
    end
  end
  test.eq(bus_bars, 3, 'one studio bus chain renders three slider bars')
  test.eq(send_bars, 4, 'four send stems are coloured by their bus')
  test.ok(dry_bars > 0, 'dry stems are rendered with the warm colour')

  local added, add_err = mixer.add_bus(bufnr, 'warm')
  test.eq(add_err, nil, 'added warm bus applies')
  test.eq(added.bus_id, 2, 'warm occupies bus 2')
  slider.refresh(bufnr)
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  buses = mixer.bus_effects(lines)
  test.eq(buses[2], 'warm', 'bus 2 resolves warm')
  grouped = slider_highlights(bufnr)
  local warm_chain, warm_sends = 0, 0
  for row, line in ipairs(lines) do
    local groups = grouped[row - 1] or {}
    if line:match('^s%("bus"%)%.n%(2%)') then
      for _, group in ipairs(groups) do
        test.eq(group, 'StrdlSliderWarm', 'warm bus chain uses StrdlSliderWarm')
      end
      warm_chain = warm_chain + #groups
    end
    if line:match('^%s*%w+%.bus%(2%)%.busgain%(') then
      test.eq(groups[1], 'StrdlSliderWarm', 'warm send stem uses StrdlSliderWarm')
      warm_sends = warm_sends + 1
    end
  end
  test.eq(warm_chain, 2, 'warm bus chain renders two slider bars')
  test.eq(warm_sends, 4, 'four warm send stems are coloured')

  local added_tape, tape_err = mixer.add_bus(bufnr, 'tape')
  test.eq(tape_err, nil, 'added tape bus applies')
  test.eq(added_tape.bus_id, 3, 'tape occupies bus 3')
  slider.refresh(bufnr)
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  grouped = slider_highlights(bufnr)
  local tape_chain, tape_sends = 0, 0
  for row, line in ipairs(lines) do
    local groups = grouped[row - 1] or {}
    if line:match('^s%("bus"%)%.n%(3%)') then
      for _, group in ipairs(groups) do
        test.eq(group, 'StrdlSliderTape', 'tape bus chain uses StrdlSliderTape')
      end
      tape_chain = tape_chain + #groups
    end
    if line:match('^%s*%w+%.bus%(3%)%.busgain%(') then
      test.eq(groups[1], 'StrdlSliderTape', 'tape send stem uses StrdlSliderTape')
      tape_sends = tape_sends + 1
    end
  end
  test.eq(tape_chain, 3, 'tape bus chain renders three slider bars')
  test.eq(tape_sends, 4, 'four tape send stems are coloured')
  test.eq(highlights.GROUPS.StrdlSliderTape.link, effects.PURPLE_LINK,
    'tape sliders use the purple theme link')

  local warm_bus = nil
  for _, descriptor in ipairs(slider.refresh(bufnr)) do
    if descriptor.effect == 'lpf' and descriptor.row > 0 then
      local line = lines[descriptor.row + 1] or ''
      if line:find('s%("bus"%)%.n%(2%)', 1, false) then
        warm_bus = descriptor
        break
      end
    end
  end
  test.ok(warm_bus ~= nil, 'warm bus slider is tracked')
  test.eq(slider.set_value(bufnr, warm_bus.id, 800), true,
    'live update on the warm bus slider succeeds')
  grouped = slider_highlights(bufnr)
  test.eq(grouped[warm_bus.row][1], 'StrdlSliderWarm',
    'live update preserves the dedicated bus colour')

  local _, off_err = mixer.apply(bufnr, 'off')
  test.eq(off_err, nil, 'mixer off succeeds')
  test.eq(next(slider.refresh(bufnr)), nil, 'off removes all bus sliders')
  test.eq(next(slider_highlights(bufnr)), nil, 'off clears coloured slider bars')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Collect extmarks on one row via a full-buffer query and row filter.
---@param bufnr bufnr Target buffer.
---@param ns number Extmark namespace.
---@param row number Zero-based row.
---@return table[] Extmark tuples with details.
---@private
local function row_extmarks(bufnr, ns, row)
  local out = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1,
    { details = true })) do
    if mark[2] == row then out[#out + 1] = mark end
  end
  return out
end

--- Return the trailing `StrdlMixerEffect` label chunk on one row, if present.
---@param bufnr bufnr Target buffer.
---@param row number Zero-based row to inspect.
---@return table|nil Final effect chunk `{ text, hl }`, or nil.
---@private
local function trailing_effect(bufnr, row)
  local ns = vim.api.nvim_create_namespace('strdl_slider')
  for _, mark in ipairs(row_extmarks(bufnr, ns, row)) do
    local virt_lines = mark[4].virt_lines
    if virt_lines and #virt_lines > 0 then
      local last = virt_lines[#virt_lines]
      local tail = last[#last]
      if tail and tail[2] == 'StrdlMixerEffect' then return tail end
    end
    for _, chunk in ipairs(mark[4].virt_text or {}) do
      if chunk[2] == 'StrdlMixerEffect' then return chunk end
    end
  end
  return nil
end

--- Bus chain lines label their last slider widget with the effect name: EOL
--- when the label fits within the width budget, otherwise at the end of the
--- extra virtual row (ADR-0095).
test.run('bus chains append their effect name after the last slider widget', function()
  local mixer = require('strdl.mixer')
  local scaffold = require('strdl.scaffold')
  slider.setup({ enabled = true, mouse = false })
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, scaffold.lines())
  local _, err = mixer.apply(bufnr, 'studio', { variant = 'sliders' })
  test.eq(err, nil, 'studio sliders applies')
  local found = slider.refresh(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local buses = mixer.bus_effects(lines)
  local ns = vim.api.nvim_create_namespace('strdl_slider')
  local checked = 0
  for row, line in ipairs(lines) do
    local bus_id = line:match('^s%("bus"%)%.n%((%d+)%)')
    if bus_id then
      local tail = trailing_effect(bufnr, row - 1)
      test.ok(tail ~= nil, 'bus ' .. bus_id .. ' carries an effect label')
      test.eq(tail[1], ' ' .. buses[tonumber(bus_id)],
        'bus ' .. bus_id .. ' label matches its vetted effect')
      local marks = row_extmarks(bufnr, ns, row - 1)
      local virt_lines = marks[1][4].virt_lines
      test.ok(virt_lines ~= nil, 'long bus chain uses an extra virtual row')
      local last = virt_lines[#virt_lines]
      test.eq(last[#last][1], tail[1], 'effect label ends the extra virtual row')
      test.eq(last[#last][2], 'StrdlMixerEffect',
        'extra virtual row label uses the mixer effect highlight')
      test.ok(last[#last - 1][2]:find('StrdlSlider', 1, true) ~= nil,
        'effect label follows the last slider bar')
      checked = checked + 1
    end
  end
  test.eq(checked, 1, 'the studio bus chain is labelled')
  local chain_slider
  for _, descriptor in ipairs(found) do
    if lines[descriptor.row + 1]:find('^s%("bus"%)%.n%(1%)', 1, false) then
      chain_slider = descriptor
      break
    end
  end
  test.ok(chain_slider ~= nil, 'studio chain slider is tracked')
  test.eq(slider.set_value(bufnr, chain_slider.id, 0.2), true,
    'live update on the bus chain succeeds')
  test.eq(trailing_effect(bufnr, chain_slider.row)[1], ' studio',
    'live update keeps the effect label at the end of the virtual row')
  local _, off_err = mixer.apply(bufnr, 'off')
  test.eq(off_err, nil, 'mixer off succeeds')
  test.eq(trailing_effect(bufnr, chain_slider.row), nil,
    'removing the mixer clears the effect label')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- A short bus chain fits its label at EOL; one extra gain call exceeds the
--- width budget and moves the same label to the end of the extra virtual row.
test.run('bus chain effect label switches from EOL to the virtual row at MAX_WIDTH', function()
  slider.setup({ enabled = true, mouse = false })
  local prefix = 's("bus").n(1)'
  local tail_expr = '.lpf(slider(1200, 200, 4000, 50))'
  local short_line = prefix .. tail_expr
  local long_line = prefix .. tail_expr .. string.rep('.gain(1)', 2)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    '// @strdl mixer: begin custom',
    short_line,
    long_line,
    '// @strdl mixer: end',
  })
  local found = slider.refresh(bufnr)
  test.eq(#found, 2, 'both bus chain sliders are detected')
  local ns = vim.api.nvim_create_namespace('strdl_slider')
  local short_mark = row_extmarks(bufnr, ns, 1)[1]
  local long_mark = row_extmarks(bufnr, ns, 2)[1]
  test.ok(short_mark[4].virt_text ~= nil, 'short bus chain keeps EOL bars')
  local short_tail = trailing_effect(bufnr, 1)
  test.ok(short_tail ~= nil, 'short bus chain carries the effect label')
  test.eq(short_tail[1], ' lpf', 'short bus chain label matches its first method')
  test.eq(short_mark[4].virt_text[#short_mark[4].virt_text][1], short_tail[1],
    'short bus chain ends with the effect label')
  test.eq(short_mark[4].virt_text[#short_mark[4].virt_text][2],
    'StrdlMixerEffect', 'EOL effect label uses the mixer effect highlight')
  test.ok(long_mark[4].virt_lines ~= nil, 'wider bus chain uses a virtual row')
  local last_virt = long_mark[4].virt_lines[#long_mark[4].virt_lines]
  test.eq(last_virt[#last_virt][1], ' lpf',
    'over-budget bus chain ends its virtual row with the effect label')
  test.eq(last_virt[#last_virt][2], 'StrdlMixerEffect',
    'virtual-row effect label uses the mixer effect highlight')
  test.eq(slider.set_value(bufnr, found[2].id, 2000), true,
    'live update on the EOL label case succeeds')
  short_mark = row_extmarks(bufnr, ns, 1)[1]
  test.eq(short_mark[4].virt_text[#short_mark[4].virt_text][1], ' lpf',
    'live update keeps the EOL effect label')
  test.eq(trailing_effect(bufnr, 0), nil, 'marker line has no effect label')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Sixteen default-slider buses with eight instruments stay live past 32 bars.
test.run('slider detection tracks a full sixteen-bus default-slider mixer', function()
  local mixer = require('strdl.mixer')
  local scaffold = require('strdl.scaffold')
  local buses, sends = {}, {}
  for index = 1, 16 do
    buses[index] = { name = 'b' .. tostring(index), chain = 'dub' }
  end
  for _, instrument in ipairs({
    'intro', 'verse', 'chorus', 'outro', 'bridge', 'break', 'coda', 'finale',
  }) do
    sends[instrument] = {}
    for _, bus in ipairs(buses) do
      sends[instrument][bus.name] = 0.02
    end
  end
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  local base = scaffold.generate({ mixer = 'off' })
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, base)
  local _, apply_err = mixer.apply(bufnr, 'heavy',
    { source = { heavy = { buses = buses, sends = sends } } })
  test.eq(apply_err, nil, 'sixteen-bus default-slider mixer applies')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local expected = 0
  for _, line in ipairs(lines) do
    for _ in line:gmatch('slider%(') do expected = expected + 1 end
  end
  test.ok(expected > 32, 'generated mixer exceeds the old 32-slider ceiling')
  local found = slider.refresh(bufnr)
  test.eq(#found, expected, 'every slider call gets a live bar')
  test.eq(slider.set_value(bufnr, found[40].id, 0.5), true,
    'a slider past index 32 accepts live updates')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Persistent slider-id extmarks bind semantic parameter slots and survive
--- offset shifts, carrying live values for mixer memory and future presets.
test.run('persistent slider ids bind slots and survive offset shifts', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local lines = {
    'const intro = note("c4").gain(slider(0.5, 0, 1, 0.05))',
    'const verse = note("e4").gain(slider(0.7, 0, 1, 0.05))',
  }
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  local intro_col = lines[1]:find('0.5', 1, true) - 1
  local verse_col = lines[2]:find('0.7', 1, true) - 1
  local ids = slider.bind_slots(bufnr, {
    { row = 0, col = intro_col, key = 'dry:intro:1' },
    { row = 1, col = verse_col, key = 'dry:verse:1' },
  })
  local intro_id, verse_id = ids['dry:intro:1'], ids['dry:verse:1']
  test.ok(type(intro_id) == 'string' and intro_id:find('^strdl_slider_') ~= nil,
    'intro slot receives a stable string id')
  test.ok(type(verse_id) == 'string' and verse_id ~= intro_id,
    'verse slot receives a distinct stable id')
  local found = slider.refresh(bufnr)
  test.eq(#found, 2, 'both slider calls render bars')
  test.eq(slider.stable_ids(bufnr)[found[1].id], intro_id,
    'first descriptor maps to the intro stable id')
  test.eq(slider.stable_ids(bufnr)[found[2].id], verse_id,
    'second descriptor maps to the verse stable id')
  test.eq(slider.set_value(bufnr, found[1].id, 0.25), true,
    'intro slider is tuned')
  test.ok(math.abs(slider.stable_values(bufnr)[intro_id] - 0.25) < 1e-9,
    'live value is readable by stable id')

  vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { '-- one', '-- two', '-- three' })
  local shifted = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local rebound = slider.bind_slots(bufnr, {
    { row = 3, col = shifted[4]:find('0.5', 1, true) - 1, key = 'dry:intro:1' },
    { row = 4, col = shifted[5]:find('0.7', 1, true) - 1, key = 'dry:verse:1' },
  })
  test.eq(rebound['dry:intro:1'], intro_id, 'intro id survives offset shift')
  test.eq(rebound['dry:verse:1'], verse_id, 'verse id survives offset shift')
  local shifted_found = slider.refresh(bufnr)
  test.eq(slider.stable_ids(bufnr)[shifted_found[1].id], intro_id,
    'shifted descriptor keeps its stable id')
  test.ok(math.abs(slider.stable_values(bufnr)[intro_id] - 0.25) < 1e-9,
    'tuned value survives the offset shift')

  local pruned = slider.bind_slots(bufnr, {
    { row = 3, col = shifted[4]:find('0.5', 1, true) - 1, key = 'dry:intro:1' },
  })
  test.eq(pruned['dry:verse:1'], nil, 'absent slot is pruned')
  test.eq(pruned['dry:intro:1'], intro_id, 'remaining slot keeps its id')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr,
    vim.api.nvim_create_namespace('strdl_slider_ids'), 0, -1, {})
  test.eq(#marks, 1, 'only one persistent id extmark remains')
  test.eq(slider.restore_stable_values(bufnr, { [intro_id] = 0.4 }), 1,
    'one slider is restored by stable id')
  test.ok(math.abs(slider.stable_values(bufnr)[intro_id] - 0.4) < 1e-9,
    'restored value is visible by stable id')
  slider.clear_ids(bufnr)
  test.eq(next(slider.stable_ids(bufnr)), nil, 'clear_ids removes stable mappings')
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr,
    vim.api.nvim_create_namespace('strdl_slider_ids'), 0, -1, {}), 0,
    'clear_ids removes persistent extmarks')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.finish()
