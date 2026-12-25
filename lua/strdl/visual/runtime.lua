--- Runtime event bridge for image-only inline visuals.
--
-- Subscribes to a runtime session, translates `visual_image` events into
-- rendered frames and tracks widget anchors for redraws. The bridge is opt-in:
-- it activates only when `opts.enable == true` and an editor bridge table is
-- supplied. Helper callbacks arrive in a fast event context, so event handling
-- is deferred to Neovim's main loop.
---@module 'strdl.visual.runtime'

local M = {}

local native_img = require('strdl.visual.native_img')
local notify = require('strdl.notify')
local runtime = require('strdl.runtime')

local AUGROUP = 'strdl_visual_runtime'
local STOP_STATES = { stopped = true, disconnected = true, absent = true, error = true }
local HYDRA_SOURCE = 'hydra'
local HYDRA_INLINE_KEY = 'hydra:0'
local HYDRA_BACKGROUND_KEY = 'hydra:background'
local ANIMATE_BACKGROUND_KEY = 'animate:background'
-- Hydra and animate are base background layers; full-window draw frames
-- overlay them so all can run together without clearing each other on polls.
local BASE_BACKGROUND_ZINDEX = -10
local DRAW_BACKGROUND_ZINDEX = -9

local state = {
  enabled = false,
  session = nil,
  unsubscribe = nil,
  widgets = {},
  image_paths = {},
  image_params = {},
  image_active = {},
  image_renderer = nil,
  redraw_pending = false,
  notice_at = 0,
  notice_count = 0,
  setup_opts = nil,
  source = nil,
  presentation = 'inline',
}

--- Emit a throttled image-backend unavailable notice.
--
-- Rate-limits to one warning per five seconds and increments the notice count
-- reported by `status`. Points the user to `:checkhealth strdl`.
---@note Side effect: a safe WARN notification via `strdl.notify`.
---@private
---@return nil Nothing; the function acts through side effects.
local function unavailable()
  local uv = vim.uv or vim.loop
  local now = uv and type(uv.now) == 'function' and uv.now() or os.time()
  if now - state.notice_at < 5000 then
    return
  end
  state.notice_at = now
  state.notice_count = state.notice_count + 1
  notify.safe('strdl.nvim: vim.ui.img could not render inline visuals; no visual is shown. '
    .. 'Audio is unaffected. Check :checkhealth strdl.', vim.log.levels.WARN,
    { title = 'strdl.nvim' })
end

--- Reset all tracked widget and image state.
--
-- Drops widget descriptors, image paths/params and active placements, then
-- clears the renderer's cached images when it exposes `clear_all`.
---@note Side effect: clears renderer images; mutates the module state tables.
---@private
---@return nil Nothing; the function acts through side effects.
local function clear()
  state.widgets = {}
  state.image_paths = {}
  state.image_params = {}
  state.image_active = {}
  if state.image_renderer and type(state.image_renderer.clear_all) == 'function' then
    state.image_renderer.clear_all()
  end
end

--- Clear cached full-window background placements for one buffer.
---
--- `keep_key` preserves the frame about to be replaced. When `keep_base` is
--- true, the base `hydra:background` and `animate:background` placements
--- survive so draw overlays can coexist with them; otherwise all backgrounds
--- are removed (stop/panic).
---@param bufnr bufnr Buffer owning the placements.
---@param keep_key string|nil Background key to preserve, if any.
---@param keep_base boolean|nil Whether to preserve the base background layers.
---@private
---@return nil Nothing; deletes renderer placements and cached state.
local function clear_backgrounds(bufnr, keep_key, keep_base)
  local active = state.image_active[bufnr]
  if type(active) ~= 'table'
    or not state.image_renderer
    or type(state.image_renderer.clear) ~= 'function' then
    return
  end
  for key in pairs(active) do
    local is_scrim = key == 'strdl:scrim'
    local is_background = key:match(':background$') ~= nil
      and not (keep_base and (key == HYDRA_BACKGROUND_KEY
        or key == ANIMATE_BACKGROUND_KEY))
    if key ~= keep_key and (is_background or (is_scrim and not keep_base)) then
      pcall(state.image_renderer.clear, bufnr, key)
      active[key] = nil
      state.image_paths[key] = nil
      state.image_params[key] = nil
    end
  end
  if not keep_base and type(state.image_renderer.clear_scrim) == 'function' then
    pcall(state.image_renderer.clear_scrim, bufnr)
  end
