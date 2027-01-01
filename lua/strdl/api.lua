--- Public Lua API surface for strdl.nvim.
--
-- Exposes the editor-facing operations used by `plugin/strdl.lua` and
-- `lua/strdl/init.lua`. Most functions are thin wrappers over focused
-- subsystems (`strdl.eval`, `strdl.runtime`, `strdl.export`, `strdl.visual`,
-- `strdl.lsp`, `strdl.mcp`) and relay their `(err, result)` callbacks unchanged.
-- The module owns the local mute flag and re-exports several submodules, and refreshes the
-- sidebar on state changes that do not emit a runtime status event.
---@module 'strdl.api'

local M = {}

local config = require('strdl.config')
local eval_module = require('strdl.eval')
local logs_module = require('strdl.logs')
local console_float = require('strdl.console_float')
local log = require('strdl.log')
local ui = require('strdl.ui')
local runtime = require('strdl.runtime')
local snippets = require('strdl.snippets')
local samples = require('strdl.samples')
local workspace = require('strdl.workspace')
local visual = require('strdl.visual')
local export_module = require('strdl.export')
local health = require('strdl.health')
local health_report = require('strdl.health_report')
local bootstrap = require('strdl.bootstrap')
local runtime_deps = require('strdl.runtime_deps')
local status_module = require('strdl.status')
local perf = require('strdl.perf')
local tutorial_mod = require('strdl.tutorial')
local dashboard_mod = require('strdl.dashboard')
local sidebar_mod = require('strdl.sidebar')
local reference_picker = require('strdl.reference_picker')
local lsp = require('strdl.lsp')
local filetype = require('strdl.filetype')
local ts = require('strdl.ts')
local metadata_mod = require('strdl.metadata')
local scaffold_mod = require('strdl.scaffold')
local mcp = require('strdl.mcp')
local mcp_runtime = require('strdl.mcp_runtime')
local voices = require('strdl.voices')

M.ui = ui
M.snippets = snippets
M.samples = samples.pick
M.samples_available = samples.available
M.voices = voices.pick
M.workspace = workspace
M.visual = visual
M.sidebar = sidebar_mod
M.console_float = console_float
M.reference_pick = reference_picker.pick
M.mcp = mcp
M.export = export_module
M.health = health

local muted = false
local transport_cache = nil
local TRANSPORT_VERSION = 'strdl/transport-info/1'

-- Keep the sidebar's Live set in step with editor-side state changes that do
-- not emit a runtime status event (visuals, auto-eval, mute).
--- Refresh the sidebar after an editor-side state change.
--
-- Wraps `sidebar_mod.refresh` in `pcall` so a UI failure never breaks the API
-- call that triggered it. Used for visuals, auto-eval and mute changes, which
-- do not emit a runtime status event.
---@note Errors raised by the sidebar are swallowed deliberately.
---@private
---@return nil Nothing; the function acts through side effects.
local function refresh_sidebar()
  pcall(sidebar_mod.refresh)
end

--- Resolve the effective configuration table.
--
-- Returns the live config from `strdl.config.get()`, or the canonical defaults
-- when no configuration has been set yet.
---@return table The active configuration or the plugin defaults.
---@private
local function cfg()
  return config.get() or config.defaults()
end

--- Resolve the Strudel Vault directory for new buffers.
--
-- Precedence is `workspace.vault_dir` from setup, `STRUDEL_VAULT_PATH`, then
-- `~/C0D3/STRUDEL/strudel.vault`. `~` is expanded; the path is not required to
-- exist so callers can warn when it is missing.
---@return string Expanded vault directory path.
---@private
local function vault_dir()
  local configured = cfg().workspace.vault_dir
  local env_dir = vim.env.STRUDEL_VAULT_PATH
  local raw = (type(configured) == 'string' and configured ~= '')
    and configured
    or ((type(env_dir) == 'string' and env_dir ~= '')
      and env_dir or '~/C0D3/STRUDEL/strudel.vault')
  return vim.fn.expand(raw)
end

--- Resolve a runtime session from an options table.
--
-- A table carrying a `session` key selects that named session; otherwise the
-- current/default session is returned.
---@param opts table|nil Options possibly containing a `session` name.
---@return any The resolved session object, or nil when none exists.
---@see strdl.runtime.instance
---@private
local function resolve_session(opts)
  if type(opts) == 'table' and opts.session ~= nil then
    return runtime.instance(opts.session)
  end
  return runtime.instance()
end

--- Dispatch a session method with an optional named-session selector.
--
-- Scans the arguments for the first table with a `session` key, resolves that
-- session and invokes `session[method]` with the original argument list.
-- Returns `false` when no session exists or the method is not implemented;
-- otherwise the method's return values pass through unchanged.
---@param method string Name of the session method to invoke.
---@param ... any Arguments forwarded to the session method.
---@return any The session method's results, or `false` when unavailable.
---@private
local function with_runtime(method, ...)
  local args = { ... }
  local session_opts = nil
  if type(args[1]) == 'table' and args[1].session ~= nil and type(args[2]) == 'function' then
    session_opts = args[1]
  elseif type(args[1]) == 'table' and args[1].session ~= nil and #args == 1 then
    session_opts = args[1]
  end
  -- heuristic: first table with session key
  for _, a in ipairs(args) do
    if type(a) == 'table' and a.session ~= nil then
      session_opts = a
      break
    end
  end
  local session = resolve_session(session_opts or {})
  if not session or type(session[method]) ~= 'function' then
    local err = {
      code = 'session_unavailable',
      message = 'strdl.nvim runtime session is unavailable for ' .. method,
    }
    local callback
    for _, value in ipairs({ ... }) do
      if type(value) == 'function' then
        callback = value
        break
      end
    end
    if callback then
      callback(err, nil)
    else
      require('strdl.notify').warn(err.message)
    end
    return false
  end
  -- strip session-only opts? pass through
  return session[method](session, ...)
end

--- Initialise the API module and its stateful subsystems.
--
-- Clears the local mute flag, resets the performance counters and the log
-- ring, then forwards the configuration to the evaluation and snippet
-- subsystems. Evaluation setup recreates its Neovim autocmd group and may
-- register auto-eval or save-eval triggers. Call once during plugin setup.
---@param current_cfg table|nil Resolved plugin configuration.
---@see strdl.eval.setup
---@return nil Nothing; the function acts through side effects.
function M.setup(current_cfg)
  muted = false
  perf.reset()
  log.reset()
  eval_module.setup(current_cfg)
  snippets.setup(current_cfg)
