local M = {}

local log = require('strdl.log')

local AUGROUP = 'strdl_sync'
local MAX_FOLLOWERS = 8
local MAX_DRIFT = 0.5

local groups = {}
local membership = {}
local setup_done = false

local function session_name(session)
  return type(session) == 'table' and type(session.name) == 'string' and session.name or nil
end

local function report(message, name)
  log.emit('warn', message, { kind = 'sync_error', group = name }, { session = name })
end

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

function M.time(session)
  local name = session_name(session)
  local group = name and groups[membership[name]] or nil
  if not group or not group.enabled or not group.clock then
    return nil
  end
  return group.clock.time
end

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

function M.shutdown()
  groups = {}
  membership = {}
  if setup_done then
    pcall(vim.api.nvim_del_augroup_by_name, AUGROUP)
    setup_done = false
  end
end

return M
