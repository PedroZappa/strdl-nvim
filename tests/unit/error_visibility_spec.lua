--- Regression specs for user-visible error reporting.
--
-- Ensures user-initiated failures and background hot-path failures are never
-- swallowed silently: config/control/eval errors emit non-modal notices,
-- protocol callback errors are reported without aborting transport processing,
-- and feature-module failures return explicit errors with diagnostics.
-- Deterministic and local: no real browser, LSP server, network or telemetry.
---@module 'tests.unit.error_visibility_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local notify = require('strdl.notify')
local api = require('strdl.api')
local commands = require('strdl.commands')
local keymaps = require('strdl.keymaps')
local completion = require('strdl.completion')
local protocol = require('strdl.runtime.protocol')

local notices = {}
local original_notify = vim.notify

--- Capture every notification into the module-local `notices` list.
---@param message any Notification text.
---@param level number|nil Log level.
---@param opts table|nil Notification options.
---@return nil Nothing; the notice is recorded.
---@private
rawset(vim, 'notify', function(message, level, opts)
  notices[#notices + 1] = {
    message = tostring(message), level = level, opts = opts or {},
  }
end)

--- Find one recorded notice matching a substring.
---@param text string Substring expected in the notice message.
---@return table|nil Matching notice, or nil.
---@private
local function find_notice(text)
  for _, item in ipairs(notices) do
    if item.message:find(text, 1, true) ~= nil then
      return item
    end
  end
  return nil
end

test.run('notify.warn and notify.error emit titled non-modal notices', function()
  local before = #notices
  notify.warn('warning text')
  notify.error('error text')
  local warn = notices[before + 1]
  local err = notices[before + 2]
  test.eq(warn.level, vim.log.levels.WARN, 'warn uses WARN level')
  test.eq(warn.opts.title, 'strdl.nvim', 'warn carries the plugin title')
  test.eq(err.level, vim.log.levels.ERROR, 'error uses ERROR level')
  test.eq(err.opts.title, 'strdl.nvim', 'error carries the plugin title')
end)

test.run('user commands surface runtime control errors', function()
  config.setup({ config_version = 1 })
  local strdl = require('strdl')
  strdl.setup({ config_version = 1 })
  local before = #notices
  local original_stop = strdl.stop
  local original_panic = strdl.panic
  strdl.stop = function(callback)
    callback({ code = 'provider_error', message = 'control stop rejected' })
  end
  strdl.panic = function(callback)
    callback({ code = 'provider_error', message = 'control panic rejected' })
  end
  vim.cmd('StrdlStop')
  vim.cmd('StrdlPanic')
  strdl.stop = original_stop
  strdl.panic = original_panic
  local stop = find_notice('control stop rejected')
  local panic = find_notice('control panic rejected')
  test.ok(stop ~= nil and stop.level == vim.log.levels.WARN,
    'StrdlStop reports the control error')
  test.ok(panic ~= nil and panic.level == vim.log.levels.WARN,
    'StrdlPanic reports the control error')
  test.ok(before < #notices, 'notices were appended')
end)

test.run('leader eval mapping reports actionable errors and suppresses cancellations', function()
  config.setup({ config_version = 1 })
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  require('strdl').setup({ config_version = 1 })
  keymaps.setup(bufnr, {
    supports_method = function() return false end,
    name = 'fake_lsp',
  })
  local mapping
  for _, item in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if item.desc == 'Strudel: evaluate auto scope' then
      mapping = item
      break
    end
  end
  test.ok(mapping and type(mapping.callback) == 'function', 'leader se mapping is installed')
  local before = #notices
  local original_eval = api.eval
  api.eval = function(_, callback)
    callback({ code = 'runtime_unavailable', message = 'runtime not started' })
  end
  mapping.callback()
  api.eval = function(_, callback)
    callback({ code = 'eval_cancelled', message = 'superseded' })
  end
  mapping.callback()
  api.eval = original_eval
  local err = find_notice('runtime not started')
  test.ok(err ~= nil, 'actionable eval failure is reported')
  test.eq(#notices - before, 1, 'benign cancellation is not reported')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('widget option schema failure and complete() failure are reported', function()
  completion.setup({ path = '/tmp/opencode/strdl-missing-schema.json' })
  local before = #notices
  test.eq(completion.options_at(0, 0, 0), nil, 'missing schema returns no options')
  test.ok(find_notice('widget option completion unavailable') ~= nil,
    'schema load failure emits one warning')
  local warn_count = #notices - before
  test.eq(completion.options_at(0, 0, 0), nil, 'repeated load still returns no options')
  test.eq(#notices - before, warn_count, 'sticky schema failure warns only once')
  test.ok(type(completion.status().error) == 'string', 'status exposes the schema error')

  completion.setup({})
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("c4")._pianoroll({ pl' })
  vim.api.nvim_win_set_cursor(0, { 1, 25 })
  local original_complete = vim.fn.complete
  rawset(vim.fn, 'complete', function()
    error('complete failed')
  end)
  local ok = completion.complete(bufnr)
  vim.fn.complete = original_complete
  vim.api.nvim_buf_delete(bufnr, { force = true })
  test.eq(ok, false, 'complete returns false when vim.fn.complete raises')
  test.ok(find_notice('widget option completion failed') ~= nil,
    'complete failure emits a warning')
  completion.setup({})
end)

test.run('protocol client close reports throwing pending callbacks and settles the rest', function()
  local reported = {}
  local first_settled = false
  local second_settled = false
  local transport = {
    write = function() return true end,
    close = function() end,
  }
  local client = protocol.new_client(transport, {
    timeout_ms = 0,
    on_malformed = function(message)
      reported[#reported + 1] = message
    end,
  })
  client.pending[1] = { fn = function() error('callback exploded') end }
  client.pending[2] = { fn = function() first_settled = true end }
  client.pending[3] = { fn = function() second_settled = true end }
  client:close()
  test.ok(first_settled and second_settled,
    'one throwing callback does not abort remaining pending requests')
  test.ok(#reported == 1 and reported[1]:find('callback exploded', 1, true) ~= nil,
    'throwing callback is reported through on_malformed')
end)

vim.notify = original_notify

test.finish()
