--- Configuration schema, defaults, migration and validation specs.
--
-- Covers the canonical `config_version = 1` defaults, in-memory migration of
-- legacy keys, validation of eval/ui/snippet/workspace values, autoplay
-- consent rejection, LSP settings whitelisting and validated `config.set`
-- session edits. Deterministic and local: notifications are captured in
-- process and no real LSP, browser, network, or visible window is involved.
---@module 'tests.unit.config_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')

local notices = {}
local original_notify = vim.notify
--- Capture notifications emitted during configuration scenarios.
--
-- Replaces `vim.notify` globally to record message, level and options in the
-- module-local `notices` list; the original is restored after the spec.
---@param message any Notification text, coerced with `tostring`.
---@param level number|nil Vim log level.
---@param opts table|nil Notification options.
---@return nil Nothing; the notification is only recorded.
---@private
rawset(vim, 'notify', function(message, level, opts)
  notices[#notices + 1] = { message = tostring(message), level = level, opts = opts }
end)

test.run('config defaults are canonical', function()
  local ok, cfg = config.setup({})
  test.ok(ok, 'default config should be valid')
  test.eq(cfg.config_version, 1, 'config_version')
  test.eq(config.PROTOCOL_VERSION, 'strdl/1', 'protocol version')
  test.eq(cfg.runtime.engine.autoplay_gesture, false, 'autoplay default')
  test.eq(cfg.visual.inline.image_backend, 'vim.ui.img', 'draw pixels are the default when available')
  test.eq(cfg.runtime.timeout_ms, 10000, 'evaluate RPC timeout allows real widget captures')
  test.eq(cfg.runtime.eval.auto_eval_mode, 'refresh_only', 'auto eval mode')
  test.eq(cfg.runtime.eval.on_save, true, 'save eval is on by default')
  test.eq(cfg.runtime.eval.in_flight, 'latest', 'in-flight policy')
  test.eq(cfg.runtime.eval.debounce_ms, 250, 'eval debounce')
  test.eq(cfg.runtime.eval.fragment_context, 'definitions', 'fragment context')
  test.eq(cfg.runtime.eval.should_hush.buffer, true, 'buffer hush policy')
  test.eq(cfg.runtime.eval.should_hush.fragment, false, 'fragment hush policy')
  test.eq(cfg.runtime.history.max_entries, 200, 'history cap')
  test.eq(cfg.visual.source_highlight.fps, 30, 'source highlight update rate')
  test.eq(cfg.visual.source_highlight.max_entries, 256, 'source highlight entry cap')
  test.eq(cfg.visual.image.fps, 12, 'inline frame rate')
  test.eq(cfg.visual.image.max_frame_bytes, 1048576, 'inline frame byte cap')
  test.eq(cfg.keymaps.enable, true, 'keymaps enabled by default')
  test.eq(cfg.ui.statusline, true, 'statusline enabled by default')
  test.eq(cfg.ui.eval_marks, true, 'eval marks enabled by default')
  test.eq(cfg.ui.eval_mark_ttl_ms, 1500, 'eval mark TTL')
  test.eq(cfg.ui.logs, 'quickfix', 'log destination')
  test.eq(cfg.editor.mcp.enable, false, 'MCP client is off by default')
  test.eq(cfg.editor.mcp.command, false, 'MCP command is unset by default')
  test.eq(cfg.editor.mcp.timeout_ms, 5000, 'MCP request timeout default')
  test.eq(cfg.parser.auto_install, false, 'parser auto-install default')
  test.eq(cfg.workspace.config_file, '.strdl/config.json', 'project config file default')
  test.eq(cfg.workspace.sample_root, 'samples', 'local sample root default')
  test.eq(cfg.workspace.store_state, true, 'workspace state storage default')
  test.eq(cfg.snippets.trust_external, 'warn', 'external snippet trust default')
end)

test.run('MCP config requires a command when enabled', function()
  local ok, errs = config.setup({ editor = { mcp = { enable = true } } })
  test.eq(ok, false, 'enabling MCP without a command is rejected')
  test.ok(vim.tbl_contains(errs, 'editor.mcp.command is required when editor.mcp.enable is true'),
    'the error names the missing command')
  ok, errs = config.setup({ editor = { mcp = { timeout_ms = 0 } } })
  test.eq(ok, false, 'a non-positive MCP timeout is rejected')
  ok, _ = config.setup({
    editor = { mcp = { enable = true, command = '/fake/strudel-mcp', timeout_ms = 250 } },
  })
  test.eq(ok, true, 'a configured MCP client is valid')
end)

test.run('legacy config keys migrate in memory', function()
  local ok, cfg = config.setup({
    runtime = {
      auto_eval_debounce_ms = 99,
      eval = { max_entries = 12 },
    },
    visual = {
      targets = { 'native' },
      source = 'draw',
      image = { target = 'focus' },
      native = { style = 'step-grid' },
    },
    parser = { name = 'strudel', filetypes = { 'strudel', 'strdl' }, install = 'auto' },
    keymaps = { references = 'gr' },
  })
  test.ok(ok, 'migrated config should be valid')
  test.eq(cfg.runtime.eval.debounce_ms, 99, 'debounce migration')
  test.eq(cfg.runtime.history.max_entries, 12, 'history migration')
  test.eq(cfg.visual.sources, nil, 'retired visual source registry is ignored')
  test.eq(cfg.visual.default_source, nil, 'retired default source is ignored')
  test.eq(cfg.visual.layout, nil, 'retired visual layout is ignored')
  test.eq(cfg.visual.native, nil, 'retired native renderer config is ignored')
  test.eq(cfg.parser.language, 'strudel', 'parser language migration')
  test.eq(cfg.extensions[1], 'strudel', 'parser filetypes migration')
  test.eq(cfg.parser.auto_install, true, 'parser install migration')
  test.eq(cfg.keymaps.references, nil, 'bare gr mapping removed')
  test.ok(#notices > 0, 'migrations produce non-modal notices')
end)

test.run('eval and ui config values are validated', function()
  notices = {}
  local ok, errs = config.setup({
    ui = { logs = 'invalid' },
    runtime = { eval = { fragment_context = 'invalid', on_save = 'yes' } },
  })
  test.eq(ok, false, 'invalid eval/ui values are rejected')
  test.ok(#errs >= 3, 'each invalid value is reported')
  test.eq(config.get(), nil, 'invalid config is not published')
end)

test.run('snippet directories are validated', function()
  notices = {}
  local ok, errs = config.setup({ snippets = { dirs = { '~/snippets', 42 } } })
  test.eq(ok, false, 'invalid snippet dirs are rejected')
  test.ok(#errs == 1, 'one snippet dir error is reported')
  test.ok(errs[1]:find('non%-empty strings') ~= nil, 'error explains the dir requirement')
  test.eq(config.get(), nil, 'invalid config is not published')

  local valid_ok, valid_cfg = config.setup({ snippets = { dirs = { '~/snippets' } } })
  test.eq(valid_ok, true, 'valid snippet dirs are accepted')
  test.eq(type(valid_cfg), 'table', 'valid config is published')
  test.eq(valid_cfg.snippets.dirs[1], '~/snippets', 'valid snippet dir is retained')
  test.eq(valid_cfg.snippets.builtin, true, 'shipped snippets are enabled by default')

  local bad_ok, bad_errs = config.setup({ snippets = { builtin = 'yes' } })
  test.eq(bad_ok, false, 'non-boolean builtin option is rejected')
  test.ok(bad_errs[1]:find('builtin', 1, true) ~= nil, 'error names the builtin option')
end)

test.run('workspace config values are validated', function()
  notices = {}
  local ok, errs = config.setup({
    workspace = { config_file = '', sample_root = '', store_state = 'yes' },
  })
  test.eq(ok, false, 'invalid workspace values are rejected')
  test.eq(#errs, 3, 'all invalid workspace fields are reported')
  test.eq(config.get(), nil, 'invalid config is not published')
end)

test.run('legacy autoplay true is rejected', function()
  notices = {}
  local ok, errs = config.setup({ runtime = { engine = { autoplay_gesture = true } } })
  test.eq(ok, false, 'autoplay true must be rejected')
  test.ok(#errs == 1, 'expected exactly one rejection error')
  test.ok(errs[1]:find('rejected') ~= nil, 'error explains rejection')
  test.eq(config.get(), nil, 'invalid config is not published')
end)

test.run('unknown keys are dropped and LSP settings are whitelisted', function()
  local ok, cfg = config.setup({
    unknown_key = true,
    lsp = { settings = { strudelLsp = { diagnostics = { enabled = false, bogus = 1 }, extra = true } } },
  })
  test.ok(ok, 'config should remain valid')
  test.eq(cfg.unknown_key, nil, 'unknown key dropped')
  local settings = config.lsp_settings()
  test.eq(settings.strudelLsp.diagnostics.enabled, false, 'allowed diagnostics setting kept')
  test.eq(settings.strudelLsp.diagnostics.bogus, nil, 'unknown diagnostics setting dropped')
  test.eq(settings.strudelLsp.extra, nil, 'unknown LSP namespace dropped')
end)

test.run('config.set applies validated session-only edits', function()
  test.ok(config.setup({}), 'config setup succeeds')
  test.eq(config.get().visual.enable, false, 'visuals are audio-only by default')
  local ok, err = config.set('reference.sidebar.width', 58)
  test.eq(ok, true, 'valid width is accepted')
  test.eq(config.get().reference.sidebar.width, 58, 'width is updated')
  test.eq(config.set('reference.sidebar.width', 4), false, 'invalid width is rejected')
  test.eq(config.get().reference.sidebar.width, 58, 'invalid edit leaves config unchanged')
  test.eq(config.set('config_version', 2), false, 'readonly paths are refused')
  test.eq(config.set('runtime.audio.max_polyphony', 128), true, 'audio knobs are settable')
  test.eq(config.get().runtime.audio.max_polyphony, 128, 'polyphony is updated')
  test.eq(config.set('runtime.audio.max_polyphony', 0), false, 'invalid polyphony is rejected')
  test.eq(config.get().runtime.audio.max_polyphony, 128, 'invalid audio edit leaves config unchanged')
  test.eq(config.set('runtime.audio.multi_channel_orbits', true), true, 'orbit toggle is settable')
  test.eq(config.set('runtime.audio.audio_device_name', false), true, 'device name may be cleared')
  test.eq(config.set('runtime.audio.gain', 0.5), false, 'unmapped audio keys stay read-only')
  config.setup({})
end)

test.run('hidden Chromium launch options obey the R-126 policy', function()
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { url = 'http://127.0.0.1:8765/page', launch_args = { '--enable-webgl' } },
  } }), true, 'loopback URL and safe launch args are accepted')
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { url = 'https://example.com/strudel' },
  } }), false, 'external URL is rejected')
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { launch_args = { '--remote-debugging-port=9222' } },
  } }), false, 'CDP flag is rejected')
  for _, url in ipairs({
    'http://localhost@evil.test/',
    'http://localhost?x=1',
    'http://127.0.0.1:99999/',
    'http://localhost:80:90/',
  }) do
    test.eq(config.setup({ config_version = 1, runtime = { engine = { url = url } } }),
      false, 'loopback validator rejects ' .. url)
  end
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { launch_args = { '--no-sandbox' } },
  } }), false, 'sandbox-weakening flag is rejected')
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { cdp_port = 9222 },
  } }), false, 'nonzero inert cdp_port is rejected')
  local errors = table.concat(config.errors(), '\n')
  test.ok(errors:find('R%-126', 1, false) ~= nil, 'errors cite the R-126 policy')
  config.setup({ config_version = 1 })
