local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local visual = require('strdl.visual')

local function new_session()
  local handlers = {}
  local session = { requests = {} }

  function session:subscribe_events(handler)
    handlers[#handlers + 1] = handler
    return function()
      for index, candidate in ipairs(handlers) do
        if candidate == handler then
          table.remove(handlers, index)
          break
        end
      end
    end
  end

  function session:control(method, args, callback)
    self.requests[#self.requests + 1] = { method = method, params = args[1] }
    local result = {}
    if method == 'start_visual' then
      result.stream_id = args[1].source .. '-focus'
    end
    if callback then
      callback(nil, result)
    end
  end

  return session
end

local function setup_visual(session)
  local ok, cfg = config.setup({
    config_version = 1,
    runtime = { enable = false, provider = 'noop' },
  })
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))
  visual.setup(cfg, {
    session = session,
    features = {
      ['vim.ui.img'] = false,
      ['image.nvim'] = false,
      ueberzugpp = false,
      ansi = false,
      ascii = { render = function() end },
    },
    notify = function() end,
  })
end

test.run('focus layout projects a managed window and restores the previous window', function()
  local session = new_session()
  setup_visual(session)

  for _, source in ipairs({ 'draw', 'hydra', 'native' }) do
    local origin = vim.api.nvim_get_current_win()
    local result, err = visual.show({ source = source, layout = 'focus' })
    test.eq(err, nil, source .. ' focus show succeeds: ' .. tostring(err and err.message))

    local record = result.sources[source]
    test.eq(vim.api.nvim_buf_get_name(record.bufnr), 'strdl://visual/' .. source, source .. ' window name')
    test.eq(vim.bo[record.bufnr].filetype, 'strdl-visual', source .. ' filetype')
    test.eq(vim.w[record.win].strdl_layout, 'focus', source .. ' layout marker')
    test.eq(vim.w[record.win].strdl_source, source, source .. ' source marker')
    test.eq(vim.w[record.win].strdl_focus_origin_win, origin, source .. ' records the previous window')
    test.ok(vim.api.nvim_get_current_win() == record.win, source .. ' takes focus')

    local stopped, stop_err = visual.stop({ source = source })
    test.eq(stop_err, nil, source .. ' focus stop succeeds')
    test.eq(stopped.sources[source].active, false, source .. ' source stopped')
    test.eq(vim.api.nvim_buf_is_valid(record.bufnr), false, source .. ' buffer wiped')
    test.eq(vim.api.nvim_get_current_win(), origin, source .. ' restores the previous window')
  end
end)

test.run('focus projection keeps the layout marker when switching views', function()
  local session = new_session()
  setup_visual(session)

  local origin = vim.api.nvim_get_current_win()
  local result, err = visual.show({ source = 'draw', layout = 'focus', view = 'punchcard' })
  test.eq(err, nil, 'punchcard focus show succeeds: ' .. tostring(err and err.message))
  local record = result.sources.draw
  test.eq(record.view, 'punchcard', 'initial focus view')

  result = visual.show({ source = 'draw', layout = 'focus', view = 'wordfall' })
  test.eq(result.sources.draw.view, 'wordfall', 'view updated without reopening')
  test.eq(result.sources.draw.bufnr, record.bufnr, 'managed buffer is reused')
  test.eq(vim.w[result.sources.draw.win].strdl_layout, 'focus', 'focus marker retained')
  test.eq(vim.w[result.sources.draw.win].strdl_focus_origin_win, origin, 'origin retained')

  visual.stop({ source = 'draw' })
  test.eq(vim.api.nvim_get_current_win(), origin, 'origin restored after view switch')
end)

test.finish()
