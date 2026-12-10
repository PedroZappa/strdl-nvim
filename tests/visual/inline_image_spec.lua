local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local inline_image = require('strdl.visual.inline_image')

local function fake_api(records)
  return {
    from_file = function(path, opts)
      records[#records + 1] = { path = path, opts = opts }
      return {
        render = function(_, geometry)
          records[#records + 1] = { render = true, geometry = geometry or {} }
        end,
        clear = function()
          records[#records + 1] = { clear = true }
        end,
      }
    end,
  }
end

test.run('image backend is opt-in and requires image.nvim', function()
  inline_image.setup({ backend = false }, fake_api({}))
  test.eq(inline_image.available(), false, 'disabled backend is unavailable')
  inline_image.setup({ backend = 'image.nvim' }, fake_api({}))
  test.eq(inline_image.available(), true, 'image.nvim backend available when injected')
end)

test.run('render binds an image inline and clear releases it', function()
  local records = {}
  inline_image.setup({ backend = 'image.nvim' }, fake_api(records))
  local bufnr = vim.api.nvim_create_buf(false, true)
  test.eq(inline_image.render(bufnr, 3, { path = '/tmp/strdl.png', width = 40, height = 5 }), true,
    'image rendered')
  test.eq(records[1].opts.inline, true, 'image is inline')
  test.eq(records[1].opts.with_virtual_padding, true,
    'virtual padding reserves the placeholder rows so the cursor stays aligned')
  test.eq(records[1].opts.render_offset_top, 1,
    'image renders one row below the source line instead of covering it')
  test.eq(records[1].opts.buffer, bufnr, 'image bound to the source buffer')
  test.eq(records[1].opts.y, 3, 'image anchored at the source row')
  test.eq(records[2].render, true, 'render called')
  test.eq(inline_image.status().images, 1, 'one image tracked')
  test.eq(inline_image.clear(bufnr), true, 'image cleared')
  test.eq(records[3].clear, true, 'clear called')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('invalid paths are rejected without touching the backend', function()
  local records = {}
  inline_image.setup({ backend = 'image.nvim' }, fake_api(records))
  test.eq(inline_image.render(0, 0, {}), false, 'no path is rejected')
  test.eq(#records, 0, 'backend untouched')
end)

test.run('pixel dimensions map to bounded aspect-correct cells', function()
  local records = {}
  inline_image.setup({ backend = 'image.nvim' }, fake_api(records))
  local bufnr = vim.api.nvim_create_buf(false, true)
  test.eq(inline_image.render(bufnr, 2, {
    path = '/tmp/strdl-canvas.png', pixel_width = 500, pixel_height = 60, source = 'canvas',
  }), true, 'canvas frame rendered')
  test.eq(records[1].opts.width, 50, '500px maps to 50 cells')
  test.eq(records[1].opts.height, 3, '60px maps to 3 cells at the 2:1 cell ratio')

  test.eq(inline_image.render(bufnr, 2, {
    path = '/tmp/strdl-canvas.png', pixel_width = 10000, pixel_height = 10000,
  }), true, 'oversize frame is clamped')
  test.eq(records[3].geometry.width, 48, 'width is scaled to fit the height cap')
  test.eq(records[3].geometry.height, 24, 'height is capped')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('repeated frames reuse the image instead of recreating it', function()
  local records = {}
  local geometry = {}
  local api = {
    from_file = function(path, opts)
      records[#records + 1] = { path = path, opts = opts }
      return {
        render = function(_, g) geometry[#geometry + 1] = g or {} end,
        clear = function() records[#records + 1] = { clear = true } end,
      }
    end,
  }
  inline_image.setup({ backend = 'image.nvim' }, api)
  inline_image.clear_all()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local opts = { path = '/tmp/strdl-frame.png', pixel_width = 500, pixel_height = 60,
    source = 'canvas', widget_type = '_pianoroll' }
  test.eq(inline_image.render(bufnr, 8, opts), true, 'first frame rendered')
  test.eq(inline_image.render(bufnr, 8, opts), true, 'second frame rendered')
  test.eq(#records, 1, 'no second from_file for the same widget')
  test.eq(#geometry, 2, 'existing image re-rendered on the second frame')
  test.eq(geometry[2].y, 8, 'geometry stays anchored at the source row')
  test.eq(geometry[2].width, 50, 'geometry keeps bounded width')
  inline_image.clear_all()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('edited frames refresh the existing image in place', function()
  local records = {}
  local clears = {}
  local invalidations = {}
  local geometry = {}
  local api = {
    from_file = function(path, opts)
      records[#records + 1] = { path = path, opts = opts }
      return {
        id = 'strdl-inline-test',
        global_state = { backend = {
          invalidate = function(id) invalidations[#invalidations + 1] = id end,
        } },
        render = function(_, g) geometry[#geometry + 1] = g or {} end,
        clear = function(_, shallow, keep_extmark)
          clears[#clears + 1] = { shallow = shallow, keep_extmark = keep_extmark }
        end,
      }
    end,
  }
  inline_image.setup({ backend = 'image.nvim' }, api)
  inline_image.clear_all()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local opts = { path = '/tmp/strdl-frame.png', pixel_width = 500, pixel_height = 60,
    source = 'canvas', widget_type = '_pianoroll', seq = 1 }
  test.eq(inline_image.render(bufnr, 8, opts), true, 'first frame rendered')
  local edited = vim.deepcopy(opts)
  edited.seq = 2
  edited.pixel_height = 100
  test.eq(inline_image.render(bufnr, 8, edited), true, 'edited frame rendered')
  test.eq(#records, 1, 'no second from_file for the same widget id')
  test.eq(#clears, 0, 'the placement is not deleted between frames')
  test.eq(#invalidations, 1, 'the backend transmit cache is invalidated in place')
  test.eq(invalidations[1], 'strdl-inline-test', 'the current image id is invalidated')
  test.eq(#geometry, 2, 'the same image is re-rendered')
  test.eq(geometry[2].height, 5, 'new frame geometry is applied')
  test.eq(inline_image.status().images, 1, 'only one image is tracked')
  inline_image.clear_all()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('widget images coexist without clearing each other', function()
  local records = {}
  local api = {
    from_file = function(path, opts)
      records[#records + 1] = { path = path, opts = opts }
      return {
        render = function() end,
        clear = function() records[#records + 1] = { clear = true, id = opts.id } end,
      }
    end,
  }
  inline_image.setup({ backend = 'image.nvim' }, api)
  inline_image.clear_all()
  local bufnr = vim.api.nvim_create_buf(false, true)
  inline_image.render(bufnr, 8, { path = '/tmp/roll.png', widget_type = '_pianoroll' })
  inline_image.render(bufnr, 9, { path = '/tmp/card.png', widget_type = '_punchcard' })
  test.eq(inline_image.status().images, 2, 'both widget images are tracked')
  test.ok(records[1].opts.id ~= records[2].opts.id, 'each widget has its own backend id')
  test.eq(records[1].opts.y, 8, 'first image stays at its row')
  inline_image.render(bufnr, 8, { path = '/tmp/roll.png', widget_type = '_pianoroll' })
  test.eq(inline_image.status().images, 2, 'refreshing one widget keeps the other')
  inline_image.clear(bufnr, '_punchcard')
  test.eq(inline_image.status().images, 1, 'a single widget can be cleared')
  inline_image.clear_all()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('same widget type with distinct keys coexist', function()
  local records = {}
  local api = {
    from_file = function(path, opts)
      records[#records + 1] = { path = path, opts = opts }
      return { render = function() end, clear = function() end }
    end,
  }
  inline_image.setup({ backend = 'image.nvim' }, api)
  inline_image.clear_all()
  local bufnr = vim.api.nvim_create_buf(false, true)
  inline_image.render(bufnr, 2, {
    path = '/tmp/roll-1.png', widget_type = '_pianoroll', widget_key = '_pianoroll:1:2',
  })
  inline_image.render(bufnr, 5, {
    path = '/tmp/roll-2.png', widget_type = '_pianoroll', widget_key = '_pianoroll:3:5',
  })
  test.eq(inline_image.status().images, 2, 'both pianoroll instances are tracked')
  test.ok(records[1].opts.id ~= records[2].opts.id, 'each instance has its own backend id')
  inline_image.clear(bufnr, '_pianoroll:3:5')
  test.eq(inline_image.status().images, 1, 'one instance can be cleared by key')
  inline_image.clear_all()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.finish()