end

--- Evaluate Strudel code from a buffer or explicit source.
--
-- Delegates to `strdl.eval.eval`; the callback follows the `(err, result)`
-- convention. With no `bufnr` the current buffer is used, and omitting an
-- explicit scope evaluates the whole `buffer`.
---@param opts table|nil Evaluation options such as `bufnr`, `scope` and `session`.
---@param callback callback|nil Called as `(err, result)` when the run finishes.
---@return boolean|nil `true` when a request was dispatched; `nil` on validation failure.
---@return table|nil An error table on validation failure, otherwise nil.
---@see strdl.eval.eval
function M.eval(opts, callback)
  return eval_module.eval(opts, callback)
end

--- Start or create the hidden runtime session.
--
-- Accepts `(opts, callback)` or `(callback)`. Ensures a session exists with the
-- active configuration, then calls `session:start(callback)`. Returns `false`
-- when no session can be created or the `start` method is unavailable.
---@param opts table|nil Options; `session` selects a named session.
---@param callback callback|nil Called as `(err, status)` on completion.
---@return any The session `start` result, or `false` on failure.
---@see strdl.runtime.ensure_session
function M.start(opts, callback)
  if type(opts) == 'function' then
    callback = opts
    opts = nil
  end
  opts = type(opts) == 'table' and opts or {}
  local session = runtime.ensure_session(opts.session, { config = cfg() })
  if not session or type(session.start) ~= 'function' then
    local err = { code = 'session_unavailable', message = 'strdl.nvim runtime session is unavailable' }
    if type(callback) == 'function' then
      callback(err, nil)
    else
      require('strdl.notify').warn(err.message)
    end
    return false
  end
  return session:start(callback)
end

--- Quit the runtime and tear down editor-side visuals and UI.
--
-- Cancels pending auto-evaluation with reason `'quit'`, dispatches `quit` to
-- the active session, cleans up visual state and clears all strdl UI windows.
-- Cleanup runs even when no session is available.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session `quit` result, or `false` when unavailable.
function M.quit(callback)
  eval_module.cancel_auto_eval('quit')
  local result = with_runtime('quit', callback)
  visual.cleanup('runtime_quit')
  ui.clear_all()
  return result
end

--- Connect the active session's runtime transport.
--
-- Delegates to `session:connect(callback)`. Unlike `disconnect`, this leaves
-- auto-evaluation and visual state untouched.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session `connect` result, or `false` when unavailable.
function M.connect(callback)
  return with_runtime('connect', callback)
end

--- Detach the transport without killing the runtime helper.
--
-- Cancels pending auto-evaluation with reason `'disconnect'`, dispatches
-- `disconnect` and cleans up visual state. The helper stays alive and can be
-- reattached with `connect`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session `disconnect` result, or `false` when unavailable.
function M.disconnect(callback)
  eval_module.cancel_auto_eval('disconnect')
  local result = with_runtime('disconnect', callback)
  visual.cleanup('runtime_disconnect')
  return result
end

--- Stop the currently playing pattern.
--
-- Cancels pending auto-evaluation with reason `'stop'`, clears full-window
-- background placements, then delegates to `session:stop(callback)`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session `stop` result, or `false` when unavailable.
function M.stop(callback)
  eval_module.cancel_auto_eval('stop')
  visual.clear_backgrounds()
  return with_runtime('stop', callback)
end

--- Pause pattern playback.
--
-- Clears full-window background placements and delegates to
-- `session:pause(callback)`; auto-evaluation is not cancelled.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session `pause` result, or `false` when unavailable.
function M.pause(callback)
  visual.clear_backgrounds()
  return with_runtime('pause', callback)
end

--- Hush all active sounds without changing transport state.
--
-- Delegates to `session:hush(callback)`. Hush clears full-window backgrounds
-- and, on success, source highlights, since no status transition accompanies
-- it and stale marks would otherwise survive the hushed set. The buffer is
-- captured at call time and the
-- clear is scheduled: the runtime callback runs in a fast event where buffer
-- APIs raise E5560.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session `hush` result, or `false` when unavailable.
function M.hush(callback)
  visual.clear_backgrounds()
  local bufnr = vim.api.nvim_get_current_buf()
  local done = type(callback) == 'function' and callback or function() end
  return with_runtime('hush', function(err, result)
    if not err then
      vim.schedule(function()
        local ok, clear_err = pcall(function()
          require('strdl.visual.source_highlight').clear(bufnr)
        end)
        if not ok then
          vim.notify('strdl.nvim: could not clear source highlights after hush: '
            .. tostring(clear_err), vim.log.levels.WARN, { title = 'strdl.nvim' })
        end
      end)
    end
    done(err, result)
  end)
end

--- Set or toggle the editor-side mute flag and forward it to the runtime.
--
-- A nil `state` toggles the flag; otherwise it is set to `state == true`. The
-- sidebar is refreshed to reflect the change before the resulting boolean is
-- sent to the session.
---@param state boolean|nil Explicit mute state, or nil to toggle.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session `mute` result, or `false` when unavailable.
---@see strdl.api.muted
function M.mute(state, callback)
  if state == nil then
    muted = not muted
  else
    muted = state == true
  end
  refresh_sidebar()
  return with_runtime('mute', muted, callback)
end

--- Return the editor-side mute flag.
--
-- Reflects the last value set by `mute` or `panic`; it does not query the
-- runtime session.
---@return boolean True while strdl is muted.
function M.muted()
  return muted
end

--- Emergency stop: mute, stop and hush every active pattern.
--
-- Cancels pending auto-evaluation with reason `'panic'`. Without a session the
-- callback receives `(false, { stopped = false, reason =
-- 'runtime_unavailable' })` and the function returns `false`. Otherwise the
-- mute flag is set and the session's coordinated panic is started.
---@param callback callback|nil Called as `(ok, results)` on completion.
---@return any The session `panic` result, or `false` when unavailable.
function M.panic(callback)
  callback = callback or function() end
  eval_module.cancel_auto_eval('panic')
  visual.clear_backgrounds()

  local session = runtime.instance()
  if not session then
    callback(false, { stopped = false, reason = 'runtime_unavailable' })
    return false
  end

  muted = true
  return session:panic(callback)
