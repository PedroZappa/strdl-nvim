--- Image-only inline visual orchestration for strdl.nvim.
--
-- Coordinates the hidden runtime polling stream, native image rendering and
-- the source-decoration bridges. Visuals are opt-in (`visual.enable`) and
-- audio-only by default: nothing is drawn unless the `vim.ui.img` backend is
-- available and a pattern with a graphics call is evaluated. The helper's
-- `pattern_events` stream still drives source highlighting independently of
-- the image backend. The retained `show`/`stop`/`snapshot`/`visibility`
-- entry points are retired shims that emit compatibility notices.
---@module 'strdl.visual'

local M = {}

local runtime = require('strdl.runtime')
local widgets = require('strdl.visual.widgets')
local runtime_visual = require('strdl.visual.runtime')
local visualization_editor = require('strdl.visualization.editor')
local source_highlight = require('strdl.visual.source_highlight')
local source_map = require('strdl.source_map')

local AUGROUP = 'strdl_visual'
local WINDOW = 'strdl://visual/native'
local VIEW = 'steps'
local HYDRA_WINDOW = 'strdl://visual/hydra'
local HYDRA_VIEW = 'hydra'

local current = nil

--- Build a visual error table.
--
-- Returns the `(err, result)` error shape used by visual callbacks: a table
-- carrying `code` and `message`. No notification is emitted here.
---@param code string Stable error code.
---@param message string Human-readable detail.
---@return table Error table with `code` and `message` fields.
---@private
local function visual_error(code, message)
  return { code = code, message = message }
end

--- Emit a visual notification from any event context.
--
-- Defers the `vim.notify` call to the main loop when invoked from a fast event
-- context, where API calls are forbidden. Notifications carry the
-- 'strdl.nvim visual' title and default to WARN.
---@param message string Notification body.
---@param level number|nil vim.log.levels value; defaults to WARN.
---@note Side effect: a non-modal `vim.notify`, deferred when needed.
---@private
---@return nil Nothing; the function acts through side effects.
local function notify(message, level)
  --- Perform the deferred `vim.notify` call.
  --
  -- Closure invoked directly or via `vim.schedule` by `notify`, using the
  -- captured message, level and 'strdl.nvim visual' title.
  ---@note Takes no parameters and returns nothing; the side effect is a
  --   notification.
  ---@private
  local function fire()
    vim.notify(message, level or vim.log.levels.WARN, { title = 'strdl.nvim visual' })
  end
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fire)
  else
    fire()
  end
end

--- Dispatch a control request to the current runtime session.
--
-- Resolves the session captured at setup and calls `session.control` with a
-- single-element params array. Reports `session_unavailable` or `control_failed`
-- through the callback and returns false when no session or method exists.
---@param method string Control method name.
---@param params table Payload forwarded as `{ params }`.
---@param callback callback|nil Called as `(err, result)`; defaults to a no-op.
---@return boolean True when the call was dispatched without a Lua error.
---@note Side effect: sends one control request to the runtime session.
---@private
local function control(method, params, callback)
  local session = current and current.session
  if type(session) ~= 'table' or type(session.control) ~= 'function' then
    if callback then
      callback(visual_error('session_unavailable', 'No runtime session is available'), nil)
    end
    return false
  end
  local ok, err = pcall(session.control, session, method, { params }, callback or function() end)
  if not ok and callback then
    callback(visual_error('control_failed', tostring(err)), nil)
  end
  return ok
end

-- The helper still needs a polling stream to produce visual_image events. It is
-- a transport pump only; no native/text visual is rendered from it.
--- Start the hidden helper's visual polling stream for a buffer.
--
-- Sends a `start_visual` control request with source 'native', view 'steps',
-- window 'strdl://visual/native' and the 'buffer' layout. This is a transport
-- pump only: it produces `visual_image` and `pattern_events` events but renders
-- no native or text visual itself. FPS comes from `visual.image.fps` (15 by
-- default).
---@param bufnr bufnr|nil Buffer to anchor the stream to.
---@return boolean Whether the control request was dispatched.
---@note Side effect: one `start_visual` control request to the session.
---@see strdl.visual.runtime.on_event
function M.ensure_inline_stream(bufnr)
  if not current or not current.enabled then
    return false
  end
  return control('start_visual', {
    source = 'native',
    view = VIEW,
    window = WINDOW,
    layout = 'buffer',
    fps = current.cfg.visual.image and current.cfg.visual.image.fps or 12,
    bufnr = bufnr,
  })
end

