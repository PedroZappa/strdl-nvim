--- Fake `vim.ui.select` for deterministic picker-fallback tests.
--
-- Mirrors the fallback picker contract from `docs/PLUGIN_SKELETON.md`: the
-- shared picker uses `vim.ui.select` when Telescope is unavailable, and this
-- stub replaces it with a handler-driven implementation that records each
-- call's items and options and immediately invokes `on_choice` with the
-- handler's selection. `restore` reinstates the original function.
---@module 'tests.harness.ui_select'

local M = {}

--- Replace `vim.ui.select` with a handler-driven fake.
---@param handler callback Called as `(items, opts, call_count)` and expected
--   to return the chosen item passed to `on_choice`.
---@return table State with a `calls` record list and the `original` function.
---@note Mutates the global `vim.ui.select`; pair with `M.restore`.
function M.install(handler)
  local state = { calls = {}, original = vim.ui.select }
  rawset(vim.ui, 'select', function(items, opts, on_choice)
    state.calls[#state.calls + 1] = { items = items, opts = opts }
    local choice = handler(items, opts, #state.calls)
    on_choice(choice)
  end)
  return state
end

--- Reinstate the original `vim.ui.select` captured by `install`.
---@param state table|nil State returned by `install`; nil or a state without
--   an `original` function is a no-op.
---@note Mutates the global `vim.ui.select`.
---@return nil Nothing; the function acts through side effects.
function M.restore(state)
  if state and state.original then
    vim.ui.select = state.original
  end
end

return M