end

--- Clear rendered images and reset tracked visual state.
---@return boolean Always true.
---@note Side effect: clears renderer placements and widget state.
---@see strdl.visual.runtime.clear
function M.clear_images()
  clear()
  return true
end

--- Clear all cached full-window background placements.
---
--- Called on stop, pause, hush and panic, which keep the runtime session
--- `ready` and therefore never emit a `stopped` status change to `clear()`.
--- Inline widget placements are left intact.
---@return boolean Always true.
---@note Side effect: deletes renderer background placements and cached state.
function M.clear_backgrounds()
  for bufnr in pairs(state.image_active) do
    clear_backgrounds(bufnr, nil)
  end
  return true
end

--- Clear full-window background placements for one buffer.
---
--- Used when the window showing the buffer is left (for example focus moves to
--- the sidebar or another split), so screen-absolute background frames do not
--- linger as stale or doubled visuals. Inline placements are left intact.
---@param bufnr bufnr Buffer whose window was left.
---@return boolean Always true.
---@note Side effect: deletes renderer background placements for `bufnr`.
function M.clear_backgrounds_for(bufnr)
  clear_backgrounds(bufnr, nil)
  return true
end

--- Subscribe to a runtime session's event stream.
--
-- Unsubscribes from any previous session first, then subscribes to its events
-- and routes them through `on_event`. A non-table session detaches only.
---@param session table|nil Session exposing `subscribe_events`.
---@note Side effect: replaces the stored unsubscribe callback.
---@see strdl.visual.runtime.on_event
---@return nil Nothing; the function acts through side effects.
function M.attach(session)
  if state.unsubscribe then
    pcall(state.unsubscribe)
    state.unsubscribe = nil
  end
  state.session = type(session) == 'table' and session or nil
  if state.session and type(state.session.subscribe_events) == 'function' then
    state.unsubscribe = state.session:subscribe_events(function(event)
      M.on_event(event)
    end)
  end
end

--- Register graphics widget descriptors found in a buffer's pattern.
--
-- Converts graphic sections into per-occurrence descriptors keyed as
-- `name:index`, matching the helper's per-method occurrence key. No-op when the
-- bridge is disabled or the buffer is invalid.
---@param bufnr bufnr Buffer that owns the widgets.
---@param sections table[] Graphic sections with `name` and optional `row`.
---@return boolean True when at least one descriptor was registered.
---@note Side effect: replaces `state.widgets[bufnr]`.
function M.note_widgets(bufnr, sections)
  if not state.enabled or type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  local widgets = {}
  local counts = {}
  for _, section in ipairs(sections or {}) do
    if type(section.name) == 'string' and section.name ~= '' then
      local index = counts[section.name] or 0
      counts[section.name] = index + 1
      widgets[#widgets + 1] = {
        name = section.name,
        row = section.row or 0,
        -- Matches the helper's per-method occurrence key, so two calls to the
        -- same graphic method get their own pattern, frame path and image.
        key = section.name .. ':' .. index,
      }
    end
  end
  if #widgets == 0 then
    state.widgets[bufnr] = nil
    return false
  end
  state.widgets[bufnr] = widgets
  return true
end

--- Build the per-buffer active-image lookup key.
---@param bufnr bufnr Buffer number.
---@param key string Widget key.
---@return string `bufnr:key` lookup key.
---@private
local function active_key(bufnr, key)
  return tostring(bufnr) .. ':' .. key
end

