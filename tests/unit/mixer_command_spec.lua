--- Deterministic specs for `:StrdlMixer` argument dispatch and evaluation.
--
-- Uses an injected API table so no runtime session, browser or audio device is
-- needed. Checks the `<preset> toggle` variant toggle, bare block toggle and
-- buffer evaluation after every successful mixer edit (ADR-0102).
---@module 'tests.unit.mixer_command_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local commands = require('strdl.commands')

--- Build a recording API table for the `:StrdlMixer` command.
---@return table Recording API and its `calls` log.
---@private
local function fake_api()
  local calls = {
    mixer = {}, mixer_toggle = {}, mixer_toggle_variant = {}, eval = {},
  }
  local api = { calls = calls }
  function api.mixer(name, variant)
    calls.mixer[#calls.mixer + 1] = { name, variant }
    return { applied = true, name = name or 'studio', variant = variant or 'sliders',
      buses = 2, sends = 8 }
  end
  function api.mixer_toggle(variant)
    calls.mixer_toggle[#calls.mixer_toggle + 1] = { variant }
    return { applied = false, name = nil, buses = 0, sends = 0 }
  end
  function api.mixer_toggle_variant(name)
    calls.mixer_toggle_variant[#calls.mixer_toggle_variant + 1] = { name }
    return { applied = true, name = name or 'studio', variant = 'static',
      buses = 2, sends = 8 }
  end
  function api.eval(opts, callback)
    calls.eval[#calls.eval + 1] = opts
    if callback then callback(nil, {}) end
    return true
  end
  return api
end

--- `<preset> toggle` toggles sliders and evaluates the buffer.
test.run('StrdlMixer preset toggle switches variant and evaluates', function()
  local api = fake_api()
  commands.setup(api)
  local bufnr = vim.api.nvim_get_current_buf()

  vim.cmd('StrdlMixer studio toggle')
  test.eq(#api.calls.mixer_toggle_variant, 1, 'variant toggle reached the API')
  test.eq(api.calls.mixer_toggle_variant[1][1], 'studio',
    'preset name reached the variant toggle')
  test.eq(#api.calls.mixer, 0, 'apply did not run')
  test.eq(#api.calls.mixer_toggle, 0, 'block toggle did not run')
  test.eq(#api.calls.eval, 1, 'buffer evaluated after the edit')
  test.eq(api.calls.eval[1].scope, 'buffer', 'evaluation uses buffer scope')
  test.eq(api.calls.eval[1].bufnr, bufnr, 'evaluation uses the current buffer')

  vim.cmd('StrdlMixer toggle')
  test.eq(#api.calls.mixer_toggle, 1, 'bare toggle removes or restores the block')
  test.eq(api.calls.mixer_toggle[1][1], nil, 'bare toggle has no explicit variant')
  test.eq(#api.calls.eval, 2, 'bare toggle evaluates the buffer')

  vim.cmd('StrdlMixer studio static')
  test.eq(#api.calls.mixer, 1, 'explicit variant reaches apply')
  test.eq(api.calls.mixer[1][1], 'studio', 'preset reaches apply')
  test.eq(api.calls.mixer[1][2], 'static', 'variant reaches apply')
  test.eq(#api.calls.eval, 3, 'apply evaluates the buffer')
end)

--- Invalid arguments never mutate the buffer or trigger evaluation.
test.run('StrdlMixer rejects invalid variants before evaluating', function()
  local api = fake_api()
  commands.setup(api)
  vim.cmd('StrdlMixer studio nope')
  test.eq(#api.calls.mixer, 0, 'invalid variant does not apply')
  test.eq(#api.calls.mixer_toggle_variant, 0, 'invalid variant does not toggle')
  test.eq(#api.calls.eval, 0, 'invalid variant does not evaluate')
  vim.cmd('StrdlMixer toggle toggle')
  test.eq(#api.calls.mixer_toggle, 0, 'double toggle is refused')
  test.eq(#api.calls.eval, 0, 'refused command does not evaluate')
end)

--- Completion offers `toggle` as the second argument.
test.run('StrdlMixer completes toggle after a preset name', function()
  local api = fake_api()
  commands.setup(api)
  local complete = vim.api.nvim_get_commands({}).StrdlMixer.complete
  local options = complete('', 'StrdlMixer studio ', 1)
  test.ok(vim.tbl_contains(options, 'toggle'), 'toggle completes for a preset')
  test.ok(vim.tbl_contains(options, 'static'), 'static still completes')
  test.ok(vim.tbl_contains(options, 'sliders'), 'sliders still completes')
  local filtered = complete('t', 'StrdlMixer studio t', 1)
  test.eq(table.concat(filtered, ','), 'toggle',
    'second-argument completion filters by lead')
  local first = complete('st', 'StrdlMixer st', 1)
  test.ok(vim.tbl_contains(first, 'studio'), 'first-argument completion keeps presets')
end)

test.finish()
