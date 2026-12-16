--- Advisory terminal capability detection and backend selection for visual output.
--
-- Provides hints only: `vim.ui.img` is the sole presentation backend and does
-- not auto-detect the terminal. These hints exist for diagnostics and graceful
-- fallback, never to switch or implement a graphics protocol implicitly. The
-- `noop` backend is reported only when visuals are explicitly disabled or the
-- injected image API is unavailable.
---@module 'strdl.visualization.backends.capabilities'

local M = {}

-- Advisory detection only. vim.ui.img uses the Kitty graphics protocol and
-- does not auto-detect the terminal. These hints exist for diagnostics and
-- graceful fallback, never to switch or implement a protocol implicitly.
M.HINTS = { kitty = true, sixel = true, iterm2 = true, tmux = true }
M.KITTY_TERMINALS = { Ghostty = true, WezTerm = true }
M.SIXEL_TERMINALS = { foot = true, mlterm = true }

--- Case-insensitive substring check on a string value.
--
-- Returns false for non-string input; the needle is matched literally.
---@param text any Value to search; only strings are considered.
---@param needle string Literal substring to find.
---@return boolean True when `text` is a string containing `needle`.
---@private
local function contains(text, needle)
  return type(text) == 'string' and text:lower():find(needle, 1, true) ~= nil
end

--- Detect advisory terminal capability hints from an environment table.
--
-- Reads `TERM`, `TERM_PROGRAM`, `TMUX`, Kitty and iTerm2 variables. Detection
-- is advisory only: it never changes the configured backend. `tmux_passthrough`
-- stays nil because confirming it requires an external tmux query, which would
-- break local, deterministic gating. `hints.env_source` records whether `env`
-- was injected (tests) or taken from the process.
---@param opts table|nil Options: `env` injected environment table,
--   `kitty_method` selected Kitty presentation method.
---@return table<string,any> Capability hints with boolean kitty/sixel/iterm2/tmux
--   flags, `unicode_placeholders`, `kitty_method`, nil `tmux_passthrough` and `hints`.
---@see strdl.visualization.backends.capabilities.select
function M.detect(opts)
  opts = type(opts) == 'table' and opts or {}
  local env = type(opts.env) == 'table' and opts.env or vim.env
  local term = env.TERM or ''
  local program = env.TERM_PROGRAM or ''
  local tmux = env.TMUX ~= nil
  return {
    kitty = env.KITTY_WINDOW_ID ~= nil or env.KITTY_PID ~= nil
      or contains(term, 'kitty') or M.KITTY_TERMINALS[program] == true,
    sixel = contains(term, 'sixel') or M.SIXEL_TERMINALS[program] == true,
    iterm2 = env.ITERM_SESSION_ID ~= nil,
    tmux = tmux,
    -- tmux passthrough requires an external tmux query; deliberately unknown
    -- here so gating checks stay local and deterministic.
    tmux_passthrough = nil,
    unicode_placeholders = opts.kitty_method == 'unicode-placeholders',
    kitty_method = type(opts.kitty_method) == 'string' and opts.kitty_method or nil,
    hints = {
      env_source = type(opts.env) == 'table' and 'injected' or 'process',
    },
  }
end

-- Graceful fallback: terminal hints never replace the configured backend.
-- vim.ui.img remains the only presentation backend; 'noop' is reported only
-- when it is explicitly disabled or the injected API is unavailable.
--- Choose the visual presentation backend from configuration and hints.
--
-- Terminal hints never replace the configured backend: `vim.ui.img` is the
-- only presentation backend. The `noop` fallback is returned only when visuals
-- are explicitly disabled (`backend == false` or `enable == false`) or the
-- injected image API is reported unavailable. Otherwise the configured backend
-- is preserved with its Kitty method and hints for diagnostics.
---@param opts table|nil Options: `backend` (false disables), `enable` (false
--   disables), `api_available` (false forces noop), `kitty_method`, `env`.
---@param capabilities table|nil Precomputed hints from `detect`; recomputed
--   from `opts` when omitted.
---@return table Result with `backend` and `reason`, plus `kitty_method` and
--   `hints` for the selected backend.
---@see strdl.visualization.backends.capabilities.detect
function M.select(opts, capabilities)
  opts = type(opts) == 'table' and opts or {}
  local caps = capabilities or M.detect(opts)
  if opts.backend == false or opts.enable == false then
    return { backend = 'noop', reason = 'disabled' }
  end
  if opts.api_available == false then
    return { backend = 'noop', reason = 'vim.ui.img unavailable' }
  end
  return {
    backend = 'vim.ui.img',
    kitty_method = caps.kitty_method,
    reason = (caps.kitty or caps.sixel or caps.iterm2)
      and 'terminal hint available' or 'no terminal hint; configured backend preserved',
    hints = {
      kitty = caps.kitty, sixel = caps.sixel,
      iterm2 = caps.iterm2, tmux = caps.tmux,
    },
  }
end

return M
