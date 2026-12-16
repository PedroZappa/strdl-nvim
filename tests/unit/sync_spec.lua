--- Unit specs for coordinated group clocks in `strdl.sync`.
--
-- Covers group creation, bounded follower joins, coordinator-only clock
-- advancement, bounded drift correction and explicit leave/VimLeavePre
-- cleanup. Sessions are plain in-memory tables carrying only a name, so the
-- spec is deterministic and local with no runtime helper, browser or network.
---@module 'tests.unit.sync_spec'
local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local sync = require('strdl.sync')

--- Build a minimal in-memory session stub for sync groups.
--
-- Only the `name` field is needed because `strdl.sync` identifies sessions by
-- name; no runtime or helper is involved.
---@param name string Session name used as the identity key.
---@return table A session stub with a `name` field.
---@private
local function session(name)
  return { name = name }
end

sync.setup()

test.run('sync group creation and bounded joining', function()
  sync.shutdown()
  sync.setup()
  local coordinator = session('default')
  test.eq(sync.create('set', coordinator), true, 'group created')
  test.eq(sync.create('set', session('other')), false, 'duplicate name rejected')
  for index = 1, 8 do
    test.eq(sync.join(session('follower' .. index), 'set'), true, 'follower joined')
  end
  test.eq(sync.join(session('follower9'), 'set'), false, 'membership is bounded')
  test.eq(#sync.status().set.followers, 8, 'eight followers recorded')
end)

test.run('only the coordinator clock advances followers', function()
  local coordinator = session('default')
  local follower = session('follower1')
  test.eq(sync.update(follower, { params = { time = 9.5, phase = 0.5 } }), false,
    'follower cannot drive the group')
  test.eq(sync.update(coordinator, { params = { time = 3.75, phase = 0.75 } }), true,
    'coordinator clock accepted')
  test.eq(sync.time(follower), 3.75, 'follower reads shared time')
  test.eq(sync.phase(follower), 0.75, 'follower reads shared phase')
  test.eq(sync.time(session('unjoined')), nil, 'unjoined sessions stay independent')
end)

test.run('drift correction is bounded and explicit', function()
  local coordinator = session('default')
  test.eq(sync.correct(session('follower1'), 0.2), true, 'small drift accepted')
  test.eq(sync.correct(session('follower1'), 2), false, 'large drift rejected')
  test.eq(sync.status().set, nil, 'large drift disables the group')
  test.eq(sync.time(session('follower1')), nil, 'followers return to local time')
end)

test.run('leave and VimLeavePre clean up groups', function()
  local coordinator = session('c2')
  test.eq(sync.create('set2', coordinator), true, 'second group created')
  test.eq(sync.join(session('f2'), 'set2'), true, 'follower joined')
  test.eq(sync.leave(session('f2')), true, 'follower left')
  test.eq(#sync.status().set2.followers, 0, 'group has no followers')
  test.eq(sync.leave(coordinator), true, 'coordinator left')
  test.eq(sync.status().set2, nil, 'group destroyed')
  sync.create('set3', session('c3'))
  vim.api.nvim_exec_autocmds('VimLeavePre', {})
  test.eq(next(sync.status()), nil, 'VimLeavePre clears all groups')
  sync.setup()
end)

test.finish()
