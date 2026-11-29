local M = {}

local image = require('strdl.visual.image')

local HELPER_METHOD = 'visual.snapshot'
local FALLBACK_CODES = { method_not_found = true, snapshot_unavailable = true }

function M.helper(session, params)
  local result, err, completed
  if type(session) ~= 'table' or type(session.control) ~= 'function' then
    return nil, nil, false
  end

  local ok, call_err = pcall(session.control, session, HELPER_METHOD, { params }, function(control_err, value)
    completed = true
    err = control_err
    result = value
  end)
  if not ok then
    return nil, { code = 'control_failed', message = tostring(call_err) }, true
  end
  return result, err, completed == true
end

function M.fallback(frame, path, source, window)
  local result, err = image.snapshot(frame, path, { source = source, window = window })
  if not result then
    return nil, err
  end
  result.source = source
  result.window = window
  result.helper = nil
  return result, nil
end

function M.should_fallback(err)
  return type(err) == 'table' and FALLBACK_CODES[err.code] == true
end

return M
