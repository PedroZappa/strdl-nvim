local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local snippets = require('strdl.snippets')
local telescope = require('strdl.telescope')
local telescope_stub = require('tests.harness.telescope_stub')
local ui_select = require('tests.harness.ui_select')

local fixture_dir = vim.fs.joinpath(root, 'tests/fixtures/snippets')

local function replace(tbl, key, value)
  local original = tbl[key]
  tbl[key] = value
  return function()
    tbl[key] = original
  end
end

local function no_eval()
  return replace(runtime, 'instance', function()
    return { evaluate = function()
      error('snippet pick must not evaluate')
    end }
  end)
end

test.run('the Telescope default action opens a new buffer without evaluating', function()
  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { dirs = { fixture_dir } } }), 'config setup succeeds')
  local entry = snippets.available({})[1]
  local attached_clients = {}
  local restore_eval = no_eval()
  local restore_get_clients = replace(vim.lsp, 'get_clients', function()
    return { { id = 42, config = { filetypes = { 'strudel' } } } }
  end)
  local restore_attach = replace(vim.lsp, 'buf_attach_client', function(bufnr, client_id)
    attached_clients[#attached_clients + 1] = { bufnr = bufnr, id = client_id }
  end)

  local state = telescope_stub.install()
  local ok, err = pcall(function()
    telescope.pick({ bufnr = vim.api.nvim_get_current_buf() })
    state.selected = { value = entry }
    state.default(101)
  end)
  telescope_stub.restore(state)
  restore_attach()
  restore_get_clients()
  restore_eval()
  test.ok(ok, err or 'Telescope default action completes')

  local opened
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(bufnr) == entry.path then
      opened = bufnr
      break
    end
  end
  test.ok(opened ~= nil, 'the default action opens a new buffer')
  test.eq(vim.bo[opened].filetype, 'strudel', 'the new buffer has the strudel filetype')
  test.eq(vim.api.nvim_buf_get_lines(opened, 0, -1, true)[4], 'note("bd")', 'the new buffer contains the snippet')
  test.eq(attached_clients[1].bufnr, opened, 'the new buffer receives LSP attach')
end)

test.run('the fallback insert action edits one undo block without evaluating', function()
  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { dirs = { fixture_dir } } }), 'config setup succeeds')
  local entry = snippets.available({})[1]
  local source = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(source, 'fallback-source.strudel')
  vim.api.nvim_buf_set_lines(source, 0, -1, false, { 'before', 'after' })
  vim.api.nvim_set_current_buf(source)
  vim.api.nvim_win_set_cursor(vim.fn.win_findbuf(source)[1], { 2, 0 })
  vim.bo[source].undolevels = vim.bo[source].undolevels

  local state = ui_select.install(function(items, _, call)
    if call == 1 then
      for _, action in ipairs(items) do
        if action.action == 'insert_at_cursor' then
          return action
        end
      end
    end
    return call == 2 and entry or nil
  end)
  local restore_eval = no_eval()
  local ok, err = pcall(function()
    test.eq(snippets.fallback_pick({ bufnr = source }), true, 'fallback picker opens')
  end)
  restore_eval()
  ui_select.restore(state)
  test.ok(ok, err or 'fallback insert action completes')

  local lines = vim.api.nvim_buf_get_lines(source, 0, -1, true)
  test.eq(lines[2], '// @strdl title: Alpha kick', 'the snippet is inserted at the cursor')
  test.eq(lines[#lines], 'after', 'unrelated lines are preserved')
  vim.cmd('normal! u')
  lines = vim.api.nvim_buf_get_lines(source, 0, -1, true)
  test.eq(table.concat(lines, '|'), 'before|after', 'one undo restores the source buffer')
end)

test.run('the fallback preview action leaves the source buffer unchanged', function()
  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { dirs = { fixture_dir } } }), 'config setup succeeds')
  local entry = snippets.available({})[2]
  local source = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_lines(source, 0, -1, false, { 'unchanged' })
  local changedtick = vim.api.nvim_buf_get_changedtick(source)

  local state = ui_select.install(function(items, _, call)
    if call == 1 then
      for _, action in ipairs(items) do
        if action.action == 'preview_only' then
          return action
        end
      end
    end
    return call == 2 and entry or nil
  end)
  local restore_eval = no_eval()
  local ok, err = pcall(function()
    test.eq(snippets.fallback_pick({ bufnr = source }), true, 'fallback picker opens')
  end)
  restore_eval()
  ui_select.restore(state)
  test.ok(ok, err or 'fallback preview action completes')

  test.eq(vim.api.nvim_buf_get_changedtick(source), changedtick, 'preview does not change the source buffer')

  local preview
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(bufnr)
    if name:find('snippet-preview', 1, true) then
      preview = bufnr
      break
    end
  end
  test.ok(preview ~= nil, 'preview opens its own buffer')
  test.eq(vim.bo[preview].filetype, 'strudel', 'preview buffer is syntax highlighted')
end)

test.finish()