--- Test whether an active-image key belongs to a widget type.
--
-- Matches both the bare type key and keys with a `:occurrence` suffix.
---@param key string Active-image key.
---@param widget_type string Graphics method name.
---@return boolean True when the key is for that widget type.
---@private
local function belongs_to(key, widget_type)
  return key == widget_type or key:sub(1, #widget_type + 1) == widget_type .. ':'
end

--- Render a `visual_image` frame at every registered anchor of its widget.
--
-- Uses `params.widget_key` to target a single graphics call when present;
-- otherwise applies the frame to all anchors of the widget type (legacy path).
-- Clears anchors of the same widget that were not rendered in this frame.
---@param widget_type string Graphics method name from the event.
---@param params table Event params: `path`, optional `width`, `height`,
--   `widget_key`, `source` and `seq`.
---@return boolean|nil True when a render was attempted and succeeded, false
--   when an attempt failed, nil when no anchor was registered (normal).
---@note Side effects: renderer calls and `state.image_active` updates.
---@private
local function render_image(widget_type, params)
  local path = type(params) == 'table' and params.path or nil
  if not state.image_renderer or type(path) ~= 'string' then
    return false
  end
  -- A per-occurrence key from the helper identifies one graphics call. Without
  -- it, a frame is applied to every anchor of the same method (legacy path).
  local requested = type(params.widget_key) == 'string' and params.widget_key or nil
  local specific = requested ~= nil and requested ~= widget_type
  local rendered = {}
  local attempted = false
  for bufnr, widgets in pairs(state.widgets) do
    if vim.api.nvim_buf_is_valid(bufnr) then
      for index, widget in ipairs(widgets) do
        if widget.name == widget_type and (not specific or widget.key == requested) then
          attempted = true
          local key = widget.key or (widget_type .. ':' .. index .. ':' .. tostring(widget.row))
          local ok = state.image_renderer.render(bufnr, widget.row, {
            path = path,
            pixel_width = params.width,
            pixel_height = params.height,
            source = params.source,
            seq = params.seq,
            widget_type = widget_type,
            widget_key = key,
          })
          if ok then
            rendered[active_key(bufnr, key)] = { bufnr = bufnr, key = key }
          end
        end
      end
    end
  end

  local cleanup_key = specific and requested or widget_type
  for bufnr, active in pairs(state.image_active) do
    for key in pairs(active) do
      if belongs_to(key, cleanup_key) then
        if not rendered[active_key(bufnr, key)]
          and state.image_renderer and type(state.image_renderer.clear) == 'function' then
          state.image_renderer.clear(bufnr, key)
        end
        active[key] = nil
      end
    end
  end
  for _, entry in pairs(rendered) do
    state.image_active[entry.bufnr] = state.image_active[entry.bufnr] or {}
    state.image_active[entry.bufnr][entry.key] = true
  end
  -- nil means no anchor was registered for this widget type, which is normal:
  -- the helper emits every graphics widget each frame. Only a failed render
  -- attempt means the image backend is unavailable.
  if not attempted then
    return nil
  end
  return next(rendered) ~= nil
end

--- Render a Hydra frame without requiring a widget anchor.
---
--- Inline Hydra frames attach to the first line of the current buffer; the
--- opt-in background mode uses the renderer's window geometry branch and a
--- dedicated cache key. Both paths share the bounded image params cache so
--- later redraws can re-place the frame.
---@param params table Event params with `path`, optional `width`/`height` and `seq`.
---@return boolean|nil True when rendered, false on a backend failure, nil when
---   no usable buffer was found.
---@note Side effects: renderer calls and `state.image_active` updates.
---@private
local function render_hydra(params)
  if not state.image_renderer or type(params.path) ~= 'string' then
    return false
  end
  local bufnr = vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  local background = state.presentation == 'background'
  local key = background and HYDRA_BACKGROUND_KEY or HYDRA_INLINE_KEY
  local ok = state.image_renderer.render(bufnr, 0, {
    path = params.path,
    pixel_width = params.width,
    pixel_height = params.height,
    source = params.source,
    seq = params.seq,
    widget_type = HYDRA_SOURCE,
    widget_key = key,
    presentation = state.presentation,
    zindex = BASE_BACKGROUND_ZINDEX,
  })
  state.image_paths[key] = params.path
  state.image_params[key] = vim.deepcopy(params)
  if ok then
    state.image_active[bufnr] = state.image_active[bufnr] or {}
    state.image_active[bufnr][key] = true
  end
  return ok
end

--- Render a full-window background frame for an underscoreless draw method.
---
--- Uses `native_img.render`'s window-geometry branch with a dedicated cache
--- key, requiring no widget anchor and reserving no virtual rows.
---@param params table Event params with `path`, `widget_type`, optional
---   `width`, `height`, `source`, `seq`.
---@return boolean|nil True when rendered, false on backend failure, nil when
---   no usable buffer exists.
---@note Side effects: renderer calls and `state.image_active` updates.
---@private
local function render_full_window(params)
  if not state.image_renderer or type(params.path) ~= 'string' then
    return false
  end
  local bufnr = vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  local key = tostring(params.widget_type or 'background') .. ':background'
  clear_backgrounds(bufnr, key, true)
  local zindex = key == ANIMATE_BACKGROUND_KEY
    and BASE_BACKGROUND_ZINDEX or DRAW_BACKGROUND_ZINDEX
  local ok = state.image_renderer.render(bufnr, 0, {
    path = params.path,
    pixel_width = params.width,
    pixel_height = params.height,
    source = params.source,
    seq = params.seq,
    widget_type = params.widget_type,
    widget_key = key,
    presentation = 'background',
    zindex = zindex,
  })
  state.image_paths[key] = params.path
  state.image_params[key] = vim.deepcopy(params)
  if ok then
    state.image_active[bufnr] = state.image_active[bufnr] or {}
    state.image_active[bufnr][key] = true
  end
  return ok
end

--- Select the active visual source and presentation mode.
---
--- Only the opt-in `hydra` source is accepted. The inline presentation remains
--- the default; `background` uses the renderer's negative-z window mode.
---@param source string Visual source name.
---@param presentation string|nil `background` or `inline`.
---@return boolean True when the selection was accepted.
---@note Mutates the module source and presentation state.
function M.set_source(source, presentation)
  if source ~= HYDRA_SOURCE then
    return false
  end
  state.source = source
  state.presentation = presentation == 'background' and 'background' or 'inline'
  return true
end

--- Handle one runtime event.
--
-- Defers the whole handler to the main loop when called from a fast event
-- context. `visual_image` events need a string `path`; inline frames also need
-- `widget_type`, while the selected Hydra source and `presentation =
-- 'background'` frames render without an anchor.
-- The latest path and params are cached for later redraws.
---@param event table|nil Runtime event payload.
---@return boolean True for a deferred event or a rendered frame; false for
--   non-visual or invalid events.
---@see strdl.visual.runtime.render_image
function M.on_event(event)
  if type(event) ~= 'table' then
    return false
  end
  -- Helper stdout callbacks are fast events where buffer and window APIs are
  -- forbidden. Defer the whole handler to Neovim's main loop.
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(function()
      local ok, err = pcall(M.on_event, event)
      if not ok then
        require('strdl.notify').warn('strdl.nvim visual event failed: ' .. tostring(err))
      end
    end)
    return true
  end
  if event.type ~= 'visual_image' then
    return false
  end
  local params = event.params or {}
  if type(params.path) ~= 'string' then
    return false
  end
  if params.source == HYDRA_SOURCE and state.source == HYDRA_SOURCE then
    local result = render_hydra(params)
    if result == false then
      unavailable()
    end
    return result == true
  end
  if params.presentation == 'background' and params.widget_type ~= HYDRA_SOURCE then
    local result = render_full_window(params)
    if result == false then
      unavailable()
    end
    return result == true
  end
  local widget_type = params.widget_type
  if type(widget_type) ~= 'string' then
    return false
  end
  local widget_key = type(params.widget_key) == 'string' and params.widget_key or widget_type
  state.image_paths[widget_key] = params.path
  state.image_params[widget_key] = vim.deepcopy(params)
  local result = render_image(widget_type, params)
  if result then
    return true
  end
  if result == false then
    unavailable()
  end
  return false
end

-- Cursor autocmds run before Neovim paints the screen. Deferring the re-render
-- lets us re-assert placeholders after the redraw instead of before it, and the
-- pending flag coalesces bursts of cursor movement into one terminal update.
--- Coalesce redraw requests onto the main loop.
--
-- Schedules at most one `redraw` per burst so cursor autocmds can re-assert
-- placeholders after Neovim paints. No-op when disabled.
---@note Side effect: a `vim.schedule` callback.
---@return nil Nothing; the function acts through side effects.
function M.schedule_redraw()
  if state.redraw_pending or not state.enabled then
    return
  end
  state.redraw_pending = true
  vim.schedule(function()
    state.redraw_pending = false
    M.redraw()
  end)
end

-- Terminal redraws during cursor movement can overwrite unicode placeholder
-- cells with the image's foreground colour. Re-assert cached frames so the
-- placeholders are restored immediately.
--- Re-assert cached image frames after a terminal redraw.
--
-- Re-renders every active frame so unicode placeholder cells are restored, and
-- drops active entries for invalid buffers. No-op when disabled or without a
-- renderer.
---@note Side effect: renderer calls; mutates `state.image_active`.
---@return nil Nothing; the function acts through side effects.
function M.redraw()
  if not state.enabled or not state.image_renderer then
    return
  end
  for bufnr, active in pairs(state.image_active) do
    if not vim.api.nvim_buf_is_valid(bufnr) then
      state.image_active[bufnr] = nil
    else
      for key in pairs(active) do
        for _, widget in ipairs(state.widgets[bufnr] or {}) do
          if (widget.key or widget.name) == key then
            local params = state.image_params[key] or state.image_params[widget.name]
            if params and type(params.path) == 'string' then
              pcall(state.image_renderer.render, bufnr, widget.row, {
                path = params.path,
                pixel_width = params.width,
                pixel_height = params.height,
                source = params.source,
                widget_type = widget.name,
                widget_key = key,
              })
            end
            break
          end
        end
      end
    end
  end
end

--- Initialise the visual runtime bridge.
--
-- Retains options for later re-enabling, then shuts down existing state.
-- Enables only when `opts.enable == true` and `opts.editor` is a table. Resolves
-- the renderer (`opts.image_renderer` or the native module), installs its
-- autocmds when it is the native module, and watches `VimLeavePre` and
-- `StrdlStatusChanged` for lifecycle. Attaches to the given or current session.
---@param opts table|nil Options: `enable`, `editor`, `image_renderer`,
--   `image_backend`, `session`.
---@return boolean Whether the bridge is enabled.
---@note Side effect: creates augroups and renderer autocmds, subscribes to
--   session events.
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  -- Keep the original options so a later :StrdlVisual on can re-enable the
  -- bridge without losing the configured renderer, backend, or session.
  state.setup_opts = opts
  M.shutdown()
  if opts.enable ~= true or type(opts.editor) ~= 'table' then
    return false
  end
  state.enabled = true
  state.image_renderer = opts.image_renderer or native_img
  if state.image_renderer == native_img then
    state.image_renderer.setup({ backend = opts.image_backend, background = opts.background })
    if type(state.image_renderer.install_autocmds) == 'function' then
      state.image_renderer.install_autocmds()
    end
  end
  state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = state.augroup,
    callback = function() M.shutdown() end,
    desc = 'strdl.nvim image-only visual cleanup',
  })
  vim.api.nvim_create_autocmd('User', {
    group = state.augroup,
    pattern = 'StrdlStatusChanged',
    callback = function(args)
      local data = args.data or {}
      if STOP_STATES[data.state] then
        clear()
      elseif data.state == 'ready' and not state.unsubscribe then
        -- setup() runs before the runtime exists in normal startup; attach as
        -- soon as the session reports ready so visual_image events are seen.
        M.attach(runtime.instance())
      end
    end,
  })
  local session = opts.session or runtime.instance()
  if session then
    M.attach(session)
  end
  return true