end

--- Grant explicit per-session hidden-page audio-capture consent.
---
--- Delegates to `session:grant_audio_capture(callback)`. Required before
--- `strdl.audio_devices()` may call upstream `getUserMedia({ audio: true })`.
---@param callback callback|nil Called as `(err, result)`.
---@return any The session result, or `false` when unavailable.
function M.grant_audio_capture(callback)
  return with_runtime('grant_audio_capture', callback)
end

--- Enumerate hidden Chromium audio output devices after capture consent.
---
---@param callback callback|nil Called as `(err, result)`.
---@return any The session result with `devices`, or `false` when unavailable.
function M.audio_devices(callback)
  return with_runtime('audio_devices', callback)
end

--- Toggle editor-side live slider controls.
---
---@return boolean The resulting enabled state.
---@note Side effect: refreshes or clears slider extmarks and mappings.
function M.toggle_slider()
  local slider = require('strdl.slider')
  return slider.set_enabled(not slider.is_enabled())
end

--- Update one live slider value without re-evaluating the buffer.
---
--- Delegates to `session:set_slider(id, value, callback)`; the hidden page
--- reads `sliderValues` at query time so a playing set picks up the change.
---@param id string Stable buffer-derived slider id.
---@param value number Finite numeric value.
---@param callback callback|nil Called as `(err, result)`.
---@return any The session `set_slider` result, or `false` when unavailable.
function M.set_slider(id, value, callback)
  return with_runtime('set_slider', id, value, callback)
end

--- Set the runtime tempo in beats per minute.
--
-- Converts `bpm` with `tonumber` and rejects non-numeric, zero or negative
-- values: a warning notification is emitted and an `invalid_tempo` error table
-- is passed to the callback. Valid values are forwarded to the session.
---@param bpm number|string Beats per minute; must convert to a positive number.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return number|nil The accepted BPM when forwarded, or nil when invalid.
---@return table|nil An `invalid_tempo` error table on validation failure.
---@note Invalid input also emits a non-modal `vim.notify` warning.
function M.tempo(bpm, callback)
  local value = tonumber(bpm)
  if not value or value <= 0 then
    local err = { code = 'invalid_tempo', message = 'Tempo must be a positive number', retryable = false }
    vim.notify(err.message, vim.log.levels.WARN, { title = 'strdl.nvim' })
    if callback then
      callback(err, nil)
    end
    return nil, err
  end
  return with_runtime('tempo', value, callback)
end

--- Grant per-session audio autoplay consent.
--
-- Delegates to `session:grant_autoplay(callback)`. The session must already be
-- ready; otherwise it reports a `session_not_ready` error to the callback.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session `grant_autoplay` result, or `false` when unavailable.
function M.grant_autoplay(callback)
  return with_runtime('grant_autoplay', callback)
end

-- Full first-set flow: inline visuals on, start the hidden runtime, grant this
-- session's audio consent, then evaluate the current buffer. Each stage waits
-- for the previous one because a grant needs a ready session and eval needs a
-- ready, consented runtime. A failure stops the chain and is reported once.
--- Run the complete first-set flow.
--
-- Enables inline visuals, starts the hidden runtime, grants audio consent for
-- this session and then evaluates the buffer. Each stage waits for the previous
-- one because a grant needs a ready session and evaluation needs a consented
-- runtime; a failure stops the chain and is reported once. The buffer read is
-- deferred to the main loop when callbacks arrive from a fast event context.
---@param opts table|nil Options: `bufnr` (defaults to the current buffer) and
--   `scope` (defaults to `'buffer'`).
---@param callback callback|nil Called as `(err, result)` with the eval result.
---@see strdl.api.start
---@see strdl.api.grant_autoplay
---@see strdl.api.eval
---@return nil Nothing; the function acts through side effects.
function M.go(opts, callback)
  if type(opts) == 'function' then
    callback = opts
    opts = nil
  end
  opts = type(opts) == 'table' and opts or {}
  callback = callback or function() end

  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  M.set_visual(true)

  M.start(function(start_err)
    if start_err then
      callback(start_err, nil)
      return
    end
    M.grant_autoplay(function(audio_err)
      if audio_err then
        callback(audio_err, nil)
        return
      end
      local eval_opts = { scope = opts.scope or 'buffer', bufnr = bufnr }
      -- Control callbacks can arrive from Neovim's fast event context, where
      -- buffer APIs are forbidden. Defer the eval's buffer read to the main loop.
      --- Evaluate the buffer with the prepared options.
      --
      -- Deferred closure that calls `M.eval` with `eval_opts` and the caller's
      -- callback. Scheduling matters because Neovim buffer APIs are forbidden
      -- in a fast event context, where control callbacks may arrive.
      ---@note Takes no parameters and returns nothing directly.
      ---@private
      local function run_eval()
        M.eval(eval_opts, callback)
      end
      if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
        vim.schedule(run_eval)
      else
        run_eval()
      end
    end)
  end)
end

--- Export the current pattern as a WAV file.
--
-- Delegates to `strdl.export.wav`. The default filename is `pattern.wav`;
-- `opts.path` overrides it and `opts.source` selects a specific pattern.
---@param opts table|nil Export options: `path`, `source`, `window`, `session`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session control result, or `false` when unavailable.
---@see strdl.export.wav
function M.export_wav(opts, callback)
  return export_module.wav(opts, callback)
end

--- Export a visual capture as a PNG file.
--
-- Delegates to `strdl.export.png`. The default filename is `visual.png`;
-- `opts.path` overrides it and `opts.window` selects the capture window.
---@param opts table|nil Export options: `path`, `source`, `window`, `session`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session control result, or `false` when unavailable.
---@see strdl.export.png
function M.export_png(opts, callback)
  return export_module.png(opts, callback)
end

--- Export pattern events as JSON Lines.
--
-- Delegates to `strdl.export.events`. The default filename is `events.jsonl`;
-- `opts.path` overrides it.
---@param opts table|nil Export options: `path`, `source`, `window`, `session`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session control result, or `false` when unavailable.
---@see strdl.export.events
function M.export_events(opts, callback)
  return export_module.events(opts, callback)
