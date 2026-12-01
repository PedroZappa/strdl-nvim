local M = {}

local runtime = require('strdl.runtime')
local persistence = require('strdl.persistence')

M.persistence = persistence

function M.list()
  return runtime.sessions()
end

function M.get(name)
  return runtime.instance(name)
end

function M.start(name, opts)
  opts = type(opts) == 'table' and opts or {}
  opts.session = name or opts.session
  local api = require('strdl.api')
  return api.start and api.start(opts) or nil
end

function M.quit(name, opts)
  opts = type(opts) == 'table' and opts or {}
  local session = runtime.instance(name)
  if session and type(session.quit) == 'function' then
    return session:quit()
  end
  return false
end

function M.save(name, state)
  return persistence.save(name, state)
end

function M.load(name)
  return persistence.load(name)
end

return M