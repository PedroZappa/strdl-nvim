--- Deterministic spec for the labelled-evaluation probe's fast-event boundary.
---
--- Loads the real probe with a fake `strdl` module whose start/grant callbacks
--- run while `vim.in_fast_event()` is true. The probe must defer buffer work to
--- the main loop via `vim.schedule`, otherwise the fake eval raises E5560.
--- No real browser, helper, LSP server or nested Neovim process is involved.
---@module 'tests.unit.label_eval_probe_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')

test.run('labelled-eval probe runs buffer work on the main loop', function()
  local original_fast = vim.in_fast_event
  local original_schedule = vim.schedule
  local original_print = print
  local original_mode = os.getenv('STRDL_LABEL_MODE')

  local state = { fast = false, lines = {}, evals = 0, main_loop_evals = 0, stops = 0 }
  local function emit(...)
    local parts = {}
    for index = 1, select('#', ...) do
      parts[#parts + 1] = tostring(select(index, ...))
    end
    state.lines[#state.lines + 1] = table.concat(parts, ' ')
  end

  local fake = {
    info = function()
      return { runtime = { state = 'absent', provider = 'stub' } }
    end,
    start = function(_, callback)
      state.fast = true
      callback(nil, {})
      state.fast = false
    end,
    grant_autoplay = function(callback)
      state.fast = true
      callback(nil, {})
      state.fast = false
    end,
    eval = function(opts, callback)
      state.evals = state.evals + 1
      if state.fast then
        error('E5560: nvim_buf_is_valid must not be called in a fast event context')
      end
      local lines = vim.api.nvim_buf_line_count(opts.bufnr)
      state.main_loop_evals = state.main_loop_evals + 1
      callback(nil, { reason = 'ok', lines = lines })
    end,
    stop = function(callback)
      state.stops = state.stops + 1
      callback(nil, {})
    end,
  }
  local previous_module = package.loaded['strdl']
  package.loaded['strdl'] = fake
  rawset(vim, 'in_fast_event', function() return state.fast end)
  rawset(vim, 'schedule', function(fn)
    local previous_fast = state.fast
    state.fast = false
    fn()
    state.fast = previous_fast
  end)
  _G.print = emit

  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("c3")' })
  vim.env.STRDL_LABEL_MODE = 'eval'
  local probe_path = vim.env.STRDL_PROBE_PATH
    or (root .. '/tests/integration/label_eval_probe.lua')
  local ok, err = pcall(dofile, probe_path)

  package.loaded['strdl'] = previous_module
  vim.in_fast_event = original_fast
  vim.schedule = original_schedule
  _G.print = original_print
  if original_mode then vim.env.STRDL_LABEL_MODE = original_mode end

  test.ok(ok, 'probe completes without a fast-event buffer API error: ' .. tostring(err))
  test.eq(state.evals, 1, 'one evaluation was dispatched')
  test.eq(state.main_loop_evals, 1, 'evaluation read the buffer on the main loop')
  test.eq(state.stops, 1, 'probe stopped the runtime')
  local output = table.concat(state.lines, '\n')
  test.ok(output:find('LABEL_WALK mode=eval stage=loaded', 1, true) ~= nil,
    'probe prints its loaded stage')
  test.ok(output:find('LABEL_WALK mode=eval ok=true eval=1/1', 1, true) ~= nil,
    'probe reports a successful evaluation')
  test.ok(output:find('lines=1->1 buffer_unchanged=true', 1, true) ~= nil,
    'buffer stayed unchanged')
  test.ok(output:find('stopped=true', 1, true) ~= nil,
    'probe reports cleanup')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.finish()