end)

test.run('feed_strudel parity is opt-in and validated', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().runtime.engine.feed_strudel, false,
    'Hydra feedStrudel parity is off by default')
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { feed_strudel = true },
  } }), true, 'feed_strudel can be enabled')
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { feed_strudel = 'yes' },
  } }), false, 'non-boolean feed_strudel is rejected')
  config.setup({ config_version = 1 })
end)

test.run('user-supplied soundfont directory is opt-in and validated', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().runtime.engine.soundfonts.enable, false,
    'soundfonts are disabled by default')
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { soundfonts = { enable = true, dir = '/tmp/sf2' } },
  } }), true, 'explicit local soundfont directory is accepted')
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { soundfonts = { enable = true } },
  } }), false, 'enable without a directory is rejected')
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { soundfonts = { enable = false, dir = '' } },
  } }), false, 'empty directory string is rejected')
  test.eq(config.setup({ config_version = 1, runtime = {
    engine = { soundfonts = { enable = 'yes' } },
  } }), false, 'non-boolean enable is rejected')
  config.setup({ config_version = 1 })
end)

test.run('visual.slider.mouse defaults on and validates (R-134, ADR-0088)', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().visual.slider.mouse, true,
    'mouse slider dragging is on by default')
  test.eq(config.setup({ config_version = 1, visual = {
    slider = { mouse = false },
  } }), true, 'mouse slider dragging can be disabled')
  test.eq(config.get().visual.slider.mouse, false, 'mouse toggle is stored')
  test.eq(config.setup({ config_version = 1, visual = {
    slider = { mouse = 'yes' },
  } }), false, 'non-boolean mouse toggle is rejected')
  config.setup({ config_version = 1 })
