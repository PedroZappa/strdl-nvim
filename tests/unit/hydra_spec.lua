--- Deterministic unit spec for Hydra packaging and vendoring contracts.
--
-- Reads local manifests, vendor artifacts, the hidden page and the opt-in
-- integration script to assert exact dependency pins, preserved AGPL licenses,
-- same-origin loading and network-free behaviour. No browser or network access
-- is used.
---@module 'tests.unit.hydra_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')

--- Read a local file into a string, failing loudly when it is missing.
---@param path string Absolute path of the file to read.
---@return string Full file contents.
---@throws Raises an assertion error when the file cannot be opened.
---@private
local function read(path)
  local file = assert(io.open(path, 'r'), 'missing Hydra artifact: ' .. path)
  local content = file:read('*a')
  file:close()
  return content
end

--- Report whether a path relative to the repository root is a readable file.
--
-- Opens the file read-only and closes it immediately; nothing is created or
-- modified.
---@param relative string Path relative to the repository root.
---@return boolean True when the file exists and can be opened.
---@private
local function exists(relative)
  local file = io.open(root .. '/' .. relative, 'r')
  if not file then
    return false
  end
  file:close()
  return true
end

test.run('Hydra packages are pinned as exact helper dependencies', function()
  local manifest = read(root .. '/runtime-helper/package.json')
  test.ok(manifest:find('"@strudel/hydra": "1.3.0"', 1, true) ~= nil,
    'helper pins @strudel/hydra')
  test.ok(manifest:find('"hydra-synth": "1.4.0"', 1, true) ~= nil,
    'helper pins hydra-synth')

  local lock = read(root .. '/runtime-helper/package-lock.json')
  test.ok(lock:find('"@strudel/hydra": "1.3.0"', 1, true) ~= nil,
    'lockfile agrees on @strudel/hydra')
  test.ok(lock:find('"hydra-synth": "1.4.0"', 1, true) ~= nil,
    'lockfile agrees on hydra-synth')
end)

test.run('Hydra assets are vendored with their AGPL licenses', function()
  local vendoring = read(root .. '/runtime-helper/vendor-strudel.mjs')
  test.ok(vendoring:find("specifier: '@strudel/hydra'", 1, true) ~= nil,
    'vendor script includes @strudel/hydra')
  test.ok(vendoring:find("specifier: 'hydra-synth'", 1, true) ~= nil,
    'vendor script includes hydra-synth')

  for _, relative in ipairs({
    'runtime-helper/public/vendor/@strudel/hydra.js',
    'runtime-helper/public/vendor/@strudel/hydra/dist/index.mjs',
    'runtime-helper/public/vendor/@strudel/hydra/package.json',
    'runtime-helper/public/vendor/@strudel/hydra/LICENSE',
    'runtime-helper/public/vendor/hydra-synth/dist/hydra-synth.js',
    'runtime-helper/public/vendor/hydra-synth/package.json',
    'runtime-helper/public/vendor/hydra-synth/LICENSE',
  }) do
    test.ok(exists(relative), 'vendored file exists: ' .. relative)
  end

  local hydra_pkg = read(root .. '/runtime-helper/public/vendor/@strudel/hydra/package.json')
  test.ok(hydra_pkg:find('AGPL-3.0-or-later', 1, true) ~= nil,
    'vendored @strudel/hydra license is preserved')
  local synth_pkg = read(root .. '/runtime-helper/public/vendor/hydra-synth/package.json')
  test.ok(synth_pkg:find('AGPL', 1, true) ~= nil,
    'vendored hydra-synth license is preserved')
end)

