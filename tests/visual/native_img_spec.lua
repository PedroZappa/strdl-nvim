local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local native = require('strdl.visual.native_img')

-- The suite may itself run inside tmux; keep placement tests deterministic.
local original_tmux = vim.env.TMUX
vim.env.TMUX = nil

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

local function png(seed)
  local path = vim.fn.tempname() .. '.png'
  local file = assert(io.open(path, 'wb'))
  file:write('\137PNG\r\n\26\n' .. string.rep(seed or 'x', 64))
  file:close()
  return path
end

local function with_screenpos(spec, fn, col)
  local original = vim.fn.screenpos
  vim.fn.screenpos = function(_, line)
    return {
      row = type(spec) == 'function' and spec(line) or spec,
      col = col or 1,
      curscol = col or 1,
    }
  end
  local ok, err = pcall(fn)
  vim.fn.screenpos = original
  if not ok then
    error(err)
  end
end

test.run('native backend is opt-in and feature detected', function()
  native.shutdown()
  local calls = {}
  test.eq(native.setup({ backend = false }, fake_api(calls)), false, 'disabled backend is unavailable')
  test.eq(native.setup({ backend = 'vim.ui.img' }, fake_api(calls)), true, 'native backend available')
  test.eq(native.available(), true, 'native API exposes set/del')
  native.shutdown()
end)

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
  test.eq(native.clear(bufnr, '_pianoroll:0'), true, 'image cleared')
  test.eq(calls[3].kind, 'delete', 'clear deletes the native image')
  test.eq(native.status().images, 0, 'no images remain')
  native.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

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

test.run('placement uses the screen column, not column one', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  local original_systemlist = vim.fn.systemlist
  local original_tmux = vim.env.TMUX
  local original_pane = vim.env.TMUX_PANE
  vim.fn.systemlist = function(command)
    if command[2] == 'show-options' then
      return { 'off' }
    end
    return { '7 2' }
  end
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

test.run('an unexecutable tmux binary does not break placement', function()
  native.shutdown()
  local calls = {}
  native.setup({ backend = 'vim.ui.img' }, fake_api(calls))
  local bufnr = vim.api.nvim_create_buf(false, true)
  local original_tmux = vim.env.TMUX
  local original_systemlist = vim.fn.systemlist
  vim.env.TMUX = '/tmp/fake,1,0'
  vim.fn.systemlist = function(command)
    if command[2] == 'show-options' then
      return { 'off' }
    end
    return { '3 5' }
  end
  with_screenpos(4, function()
    test.eq(native.render(bufnr, 0, { path = png(), widget_key = 'cached' }), true, 'initial render')
  end)
  test.eq(calls[1].opts.row, 10, 'known pane offset is applied')
  test.eq(calls[1].opts.col, 4, 'known pane column is applied')
  -- Simulate tmux disappearing: pane queries now raise E475 instead of
  -- returning output. A refresh invalidates the cache and forces a re-query.
  vim.fn.systemlist = function()
    error("Vim:E475: Invalid value for argument cmd: 'tmux' is not executable")
  end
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
  with_screenpos(5, function()
    native.refresh()
  end)
  test.eq(#calls, 1, 'scroll refresh places the tracked frame')
  test.eq(calls[1].kind, 'create', 'the frame is transmitted when it becomes visible')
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
  vim.api.nvim_ui_send = function(data, ...)
    sends[#sends + 1] = data
    -- Headless CI has no attached UI; never call the real nvim_ui_send.
    return true
  end
  vim.fn.systemlist = function(command)
    queries[#queries + 1] = command
    if command[2] == 'show-options' then
      return { 'top' }
    end
    return { '7 4' }
  end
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
  vim.fn.systemlist = function()
    return { 'tmux: unknown option' }
  end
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

vim.env.TMUX = original_tmux
test.finish()