end)

test.run('visual.source_highlight.arrange_announce validates modes (ADR-0088)', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().visual.source_highlight.arrange_announce, 'both',
    'both HUD and notices are announced by default')
  for _, mode in ipairs({ 'both', 'float', 'notify', 'off', 'virt_text' }) do
    test.eq(config.setup({ config_version = 1, visual = {
      source_highlight = { arrange_announce = mode },
    } }), true, mode .. ' is accepted')
  end
  test.eq(config.setup({ config_version = 1, visual = {
    source_highlight = { arrange_announce = 'bogus' },
  } }), false, 'unknown announce mode is rejected')
  config.setup({ config_version = 1 })
end)

test.run('visual.background readability aids default on and validate (ADR-0080)', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().visual.background.scrim, true, 'scrim defaults on')
  test.eq(config.get().visual.background.high_contrast, true,
    'high-contrast profile defaults on')
  test.eq(config.set('visual.background.scrim', false), true,
    'scrim is session-settable')
  test.eq(config.get().visual.background.scrim, false, 'scrim toggle stored')
  test.eq(config.setup({ config_version = 1, visual = {
    background = { scrim = 'yes' },
  } }), false, 'non-boolean scrim is rejected')
  test.eq(config.setup({ config_version = 1, visual = {
    background = { high_contrast = 'yes' },
  } }), false, 'non-boolean high_contrast is rejected')
  config.setup({ config_version = 1 })