end

--- Preview a confined exported PNG or WAV locally.
--
-- Delegates to `strdl.preview.preview`: PNG frames use `vim.ui.img` only, WAV
-- playback uses the hidden runtime and requires per-session audio consent.
---@param path string|nil Path inside `runtime.io.export.dir`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any Preview result, or nil/false on validation failure.
---@see strdl.preview.preview
function M.preview(path, callback)
  return require('strdl.preview').preview(path, callback)
end

--- Configure OSC output on the active session.
--
-- Delegates to `strdl.export.configure_osc`. `enable` must be boolean, `host`
-- a non-empty string and `port` an integer in 1-65535; invalid values are
-- reported to the callback with an `invalid_params` error.
---@param opts table|nil Configuration: `enable`, `host`, `port`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The configure result, or `false` on invalid input or no session.
---@see strdl.export.configure_osc
function M.configure_osc(opts, callback)
  return export_module.configure_osc(opts, callback)
end

--- Configure MIDI output on the active session.
--
-- Delegates to `strdl.export.configure_midi`. `enable` must be boolean;
-- invalid values are reported to the callback with an `invalid_params` error.
---@param opts table|nil Configuration: `enable` boolean.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The configure result, or `false` on invalid input or no session.
---@see strdl.export.configure_midi
function M.configure_midi(opts, callback)
  return export_module.configure_midi(opts, callback)
end

--- Toggle automatic evaluation.
--
-- Delegates to `strdl.eval.toggle_auto_eval` and refreshes the sidebar so its
-- Live set reflects the new state.
---@return boolean The resulting auto-eval enabled state.
function M.toggle_auto_eval()
  local enabled = eval_module.toggle_auto_eval()
  refresh_sidebar()
  return enabled
end

--- Report whether automatic evaluation is enabled.
---@return boolean True while auto-eval is active.
function M.auto_eval_enabled()
  return eval_module.auto_eval_enabled()
end

--- Enable or disable evaluation on buffer save.
--
-- Delegates to `strdl.eval.set_save_eval`; enabling also ensures the save
-- autocmd is registered.
---@param enabled boolean True to enable save-triggered evaluation.
---@return boolean The resulting save-eval state.
function M.set_save_eval(enabled)
  return eval_module.set_save_eval(enabled)
end

--- Toggle evaluation on buffer save.
---@return boolean The resulting save-eval state.
function M.toggle_save_eval()
  return eval_module.toggle_save_eval()
end

--- Report whether evaluation on save is enabled.
---@return boolean True while save-eval is active.
function M.save_eval_enabled()
  return eval_module.save_eval_enabled()
end

--- Return recent evaluation history entries.
--
-- Delegates to `strdl.eval.history`. `opts.limit` clamps the number of returned
-- entries and `opts.session` filters by session name. Code text is omitted
-- unless the debug config allows it; `code_length` is always present.
---@param opts table|nil Options: `limit` number, `session` string,
--   `include_code` boolean.
---@return table[] The most recent matching entries.
---@see strdl.eval.history
function M.history(opts)
  return eval_module.history(opts)
end

--- Show recent runtime log entries in a strdl UI window.
--
-- Delegates to `strdl.logs.show`, which formats session log entries and opens
-- them in a scratch buffer, or the quickfix list when configured.
---@param opts table|nil Options: `limit` number, `open` boolean (false
--   suppresses the quickfix `copen`).
---@return any The `ui.show_lines` result.
---@see strdl.logs.show
function M.logs(opts)
  return logs_module.show(opts)
end

--- Resolve the code buffer that should anchor the console float.
---
--- Prefers a visible Strudel buffer in the current tab, falling back to the
--- current buffer so placement can report an unavailable anchor safely.
---@return bufnr Buffer number to anchor the console float.
---@private
local function console_anchor()
  local current = vim.api.nvim_get_current_buf()
  local current_ft = vim.bo[current].filetype
  if (current_ft == 'strudel' or current_ft == 'strdl')
    and vim.fn.bufwinid(current) > 0 then
    return current
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local bufnr = vim.api.nvim_win_get_buf(win)
    local ft = vim.bo[bufnr].filetype
    if ft == 'strudel' or ft == 'strdl' then
      return bufnr
    end
  end
  return current
end

--- Toggle the anchored live console float.
---
--- Delegates to `strdl.console_float.toggle`, which streams bounded `StrdlLog`
--- entries into a bottom-right float anchored to the resolved code buffer.
---@param bufnr bufnr|nil Explicit anchor buffer; defaults to the active Strudel buffer.
---@return boolean Whether the console float is open after the call.
---@see strdl.console_float.toggle
function M.console(bufnr)
  return console_float.toggle(bufnr or console_anchor())
end

--- Build the status summary consumed by statusline and dashboard code.
--
-- Gathers the active config, current session, auto-eval and mute flags and the
-- history count, then delegates to `strdl.status.build`.
---@return table A status object describing runtime state and the editor flags.
---@see strdl.status.build
function M.status()
  return status_module.build({
    config = cfg(),
    session = runtime.instance(),
    auto_eval = eval_module.auto_eval_enabled(),
    muted = muted,
    history_count = #eval_module.history({}),
  })
end

--- Build the empty read-only transport snapshot.
---
--- Unavailable clock fields are nil, never zero or false. The version marks the
--- documented schema for status lines and scripts.
---@return table Snapshot with `version`, `state`, `session` and nil clock fields.
---@private
local function empty_transport()
  return {
    version = TRANSPORT_VERSION,
    state = 'absent',
    session = nil,
    cps = nil,
    time = nil,
    started = nil,
    pattern = nil,
  }
end

--- Keep a finite number above a lower bound, or nil when unavailable.
---@param value any Candidate value from the helper.
---@param minimum number Inclusive lower bound.
---@return number|nil The bounded value or nil.
---@private
local function bounded_number(value, minimum)
  if type(value) ~= 'number' or value ~= value or value == math.huge
    or value == -math.huge or value < minimum then
    return nil
  end
  return value
end