end

--- Enable or disable the visual runtime bridge.
--
-- Disabling shuts the bridge down; enabling reuses the saved setup options and
-- the current runtime instance so `:StrdlVisual on` works after `:StrdlStart`.
---@param enabled boolean `true` enables the bridge.
---@return boolean The resulting enabled state.
---@see strdl.visual.runtime.setup
function M.set_enabled(enabled)
  if enabled ~= true then
    return M.shutdown()
  end
  local opts = state.setup_opts or {}
  opts.enable = true
  if type(opts.editor) ~= 'table' then
    opts.editor = {}
  end
  local session = runtime.instance()
  if session then
    opts.session = session
  end
  return M.setup(opts)
end

--- Report the visual runtime bridge status.
--
-- Counts active images and registered widgets and reports the attached session
-- and throttled notice count. Read-only.
---@return table Status with `enable`, `session`, `images`, `widgets` and
--   `notices`.
function M.status()
  local active = 0
  for _, entries in pairs(state.image_active) do
    active = active + vim.tbl_count(entries)
  end
  return {
    enable = state.enabled,
    session = state.session and state.session.name or nil,
    images = active,
    widgets = (function()
      local count = 0
      for _, widgets in pairs(state.widgets) do
        count = count + #widgets
      end
      return count
    end)(),
    notices = state.notice_count,
  }
end

--- Tear down the visual runtime bridge.
--
-- Unsubscribes from events, deletes the augroup, clears images and shuts the
-- renderer down. Idempotent.
---@return boolean Always true.
---@note Side effect: removes autocmds and renderer state.
function M.shutdown()
  if state.unsubscribe then
    pcall(state.unsubscribe)
    state.unsubscribe = nil
  end
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  clear()
  if state.image_renderer and type(state.image_renderer.shutdown) == 'function' then
    pcall(state.image_renderer.shutdown)
  end
  state.image_renderer = nil
  state.session = nil
  state.enabled = false
  return true
end

return M
