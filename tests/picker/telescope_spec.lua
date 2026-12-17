--- Telescope snippet picker integration under a local stub.
--
-- Exercises the `strdl` Telescope extension's registration, snippet listing,
-- preview and secondary mappings. Telescope is optional: every call goes
-- through a local stub, so no real Telescope, browser or network resource is
-- used and the results stay deterministic.
---@module 'tests.picker.telescope_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local snippets = require('strdl.snippets')
local telescope = require('strdl.telescope')
local stub = require('tests.harness.telescope_stub')

local fixture_dir = vim.fs.joinpath(root, 'tests/fixtures/snippets')

--- Run a case with the Telescope stub installed, then restore state.
--
-- Installs the stub, calls `fn` under `pcall` and always restores the stub
-- before rethrowing an error, so a failed assertion cannot leak editor state
-- into the next case. Assertions belong inside `fn`.
---@param fn callback Callback receiving the stub state table.
---@return nil No value; results are asserted inside `fn`.
---@throws any Rethrows the callback's error after the stub is restored.
---@private
local function with_stub(fn)
  local state = stub.install()
  local ok, err = pcall(fn, state)
  stub.restore(state)
  if not ok then
    error(err, 0)
  end
end

--- The Telescope extension registers, loads and lists snippets in order.
test.run('the strdl Telescope extension registers and lists snippets', function()
  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { dirs = { fixture_dir }, builtin = false } }), 'config setup succeeds')

  local extension = telescope.extension()
  test.eq(type(extension.exports.snippets), 'function', 'the snippets export is available')

  with_stub(function(state)
    test.eq(telescope.register(), true, 'the extension registers with Telescope')
    test.eq(type(state.extension.exports.snippets), 'function', 'the registered extension exports snippets')
    test.eq(telescope.load(), true, 'the extension can be loaded')
    test.eq(state.loaded, 'strdl', 'the registered extension name is strdl')

    local result = telescope.pick({ bufnr = vim.api.nvim_get_current_buf() })
    test.eq(result, state, 'the stub picker is invoked')
    test.eq(state.found, true, 'the picker opens')

    local labels = {}
    for _, entry in ipairs(state.finder.results) do
      labels[#labels + 1] = snippets.format_item(entry)
    end
    test.eq(table.concat(labels, '|'), 'Alpha kick|Beta hat|gamma', 'snippets are listed in deterministic order')

    local item = state.finder.entry_maker(state.finder.results[1])
    test.eq(item.display, 'Alpha kick', 'finder display uses the snippet label')
    test.eq(item.ordinal, 'Alpha kick ' .. state.finder.results[1].path, 'finder ordinal includes path')
    test.eq(item.filename, state.finder.results[1].path, 'finder entry carries the snippet path')
  end)
end)

--- Telescope preview and mappings reuse the shared snippet actions.
test.run('the Telescope preview and mappings use shared snippet actions', function()
  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { dirs = { fixture_dir }, builtin = false } }), 'config setup succeeds')
  local entries = snippets.available({})

  with_stub(function(state)
    telescope.pick({ bufnr = vim.api.nvim_get_current_buf() })

    local preview_bufnr = vim.api.nvim_create_buf(false, true)
    state.previewer.define_preview({ state = { bufnr = preview_bufnr } }, { value = entries[1] })
    test.eq(vim.bo[preview_bufnr].filetype, 'strudel', 'preview uses the strudel filetype')
    test.eq(vim.api.nvim_buf_get_lines(preview_bufnr, 0, -1, true)[4], 'note("bd")', 'preview shares snippet content')

    test.eq(#state.maps, 2, 'two secondary mappings are installed')
    test.eq(state.maps[1].mode, 'i', 'insert mapping is insert-mode local')
    test.eq(state.maps[1].lhs, '<C-i>', 'insert mapping uses C-i')
    test.eq(state.maps[2].lhs, '<C-p>', 'preview mapping uses C-p')
    test.eq(type(state.default), 'function', 'default mapping is replaced')
  end)
end)

test.finish()