test.run('hidden page loads Hydra without any external fetch', function()
  local page = read(root .. '/runtime-helper/public/index.html')
  test.ok(page:find('"@strudel/hydra": "./vendor/@strudel/hydra.js"', 1, true) ~= nil,
    'import map resolves @strudel/hydra locally')
  test.ok(page:find("new URL('./vendor/hydra-synth/dist/hydra-synth.js', document.baseURI).href", 1, true) ~= nil,
    'Hydra synth source is a same-origin URL')
  test.ok(page:find('globalThis.initHydra', 1, true) ~= nil,
    'upstream initHydra is exposed to evaluated patterns')
  test.ok(page:find('globalThis.clearHydra', 1, true) ~= nil,
    'upstream clearHydra is exposed to evaluated patterns')
  test.ok(page:find("canvas.dataset.strdlSource = 'hydra'", 1, true) ~= nil,
    'Hydra canvas is tagged for source-aware capture')
  test.ok(page:find("canvas.dataset.strdlSource !== 'hydra'", 1, true) ~= nil,
    'Hydra capture is distinguished from 2D painter capture')
  test.ok(page:find('requestAnimationFrame(tick)', 1, true) ~= nil,
    'Hydra capture retries across animation frames')
  test.ok(page:find('captureNow(canvas, payload, { requireVisible: true })', 1, true) ~= nil,
    'a transparent WebGL read is rejected instead of emitted')
  test.ok(page:find('unpkg', 1, true) == nil,
    'hidden page contains no external CDN reference')
end)

test.run('real Hydra capture check is opt-in and network-free', function()
  local script = read(root .. '/tests/integration/real_engine_hydra.mjs')
  test.ok(script:find("STRDL_REAL_ENGINE !== '1'", 1, true) ~= nil,
    'real Hydra check is opt-in')
  test.ok(script:find('unpkg', 1, true) == nil and script:find('fetch(', 1, true) == nil,
    'real Hydra check makes no external request')
  test.ok(script:find("source: 'hydra'", 1, true) ~= nil,
    'real Hydra check starts a hydra visual')
  test.ok(script:find("89504e470d0a1a0a", 1, true) ~= nil,
    'real Hydra check asserts a PNG payload')
  test.ok(script:find('visual_image_dir: frameDir', 1, true) ~= nil,
    'real Hydra check keeps real frames in a local directory')
  test.ok(script:find("'visual_image'", 1, true) ~= nil,
    'real Hydra check asserts a bridged visual_image event')
  test.ok(script:find('local PNG path', 1, true) ~= nil,
    'real Hydra check asserts a bounded local PNG path')
  test.ok(script:find('STRDL_HYDRA_FRAME_DIR', 1, true) ~= nil,
    'real Hydra check can save real frames for the opt-in visual walk')
  test.ok(script:find('manifest.json', 1, true) ~= nil,
    'real Hydra check writes a frame manifest for the visual walk')
  test.ok(script:find('pngHasVisiblePixels', 1, true) ~= nil,
    'real Hydra check rejects a fully transparent frame')
  test.ok(script:find('hydra_visual_inline.lua', 1, true) ~= nil,
    'real Hydra check proves the Neovim inline rendering path')
  test.ok(script:find('HYDRA_INLINE_RESULT', 1, true) ~= nil,
    'real Hydra check parses the Neovim inline result line')

  local makefile = read(root .. '/Makefile')
  test.ok(makefile:find('real-engine-hydra:', 1, true) ~= nil,
    'Makefile exposes the opt-in Hydra check')
end)

test.run('visual engine baseline captures a real Hydra pattern', function()
  local script = read(root .. '/tests/integration/visual_engine_baseline.mjs')
  test.ok(script:find('initHydra({ detectAudio: false })', 1, true) ~= nil,
    'baseline initialises Hydra before capturing frames')
  test.ok(script:find('osc(10, 0.1, 1.2).out(o0)', 1, true) ~= nil,
    'baseline evaluates a visible Hydra pattern')
  test.ok(script:find('pngHasVisiblePixels', 1, true) ~= nil,
    'baseline rejects fully transparent frames')
  local makefile = read(root .. '/Makefile')
  test.ok(makefile:find('visual-engine-baseline:', 1, true) ~= nil,
    'Makefile exposes the opt-in baseline')
end)

test.finish()