--- Resolve a valid buffer and zero-based row for an image anchor.
--
-- Falls back to the configured anchor buffer, then the current buffer, when
-- `bufnr` is absent or invalid. The row comes from `range.start_row` and is
-- clamped into the buffer's line range.
---@param bufnr bufnr|nil Preferred buffer.
---@param range table|nil Event range with an optional numeric `start_row`.
---@return bufnr The resolved, valid buffer number.
---@return number Clamped zero-based row.
---@private
local function anchor(bufnr, range)
  local fallback = current and current.anchor_bufnr or nil
  local target = type(bufnr) == 'number' and bufnr or fallback
  if not target or not vim.api.nvim_buf_is_valid(target) then
    target = vim.api.nvim_get_current_buf()
  end
  local row = type(range) == 'table' and type(range.start_row) == 'number'
    and range.start_row or 0
  local line_count = vim.api.nvim_buf_line_count(target)
  return target, math.max(0, math.min(math.floor(row), math.max(0, line_count - 1)))
end

--- Emit a one-time notice that no visual can be shown.
--
-- Sets the sticky `notice_sent` flag so the warning is raised at most once per
-- setup, and explicitly states that audio is unaffected.
---@note Side effect: a deferred WARN notification.
---@private
---@return nil Nothing; the function acts through side effects.
local function no_visual_notice()
  if not current or current.notice_sent then
    return
  end
  current.notice_sent = true
  notify('strdl.nvim: inline visuals require Neovim 0.13+ vim.ui.img; no visual is shown otherwise. '
    .. 'Audio is unaffected.', vim.log.levels.WARN)
end

--- Install the autocmd group that drives image-only visuals.
--
-- Registers `StrdlStatusChanged` (session lifecycle), `StrdlEvalPre` (anchor
-- capture), `StrdlEvalPost` (start the event stream and note widget
-- descriptors for the `vim.ui.img` backend) and `VimLeavePre` (shutdown).
-- Returns false when no augroup is configured.
---@return boolean Whether the autocmds were installed.
---@note Side effect: creates User and VimLeavePre autocmds in the group.
---@private
local function install_autocmds()
  if not current or not current.augroup then
    return false
  end
  local group = current.augroup
  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'StrdlStatusChanged',
    callback = function(args)
      if not current then
        return
      end
      local data = args.data or {}
      if data.state == 'ready' then
        current.session = runtime.instance()
      elseif data.state == 'absent' or data.state == 'stopped'
        or data.state == 'disconnected' or data.state == 'error' then
        current.session = nil
      end
    end,
    desc = 'strdl.nvim visual session lifecycle',
  })
  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'StrdlEvalPre',
    callback = function(args)
      local data = args.data or {}
      if type(data.bufnr) == 'number' and vim.api.nvim_buf_is_valid(data.bufnr) then
        current.anchor_bufnr = data.bufnr
      end
      if type(data.code) == 'string' then
        current.anchor_code = data.code
      end
    end,
    desc = 'strdl.nvim image-only visual anchor',
  })
  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'StrdlEvalPost',
    callback = function(args)
      if not current or not current.enabled then
        return
      end
      local data = args.data or {}
      local code = data.code or current.anchor_code
      if type(code) ~= 'string' then
        return
      end
      local bufnr, base_row = anchor(data.bufnr, data.range)
      local map_anchor = source_map.resolve({ bufnr = bufnr, session = data.session })
      if map_anchor and type(map_anchor.code_start_row) == 'number' then
        base_row = map_anchor.code_start_row
      end

      -- The native stream is the transport for pattern_events, whose per-token
      -- source ranges drive the current-note extmarks. Start it for every
      -- evaluation: a plain mini-notation pattern has no graphics widget, but
      -- its sounding token still needs those events. It is also independent of
      -- the image backend, so it must run before the backend check below.
      M.ensure_inline_stream(bufnr)

      if current.cfg.visual.inline.image_backend ~= 'vim.ui.img' then
        no_visual_notice()
        return
      end
      local sections = widgets.buffer_detect(bufnr) or {}
      local descriptors = {}
      for _, section in ipairs(sections) do
        descriptors[#descriptors + 1] = {
          name = section.name,
          row = base_row + (section.row or 0),
        }
      end
      if #descriptors > 0 then
        local ok, err = pcall(runtime_visual.note_widgets, bufnr, descriptors)
        if not ok then
          require('strdl.notify').warn('strdl.nvim widget descriptor sync failed: ' .. tostring(err))
        end
      end
    end,
    desc = 'strdl.nvim visual refresh and source-event transport',
  })
  vim.api.nvim_create_autocmd('WinLeave', {
    group = group,
    callback = function(args)
      if vim.api.nvim_buf_is_valid(args.buf) then
        runtime_visual.clear_backgrounds_for(args.buf)
      end
    end,
    desc = 'strdl.nvim clear full-window backgrounds when leaving a window',
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = group,
    callback = function() return M.shutdown() end,
    desc = 'strdl.nvim image-only visual cleanup',
  })
  return true