end)

test.run('runtime.network.websocket is default-off and validated (R-135)', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().runtime.network.websocket, false,
    'external WebSocket sources are off by default')
  test.eq(config.setup({ config_version = 1, runtime = {
    network = { websocket = true },
  } }), true, 'websocket can be enabled explicitly')
  test.eq(config.get().runtime.network.websocket, true, 'websocket toggle is stored')
  test.eq(config.setup({ config_version = 1, runtime = {
    network = { websocket = 'yes' },
  } }), false, 'non-boolean websocket toggle is rejected')
  config.setup({ config_version = 1 })
end)

test.run('setup failure notifies the pin/config errors loudly', function()
  local before = #notices
  local ok = require('strdl').setup({ config_version = 1, lsp = { pin = '1.7.0' } })
  test.eq(ok, false, 'stale lsp.pin aborts setup before commands register')
  local found = false
  for index = before + 1, #notices do
    local item = notices[index]
    if item.level == vim.log.levels.ERROR
      and item.message:find('lsp.pin must be 1.9.4', 1, true) then
      found = true
    end
  end
  test.ok(found, 'setup emits an ERROR notification naming the pin mismatch')
  test.eq(vim.api.nvim_get_commands({}).StrdlEval, nil,
    'no commands are registered after an aborted setup')
  config.setup({ config_version = 1 })
end)

vim.notify = original_notify

test.finish()
