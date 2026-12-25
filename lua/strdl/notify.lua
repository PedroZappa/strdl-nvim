--- Context-aware user notifications for strdl.nvim.
--
-- Runtime helpers deliver responses and events from Neovim's fast event
-- context, where `vim.notify` (`nvim_echo`) is not permitted. This module
-- defers such notifications to the main loop and isolates the caller from
-- notification failures. It emits no telemetry.
---@module 'strdl.notify'

local M = {}

-- Runtime helpers deliver responses and events from Neovim's fast event
-- context, where vim.notify (nvim_echo) is not permitted. Defer to the main
-- loop in that case and never let a notification break a control callback.
--- Emit a user notification safely from any event context.
--
-- Defers `vim.notify` to the main loop when called from Neovim's fast event
-- context, where `nvim_echo` is forbidden, and wraps the call in `pcall` so a
-- notification failure never propagates into a runtime control callback.
---@param message string|any Text to display.
---@param level number|nil Vim log level; defaults to `vim.log.levels.WARN`.
---@param opts table|nil Options forwarded verbatim to `vim.notify`.
---@return nil Nothing; the function acts through side effects.
function M.safe(message, level, opts)
  --- Perform the guarded notification call.
  --
  -- Wraps `vim.notify` in `pcall` so notification errors never escape.
  ---@private
  local function fire()
    pcall(vim.notify, message, level or vim.log.levels.WARN, opts or {})
  end
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fire)
  else
    fire()
  end
end

--- Emit a user-visible warning with the plugin title from any event context.
---
---@param message string|any Text to display.
---@return nil Nothing; the notification is emitted as a side effect.
function M.warn(message)
  M.safe(message, vim.log.levels.WARN, { title = 'strdl.nvim' })
end

--- Emit a user-visible error with the plugin title from any event context.
---
---@param message string|any Text to display.
---@return nil Nothing; the notification is emitted as a side effect.
function M.error(message)
  M.safe(message, vim.log.levels.ERROR, { title = 'strdl.nvim' })
end

return M
