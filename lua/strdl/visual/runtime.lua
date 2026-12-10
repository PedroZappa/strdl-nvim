local M = {}

local native_img = require('strdl.visual.native_img')
local notify = require('strdl.notify')
local runtime = require('strdl.runtime')

local AUGROUP = 'strdl_visual_runtime'
local STOP_STATES = { stopped = true, disconnected = true, absent = true, error = true }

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
}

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

local function clear()
  state.widgets = {}
  state.image_paths = {}
  state.image_params = {}
  state.image_active = {}
  if state.image_renderer and type(state.image_renderer.clear_all) == 'function' then
    state.image_renderer.clear_all()
  end
end

function M.clear_images()
  clear()
  return true
end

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

local function active_key(bufnr, key)
  return tostring(bufnr) .. ':' .. key
end

local function belongs_to(key, widget_type)
  return key == widget_type or key:sub(1, #widget_type + 1) == widget_type .. ':'
end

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

function M.on_event(event)
  if type(event) ~= 'table' then
    return false
  end
  -- Helper stdout callbacks are fast events where buffer and window APIs are
  -- forbidden. Defer the whole handler to Neovim's main loop.
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(function()
      M.on_event(event)
    end)
    return true
  end
  if event.type ~= 'visual_image' then
    return false
  end
  local params = event.params or {}
  local widget_type = params.widget_type
  if type(widget_type) ~= 'string' or type(params.path) ~= 'string' then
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
    state.image_renderer.setup({ backend = opts.image_backend })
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
