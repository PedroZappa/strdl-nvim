--- Registry of visual painters and their draw ordering.
--
-- Painters are named callbacks that consume a shared event payload and return
-- backend-agnostic frame output. `collect` returns enabled painters ordered by
-- descending priority, then registration order, then id, giving deterministic
-- draw order. The registry holds only data and callbacks: it performs no
-- rendering and touches no Neovim state.
---@module 'strdl.visualization.core.painters'

local M = {}

--- Create an empty painter registry.
---@return table Registry state with `entries` and a zeroed `order` counter.
function M.new()
  return { entries = {}, order = 0 }
end

--- Register a named painter callback.
--
-- Rejects an empty/non-string id, a non-function callback and duplicate ids.
-- `opts.priority` sets draw priority (default 0) and `opts.enabled == false`
-- registers the painter disabled. Registration order is recorded for stable
-- tie-breaking.
---@param state table Registry state from `new`.
---@param id string Non-empty painter identifier.
---@param callback callback Called with the shared frame payload.
---@param opts table|nil Options: `priority`, `enabled`.
---@return boolean True when registered, false otherwise.
---@return string|nil Error reason: `invalid_painter` or `duplicate_painter`.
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

--- Remove a painter by id.
---@param state table Registry state from `new`.
---@param id string Painter identifier.
---@return boolean True when a painter was removed, false for an unknown id.
function M.unregister(state, id)
  if not state.entries[id] then
    return false
  end
  state.entries[id] = nil
  return true
end

--- Enable or disable a registered painter.
--
-- Any value other than `false` enables the painter; unknown ids are ignored.
---@param state table Registry state from `new`.
---@param id string Painter identifier.
---@param enabled any False disables, anything else enables.
---@return boolean True when the painter exists, false otherwise.
function M.enable(state, id, enabled)
  local entry = state.entries[id]
  if not entry then
    return false
  end
  entry.enabled = enabled ~= false
  return true
end

--- Return enabled painters in deterministic draw order.
--
-- Sorts by descending `priority`, then ascending registration order, then
-- ascending `id`, so iteration order never leaks into frame output.
---@param state table Registry state from `new`.
---@return table[] Enabled entries with `id`, `callback`, `priority`, `enabled`
--   and `order`.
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

--- Remove all painters and reset the registration counter.
---@param state table Registry state from `new`.
---@return table The same registry state.
function M.clear(state)
  state.entries = {}
  state.order = 0
  return state
end

--- Return a read-only diagnostic snapshot of the registry.
---@param state table Registry state from `new`.
---@return table Status with `registered` and `enabled` counts.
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
