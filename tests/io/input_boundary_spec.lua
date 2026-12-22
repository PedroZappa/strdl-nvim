--- Deterministic guard for the confirmed input boundary (R-121).
--
-- Asserts that no audio/MIDI/OSC input configuration or consent RPC is shipped,
-- that the runtime providers expose only output gates, and that the user manual
-- documents the confirmed limitation with vendored evidence. Read-only and
-- local: no browser, audio device, MIDI port or network access is involved.
---@module 'tests.io.input_boundary_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')

--- Read a repository file as a string.
---@param rel string Path relative to the repository root.
---@return string File contents.
---@private
local function read(rel)
  local fh = assert(io.open(root .. '/' .. rel, 'r'), rel .. ' is readable')
  local text = fh:read('*a')
  fh:close()
  return text
end

test.run('no input config keys or consent RPCs are shipped', function()
  local defaults = config.defaults()
  test.eq(defaults.runtime.audio.input, nil, 'no audio input config key')
  for key in pairs(defaults.runtime.io.midi) do
    test.eq(key == 'input' or key == 'sysex', false, 'no MIDI input config key')
  end
  for key in pairs(defaults.runtime.io.osc) do
    test.eq(key == 'receive' or key == 'listen', false, 'no OSC receive config key')
  end
  local headless = read('lua/strdl/runtime/headless.lua')
  for _, method in ipairs({ 'capture.consent', 'midi.input', 'audio.input', 'osc.receive' }) do
    test.eq(headless:find("['" .. method .. "']", 1, true), nil,
      'headless provider has no ' .. method .. ' RPC')
  end
  test.ok(headless:find("['audio.preview']", 1, true) ~= nil,
    'the only new R-120 audio method is the output preview')
end)

test.run('input limitations are documented with vendored evidence', function()
  local manual = read('docs/USER_MANUAL.md')
  local spec = read('SPEC.md')
  test.ok(manual:find('getUserMedia({ audio: !0 })', 1, true) ~= nil,
    'user manual cites vendored getUserMedia call')
  test.ok(manual:find('midin` / `midikeys`', 1, true) ~= nil,
    'user manual identifies upstream MIDI input names')
  test.ok(manual:find('not a\nsupported feature', 1, false) ~= nil
    or manual:find('**not a\nsupported feature**', 1, false) ~= nil,
  'user manual confirms audio input is unsupported')
  test.ok(spec:find('Audio, MIDI and OSC input', 1, true) ~= nil,
    'SPEC.md records the input non-goal')
end)

test.finish()
