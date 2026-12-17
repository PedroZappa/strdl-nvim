--- Regression spec for the sidebar's local-marker refresh on save.
--
-- Verifies that writing a trusted Strudel file refreshes the patterns tree so
-- git status markers appear without a manual refresh. Git output is faked and
-- no network, real LSP server or visible window is used.
---@module 'tests.unit.sidebar_save_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local workspace = require('strdl.workspace')
local sidebar = require('strdl.sidebar')
require('strdl.reference').setup({ path = root .. '/tests/fixtures/reference.json' })

test.run('saving a tracked pattern refreshes its local git marker', function()
  config.setup({ config_version = 1 })
  local base = '/tmp/strdl-save-refresh'
  local original_root = workspace.root
  local original_trusted = workspace.is_trusted
  local original_glob = vim.fn.glob
  local original_readable = vim.fn.filereadable
  local original_systemlist = vim.fn.systemlist
  local dirty = false
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { base .. '/top.strudel' } end)
  rawset(vim.fn, 'systemlist', function()
    return dirty and { ' M top.strudel' } or {}
  end)

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'patterns' })
  local win = sidebar.open()
  test.ok(win ~= nil, 'sidebar opened')

  --- Report whether the rendered pattern row carries a modified marker.
  ---@return boolean True when top.strudel shows [M].
  ---@private
  local function marked()
    for _, line in ipairs(sidebar.build()) do
      if line:find('top.strudel', 1, true) and line:find('[M]', 1, true) then
        return true
      end
    end
    return false
  end
  test.eq(marked(), false, 'a clean file has no marker')

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(buf, base .. '/top.strudel')
  dirty = true
  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = buf })
  test.eq(marked(), true, 'a save refreshes the modified marker')

  -- Git status is re-read on every save, so a later clean status must remove a
  -- marker left by an earlier write rather than leaving stale git info.
  dirty = false
  vim.api.nvim_exec_autocmds('BufWritePost', { buffer = buf })
  test.eq(marked(), false, 'a subsequent save clears the stale marker')

  sidebar.close()
  vim.api.nvim_buf_delete(buf, { force = true })
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  vim.fn.systemlist = original_systemlist
  workspace.is_trusted = original_trusted
  workspace.root = original_root
  config.setup({ config_version = 1 })
end)

test.finish()