end

--- Initialise the visual module and its autocmds.
--
-- Shuts down previous state, resolves `cfg.visual` and creates the augroup when
-- visuals are enabled (`visual.enable == true`; the config default is false,
-- opt-in via `:StrdlVisual on` or `:StrdlGo`). Disabled mode skips autocmd setup.
---@param cfg table|nil Plugin config; `cfg.visual` is the visual subsystem config.
---@param options table|nil Options; `session` selects a runtime session.
---@return boolean Whether visuals are enabled.
---@see strdl.visual.set_enabled
function M.setup(cfg, options)
  M.shutdown()
  local opts = type(options) == 'table' and options or {}
  local visual = type(cfg) == 'table' and cfg.visual or {}
  current = {
    cfg = { visual = visual },
    enabled = visual.enable ~= false,
    session = opts.session or runtime.instance(),
    anchor_bufnr = nil,
    anchor_code = nil,
    notice_sent = false,
    augroup = nil,
    source = nil,
    presentation = 'inline',
  }
  if current.enabled then
    current.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
    install_autocmds()
  end
  return current.enabled
end

--- Apply the current enabled state to bridges and autocmds.
--
-- Tears down the existing augroup, then either re-enables the runtime,
-- visualization-editor and source-highlight bridges and reinstalls autocmds,
-- or disables those bridges. Enabling re-resolves the runtime instance so a
-- later `:StrdlVisual on` works after `:StrdlStart`.
---@note Side effect: creates/deletes augroups and toggles bridge subsystems.
---@private
---@return nil Nothing; the function acts through side effects.
local function apply_enabled()
  if not current then
    return
  end
  if current.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, current.augroup)
    current.augroup = nil
  end
  if current.enabled then
    -- The runtime bridges are set up from visual.enable at startup, so a
    -- later :StrdlVisual on must start them too, not just these autocmds.
    current.session = runtime.instance() or current.session
    runtime_visual.set_enabled(true)
    visualization_editor.set_enabled(true)
    local sh_cfg = current.cfg.visual.source_highlight or {}
    source_highlight.set_enabled(sh_cfg.enable ~= false)
    current.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
    install_autocmds()
  else
    runtime_visual.set_enabled(false)
    visualization_editor.set_enabled(false)
    source_highlight.set_enabled(false)
  end
end

--- Clear cached full-window background placements.
---
--- Delegates to the visual runtime so stop/pause/hush/panic remove stale
--- background frames without touching inline widget placements.
---@return boolean Always true.
---@note Side effect: deletes renderer background placements and cached state.
function M.clear_backgrounds()
  return runtime_visual.clear_backgrounds()
end

--- Reset visual bridges to the current enabled state without changing it.
--
-- Re-applies the enabled state so cached inline images, full-window
-- backgrounds, slider extmarks and source-highlight marks are cleared and
-- reattached, matching the visual reset performed by `:StrdlGo`. A no-op
-- before `M.setup` has run.
---@return boolean True when the visual state was reset; false before setup.
---@see strdl.visual.set_enabled
function M.reset()
  if not current then
    return false
  end
  apply_enabled()
  return true
end

--- Enable or disable inline visuals at runtime.
--
-- Updates the flag and applies the bridge/autocmd changes. When called from a
-- fast event context the work is deferred to the main loop so buffer and
-- autocmd APIs stay legal; the new state is returned immediately.
---@param enabled boolean `true` enables visuals; any other value disables them.
---@return boolean The resulting enabled state.
function M.set_enabled(enabled)
  if not current then
    return false
  end
  current.enabled = enabled == true
  -- Control callbacks run in Neovim's fast event context, where buffer and
  -- autocmd APIs are forbidden. Defer the bridge/autocmd work to the main loop
  -- so a keymap chained after :StrdlStart can enable images reliably.
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(function()
      if current then
        apply_enabled()
      end
    end)
    return current.enabled
  end
  apply_enabled()
  return current.enabled
end

