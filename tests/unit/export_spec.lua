--- Deterministic specs for WAV export render knobs.
--
-- Uses an injected runtime session so no browser, audio device, network or
-- file write is involved. Verifies that bounded options reach export.wav and
-- that invalid values are refused before any control request is sent.
---@module 'tests.unit.export_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local export = require('strdl.export')
local runtime = require('strdl.runtime')

local original_instance = runtime.instance
local captured

--- Install a fake active session with WAV export enabled.
---@return nil Nothing; the runtime module is patched for the current case.
---@private
local function enable_session()
  runtime.instance = function()
    return {
      config = { runtime = { io = { export = { wav = true } } } },
      control = function(_, method, args, callback)
        captured = { method = method, params = args[1] }
        if type(callback) == 'function' then callback(nil, { path = 'pattern.wav' }) end
        return true
      end,
    }
  end
end

test.run('wav export forwards bounded render knobs', function()
  enable_session()
  captured = nil
  local err = export.wav({ cps = 2, begin = 0.5, ['end'] = 4.5, sample_rate = 44100 })
  runtime.instance = original_instance
  test.eq(err, true, 'the control request succeeds')
  test.eq(captured.method, 'export.wav', 'the wav method is dispatched')
  test.eq(captured.params.cps, 2, 'cps reaches the helper')
  test.eq(captured.params.begin, 0.5, 'begin reaches the helper')
  test.eq(captured.params['end'], 4.5, 'end reaches the helper')
  test.eq(captured.params.sample_rate, 44100, 'sample_rate reaches the helper')
end)

test.run('wav export rejects invalid render knobs', function()
  enable_session()
  local invalid = {
    { cps = 0 }, { cps = -1 }, { begin = -1 },
    { ['end'] = 1, begin = 1 }, { sample_rate = 100 }, { sample_rate = 300000 },
  }
  for _, opts in ipairs(invalid) do
    captured = nil
    local err = export.wav(opts)
    test.eq(err, false, 'invalid render options are refused')
  end
  runtime.instance = original_instance
  test.eq(captured, nil, 'no control request is sent for invalid options')
end)

test.run('wav export keeps its default parameter set', function()
  enable_session()
  captured = nil
  export.wav({})
  runtime.instance = original_instance
  test.eq(captured.params.cps, nil, 'no default cps is invented')
  test.eq(captured.params.begin, nil, 'no default begin is invented')
  test.eq(captured.params['end'], nil, 'no default end is invented')
  test.eq(captured.params.sample_rate, nil, 'no default sample_rate is invented')
end)

test.run('StrdlExportWav parses render knobs into export options', function()
  local api = require('strdl.api')
  local commands = require('strdl.commands')
  local original = api.export_wav
  local captured
  api.export_wav = function(opts, callback)
    captured = opts
    if type(callback) == 'function' then callback(nil, { path = 'notes.wav' }) end
    return true
  end
  commands.setup(api)
  vim.cmd('StrdlExportWav notes.wav cps=2 begin=0 end=4 sample_rate=44100')
  api.export_wav = original
  test.eq(captured.path, 'notes.wav', 'the path is separated from render knobs')
  test.eq(captured.cps, 2, 'cps is parsed as a number')
  test.eq(captured.begin, 0, 'begin is parsed as a number')
  test.eq(captured['end'], 4, 'end is parsed as a number')
  test.eq(captured.sample_rate, 44100, 'sample_rate is parsed as a number')
end)

test.finish()
