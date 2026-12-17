--- Fallback snippet picker parity with the Telescope picker.
--
-- Exercises `strdl.snippets.fallback_pick` through a `vim.ui.select` harness and
-- compares its action list, snippet order and preview with the Telescope path.
-- Telescope is optional: this spec installs a local stub and a local select
-- harness, opens no real Telescope window and never uses the network.
---@module 'tests.picker.fallback_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local snippets = require('strdl.snippets')
local telescope = require('strdl.telescope')
local telescope_stub = require('tests.harness.telescope_stub')
local ui_select = require('tests.harness.ui_select')

local fixture_dir = vim.fs.joinpath(root, 'tests/fixtures/snippets')

--- Join formatted items into one pipe-delimited label string.
--
-- Applies `format` to every item in display order and concatenates the results
-- with `|`, so action and snippet lists can be compared as a single string.
---@param items table[] Items to format, in display order.
---@param format callback Called per item to produce its string label.
---@return string Pipe-delimited labels in the original order.
---@private
local function labels(items, format)
  local out = {}
  for _, item in ipairs(items) do
    out[#out + 1] = format(item)
  end
  return table.concat(out, '|')
end

--- Fallback picker mirrors the Telescope actions, snippet order and preview.
test.run('the fallback picker offers the same snippets and action matrix', function()
  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { dirs = { fixture_dir }, builtin = false } }), 'config setup succeeds')

  local source = vim.api.nvim_create_buf(true, false)
  local telescope_names
  local stub_state = telescope_stub.install()
  local ok, err = pcall(function()
    telescope.pick({ bufnr = source })
    telescope_names = labels(stub_state.finder.results, snippets.format_item)
  end)
  telescope_stub.restore(stub_state)
  test.ok(ok, err or 'Telescope path completes')

  local select_state = ui_select.install(function(items, _, call)
    if call == 1 then
      return items[1]
    end
    return nil
  end)
  ok, err = pcall(function()
    test.eq(snippets.fallback_pick({ bufnr = source }), true, 'fallback picker opens')
  end)
  ui_select.restore(select_state)
  test.ok(ok, err or 'fallback path completes')

  test.eq(#select_state.calls, 2, 'fallback asks for an action before a snippet')
  test.eq(labels(select_state.calls[1].items, snippets.format_action),
    '1  new buffer (default)|2  insert at cursor|3  preview only', 'fallback exposes the canonical actions')
  test.eq(labels(select_state.calls[2].items, snippets.format_item), telescope_names,
    'fallback and Telescope list the same snippets in the same order')

  local fallback_entry = select_state.calls[2].items[1]
  local fallback_lines = snippets.preview_lines(fallback_entry)
  test.eq(table.concat(fallback_lines, '\n'), table.concat(snippets.available({})[1].lines, '\n'),
    'fallback preview content matches discovery')
end)

--- An explicit action bypasses the fallback action prompt.
test.run('an explicit fallback action skips the action prompt', function()
  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { dirs = { fixture_dir }, builtin = false } }), 'config setup succeeds')

  local state = ui_select.install(function()
    return nil
  end)
  local ok, err = pcall(function()
    test.eq(snippets.fallback_pick({ action = 'preview_only' }), true, 'explicit action opens the picker')
  end)
  ui_select.restore(state)
  test.ok(ok, err or 'explicit-action fallback completes')

  test.eq(#state.calls, 1, 'only the snippet prompt is shown')
  test.eq(state.calls[1].opts.prompt, 'Strdl snippets', 'the snippet prompt is unchanged')
end)

test.finish()
