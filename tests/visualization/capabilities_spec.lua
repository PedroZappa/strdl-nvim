local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local viz = require('strdl.visualization')
local capabilities = viz.capabilities

test.run('capability hints come from injected terminal environment', function()
  local kitty = capabilities.detect({ env = { TERM = 'xterm-kitty', KITTY_WINDOW_ID = '1' } })
  test.eq(kitty.kitty, true, 'kitty window id is a hint')
  test.eq(kitty.sixel, false, 'kitty is not reported as sixel')
  test.eq(kitty.tmux, false, 'no tmux without TMUX')

  local ghostty = capabilities.detect({ env = { TERM_PROGRAM = 'Ghostty', TMUX = '/tmp/tmux.sock' } })
  test.eq(ghostty.kitty, true, 'Ghostty speaks the kitty protocol')
  test.eq(ghostty.tmux, true, 'tmux detected')
  test.eq(ghostty.tmux_passthrough, nil, 'passthrough is not probed')

  local sixel = capabilities.detect({ env = { TERM = 'foot-sixel' } })
  test.eq(sixel.sixel, true, 'sixel terminal name is a hint')
  test.eq(sixel.kitty, false, 'sixel is not reported as kitty')

  local iterm = capabilities.detect({ env = { ITERM_SESSION_ID = 'abc' } })
  test.eq(iterm.iterm2, true, 'iTerm2 session id is a hint')

  local plain = capabilities.detect({ env = { TERM = 'xterm-256color' } })
  test.eq(plain.kitty or plain.sixel or plain.iterm2, false, 'no protocol hint')
  test.eq(plain.hints.env_source, 'injected', 'env source recorded')
end)

test.run('unicode placeholders are explicit configuration, not a guess', function()
  local unset = capabilities.detect({ env = { TERM = 'xterm-kitty' } })
  test.eq(unset.unicode_placeholders, false, 'method not inferred from terminal')
  local configured = capabilities.detect({
    env = { TERM = 'xterm-kitty' }, kitty_method = 'unicode-placeholders',
  })
  test.eq(configured.unicode_placeholders, true, 'explicit method preserved')
  test.eq(configured.kitty_method, 'unicode-placeholders', 'method forwarded')
end)

test.run('backend selection falls back without switching protocols', function()
  local caps = capabilities.detect({ env = { TERM = 'xterm-kitty' },
    kitty_method = 'unicode-placeholders' })
  local selected = capabilities.select({ backend = 'image.nvim' }, caps)
  test.eq(selected.backend, 'image.nvim', 'configured backend preserved')
  test.eq(selected.kitty_method, 'unicode-placeholders', 'configured method preserved')
  test.eq(selected.reason, 'terminal hint available', 'hint reported')

  local plain_caps = capabilities.detect({ env = { TERM = 'xterm-256color' } })
  local plain = capabilities.select({}, plain_caps)
  test.eq(plain.backend, 'image.nvim', 'no hint does not force a switch')
  test.eq(plain.reason, 'no terminal hint; configured backend preserved', 'fallback reason')

  test.eq(capabilities.select({ enable = false }, caps).backend, 'noop', 'disabled mode')
  test.eq(capabilities.select({ api_available = false }, caps).reason,
    'image.nvim unavailable', 'unavailable backend reported')
  test.eq(capabilities.select({ backend = false }, caps).backend, 'noop', 'explicit noop')
end)

test.finish()
