--- Deterministic specs for editor-side live slider controls (ADR-0070).
---@module 'tests.unit.slider_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local slider = require('strdl.slider')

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

test.finish()
