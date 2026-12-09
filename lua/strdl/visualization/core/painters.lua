local M = {}

function M.new()
  return { entries = {}, order = 0 }
end

function M.register(state, id, callback, opts)
  if type(id) ~= 'string' or id == '' or type(callback) ~= 'function' then
    return false, 'invalid_painter'
  end
  if state.entries[id] then
    return false, 'duplicate_painter'
  end
  opts = type(opts) == 'table' and opts or {}
  state.order = state.order + 1
  state.entries[id] = {
    id = id,
    callback = callback,
    priority = tonumber(opts.priority) or 0,
    enabled = opts.enabled ~= false,
    order = state.order,
  }
  return true, nil
end

function M.unregister(state, id)
  if not state.entries[id] then
    return false
  end
  state.entries[id] = nil
  return true
end

function M.enable(state, id, enabled)
  local entry = state.entries[id]
  if not entry then
    return false
  end
  entry.enabled = enabled ~= false
  return true
end

function M.collect(state)
  local out = {}
  for _, entry in pairs(state.entries) do
    if entry.enabled then
      out[#out + 1] = entry
    end
  end
  table.sort(out, function(a, b)
    if a.priority ~= b.priority then
      return a.priority > b.priority
    end
    if a.order ~= b.order then
      return a.order < b.order
    end
    return a.id < b.id
  end)
  return out
end

function M.clear(state)
  state.entries = {}
  state.order = 0
  return state
end

function M.status(state)
  local enabled = 0
  for _, entry in pairs(state.entries) do
    if entry.enabled then
      enabled = enabled + 1
    end
  end
  return { registered = vim.tbl_count(state.entries), enabled = enabled }
end

return M
