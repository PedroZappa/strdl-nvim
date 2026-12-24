--- Deterministic specs for full-window readability aids (ADR-0080).
---@module 'tests.visual.scrim_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local scrim = require('strdl.visual.scrim')
local native = require('strdl.visual.native_img')

test.run('scrim PNG is a bounded translucent RGBA image', function()
  scrim.setup({ scrim = true, high_contrast = true })
  test.eq(scrim.enabled(), true, 'scrim enabled by default')
  local bytes = scrim.png()
  test.ok(type(bytes) == 'string' and #bytes > 0, 'decoded PNG bytes exist')
  test.ok(#bytes <= 512, 'embedded PNG stays tiny')
  test.eq(bytes:sub(1, 8), '\137PNG\r\n\26\n', 'PNG signature is valid')
  test.eq(bytes:byte(26), 6, 'RGBA colour type carries an alpha channel')
  scrim.setup({ scrim = false })
  test.eq(scrim.enabled(), false, 'scrim can be disabled')
  scrim.setup({ scrim = true, high_contrast = true })
end)

test.run('high-contrast profile saves and restores winhighlight exactly once', function()
  local win = vim.api.nvim_get_current_win()
  local original = vim.wo[win].winhighlight or ''
  scrim.highlight(win)
  test.ok(vim.wo[win].winhighlight:find('StrdlVisualOnBg', 1, true) ~= nil,
    'profile overrides window highlights')
  scrim.highlight(win)
  local _, count = vim.wo[win].winhighlight:gsub('StrdlVisualOnBg', 'StrdlVisualOnBg')
  test.ok(count >= 1, 'profile is present')
  scrim.clear_highlight(win)
  test.eq(vim.wo[win].winhighlight or '', original, 'previous winhighlight restored')
end)

test.run('scrim placement is reused and cleared without touching visuals', function()
  native.shutdown()
  local sent, deleted = {}, {}
  local api = {
    set = function(bytes, opts)
      sent[#sent + 1] = { bytes = bytes, opts = opts }
      return 1000 + #sent
    end,
    del = function(id)
      deleted[#deleted + 1] = id
      return true
    end,
  }
  native.setup({ backend = 'vim.ui.img' }, api)
  local win = vim.api.nvim_get_current_win()
  local bufnr = vim.api.nvim_get_current_buf()
  local original = vim.wo[win].winhighlight or ''
  local function place()
    vim.fn.screenpos = function() return { row = 1, col = 1 } end
    test.eq(native.apply_scrim(bufnr), true, 'scrim placed')
  end
  place()
  test.eq(#sent, 1, 'one scrim placement sent')
  test.eq(sent[1].opts.zindex, -1, 'scrim z-index is just behind text')
  place()
  test.eq(#sent, 2, 'reposition reuses set(id, geometry)')
  test.eq(sent[2].bytes, 1001, 'second call positions the existing image')
  test.ok(vim.wo[win].winhighlight:find('StrdlVisualOnBg', 1, true) ~= nil,
    'code window uses the high-contrast profile')
  test.eq(native.clear_scrim(bufnr), true, 'scrim cleared')
  test.eq(#deleted, 1, 'current scrim placement was deleted')
  test.eq(deleted[1], 1001, 'the current scrim image id was removed')
  test.eq(vim.wo[win].winhighlight or '', original, 'highlight restored on clear')
  native.shutdown()
end)

scrim.shutdown()
test.finish()
