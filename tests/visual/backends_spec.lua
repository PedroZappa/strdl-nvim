local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local backend = require('strdl.visual.backend')

local function fake_features(calls)
  calls = calls or {}
  local function recorder(name, result)
    return {
      render = function()
        calls[#calls + 1] = name
        if result == 'error' then
          error(name .. ' unavailable')
        end
        return result ~= false
      end,
    }
  end
  return {
    ['vim.ui.img'] = recorder('vim.ui.img'),
    ['image.nvim'] = recorder('image.nvim'),
    ueberzugpp = recorder('ueberzugpp'),
    ansi = recorder('ansi'),
    ascii = recorder('ascii'),
  }
end

local function without(features, name)
  local copy = vim.deepcopy(features)
  copy[name] = false
  return copy
end

local PNG = vim.base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==')

local frame = {
  stream_id = 'draw-1', source = 'draw', view = 'spiral', window = 'strdl://visual/draw',
  seq = 1, ts_ms = 1, encoding = 'base64-png', mime = 'image/png',
  width = 1, height = 1, bytes = #PNG, data = vim.base64.encode(PNG), png = PNG,
}
local context = { bufnr = nil, layout = 'float', source = 'draw', view = 'spiral' }

test.run('auto detection follows the documented backend order', function()
  local features = fake_features()
  local expected = { 'vim.ui.img', 'image.nvim', 'ueberzugpp', 'ansi', 'ascii' }

  for _, name in ipairs(expected) do
    local selector, err = backend.new({
      backend = 'auto',
      features = features,
      executable = function()
        return false
      end,
    })
    test.eq(err, nil, 'selector created for ' .. name)
    test.eq(selector:select().name, name, 'selected backend is ' .. name)
    features = without(features, name)
  end

  local selector, err = backend.new({ backend = 'auto', features = features, executable = function()
    return false
  end })
  test.eq(err, nil, 'empty feature set still constructs a selector')
  test.eq(selector:select().name, 'disabled', 'no available backend disables rendering')
end)

test.run('auto mode falls through on runtime failure with a diagnostic', function()
  local calls = {}
  local features = fake_features(calls)
  features['vim.ui.img'].render = function()
    calls[#calls + 1] = 'vim.ui.img'
    error('kitty protocol missing')
  end

  local diagnostics = {}
  local selector = backend.new({ backend = 'auto', features = features })
  local ok, name, failures = selector:render(frame, context, function(failure)
    diagnostics[#diagnostics + 1] = failure
  end)

  test.eq(ok, true, 'auto mode renders with the next candidate')
  test.eq(name, 'image.nvim', 'next backend selected')
  test.eq(calls[1], 'vim.ui.img', 'first backend attempted')
  test.eq(calls[2], 'image.nvim', 'fallback attempted')
  test.eq(#failures, 1, 'one failure reported')
  test.eq(failures[1].name, 'vim.ui.img', 'failure names the failed backend')
  test.eq(diagnostics[1].code, 'backend_error', 'diagnostic carries an error code')
end)

test.run('explicit override wins and never silently falls back', function()
  local calls = {}
  local features = fake_features(calls)

  local selector, err = backend.new({ backend = 'image.nvim', features = features })
  test.eq(err, nil, 'explicit backend selected')
  test.eq(selector:select().name, 'image.nvim', 'explicit overrides vim.ui.img')
  test.eq(selector:select().explicit, true, 'selection is marked explicit')

  local ok, render_err, failures = selector:render(frame, context)
  test.eq(ok, true, 'healthy explicit backend renders')

  features['image.nvim'].render = function()
    calls[#calls + 1] = 'image.nvim'
    error('image.nvim plugin failed')
  end
  selector = backend.new({ backend = 'image.nvim', features = features })
  ok, render_err, failures = selector:render(frame, context)
  test.eq(ok, false, 'failed explicit backend reports failure')
  test.eq(render_err.code, 'backend_error', 'explicit failure code preserved')
  test.eq(#failures, 1, 'only the explicit backend was attempted')
  test.eq(#calls, 2, 'explicit override did not try a fallback')
end)

test.run('unavailable and disabled backends are explicit errors', function()
  local features = fake_features()
  local selector, err = backend.new({ backend = 'ueberzugpp', features = without(features, 'ueberzugpp') })
  test.eq(selector, nil, 'unavailable explicit backend is not selected')
  test.eq(err.code, 'backend_unavailable', 'structured unavailable code')

  selector, err = backend.new({ backend = false, features = features })
  test.eq(err, nil, 'false backend is a valid disabled mode')
  test.eq(selector.enabled, false, 'disabled backend has no candidates')
  local ok, render_err = selector:render(frame, context)
  test.eq(ok, false, 'disabled backend does not render')
  test.eq(render_err.code, 'backend_disabled', 'disabled backend code')
end)

test.run('backend selection passes layouts through to the renderer', function()
  local calls = {}
  local features = fake_features(calls)
  local selector = backend.new({ backend = 'ascii', features = features })

  for _, layout in ipairs({ 'float', 'split', 'buffer', 'focus' }) do
    context.layout = layout
    local ok = selector:render(frame, context)
    test.eq(ok, true, layout .. ' layout rendered')
  end
  test.eq(#calls, 4, 'one render call per layout')
end)

test.finish()
