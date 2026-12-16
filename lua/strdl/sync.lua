--- Runtime session synchronisation groups for strdl.nvim.
--
-- Tracks one coordinator session and up to eight follower sessions per group,
-- advances a shared clock only from coordinator runtime events, and checks
-- reported drift. Groups are cleaned up on `VimLeavePre` and can be torn down
-- explicitly with `shutdown`.
---@module 'strdl.sync'

local M = {}

local log = require('strdl.log')

local AUGROUP = 'strdl_sync'
local MAX_FOLLOWERS = 8
local MAX_DRIFT = 0.5

local groups = {}
local membership = {}
local setup_done = false

--- Read a session's name when it is a string.
---@param session any Candidate session object.
---@return string|nil The session name, or nil when unavailable.
---@private
local function session_name(session)
  return type(session) == 'table' and type(session.name) == 'string' and session.name or nil
end

--- Emit a synchronisation warning to the log ring.
---@param message string Warning text.
---@param name string|nil Group name used as log context.
---@return nil
---@private
local function report(message, name)
  log.emit('warn', message, { kind = 'sync_error', group = name }, { session = name })
end

--- Initialise synchronisation state once.
--
-- Creates the `strdl_sync` augroup and a `VimLeavePre` autocmd that shuts all
-- groups down. Repeated calls return true without re-registering autocmds.
---@return boolean `true` when setup is complete.
function M.setup()
  if setup_done then
    return true
  end
  setup_done = true
  vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = AUGROUP,
    callback = function()
      M.shutdown()
    end,
    desc = 'strdl.nvim sync group cleanup',
  })
  return true
end

--- Create a named sync group owned by a coordinator session.
--
-- Rejects empty names, sessions without a string name and duplicate group
-- names. The coordinator becomes a member of the new group.
---@param name string Unique group name.
---@param session any Coordinator session.
---@return boolean True when the group was created.
---@note A session may belong to only one group at a time.
function M.create(name, session)
  local owner = session_name(session)
  if type(name) ~= 'string' or name == '' or not owner or groups[name] then
    return false
  end
  groups[name] = {
    name = name,
    coordinator = session,
    followers = {},
    clock = nil,
    enabled = true,
  }
  membership[owner] = name
  return true
end

--- Add a follower session to an existing enabled group.
--
-- Rejects sessions without a name, unknown or disabled groups, sessions already
-- in any group, the coordinator itself and duplicate followers. Groups are
-- capped at `MAX_FOLLOWERS`.
---@param session any Follower session.
---@param name string Target group name.
---@return boolean True when the follower joined.
---@note An over-capacity join is logged and rejected without changing state.
function M.join(session, name)
  local follower = session_name(session)
  local group = type(name) == 'string' and groups[name] or nil
  if not follower or not group or not group.enabled or membership[follower] then
    return false
  end
  if group.followers[follower] or group.coordinator.name == follower then
    return false
  end
  if vim.tbl_count(group.followers) >= MAX_FOLLOWERS then
    report('sync group is full: ' .. name, name)
    return false
  end
  group.followers[follower] = { session = session, offset = 0 }
  membership[follower] = name
  return true
end

--- Remove a session from its sync group.
--
-- Removing the coordinator dissolves the whole group and clears every
-- follower's membership. Removing a follower only drops that member.
---@param session any Session to remove.
---@return boolean True when a membership was removed.
function M.leave(session)
  local name = session_name(session)
  if not name or not membership[name] then
    return false
  end
  local group = groups[membership[name]]
  membership[name] = nil
  if not group then
    return false
  end
  if group.coordinator.name == name then
    for follower in pairs(group.followers) do
      membership[follower] = nil
    end
    group.followers = {}
    group.enabled = false
    groups[group.name] = nil
    return true
  end
  group.followers[name] = nil
  return true
end

-- Only the coordinator's runtime clock advances a group.
--- Advance a group's shared clock from a coordinator runtime event.
--
-- Only the coordinator may advance the clock. Requires a numeric
-- `event.params.time`; `phase` falls back to the fractional part of `time`.
-- Each accepted update increments the clock sequence and records the owner.
---@param session any Coordinator session.
---@param event table|nil Runtime event carrying `params.time`/`params.phase`.
---@return boolean True when the clock was updated.
---@note Followers cannot advance the clock.
function M.update(session, event)
  local name = session_name(session)
  if not name or not membership[name] then
    return false
  end
  local group = groups[membership[name]]
  if not group or not group.enabled or group.coordinator.name ~= name then
    return false
  end
  local params = type(event) == 'table' and event.params or nil
  local time = params and params.time
  if type(time) ~= 'number' then
    return false
  end
  local phase = params.phase
  if type(phase) ~= 'number' then
    phase = time - math.floor(time)
  end
  group.clock = {
    epoch = group.clock and group.clock.epoch or math.floor(time),
    time = time,
    phase = phase,
    seq = (group.clock and group.clock.seq or 0) + 1,
    owner = name,
  }
  return true
end

--- Read the shared clock time for a member's group.
---@param session any Member session.
---@return number|nil The current clock time, or nil when no enabled clock exists.
function M.time(session)
  local name = session_name(session)
  local group = name and groups[membership[name]] or nil
  if not group or not group.enabled or not group.clock then
    return nil
  end
  return group.clock.time
end

--- Read the shared clock phase for a member's group.
---@param session any Member session.
---@return number|nil The current phase, or nil when no enabled clock exists.
function M.phase(session)
  local name = session_name(session)
  local group = name and groups[membership[name]] or nil
  if not group or not group.enabled or not group.clock then
    return nil
  end
  return group.clock.phase
end

-- Followers report local drift; excessive drift disables the group instead of
-- forcing a visible phase jump.
--- Validate a reported drift against the allowed bound.
--
-- Drift that is not a number or exceeds `MAX_DRIFT` logs a sync error and
-- dissolves the group via `leave`, avoiding a visible phase jump.
---@param session any Reporting session.
---@param drift number Reported drift magnitude.
---@return boolean False when drift is invalid or out of bounds.
---@see strdl.sync.leave
function M.correct(session, drift)
  if type(drift) ~= 'number' or math.abs(drift) > MAX_DRIFT then
    local name = session_name(session)
    local group = name and groups[membership[name]] or nil
    if group then
      report('sync drift exceeded bound', group.name)
      M.leave(group.coordinator)
    end
    return false
  end
  return true
end

--- Return a snapshot of all sync groups.
--
-- Each entry contains the coordinator name, sorted follower names, enabled flag
-- and a deep copy of the clock when present. Read-only.
---@return table<string,table> Group snapshots keyed by group name.
function M.status()
  local result = {}
  for name, group in pairs(groups) do
    result[name] = {
      coordinator = group.coordinator.name,
      followers = vim.tbl_keys(group.followers),
      enabled = group.enabled,
      clock = group.clock and vim.deepcopy(group.clock) or nil,
    }
    table.sort(result[name].followers)
  end
  return result
end

--- Tear down all synchronisation state.
--
-- Clears groups and memberships, deletes the augroup when it was installed and
-- resets the setup guard. Called from `VimLeavePre` and safe to repeat.
---@return nil
function M.shutdown()
  groups = {}
  membership = {}
  if setup_done then
    pcall(vim.api.nvim_del_augroup_by_name, AUGROUP)
    setup_done = false
  end
end

return M
