local M = {}

function M.install(handler)
  local state = { calls = {}, original = vim.ui.select }
  vim.ui.select = function(items, opts, on_choice)
    state.calls[#state.calls + 1] = { items = items, opts = opts }
    local choice = handler(items, opts, #state.calls)
    on_choice(choice)
  end
  return state
end

function M.restore(state)
  if state and state.original then
    vim.ui.select = state.original
  end
end

return M