--- Read transport and clock state without changing playback.
---
--- Uses the existing helper `status` control method; no new protocol method,
--- control command, consent grant or evaluation is involved. The result is
--- cached for the synchronous `strdl.transport()` accessor used by statuslines.
---@param callback callback|nil Called as `(err, snapshot)` when the read settles.
---@return table Snapshot with `version`, `state`, `session`, `cps`, `time`,
---   `started` and `pattern`; clock fields are nil when unavailable.
function M.transport_info(callback)
  callback = callback or function() end
  local snapshot = empty_transport()
  local session = runtime.instance()
  if session then
    local local_status = type(session.status) == 'function' and session.status() or {}
    snapshot.state = local_status.state or snapshot.state
    snapshot.session = local_status.session
  end
  transport_cache = snapshot
  if not session or type(session.control) ~= 'function' then
    callback(nil, snapshot)
    return snapshot
  end
  session:control('status', {}, function(err, result)
    if not err and type(result) == 'table' and type(result.clock) == 'table' then
      local clock = result.clock
      snapshot.cps = bounded_number(clock.cps, 0)
      snapshot.time = bounded_number(clock.time, 0)
      snapshot.started = type(clock.started) == 'boolean' and clock.started or nil
      snapshot.pattern = type(clock.pattern) == 'boolean' and clock.pattern or nil
      transport_cache = snapshot
    end
    callback(err, snapshot)
  end)
  return snapshot
end

--- Return the most recent read-only transport snapshot synchronously.
---
--- Returns an all-unavailable snapshot until `strdl.transport_info()` has
--- completed a read. It never initiates control traffic.
---@return table Cached snapshot with nil clock fields when unavailable.
function M.transport()
  if type(transport_cache) ~= 'table' then
    return empty_transport()
  end
  return vim.deepcopy(transport_cache)
end

--- List the names of all known runtime sessions.
--
-- Delegates to `strdl.runtime.sessions`, which returns a sorted name list.
---@return string[] Sorted session names.
---@see strdl.runtime.sessions
function M.sessions()
  return runtime.sessions()
end

--- Build a local performance snapshot.
--
-- Delegates to `strdl.perf.snapshot` with the current session, evaluation
-- history, log entries and auto-eval state. The report is advisory only and
-- never enables telemetry.
---@return table A snapshot with budgets, counters, samples and observed state.
---@see strdl.perf.snapshot
function M.perf()
  return perf.snapshot({
    session = runtime.instance(),
    history = eval_module.history({}),
    logs = logs_module.entries({}),
    auto_eval = eval_module.auto_eval_enabled(),
  })
end

--- Extract the visual backend name from a status table.
--
-- Returns the `backend` field as a string, or `'false'` when it is absent.
-- Used only to render the human-readable info report.
---@param info table Visual status table.
---@return string The backend name or the string `'false'`.
---@private
local function visual_source(info)
  return tostring(info.backend or false)
end

--- Collect a structured snapshot of plugin and environment state.
--
-- Returns the session name, Neovim version, current buffer and filetype,
-- parser and LSP status, runtime session status (or an absent-session
-- placeholder), visual status, the auto-eval flag and the local mute flag.
-- Read-only: no runtime or editor state is changed.
---@return table<string,any> Structured info fields.
---@see strdl.api.show_info
function M.info()
  local current_cfg = cfg()
  local session = runtime.instance()

  return {
    session = current_cfg.runtime.default_session,
    neovim = vim.version().major .. '.' .. vim.version().minor .. '.' .. vim.version().patch,
    buffer = vim.api.nvim_get_current_buf(),
    filetype = vim.bo.filetype,
    parser = ts.status(),
    lsp = lsp.status(),
    runtime = session and session:status() or {
      enable = current_cfg.runtime.enable,
      provider = current_cfg.runtime.provider,
      state = 'absent',
      session = current_cfg.runtime.default_session,
      consent = 'not granted',
    },
    visual = visual.status(),
    auto_eval = eval_module.auto_eval_enabled(),
    muted = muted,
  }
end

--- Format the structured info report as human-readable lines.
--
-- Uses the same layout as `show_info` so the sidebar guide and the scratch
-- report stay in sync. Read-only: opens no window or buffer and changes no
-- plugin state.
---@param info table|nil Structured info; defaults to a fresh `info()` snapshot.
---@return string[] Report lines beginning with the title.
---@see strdl.api.info
---@see strdl.api.show_info
function M.info_lines(info)
  info = info or M.info()
  return {
    'strdl.nvim info',
    '  session: ' .. info.session,
    '  neovim: ' .. info.neovim,
    '  buffer: ' .. tostring(info.buffer) .. ' (' .. info.filetype .. ')',
    '  parser: ' .. (info.parser.ready and 'ready' or 'unavailable') .. ' '
      .. tostring(info.parser.parser_path or info.parser.error),
    '  parser pin: ' .. info.parser.pin .. ' (detected: ' .. info.parser.parser_version .. ')',
    '  LSP: enable=' .. tostring(info.lsp.enable) .. ' pin=' .. info.lsp.pin
      .. ' clients=' .. tostring(info.lsp.client_count),
    '  runtime: provider=' .. tostring(info.runtime.provider) .. ' session=' .. tostring(info.runtime.session)
      .. ' state=' .. tostring(info.runtime.state) .. ' consent=' .. tostring(info.runtime.consent),
    '  auto-eval: ' .. tostring(info.auto_eval) .. ' muted: ' .. tostring(info.muted),
    '  visual: enable=' .. tostring(info.visual.enable) .. ' source=' .. visual_source(info.visual),
  }
end

--- Attach a return mapping to a scratch report buffer.
--
-- Maps `q` and `<Esc>` in the report buffer to restore the buffer that was
-- current before the report opened. Re-running the report refreshes the
-- mapping, so a reused named buffer always returns to the latest caller.
-- Edits only buffer-local keymaps; no runtime or window state changes.
---@param bufnr number Scratch buffer to map.
---@param restore_buf number|nil Buffer to show again on return.
---@private
---@return nil Nothing; the function acts through side effects.
local function attach_report_return(bufnr, restore_buf)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr)
    or type(restore_buf) ~= 'number' or not vim.api.nvim_buf_is_valid(restore_buf) then
    return
  end
  --- Restore the buffer that the report replaced.
  --
  -- Validity-checked so a buffer wiped while the report was open is ignored.
  ---@note Takes no parameters and returns nothing.
  ---@private
  local function back()
    if vim.api.nvim_buf_is_valid(restore_buf) then
      pcall(vim.api.nvim_set_current_buf, restore_buf)
    end
  end
  local opts = { buffer = bufnr, silent = true, nowait = true }
  vim.keymap.set('n', 'q', back, vim.tbl_extend('force', opts, { desc = 'Return to the code buffer' }))
  vim.keymap.set('n', '<Esc>', back, vim.tbl_extend('force', opts, { desc = 'Return to the code buffer' }))
