local M = {}

-- Advisory detection only. image.nvim selects its backend and kitty_method
-- from user configuration; it does not auto-detect the terminal. These hints
-- exist for diagnostics and graceful fallback, never to install, switch, or
-- implement a graphics protocol implicitly.
M.HINTS = { kitty = true, sixel = true, iterm2 = true, tmux = true }
M.KITTY_TERMINALS = { Ghostty = true, WezTerm = true }
M.SIXEL_TERMINALS = { foot = true, mlterm = true }

local function contains(text, needle)
  return type(text) == 'string' and text:lower():find(needle, 1, true) ~= nil
end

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
-- image.nvim remains the only presentation backend; 'noop' is reported only
-- when it is explicitly disabled or the injected API is unavailable.
function M.select(opts, capabilities)
  opts = type(opts) == 'table' and opts or {}
  local caps = capabilities or M.detect(opts)
  if opts.backend == false or opts.enable == false then
    return { backend = 'noop', reason = 'disabled' }
  end
  if opts.api_available == false then
    return { backend = 'noop', reason = 'image.nvim unavailable' }
  end
  return {
    backend = 'image.nvim',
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
