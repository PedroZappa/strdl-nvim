local M = {}

-- Runtime helpers deliver responses and events from Neovim's fast event
-- context, where vim.notify (nvim_echo) is not permitted. Defer to the main
-- loop in that case and never let a notification break a control callback.
function M.safe(message, level, opts)
  local function fire()
    pcall(vim.notify, message, level or vim.log.levels.WARN, opts or {})
  end
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fire)
  else
    fire()
  end
end

return M