end

--- Display the structured info report in a read-only scratch buffer.
--
-- Renders `info_lines(info)` in `strdl://info` with filetype `strdl-info`,
-- using the Dashboard's scratch-buffer rendering and highlights. The report
-- replaces the current buffer, so `q` and `<Esc>` return to the buffer that
-- was current before the call. It never touches the quickfix list or emits a
-- notification, so the `ui.logs` preference does not affect it. Returns the
-- info table for callers.
---@return table The same structured info object produced by `info()`.
---@see strdl.api.info
---@see strdl.api.info_lines
---@see strdl.dashboard.apply_highlights
function M.show_info()
  local restore_buf = vim.api.nvim_get_current_buf()
  local info = M.info()
  local lines = M.info_lines(info)
  -- Render like the Dashboard: a persistent, read-only scratch buffer with
  -- title, key/value and status highlights. A one-shot notification or a
  -- quickfix entry disappears too fast to read this state.
  local bufnr = ui.open_buffer('strdl://info', lines, 'strdl-info')
  if bufnr then
    dashboard_mod.apply_highlights(bufnr, lines, lines[1])
    attach_report_return(bufnr, restore_buf)
  end
  return info
end

--- Show the overview dashboard.
--
-- Alias for `dashboard()` retained for command and API compatibility.
---@return table The dashboard result with `info`, `status` and `bufnr` fields.
---@see strdl.api.dashboard
function M.overview()
  return M.dashboard()
end

