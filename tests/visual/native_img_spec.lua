local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local native = require('strdl.visual.native_img')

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

local function png()
  local path = vim.fn.tempname() .. '.png'
  local file = assert(io.open(path, 'wb'))
  file:write('\137PNG\r\n\26\n' .. string.rep('x', 64))
  file:close()
  return path
end

local function with_screenpos(row, fn)
  local original = vim.fn.screenpos
  vim.fn.screenpos = function()
    return { row = row, col = 1, curscol = 1 }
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

test.finish()