--- Select the opt-in Hydra visual source and presentation mode.
---
--- Starts the helper's Hydra stream with the existing control path. No config
--- key, command name or protocol field is added; `background` is a client-side
--- presentation choice and never changes the helper frame shape. A missing
--- session or backend is reported through the callback and a non-modal notice.
---@param opts table|nil Options with `source` and optional `presentation`.
---@param callback callback|nil Called as `(err, result)`.
---@return boolean True when the control request was dispatched.
---@note Side effect: updates source state and sends one `start_visual` request.
function M.set_source(opts, callback)
  local options = type(opts) == 'table' and opts or {}
  local fail = function(code, message)
    if callback then
      callback(visual_error(code, message), nil)
    elseif code == 'visual_disabled' then
      notify('strdl.nvim: enable visuals with :StrdlVisual on before selecting a source')
    end
    return false
  end
  if options.source ~= 'hydra' then
    return fail('unsupported_source', 'Only the hydra visual source is selectable')
  end
  local presentation = options.presentation == 'background' and 'background' or 'inline'
  if not current or not current.enabled then
    return fail('visual_disabled', 'Enable visuals before selecting a source')
  end
  if current.cfg.visual.inline.image_backend ~= 'vim.ui.img' then
    no_visual_notice()
    return fail('backend_unavailable', 'No vim.ui.img image backend is configured')
  end
  current.source = options.source
  current.presentation = presentation
  runtime_visual.set_source(options.source, presentation)
  return control('start_visual', {
    source = 'hydra',
    view = HYDRA_VIEW,
    window = HYDRA_WINDOW,
    layout = 'buffer',
    fps = current.cfg.visual.image and current.cfg.visual.image.fps or 12,
    bufnr = current.anchor_bufnr,
  }, callback)
end

--- Report a retired visual command and build its error result.
--
-- Emits an INFO notice explaining that visuals are image-only, then returns a
-- `(nil, error)` pair with code 'retired'.
---@param name string Retired command name.
---@return nil Always nil as the first result.
---@return table Error table with `code = 'retired'` and `name` as message.
---@private
local function compat_notice(name)
  notify(':' .. name .. ' is retired: strdl.nvim renders inline images only. '
    .. 'Evaluate a pattern with a graphics call to see visuals.', vim.log.levels.INFO)
  return nil, visual_error('retired', name .. ' is retired')
end

--- Retired: `:StrdlVisual` no longer opens a separate visual window.
--
-- Compatibility shim delegating to `compat_notice`; inline visuals are
-- image-only and driven by evaluation.
---@param _ any Unused argument kept for compatibility.
---@return nil Always nil.
---@return table 'retired' error table.
function M.show(_) return compat_notice('StrdlVisual') end
--- Retired: `:StrdlVisualStop` is a no-op.
--
-- Compatibility shim delegating to `compat_notice`.
---@param _ any Unused argument kept for compatibility.
---@return nil Always nil.
---@return table 'retired' error table.
function M.stop(_) return compat_notice('StrdlVisualStop') end
--- Return the legacy visual summary text.
--
-- Unlike the other retired entry points this emits no notice; it returns a
-- single line explaining that visuals are image-only.
---@param _ any Unused argument kept for compatibility.
---@return table Table with a `text` list of summary lines.
function M.summary(_)
  return { text = { 'strdl.nvim uses image-only inline visuals; no textual summary.' } }
end
--- Retired: `:StrdlVisualSnapshot` is a no-op.
--
-- Compatibility shim delegating to `compat_notice`.
---@param _ any Unused argument kept for compatibility.
---@return nil Always nil.
---@return table 'retired' error table.
function M.snapshot(_) return compat_notice('StrdlVisualSnapshot') end
--- Retired: visual visibility control is a no-op.
--
-- Compatibility shim delegating to `compat_notice`.
---@param _ any Unused argument kept for compatibility.
---@return nil Always nil.
---@return table 'retired' error table.
function M.visibility(_) return compat_notice('StrdlVisual visibility') end
--- Retired: manual visual ticks are unnecessary.
--
-- Visual refreshes are event-driven; this always returns false.
---@return boolean Always false.
function M.tick() return false end

--- Report the current visual status.
--
-- Returns the enabled flag, the configured inline image backend (or false),
-- the attached session name and the native renderer status. Read-only.
---@return table Fields `enable`, `backend`, `session`, `source`,
---   `presentation` and `image`.
function M.status()
  return {
    enable = current and current.enabled or false,
    backend = current and current.cfg.visual.inline and current.cfg.visual.inline.image_backend or false,
    session = current and current.session and current.session.name or nil,
    source = current and current.source or nil,
    presentation = current and current.presentation or 'inline',
    image = current and runtime_visual.status() or nil,
  }
end

--- Report whether visuals are enabled (cleanup compatibility shim).
--
-- Does not tear down state; use `shutdown` for that. Kept for callers that
-- invoke cleanup on transport state changes.
---@param _ any Unused argument kept for compatibility.
---@return boolean Whether visuals are enabled.
---@see strdl.visual.shutdown
function M.cleanup(_)
  return current and current.enabled or false
end

--- Tear down all visual state.
--
-- Deletes the augroup, clears the module state and returns true. Called from
-- setup, on VimLeavePre and on explicit shutdown.
---@return boolean Always true.
---@note Side effect: deletes the augroup and drops session references.
function M.shutdown()
  if current then
    pcall(vim.api.nvim_del_augroup_by_id, current.augroup)
  end
  current = nil
  return true
end

return M