--- Open the strdl dashboard and report its state.
--
-- Collects `info()`, opens the `strdl://dashboard` buffer and emits an
-- informational notification with the session state, provider and consent.
---@return table Result with `info`, `status` and `bufnr`; `bufnr` may be nil
--   when the buffer could not be opened.
---@see strdl.dashboard.open
function M.dashboard()
  local info = M.info()
  local bufnr = dashboard_mod.open({})
  local st = dashboard_mod.state()
  vim.notify(table.concat({
    'strdl.nvim dashboard',
    'session=' .. tostring(st.session) .. ' state=' .. tostring(st.state),
    'provider=' .. tostring(st.provider) .. ' consent=' .. tostring(st.consent),
  }, '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
  return { info = info, status = st, bufnr = bufnr }
end

--- Open the in-editor tutorial buffer.
---@return bufnr|nil The tutorial buffer number, or nil when it could not open.
---@see strdl.tutorial.open
function M.tutorial()
  return tutorial_mod.open({})
end

--- Enable or disable inline visuals.
--
-- Delegates to `strdl.visual.set_enabled` and refreshes the sidebar so its
-- Live set reflects the change.
---@param enabled boolean True to enable visuals, false to disable them.
---@return boolean The resulting visual enabled state.
function M.set_visual(enabled)
  local result = visual.set_enabled(enabled)
  refresh_sidebar()
  return result
end

--- Toggle inline visuals from their current status.
---@return boolean The resulting visual enabled state.
function M.toggle_visual()
  local result = visual.set_enabled(not visual.status().enable)
  refresh_sidebar()
  return result
end

--- Select the opt-in Hydra visual source and presentation.
---
--- Delegates to `strdl.visual.set_source` and refreshes the sidebar so its
--- Live set reflects the selection. No config key or command name is added.
---@param opts table|nil Options with `source` and optional `presentation`.
---@param callback callback|nil Called as `(err, result)`.
---@return boolean True when the source control request was dispatched.
function M.set_visual_source(opts, callback)
  local result = visual.set_source(opts, callback)
  refresh_sidebar()
  return result
end

--- Restart the Strudel LSP client.
--
-- Delegates to `strdl.lsp.restart`, which emits a status event and re-enables
-- the client through `vim.lsp`. Returns `false` when LSP is disabled.
---@return any The `strdl.lsp.restart` result.
---@see strdl.lsp.restart
function M.restart_lsp()
  return lsp.restart()
end

--- Change LSP diagnostic visibility.
--
-- Delegates to `strdl.lsp.diagnostics`, accepting `'mute'`, `'unmute'` and
-- `'toggle'`. Any other value emits a warning notification and returns `false`.
---@param action string|nil One of `'mute'`, `'unmute'`, `'toggle'` (default).
---@return string|boolean `'muted'` or `'shown'` on success; `false` otherwise.
---@see strdl.lsp.diagnostics
function M.diagnostics(action)
  return lsp.diagnostics(action)
end

--- Look up Strudel documentation through the opt-in MCP client.
---
--- Delegates to `strdl.mcp.lookup`; the client is off until `editor.mcp` is
--- configured and a request is made. No buffer is read or written.
---@param opts table Lookup options (`query`, optional `limit` and filters).
---@param callback callback Receives `(err, result)` with structured hits.
---@return nil Nothing; the result is delivered through `callback`.
---@see strdl.mcp.lookup
function M.mcp_lookup(opts, callback)
  mcp.lookup(opts, callback)
end

--- Inspect Strudel source through the opt-in MCP client.
---
--- Delegates to `strdl.mcp.inspect`; parsing is read-only and never evaluates
--- the source or writes a buffer.
---@param opts table Inspect options (`source`, optional `include_text`,
--   `max_nodes`).
---@param callback callback Receives `(err, result)` with a parse outcome.
---@return nil Nothing; the result is delivered through `callback`.
---@see strdl.mcp.inspect
function M.mcp_inspect(opts, callback)
  mcp.inspect(opts, callback)
end

--- Read a full Strudel guide or entity document via the opt-in MCP client.
---
--- Delegates to `strdl.mcp.doc`; resolves a bare entity id to
--- `strudel://atlas/entities/<id>` and returns bounded parsed text. No buffer
--- is read or written and no code is evaluated.
---@param id_or_uri string Entity id, alias or `strudel://` resource URI.
---@param callback callback Receives `(err, result)` with `uri`, `mime_type`,
--   `text` and parsed `entry`.
---@return nil Nothing; the result is delivered through `callback`.
---@see strdl.mcp.doc
function M.mcp_doc(id_or_uri, callback)
  mcp.doc(id_or_uri, callback)
end

--- Grant an opt-in, short-lived muted runtime evaluation token (ADR-0083).
---
--- Delegates to `strdl.mcp_runtime.grant`; starts the dedicated muted helper
--- on the configured loopback endpoint. Never returns or logs the token.
---@return boolean True when the grant and listener are active.
---@return table|string|nil Public status or an error reason.
---@see strdl.mcp_runtime.grant
function M.mcp_grant_eval()
  return mcp_runtime.grant()
end

--- Revoke the active muted runtime grant and stop its helper (ADR-0083).
---@return boolean True when revocation completed.
---@return string|nil Reason when revocation failed.
---@see strdl.mcp_runtime.revoke
function M.mcp_revoke_eval()
  return mcp_runtime.revoke()
end

--- Run the plugin health checks.
---@return any The `strdl.health.check` result.
---@see strdl.health.check
function M.health()
  return health.check()
end

--- Provision optional LSP, parser and hidden-runtime helper dependencies.
--
-- Delegates to `strdl.bootstrap.run`. Downloading and building are opt-in and
-- require confirmation; this function never installs anything implicitly.
---@param opts table|nil Bootstrap options such as `assume_yes`.
---@return table A result describing success and per-tool installation state.
---@see strdl.bootstrap.run
function M.bootstrap(opts)
  return bootstrap.run(opts)
end

--- Install the hidden-runtime helper npm dependencies.
--
-- Delegates to `strdl.runtime_deps.run`. Installation is opt-in and requires
-- confirmation unless `assume_yes` is set; this function never installs from
-- `setup()`, startup, evaluation or the test gate (ADR-0056).
---@param opts table|nil Installer options such as `assume_yes` or injected collaborators.
---@return table A result with `ok`, `installed` and `message`, or `pending` while awaiting confirmation.
---@see strdl.runtime_deps.run
function M.install_runtime(opts)
  return runtime_deps.run(opts)
end

--- Produce a machine-readable health report.
---@return string|nil Encoded JSON report, or nil on encoding failure.
---@return any The encoding error when the first return value is nil.
---@see strdl.health_report.json
function M.health_report()
  return health_report.json()
end

--- Alias for `health()` used by the `:checkhealth` integration.
---@return any The `strdl.health.check` result.
---@see strdl.api.health
function M.checkhealth()
  return M.health()
end

--- Attach strdl filetype features to a buffer.
--
-- Delegates to `strdl.filetype.on_attach`, using buffer 0 (the current buffer)
-- when no buffer number is supplied.
---@param bufnr bufnr|nil Target buffer; defaults to the current buffer.
---@return any The `strdl.filetype.on_attach` result.
---@see strdl.filetype.on_attach
function M.on_filetype(bufnr)
  return filetype.on_attach(bufnr or 0)
end

--- Open a fresh unnamed Strudel buffer aimed at the Strudel Vault.
---
--- Creates a listed empty file buffer with the configured Strudel filetype in
--- the current window, then sets the window-local working directory to the
--- Strudel Vault via `:lcd` so `:w <name>.strdl` saves there by default. The
--- vault path resolves from `workspace.vault_dir`, `STRUDEL_VAULT_PATH`, or
--- `~/C0D3/STRUDEL/strudel.vault`; a missing directory emits a non-modal
--- warning and leaves the cwd unchanged. `:StrdlScaffold`,
--- `:StrdlScaffoldWizard` and `:StrdlMixer` can edit the buffer before the
--- operator chooses a name. Setting the filetype runs the regular `FileType`
--- and `ftplugin` attachment. Never evaluates, prompts, or writes a file;
--- `:enew` refuses when the current buffer has unsaved changes.
---@param opts table|nil Reserved options, currently unused.
---@return bufnr The new buffer number displayed in the current window.
---@see strdl.filetype.on_attach
---@see strdl.api.vault_dir
function M.new_buffer(opts)
  local ft = cfg().filetype or 'strudel'
  vim.cmd('enew')
  local bufnr = vim.api.nvim_get_current_buf()
  local dir = vault_dir()
  if vim.fn.isdirectory(dir) == 1 then
    vim.cmd('lcd ' .. vim.fn.fnameescape(dir))
  else
    vim.notify('Strudel vault not found: ' .. dir, vim.log.levels.WARN,
      { title = 'strdl.nvim' })
  end
  vim.bo[bufnr].filetype = ft
  return bufnr
end

--- Insert or update the `@strdl` metadata header in a Strudel buffer.
--
---@param opts table|nil Options forwarded to `strdl.metadata.prompt`: `bufnr`
---   selects the target buffer and `values` skips the interactive prompts.
---@param callback callback|nil Completion callback called as `(err, result)`;
---   cancellation reports `{ changed = false, cancelled = true }`.
---@return boolean True when prompting or a direct apply was started.
---@see strdl.metadata.prompt
function M.metadata(opts, callback)
  return metadata_mod.prompt(opts, callback)
end

--- Insert a fixed song-structure scaffold in a Strudel buffer.
--
--- Thin wrapper over `strdl.scaffold.apply`. There is no prompt: the template
--- is edited by hand in the buffer. `opts.row` selects a zero-based insertion
--- row; without it the current cursor row is used. Completion is delivered
--- through `callback(err, result)` when supplied.
---@param opts table|nil Options forwarded to `strdl.scaffold.apply`.
---@param callback callback|nil Called as `(err, result)` after insertion.
---@return table|nil Result when no callback is supplied, otherwise nil.
---@return table|nil Error when no callback is supplied, otherwise nil.
---@see strdl.scaffold.apply
function M.scaffold(opts, callback)
  local result, err = scaffold_mod.apply(opts and opts.bufnr or vim.api.nvim_get_current_buf(), opts)
  if type(callback) == 'function' then
    callback(err, result)
    return nil
  end
  return result, err
end

--- Run the Neovim-prompted song setup wizard in the current Strudel buffer.
---
--- Prompts for key, mode, tempo, meter, per-section instruments and optional
--- drums/bass/synth layers, then inserts the generated scaffold in one undo
--- step on confirmation. Choices are ephemeral; no config is changed and no
--- evaluation occurs.
---@param opts table|nil Options with injectable `ui` for tests.
---@param done callback|nil Called as `(result, err)` when finished or cancelled.
---@return boolean True when the prompt flow started.
---@see strdl.scaffold.configure
function M.scaffold_wizard(opts, done)
  local options = type(opts) == 'table' and opts or {}
  return scaffold_mod.configure(vim.api.nvim_get_current_buf(),
    options.ui, done, options.mode)
end

--- Update SCALE, BPM and BEATS in the current buffer's valid song scaffold.
---
--- Preserves hand-edited mini-notation motifs, voices, layers and arrange
--- lines in one undo step; no evaluation, consent or config change.
---@param opts table Bounded overrides: `root`, `mode`, `bpm`, `beats_per_cycle`.
---@param done callback|nil Called as `(result, err)` on completion.
---@return table|nil Result when no callback is supplied.
---@see strdl.scaffold.retune
function M.scaffold_retune(opts, done)
  return scaffold_mod.retune(vim.api.nvim_get_current_buf(), opts, done)
end

--- Set only `const BPM` in the current buffer's scaffold, with no prompts.
---@param bpm number|string Integer BPM from 40 to 240.
---@return table|nil Result or nil on refusal.
---@return table|nil Error descriptor on refusal.
---@see strdl.scaffold.set_tempo
function M.scaffold_tempo(bpm)
  return scaffold_mod.set_tempo(vim.api.nvim_get_current_buf(), bpm)
end

--- Mute, unmute or toggle one optional scaffold layer or `all` layers.
---@param layer string Layer name or `'all'`.
---@param action string|nil `'toggle'` (default), `'on'` or `'off'`.
---@return table|nil Result or nil on refusal.
---@return table|nil Error descriptor on refusal.
---@see strdl.scaffold.toggle_layer
function M.scaffold_layer(layer, action)
  return scaffold_mod.toggle_layer(vim.api.nvim_get_current_buf(), layer, action)
end

--- Cycle the harmony progression formula in the current scaffold.
---@return table|nil Result or nil on refusal.
---@return table|nil Error descriptor on refusal.
---@see strdl.scaffold.cycle_harmony
function M.scaffold_harmony()
  return scaffold_mod.cycle_harmony(vim.api.nvim_get_current_buf())
end

--- Apply, toggle or clear an effect chain on the instrument under the cursor.
---@param name string|nil Chain name or `'clear'`.
---@param use_sliders boolean|nil Prefer sliders by default; false selects static.
---@return table|nil Result or nil on refusal.
---@return table|nil Error descriptor on refusal.
---@see strdl.effects_apply.apply
function M.apply_effect(name, use_sliders)
  return require('strdl.effects_apply').apply(
    vim.api.nvim_get_current_buf(), name, use_sliders)
end

--- Apply, refresh, restore or remove a global mixer preset in the current buffer.
---
--- Uses `effects.mixer` config for the default preset and project preset file.
--- A nil `name` refreshes the active block or restores the remembered setting.
--- Edits the buffer without evaluating; `:StrdlMixer` evaluates after the edit.
---@param name string|nil Preset name, `'off'` to remove, or nil to refresh/restore.
---@param variant string|nil `'static'` or `'sliders'` for bus chains.
---@return table|nil Result with `applied`, `name`, `buses` and `sends`.
---@return table|nil Error descriptor on refusal.
---@see strdl.mixer.apply
function M.mixer(name, variant)
  local cfg = require('strdl.config').get().effects.mixer
  return require('strdl.mixer').apply(vim.api.nvim_get_current_buf(), name, {
    default = cfg.preset,
    file = cfg.file,
    variant = variant,
  })
end

--- Toggle the global mixer in the current buffer, remembering its setting.
---
---@param variant string|nil `'static'` or `'sliders'` when restoring a block.
---@return table|nil Result from `strdl.mixer.toggle`, or nil on error.
---@return table|nil Error descriptor on refusal.
---@see strdl.mixer.toggle
function M.mixer_toggle(variant)
  local cfg = require('strdl.config').get().effects.mixer
  return require('strdl.mixer').toggle(vim.api.nvim_get_current_buf(), {
    default = cfg.preset,
    file = cfg.file,
    variant = variant,
  })
end

--- Toggle the static/sliders variant of a global mixer preset in the current buffer.
---
--- Switches the active or named preset between `sliders` and `static` while
--- carrying tuned slider values into the parent method's numeric literal.
--- Edits the buffer without evaluating; `:StrdlMixer` evaluates after the edit.
---@param name string|nil Preset name; nil uses the active block's preset.
---@return table|nil Result from `strdl.mixer.toggle_variant`, or nil on error.
---@return table|nil Error descriptor on refusal.
---@see strdl.mixer.toggle_variant
function M.mixer_toggle_variant(name)
  local cfg = require('strdl.config').get().effects.mixer
  return require('strdl.mixer').toggle_variant(
    vim.api.nvim_get_current_buf(), name, {
      default = cfg.preset,
      file = cfg.file,
    })
end

--- Add one vetted effect bus to the global mixer, wired to every audio track.
---
---@param effect string Vetted effect chain name from `strdl.effects`.
---@return table|nil Result with `applied`, `name`, `buses`, `sends`, `effect`, `bus_id`.
---@return table|nil Error descriptor on refusal.
---@see strdl.mixer.add_bus
function M.mixer_bus(effect)
  local cfg = require('strdl.config').get().effects.mixer
  return require('strdl.mixer').add_bus(vim.api.nvim_get_current_buf(), effect, {
    default = cfg.preset,
    file = cfg.file,
  })
end

--- Resolve the active `arrange` section for a zero-based global cycle.
---@param cycle number|string|nil Zero-based cycle; defaults to 0.
---@return table|nil `{ section, index, cycles, position, total_cycles }`, or nil.
---@see strdl.scaffold.section_at
function M.scaffold_section(cycle)
  if cycle == nil or cycle == '' then
    return scaffold_mod.live_section(vim.api.nvim_get_current_buf())
  end
  return scaffold_mod.section_at(vim.api.nvim_get_current_buf(), cycle)
end

return M
