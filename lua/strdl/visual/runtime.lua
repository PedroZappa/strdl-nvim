local M = {}

local inline_image = require('strdl.visual.inline_image')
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
  image_active = {},
  image_renderer = nil,
  notice_at = 0,
  notice_count = 0,
}

local function unavailable()
  local uv = vim.uv or vim.loop
  local now = uv and type(uv.now) == 'function' and uv.now() or os.time()
  if now - state.notice_at < 5000 then
    return
  end
  state.notice_at = now
  state.notice_count = state.notice_count + 1
  notify.safe('strdl.nvim: image.nvim could not render inline visuals; no visual is shown. '
    .. 'Audio is unaffected. Check :checkhealth strdl.', vim.log.levels.WARN,
    { title = 'strdl.nvim' })
end

local function clear()
  state.widgets = {}
  state.image_paths = {}
  state.image_active = {}
  if state.image_renderer and type(state.image_renderer.clear_all) == 'function' then
    state.image_renderer.clear_all()
  end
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
  for _, section in ipairs(sections or {}) do
    if type(section.name) == 'string' and section.name ~= '' then
      widgets[#widgets + 1] = { name = section.name, row = section.row or 0 }
    end
  end
  if #widgets == 0 then
    state.widgets[bufnr] = nil
    return false
  end
  state.widgets[bufnr] = widgets
  return true
end

local function render_image(widget_type, params)
  local path = type(params) == 'table' and params.path or nil
  if not state.image_renderer or type(path) ~= 'string' then
    return false
  end
  local rendered = false
  local rendered_bufnr = nil
  local attempted = false
  for bufnr, widgets in pairs(state.widgets) do
    if vim.api.nvim_buf_is_valid(bufnr) then
      for _, widget in ipairs(widgets) do
        if widget.name == widget_type then
          attempted = true
          rendered = state.image_renderer.render(bufnr, widget.row, {
            path = path,
            pixel_width = params.width,
            pixel_height = params.height,
            source = params.source,
            widget_type = widget_type,
          })
          if rendered then
            rendered_bufnr = bufnr
          end
          break
        end
      end
    end
    if rendered then
      break
    end
  end

  for bufnr, active in pairs(state.image_active) do
    if active[widget_type] then
      if not (rendered and rendered_bufnr == bufnr)
        and state.image_renderer and type(state.image_renderer.clear) == 'function' then
        state.image_renderer.clear(bufnr, widget_type)
      end
      active[widget_type] = nil
    end
  end
  if rendered and rendered_bufnr then
    state.image_active[rendered_bufnr] = state.image_active[rendered_bufnr] or {}
    state.image_active[rendered_bufnr][widget_type] = true
  end
  -- nil means no anchor was registered for this widget type, which is normal:
  -- the helper emits every graphics widget each frame. Only a failed render
  -- attempt means the image backend is unavailable.
  if not attempted then
    return nil
  end
  return rendered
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
  state.image_paths[widget_type] = params.path
  local result = render_image(widget_type, params)
  if result then
    return true
  end
  if result == false then
    unavailable()
  end
  return false
end

function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  M.shutdown()
  if opts.enable ~= true or type(opts.editor) ~= 'table' then
    return false
  end
  state.enabled = true
  state.image_renderer = opts.image_renderer or inline_image
  if state.image_renderer == inline_image then
    state.image_renderer.setup({ backend = opts.image_backend })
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
  state.image_renderer = nil
  state.session = nil
  state.enabled = false
  return true
end

return M
