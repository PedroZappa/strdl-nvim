--- Deterministic spec for the opt-in `vim.ui.img` native image backend.
--
-- Exercises the `strdl.visual.native_img` renderer with a fake `vim.ui.img`
-- API: create/update/delete calls, pixel-to-cell geometry, tmux pane offsets,
-- focus suspend/resume, scrolling and off-screen tracking. Native images are
-- placed only when the backend is available; no real browser or window opens.
---@module 'tests.visual.native_img_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local native = require('strdl.visual.native_img')

-- The suite may itself run inside tmux; keep placement tests deterministic.
local original_tmux = vim.env.TMUX
vim.env.TMUX = nil

--- Build a fake `vim.ui.img` API that records set/update/delete calls.
--
-- `set` with a string allocates a fresh id for a created image; with a number
-- it records an in-place update. `del` records a delete. This mirrors the
-- contract the native renderer relies on without touching a real UI.
---@param calls table Accumulator for recorded call tables.
---@return table Fake API exposing `set` and `del`.
---@private
local function fake_api(calls)
  local next_id = 100
  return {
    set = function(data_or_id, opts)
      if type(data_or_id) == 'string' then
        local id = next_id
        next_id = next_id + 1
        calls[#calls + 1] = { kind = 'create', id = id, bytes = data_or_id, opts = opts }
        return id
      end
      calls[#calls + 1] = { kind = 'update', id = data_or_id, opts = opts }
      return data_or_id
    end,
    del = function(id)
      calls[#calls + 1] = { kind = 'delete', id = id }
      return true
    end,
  }
end

--- Write a tiny PNG file to a temporary path for renderer fixtures.
---@param seed string|nil Byte repeated as the fake payload; defaults to `x`.
---@return string Path to the created temporary `.png` file.
---@private
local function png(seed)
  local path = vim.fn.tempname() .. '.png'
  local file = assert(io.open(path, 'wb'))
  file:write('\137PNG\r\n\26\n' .. string.rep(seed or 'x', 64))
  file:close()
  return path
end

--- Run a body with a stubbed `vim.fn.screenpos`, restoring it afterwards.
--
-- `spec` may be a fixed row or a function mapping a source line to a row;
-- `col` sets the reported screen column. The original function is restored
-- even when `fn` raises, after which the error is rethrown to the caller.
---@param spec number|callback Screen row or a line-to-row function.
---@param fn callback Body to execute while `screenpos` is stubbed.
---@param col number|nil Reported screen column; defaults to 1.
---@throws Re-raises any error from `fn` after restoring `screenpos`.
---@private
---@return nil Nothing; the function acts through side effects.
local function with_screenpos(spec, fn, col)
  local original = vim.fn.screenpos
  rawset(vim.fn, 'screenpos', function(_, line)
    return {
      row = type(spec) == 'function' and spec(line) or spec,
      col = col or 1,
      curscol = col or 1,
    }
  end)
  local ok, err = pcall(fn)
  vim.fn.screenpos = original
  if not ok then
    error(err)
  end
end

--- Backend is opt-in and feature-detected from the `vim.ui.img` API.
test.run('native backend is opt-in and feature detected', function()
  native.shutdown()
  local calls = {}
  test.eq(native.setup({ backend = false }, fake_api(calls)), false, 'disabled backend is unavailable')
  test.eq(native.setup({ backend = 'vim.ui.img' }, fake_api(calls)), true, 'native backend available')
  test.eq(native.available(), true, 'native API exposes set/del')
  native.shutdown()
end)

--- Rendering creates, updates and clears an inline image on its source line.
test.run('native render places, updates and clears an inline image', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  local path = png()
  with_screenpos(4, function()
    test.eq(native.render(bufnr, 2, {
      path = path, pixel_width = 500, pixel_height = 60, widget_key = '_pianoroll:0',
    }), true, 'image rendered')
    test.eq(native.render(bufnr, 2, {
      path = path, pixel_width = 500, pixel_height = 60, widget_key = '_pianoroll:0',
    }), true, 'frame updated')
  end)
  test.eq(#calls, 2, 'one create and one update')
  test.eq(calls[1].kind, 'create', 'first frame creates an image')
  test.ok(type(calls[1].bytes) == 'string' and #calls[1].bytes > 0, 'PNG bytes are passed to the API')
  test.eq(calls[1].opts.row, 5, 'screen row is below the source row')
  test.eq(calls[1].opts.col, 1, 'placement starts at column one')
  test.eq(calls[1].opts.width, 50, '500px maps to 50 cells')
  test.eq(calls[1].opts.height, 3, '60px maps to 3 cells')
  test.eq(calls[2].kind, 'update', 'later frame updates the same image in place')
  test.eq(native.status().images, 1, 'one image tracked')
  test.eq(native.status().frames[tostring(bufnr) .. ':_pianoroll:0'], 'placed',
    'placed frame outcome is reported')
  test.eq(native.clear(bufnr, '_pianoroll:0'), true, 'image cleared')
  test.eq(calls[3].kind, 'delete', 'clear deletes the native image')
  test.eq(native.status().images, 0, 'no images remain')
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Several widgets in one buffer keep independent placements and reserved rows.
test.run('one buffer keeps several widgets on their own source lines', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'first', 'second', 'third' })
  with_screenpos(function(line) return line + 1 end, function()
    test.eq(native.render(bufnr, 0, { path = png('a'), widget_key = '_pianoroll:1' }), true, 'first widget')
    test.eq(native.render(bufnr, 1, { path = png('b'), widget_key = '_punchcard:1' }), true, 'second widget')
    test.eq(native.render(bufnr, 2, { path = png('c'), widget_key = '_spiral:1' }), true, 'third widget')
  end)
  test.eq(native.status().images, 3, 'three images tracked in one buffer')
  test.eq(calls[1].opts.row, 3, 'first image sits below its source line')
  test.eq(calls[2].opts.row, 4, 'second image sits below its source line')
  test.eq(calls[3].opts.row, 5, 'third image sits below its source line')
  local ns = vim.api.nvim_get_namespaces().strdl_native_img
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  test.eq(#marks, 3, 'each image reserves virtual rows')
  test.eq(#marks[1][4].virt_lines, 6, 'reserved rows match image height')
  native.clear(bufnr, '_punchcard:1')
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {}), 2, 'clearing releases reserved rows')
  test.eq(native.status().images, 2, 'clearing one widget leaves the others')
  test.eq(calls[4].kind, 'delete', 'only the cleared widget is deleted')
  native.clear_all()
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Several calls on one source line stack in call order instead of overlapping.
test.run('several frames on one source row stack without overlap', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    'note("c4 e4").gain(0.02)._pianoroll()._punchcard()', 'next line',
  })
  with_screenpos(4, function()
    test.eq(native.render(bufnr, 0, {
      path = png('a'), pixel_width = 500, pixel_height = 60, widget_key = '_pianoroll:0',
    }), true, 'first call renders')
    test.eq(native.render(bufnr, 0, {
      path = png('b'), pixel_width = 500, pixel_height = 60, widget_key = '_punchcard:0',
    }), true, 'second call renders')
  end)
  test.eq(calls[1].opts.row, 5, 'first frame sits below the source line')
  test.eq(calls[1].opts.height, 3, 'first frame is three rows tall')
  test.eq(calls[2].opts.row, 9, 'second frame sits below its virtual call line')
  test.eq(native.status().images, 2, 'both calls are tracked separately')

  -- A display-only reflow inserts virtual code lines without editing the buffer.
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[1],
    'note("c4 e4").gain(0.02)._pianoroll()._punchcard()', 'the source buffer is unchanged')
  local ns = vim.api.nvim_get_namespaces().strdl_native_img
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  local reflow = nil
  for _, mark in ipairs(marks) do
    for _, virtual in ipairs(mark[4].virt_lines or {}) do
      if virtual[1] and virtual[1][1] ~= '' then
        reflow = mark
      end
    end
  end
  test.ok(reflow ~= nil, 'a reflow extmark renders the later call on a virtual line')
  reflow = assert(reflow, 'reflow is available')
  test.eq(reflow[2], 0, 'the reflow anchors to the source row')
  reflow = assert(reflow, 'reflow is available')
  test.eq(#reflow[4].virt_lines, 7, 'three frame rows, one call line, three frame rows')
  reflow = assert(reflow, 'reflow is available')
  local call_line = reflow[4].virt_lines[4]
  local call_text = ''
  local has_method_highlight = false
  for _, chunk in ipairs(call_line) do
    call_text = call_text .. (chunk[1] or '')
    test.ok(chunk[2] ~= 'None', 'virtual code chunks never use the placeholder highlight')
    if chunk[2] == '@function.method' then
      has_method_highlight = true
    end
  end
  test.eq(call_text, '._punchcard()', 'the second call renders on its own virtual line')
  test.ok(has_method_highlight, 'the virtual call name keeps syntax highlighting')

  -- Repositioning after a refresh must keep the same layout.
  with_screenpos(4, function()
    native.refresh()
  end)
  local rows = {}
  for _, call in ipairs(calls) do
    if call.kind == 'update' then
      rows[call.opts.row] = true
    end
  end
  test.eq(rows[5], true, 'refresh keeps the first frame on its row')
  test.eq(rows[9], true, 'refresh keeps the second frame below its call line')

  native.clear(bufnr, '_punchcard:0')
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true }), 1,
    'clearing one call removes the reflow extmarks')
  native.clear_all()
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- A nested graphics call starts its virtual line at the enclosing call.
test.run('a nested call keeps its enclosing chain on the virtual line', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  local source = 'note("c4 e4").gain(0.02)._pianoroll().add(note("g4 b4").gain(0.02)._pianoroll())'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { source, 'next line' })
  with_screenpos(4, function()
    test.eq(native.render(bufnr, 0, {
      path = png('a'), pixel_width = 500, pixel_height = 60, widget_key = '_pianoroll:0',
    }), true, 'first call renders')
    test.eq(native.render(bufnr, 0, {
      path = png('b'), pixel_width = 500, pixel_height = 60, widget_key = '_pianoroll:1',
    }), true, 'nested call renders')
  end)
  test.eq(calls[1].opts.row, 5, 'first frame sits below the source line')
  test.eq(calls[2].opts.row, 9, 'second frame sits below the virtual call line')
  local ns = vim.api.nvim_get_namespaces().strdl_native_img
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  local call_text = nil
  local conceal_col = nil
  for _, mark in ipairs(marks) do
    if mark[4].conceal == ' ' then
      conceal_col = mark[3]
    end
    for _, virtual in ipairs(mark[4].virt_lines or {}) do
      local text = ''
      for _, chunk in ipairs(virtual) do
        text = text .. (chunk[1] or '')
      end
      if text:find('.add(', 1, true) then
        call_text = text
      end
    end
  end
  test.eq(call_text, '.add(note("g4 b4").gain(0.02)._pianoroll())',
    'the whole enclosing call moves to the virtual line')
  local add_dot = source:find('.add(', 1, true) - 1
  test.eq(conceal_col, add_dot, 'the source tail conceals from the enclosing call')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[1], source,
    'the source buffer is unchanged')
  native.clear_all()
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- A stack argument starts its virtual line right after the separating comma.
test.run('a stack argument breaks after its separating comma', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  local source = 'stack(note("c4 e4").gain(0.02)._pianoroll(), note("g4 b4").gain(0.02)._punchcard())'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { source, 'next line' })
  with_screenpos(4, function()
    test.eq(native.render(bufnr, 0, {
      path = png('a'), pixel_width = 500, pixel_height = 60, widget_key = '_pianoroll:0',
    }), true, 'first stack call renders')
    test.eq(native.render(bufnr, 0, {
      path = png('b'), pixel_width = 500, pixel_height = 60, widget_key = '_punchcard:0',
    }), true, 'second stack call renders')
  end)
  test.eq(calls[1].opts.row, 5, 'first frame sits below the source line')
  test.eq(calls[2].opts.row, 9, 'second frame sits below its virtual argument line')
  local ns = vim.api.nvim_get_namespaces().strdl_native_img
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  local call_text = nil
  local conceal_col = nil
  for _, mark in ipairs(marks) do
    if mark[4].conceal == ' ' then
      conceal_col = mark[3]
    end
    for _, virtual in ipairs(mark[4].virt_lines or {}) do
      local text = ''
      for _, chunk in ipairs(virtual) do
        text = text .. (chunk[1] or '')
      end
      if text:find('_punchcard()', 1, true) then
        call_text = text
      end
    end
  end
  test.eq(call_text, ' note("g4 b4").gain(0.02)._punchcard())',
    'the second argument moves to the virtual line after the comma')
  test.eq(conceal_col, source:find(', note(', 1, true),
    'the source tail conceals from the comma onwards')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[1], source,
    'the source buffer is unchanged')
  native.clear_all()
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- A changed frame transmits new pixels and deletes the previous image.
test.run('a changed frame transmits new pixels and removes the old image', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  local first, second = png('a'), png('b')
  with_screenpos(4, function()
    test.eq(native.render(bufnr, 0, { path = first, widget_key = 'frames' }), true, 'first frame')
    test.eq(native.render(bufnr, 0, { path = second, widget_key = 'frames' }), true, 'changed frame')
    test.eq(native.render(bufnr, 0, { path = second, widget_key = 'frames' }), true, 'repeated frame')
  end)
  test.eq(#calls, 4, 'two transmits, one delete and one reposition')
  test.eq(calls[1].kind, 'create', 'first frame transmits bytes')
  test.eq(calls[2].kind, 'create', 'changed frame transmits new bytes')
  test.ok(calls[2].bytes ~= calls[1].bytes, 'new frame carries different pixels')
  test.eq(calls[3].kind, 'delete', 'previous image is removed after the new one')
  test.eq(calls[3].id, 100, 'the first image is the one deleted')
  test.eq(calls[4].kind, 'update', 'unchanged frame only repositions')
  test.eq(native.status().images, 1, 'one image remains tracked')
  native.clear_all()
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Placement combines the screen column with the tmux pane offset.
test.run('placement uses the screen column, not column one', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  local original_systemlist = vim.fn.systemlist
  local original_tmux = vim.env.TMUX
  local original_pane = vim.env.TMUX_PANE
  rawset(vim.fn, 'systemlist', function(command)
    if command[2] == 'show-options' then
      return { 'off' }
    end
    return { '7 2' }
  end)
  vim.env.TMUX = '/tmp/fake,1,0'
  vim.env.TMUX_PANE = '%42'
  with_screenpos(3, function()
    test.eq(native.render(bufnr, 0, {
      path = png(), widget_key = 'numbered',
    }), true, 'numbered buffer renders')
  end, 7)
  vim.fn.systemlist = original_systemlist
  vim.env.TMUX = original_tmux
  vim.env.TMUX_PANE = original_pane
  test.eq(calls[1].opts.col, 14, 'screen column and pane left are combined')
  test.eq(calls[1].opts.row, 6, 'screen row and pane top are combined')
  native.clear_all()
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Focus loss suspends tmux images and focus gain retransmits them.
test.run('focus loss clears tmux images and focus gain restores them', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  local original_tmux = vim.env.TMUX
  vim.env.TMUX = '/tmp/fake,1,0'
  with_screenpos(4, function()
    test.eq(native.render(bufnr, 0, { path = png(), widget_key = 'focus' }), true, 'frame renders')
  end)
  test.eq(#calls, 1, 'first frame is transmitted')
  test.eq(native.suspend(), true, 'focus loss suspends in tmux')
  test.eq(calls[2].kind, 'delete', 'suspend deletes the live image')
  test.eq(native.status().images, 1, 'suspended frames stay tracked')
  with_screenpos(4, function()
    native.render(bufnr, 0, { path = png('b'), widget_key = 'focus' })
  end)
  test.eq(#calls, 2, 'renders while suspended do not emit UI sends')
  test.eq(native.resume(), true, 'focus gain resumes')
  test.eq(calls[3].kind, 'create', 'resume retransmits the frame')
  native.clear_all()
  vim.env.TMUX = original_tmux
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- A failed tmux query keeps the last known pane offset without breaking placement.
test.run('an unexecutable tmux binary does not break placement', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  local original_tmux = vim.env.TMUX
  local original_systemlist = vim.fn.systemlist
  vim.env.TMUX = '/tmp/fake,1,0'
  rawset(vim.fn, 'systemlist', function(command)
    if command[2] == 'show-options' then
      return { 'off' }
    end
    return { '3 5' }
  end)
  with_screenpos(4, function()
    test.eq(native.render(bufnr, 0, { path = png(), widget_key = 'cached' }), true, 'initial render')
  end)
  test.eq(calls[1].opts.row, 10, 'known pane offset is applied')
  test.eq(calls[1].opts.col, 4, 'known pane column is applied')
  -- Simulate tmux disappearing: pane queries now raise E475 instead of
  -- returning output. A refresh invalidates the cache and forces a re-query.
  rawset(vim.fn, 'systemlist', function()
    error("Vim:E475: Invalid value for argument cmd: 'tmux' is not executable")
  end)
  with_screenpos(4, function()
    native.refresh()
  end)
  vim.fn.systemlist = original_systemlist
  vim.env.TMUX = original_tmux
  test.eq(calls[2].kind, 'update', 'refresh repositions without a tmux query')
  test.eq(calls[2].opts.row, 10, 'a failed query keeps the last known pane row offset')
  test.eq(calls[2].opts.col, 4, 'a failed query keeps the last known pane column offset')
  native.clear_all()
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Inserted lines move both placement and reserved-row extmarks.
test.run('reserved rows and placement follow lines inserted above the pattern', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("c4")._pianoroll()' })
  local line_of = function(line) return line end
  with_screenpos(line_of, function()
    test.eq(native.render(bufnr, 0, { path = png(), widget_key = 'anchor' }), true, 'initial render')
  end)
  test.eq(calls[1].opts.row, 2, 'frame sits below the first line')
  vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { 'above one', 'above two' })
  with_screenpos(line_of, function()
    native.refresh()
  end)
  test.eq(calls[2].opts.row, 4, 'frame follows the source line after insertions')
  local ns = vim.api.nvim_get_namespaces().strdl_native_img
  local mark = vim.api.nvim_buf_get_extmark_by_id(bufnr, ns, 1, {})
  test.eq(mark[1], 2, 'the reserved-row extmark moved with the line')
  native.clear_all()
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Off-screen frames stay tracked and are placed when scrolled into view.
test.run('off-screen widgets stay tracked and place after scrolling', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  with_screenpos(0, function()
    test.eq(native.render(bufnr, 0, { path = png(), widget_key = 'offscreen' }), true,
      'off-screen render does not report a backend failure')
  end)
  test.eq(#calls, 0, 'no image send while the source line is off-screen')
  test.eq(native.status().images, 1, 'off-screen frame remains tracked')
  test.eq(native.status().frames[tostring(bufnr) .. ':offscreen'], 'offscreen',
    'withheld frame outcome is reported')
  with_screenpos(5, function()
    native.refresh()
  end)
  test.eq(#calls, 1, 'scroll refresh places the tracked frame')
  test.eq(calls[1].kind, 'create', 'the frame is transmitted when it becomes visible')
  test.eq(native.status().frames[tostring(bufnr) .. ':offscreen'], 'placed',
    'frame outcome becomes placed when it scrolls into view')
  with_screenpos(0, function()
    native.refresh()
  end)
  test.eq(calls[2].kind, 'delete', 'scrolling out removes the placed frame')
  with_screenpos(5, function()
    native.refresh()
  end)
  test.eq(calls[3].kind, 'create', 'scrolling back restores the frame')
  native.clear_all()
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- A rejected backend call records a set_failed outcome without changing retry behavior.
test.run('a failed image send records a set_failed outcome', function()
  native.shutdown()
  local attempts = 0
  local failing_api = {
    set = function()
      attempts = attempts + 1
      error('vim:E599: image placement rejected')
    end,
    del = function() return true end,
  }
  native.setup({ backend = 'vim.ui.img' }, failing_api)
  local bufnr = vim.api.nvim_create_buf(false, true)
  local key = tostring(bufnr) .. ':rejected'
  with_screenpos(4, function()
    test.eq(native.render(bufnr, 0, { path = png(), widget_key = 'rejected' }), false,
      'a failed send still reports a render failure')
  end)
  test.eq(attempts, 1, 'one send was attempted')
  test.eq(native.status().frames[key], 'set_failed', 'send failure outcome is reported')
  test.eq(native.status().images, 0, 'failed frame is not cached')
  test.eq(native.clear(bufnr, 'rejected'), false, 'clearing an uncached frame is safe')
  test.eq(native.status().frames[key], nil, 'clearing removes the outcome')
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Oversize frames are clamped to bounded cell geometry.
test.run('native geometry clamps oversize frames', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  with_screenpos(1, function()
    test.eq(native.render(bufnr, 0, {
      path = png(), pixel_width = 10000, pixel_height = 10000, widget_key = 'big',
    }), true, 'oversize frame rendered')
  end)
  test.ok(calls[1].opts.width <= 100, 'width is bounded')
  test.ok(calls[1].opts.height <= 24, 'height is bounded')
  native.clear_all()
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- tmux wraps kitty APC sends in DCS and offsets pane placement.
test.run('tmux wraps kitty APC sends and offsets pane placement', function()
  native.shutdown()
  local sends = {}
  local placed
  local source = '\27_Ga=t,i=1;image\27\\'
  local kitty_api = {
    set = function(data_or_id, opts)
      placed = opts
      vim.api.nvim_ui_send(source)
      return type(data_or_id) == 'string' and 42 or data_or_id
    end,
    del = function(_)
      vim.api.nvim_ui_send(source)
      return true
    end,
  }
  local original_send = vim.api.nvim_ui_send
  local original_tmux = vim.env.TMUX
  local original_pane = vim.env.TMUX_PANE
  local original_systemlist = vim.fn.systemlist
  local queries = {}
  rawset(vim.api, 'nvim_ui_send', function(data, ...)
    sends[#sends + 1] = data
    -- Headless CI has no attached UI; never call the real nvim_ui_send.
    return true
  end)
  rawset(vim.fn, 'systemlist', function(command)
    queries[#queries + 1] = command
    if command[2] == 'show-options' then
      return { 'top' }
    end
    return { '7 4' }
  end)
  vim.env.TMUX = '/tmp/fake,1,0'
  vim.env.TMUX_PANE = '%42'
  native.setup({ backend = 'vim.ui.img' }, kitty_api)
  local bufnr = vim.api.nvim_create_buf(false, true)
  with_screenpos(3, function()
    test.eq(native.render(bufnr, 0, {
      path = png(), widget_key = 'tmux',
    }), true, 'tmux render succeeds')
  end)
  test.eq(placed.row, 9, 'pane top and title row are added to the screen row')
  test.eq(placed.col, 8, 'pane left is added to the screen column')
  rawset(vim.fn, 'systemlist', function()
    return { 'tmux: unknown option' }
  end)
  native.refresh()
  with_screenpos(3, function()
    test.eq(native.render(bufnr, 0, {
      path = png('b'), widget_key = 'tmux',
    }), true, 'frame after a failed pane query renders')
  end)
  test.eq(placed.row, 9, 'failed pane query keeps the last known offset')
  test.eq(placed.col, 8, 'failed pane query keeps the last known column')
  test.eq(native.clear(bufnr, 'tmux'), true, 'tmux clear succeeds')
  vim.api.nvim_ui_send = original_send
  vim.fn.systemlist = original_systemlist
  vim.env.TMUX = original_tmux
  vim.env.TMUX_PANE = original_pane
  test.eq(queries[1][4], '-t', 'pane query is targeted')
  test.eq(queries[1][5], '%42', 'pane query targets Neovim own pane')
  test.eq(queries[2][4], 'pane-border-status', 'title row is queried')
  test.ok(#sends >= 2, 'create, reposition and delete emit UI sends')
  for _, data in ipairs(sends) do
    test.ok(data:sub(1, 7) == '\27Ptmux;', 'send is wrapped in tmux DCS')
    test.ok(data:find('\27\27_G', 1, true) ~= nil, 'APC introducer is escaped inside DCS')
    test.ok(data:sub(-2) == '\27\\', 'DCS is terminated')
  end
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('background presentation fills the window without reserving rows', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'osc(10).out(o0)' })
  local window = vim.api.nvim_get_current_win()
  with_screenpos(1, function()
    test.eq(native.render(bufnr, 0, {
      path = png(), widget_key = 'hydra:background', presentation = 'background', seq = 1,
    }), true, 'background frame renders')
  end)
  test.eq(#calls, 2, 'background and readability scrim were sent')
  local opts = calls[1].opts
  test.eq(opts.zindex, -10, 'background uses a negative z-index')
  test.eq(opts.width, vim.api.nvim_win_get_width(window), 'width fills the window')
  test.eq(opts.height, vim.api.nvim_win_get_height(window), 'height fills the window')
  test.eq(calls[2].opts.zindex, -1, 'scrim sits just behind text above the visual')
  test.eq(calls[2].opts.width, opts.width, 'scrim covers the same window')
  test.ok(vim.wo[window].winhighlight:find('StrdlVisualOnBg', 1, true) ~= nil,
    'high-contrast foreground profile is applied to the code window')
  test.eq(vim.api.nvim_buf_line_count(bufnr), 1, 'no virtual rows were added')
  native.shutdown()
  test.eq(vim.wo[window].winhighlight:find('StrdlVisualOnBg', 1, true), nil,
    'shutdown restores the previous window highlights')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('background starts at the window screen origin despite number gutter', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'osc(10).out(o0)' })
  local window = vim.api.nvim_get_current_win()
  local origin = vim.fn.win_screenpos(window)
  local width = vim.api.nvim_win_get_width(window)
  local original_screenpos = vim.fn.screenpos
  local original_win_screenpos = vim.fn.win_screenpos
  -- A numbercolumn shifts screenpos(window, 1, 1) by four cells; the image
  -- must still start at the window's screen origin and stay inside its width.
  rawset(vim.fn, 'screenpos', function() return { row = 1, col = 5 } end)
  rawset(vim.fn, 'win_screenpos', function() return origin end)
  local ok, err = pcall(function()
    test.eq(native.render(bufnr, 0, {
      path = png(), widget_key = 'hydra:background',
      presentation = 'background', seq = 1,
    }), true, 'background frame renders')
  end)
  vim.fn.screenpos = original_screenpos
  vim.fn.win_screenpos = original_win_screenpos
  if not ok then error(err, 0) end
  test.eq(calls[1].opts.col, origin[2], 'col uses win_screenpos, not text col')
  test.eq(calls[1].opts.width, width, 'width stays within the code window')
  test.eq(calls[2].opts.col, origin[2], 'scrim shares the same origin')
  test.eq(calls[2].opts.width, width, 'scrim does not cover adjacent splits')
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('background presentation forwards an explicit z-index', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  with_screenpos(1, function()
    test.eq(native.render(bufnr, 0, {
      path = png(), widget_key = 'pianoroll:background',
      presentation = 'background', zindex = -9, seq = 1,
    }), true, 'layered background frame renders')
  end)
  test.eq(calls[1].opts.zindex, -9, 'explicit negative z-index is forwarded')
  test.eq(calls[1].opts.width, vim.api.nvim_win_get_width(vim.api.nvim_get_current_win()),
    'width still fills the window')
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('an older seq is ignored by the renderer', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  with_screenpos(2, function()
    test.eq(native.render(bufnr, 0, {
      path = png('a'), widget_key = 'seq', seq = 5,
    }), true, 'newer frame renders')
    test.eq(native.render(bufnr, 0, {
      path = png('b'), widget_key = 'seq', seq = 4,
    }), true, 'older frame is a safe no-op')
  end)
  test.eq(#calls, 1, 'the stale frame caused no new placement')
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('background frames do not shift inline row-0 placements', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("c4")._pianoroll()' })
  with_screenpos(1, function()
    for step = 1, 2 do
      test.eq(native.render(bufnr, 0, {
        path = png('bg' .. step), widget_key = 'pianoroll:background',
        presentation = 'background', seq = step * 2 - 1,
        pixel_width = 960, pixel_height = 540,
      }), true, 'background frame renders')
      test.eq(native.render(bufnr, 0, {
        path = png('inline' .. step), widget_key = '_pianoroll:1',
        seq = step * 2, pixel_width = 500, pixel_height = 60,
      }), true, 'inline frame renders')
    end
  end)
  local rows = {}
  for _, call in ipairs(calls) do
    if call.kind == 'create' and (call.opts.zindex or 0) > 0 then
      rows[#rows + 1] = call.opts.row
    end
  end
  test.eq(#rows, 2, 'two inline placements were sent')
  test.eq(rows[1], rows[2], 'inline row-0 placement never shifts from background seq')
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

vim.env.TMUX = original_tmux
test.finish()
