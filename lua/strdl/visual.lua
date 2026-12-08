local M = {}

local config_module = require('strdl.config')
local runtime = require('strdl.runtime')
local visual_state = require('strdl.visual.state')
local visual_stream = require('strdl.visual.stream')
local backend_module = require('strdl.visual.backend')
local image = require('strdl.visual.image')
local native = require('strdl.visual.native')
local focus = require('strdl.visual.focus')
local snapshot_module = require('strdl.visual.snapshot')
local accessibility = require('strdl.visual.accessibility')
local summary_module = require('strdl.visual.summary')
local inline_renderer = require('strdl.visual.inline')
local runtime_visual = require('strdl.visual.runtime')

local FILETYPE = 'strdl-visual'
local TRANSITION_HOOK = '__strdl_visual_transition_hook'
local DEFAULT_QUEUE_LIMIT = 4
local MAX_CLEANUPS = 16
local INLINE_GROUP = 'strdl_visual_inline'

local current = nil

-- The helper only knows the original four layouts. Inline is a Neovim-only
-- presentation mode, so advertise the closest existing layout on the wire.
local function wire_layout(layout)
  return layout == 'inline' and 'buffer' or layout
end

local function cursor_row()
  local row = vim.api.nvim_win_get_cursor(0)[1] - 1
  return math.max(0, row)
end

local function resolve_anchor(opts)
  opts = opts or {}
  local bufnr = opts.bufnr or current.anchor and current.anchor.bufnr
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    bufnr = vim.api.nvim_get_current_buf()
  end
  local row
  local range = opts.source_range or (current.anchor and current.anchor.range)
  if type(range) == 'table' and type(range.end_row) == 'number' then
    -- Whole-buffer evals cover the file; the generating expression is the
    -- last line of the range, not its first line.
    row = range.end_row
  elseif type(range) == 'table' and type(range.start_row) == 'number' then
    row = range.start_row
  else
    row = cursor_row()
  end
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  return bufnr, math.max(0, math.min(math.floor(row), math.max(0, line_count - 1)))
end

local function is_integer(value)
  return type(value) == 'number' and value == math.floor(value)
end

local function visual_error(code, message)
  return { code = code, message = message }
end

local function notify(message, level)
  local function fire()
    local fn = current and current.notify or vim.notify
    local ok, err = pcall(fn, message, level or vim.log.levels.WARN, { title = 'strdl.nvim visual' })
    if not ok then
      pcall(vim.notify, 'strdl visual notification failed: ' .. tostring(err), vim.log.levels.WARN)
    end
  end
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fire)
  else
    fire()
  end
end

local function write_lines(bufnr, lines)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  local modifiable = vim.api.nvim_buf_get_option(bufnr, 'modifiable')
  if not modifiable then
    vim.api.nvim_buf_set_option(bufnr, 'modifiable', true)
  end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines or {})
  vim.api.nvim_buf_set_option(bufnr, 'modifiable', modifiable)
  return true
end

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

-- Starts the native event stream needed by animated inline widgets without
-- rendering a placeholder over their already-posted virtual lines.
function M.ensure_inline_stream(bufnr)
  if not current or not current.enabled then
    return false
  end
  local record = current.state:source('native')
  if record.active then
    return true
  end
  local view = current.cfg.visual.native and current.cfg.visual.native.style or 'steps'
  return control('start_visual', {
    source = 'native',
    view = view,
    window = visual_state.WINDOWS.native,
    layout = wire_layout('inline'),
    fps = current.cfg.visual.image and current.cfg.visual.image.fps or 12,
    bufnr = bufnr,
  })
end

local function stop_timer()
  if not current or not current.timer then
    return
  end
  local timer = current.timer
  current.timer = nil
  if type(timer) == 'table' or type(timer) == 'userdata' then
    if type(timer.stop) == 'function' then
      pcall(timer.stop, timer)
    end
    if type(timer.close) == 'function'
      and (type(timer.is_closing) ~= 'function' or not timer:is_closing()) then
      pcall(timer.close, timer)
    end
  elseif type(timer) == 'number' then
    pcall(vim.fn.timer_stop, timer)
  end
end

local function any_active()
  if not current then
    return false
  end
  for _, name in ipairs(visual_state.SOURCES) do
    if current.state:source(name).active then
      return true
    end
  end
  return false
end

local function schedule_tick()
  stop_timer()
  if not current or not any_active() then
    return
  end
  local fps = current.cfg.visual.image.fps or 15
  local interval = math.max(16, math.floor(1000 / fps))
  current.timer = vim.defer_fn(function()
    current.timer = nil
    if not current then
      return
    end
    pcall(M.tick)
    schedule_tick()
  end, interval)
end

local function hook_transition(session)
  if type(session) ~= 'table' or type(session.transition) ~= 'function' or session[TRANSITION_HOOK] then
    return function() end
  end
  local original = session.transition
  session[TRANSITION_HOOK] = true
  local wrapped = function(self, state_name, extra)
    local result = original(self, state_name, extra)
    if (state_name == 'disconnected' or state_name == 'absent')
      and current and current.session == self then
      M.cleanup('runtime_' .. state_name)
    end
    return result
  end
  session.transition = wrapped
  return function()
    if session.transition == wrapped then
      session.transition = original
    end
    session[TRANSITION_HOOK] = nil
  end
end

local function close_source(source)
  if not current then
    return false
  end
  local record = current.state:source(source)
  local win = record.win
  local bufnr = record.bufnr

  if record.layout == 'inline' then
    if record.anchor_bufnr and vim.api.nvim_buf_is_valid(record.anchor_bufnr) then
      current.inline:clear(record.anchor_bufnr)
    end
    if bufnr and vim.api.nvim_buf_is_valid(bufnr)
      and vim.api.nvim_buf_get_name(bufnr):find('strdl://visual/', 1, true) == 1 then
      pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
    end
    current.state:deactivate(source)
    return true
  end

  if win and vim.api.nvim_win_is_valid(win) then
    focus.restore(record)
    if record.layout ~= 'focus' and vim.api.nvim_get_current_win() == win
      and current.origin_win and vim.api.nvim_win_is_valid(current.origin_win) then
      pcall(vim.api.nvim_set_current_win, current.origin_win)
    end
    if win == current.origin_win and current.origin_bufnr
      and vim.api.nvim_buf_is_valid(current.origin_bufnr) then
      pcall(vim.api.nvim_win_set_buf, current.origin_win, current.origin_bufnr)
    elseif win ~= current.origin_win then
      pcall(vim.api.nvim_win_close, win, true)
    end
  end

  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    local name = vim.api.nvim_buf_get_name(bufnr)
    if name:find('strdl://visual/', 1, true) == 1 then
      pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
    end
  end

  current.state:deactivate(source)
  return true
end

local function open_source(source, layout)
  local name = visual_state.WINDOWS[source]
  if layout == 'inline' then
    -- No managed window: the visual lives as virtual lines in the source
    -- buffer. Keep a hidden scratch buffer so status/cleanup shapes stay
    -- identical to the window layouts.
    local inline_bufnr = vim.api.nvim_create_buf(false, true)
    local named, name_err = pcall(vim.api.nvim_buf_set_name, inline_bufnr, name)
    if not named then
      pcall(vim.api.nvim_buf_delete, inline_bufnr, { force = true })
      return nil, visual_error('window_conflict', 'visual window name is already in use: ' .. tostring(name_err))
    end
    vim.api.nvim_buf_set_option(inline_bufnr, 'buflisted', false)
    vim.api.nvim_buf_set_option(inline_bufnr, 'bufhidden', 'wipe')
    vim.api.nvim_buf_set_option(inline_bufnr, 'modifiable', false)
    vim.api.nvim_buf_set_option(inline_bufnr, 'filetype', FILETYPE)
    return inline_bufnr, nil
  end
  local bufnr = vim.api.nvim_create_buf(false, true)
  local named, name_err = pcall(vim.api.nvim_buf_set_name, bufnr, name)
  if not named then
    pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
    return nil, visual_error('window_conflict', 'visual window name is already in use: ' .. tostring(name_err))
  end

  vim.api.nvim_buf_set_option(bufnr, 'buflisted', false)
  vim.api.nvim_buf_set_option(bufnr, 'bufhidden', 'wipe')
  vim.api.nvim_buf_set_option(bufnr, 'modifiable', false)
  vim.api.nvim_buf_set_option(bufnr, 'filetype', FILETYPE)

  local win
  local ok, open_err = pcall(function()
    if layout == 'float' then
      win = vim.api.nvim_open_win(bufnr, false, {
        relative = 'editor',
        width = math.min(100, math.max(40, vim.o.columns - 4)),
        height = math.min(24, math.max(8, vim.o.lines - 4)),
        row = 1,
        col = 1,
        border = 'rounded',
      })
    elseif layout == 'buffer' then
      win = current.origin_win or vim.api.nvim_get_current_win()
      vim.api.nvim_win_set_buf(win, bufnr)
    else
      win = vim.api.nvim_open_win(bufnr, false, { split = 'below', height = 10 })
    end
  end)
  if not ok or not win or not vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
    return nil, visual_error('window_open_failed', 'could not open visual window: ' .. tostring(open_err))
  end

  local origin_win = current.origin_win or vim.api.nvim_get_current_win()
  vim.w[win].strdl_layout = layout
  vim.w[win].strdl_source = source
  if layout == 'focus' then
    current.origin_win = origin_win
    local focus_origin = focus.project(win, source, origin_win)
    local focus_ok, focus_err = pcall(vim.api.nvim_set_current_win, win)
    if not focus_ok then
      pcall(vim.api.nvim_win_close, win, true)
      pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
      return nil, visual_error('window_open_failed', 'could not focus visual window: ' .. tostring(focus_err))
    end
    return bufnr, win, focus_origin
  end

  return bufnr, win
end

local function option_table(opts)
  if type(opts) == 'string' then
    return { source = opts }
  end
  return type(opts) == 'table' and opts or {}
end

local function requested_sources(opts, default)
  local source = opts.source or default or 'all'
  if source == 'all' then
    return vim.deepcopy(visual_state.SOURCES)
  end
  if not visual_state.is_source(source) then
    return nil, visual_error('invalid_source', 'visual source must be draw, hydra, native, or all')
  end
  return { source }
end

local function view_for(source, opts)
  if source == 'native' then
    return opts.view or opts.native_view or current.cfg.visual.native.style or 'steps'
  end
  if source == 'hydra' then
    return opts.view or 'hydra'
  end
  return opts.view or opts.draw_view or 'pianoroll'
end

function M.setup(cfg, options)
  if current then
    M.shutdown()
  end

  cfg = vim.deepcopy(cfg or config_module.get() or config_module.defaults())
  options = options or {}
  local session = options.session or runtime.instance()
  local enabled = cfg.visual.enable ~= false
  local visual_cfg = cfg.visual or {}
  local accessible = accessibility.normalize(visual_cfg.accessible)

  local selector, selector_err = backend_module.new({
    backend = options.backend or (visual_cfg.image and visual_cfg.image.backend) or 'auto',
    features = options.features,
    executable = options.executable,
    write_lines = write_lines,
    accessible = accessible,
  })

  local visual = visual_state.new({
    queue_limit = options.queue_limit or DEFAULT_QUEUE_LIMIT,
    event_window_cycles = visual_cfg.native and visual_cfg.native.event_window_cycles or 4,
  })
  local native_renderer = native.new({
    width = visual_cfg.native and visual_cfg.native.width,
    height = visual_cfg.native and visual_cfg.native.height,
    event_window_cycles = visual_cfg.native and visual_cfg.native.event_window_cycles,
    accessible = accessible,
  })

  current = {
    cfg = cfg,
    session = session,
    enabled = enabled,
    accessible = accessible,
    notify = options.notify or vim.notify,
    features = options.features,
    executable = options.executable,
    state = visual,
    native = native_renderer,
    inline = inline_renderer.new({
      max_lines = visual_cfg.inline and visual_cfg.inline.max_lines or 12,
      show_header = not (visual_cfg.inline and visual_cfg.inline.show_header == false),
    }),
    anchor = nil,
    selector = selector,
    selector_err = selector_err,
    stream = visual_stream.new({
      state = visual,
      session = enabled and session or nil,
      max_frame_bytes = visual_cfg.image and visual_cfg.image.max_frame_bytes or 1048576,
      on_warning = function(code, message)
        notify('strdl visual: ' .. code .. ': ' .. message, vim.log.levels.WARN)
      end,
      on_batch = function(batch)
        if not current or not current.accessible.event_summary then
          return
        end
        local summary = summary_module.from_batch(batch, {
          view = batch.view,
          cycle = batch.cycle,
          cycle_window = current.cfg.visual.native and current.cfg.visual.native.event_window_cycles,
          accessible = current.accessible,
        })
        accessibility.log_summary(current.session, summary, current.accessible)
      end,
    }),
    restore_transition = nil,
    timer = nil,
    origin_win = nil,
    origin_bufnr = nil,
    cleanups = {},
  }

  if enabled and session then
    current.restore_transition = hook_transition(session)
  end

  -- Remember the last evaluated range so an inline visual can attach to the
  -- code line that generated it without changing the helper protocol.
  vim.api.nvim_create_augroup(INLINE_GROUP, { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = INLINE_GROUP,
    pattern = 'StrdlEvalPre',
    callback = function(args)
      local data = args.data or {}
      if type(data.bufnr) == 'number' and vim.api.nvim_buf_is_valid(data.bufnr) then
        current.anchor = { bufnr = data.bufnr, range = data.range, code = data.code }
      end
    end,
    desc = 'strdl.nvim inline visual anchor',
  })
  vim.api.nvim_create_autocmd('User', {
    group = INLINE_GROUP,
    pattern = 'StrdlEvalPost',
    callback = function(args)
      if not current then
        return
      end
      local data = args.data or {}
      local anchor_bufnr, anchor_row = resolve_anchor({
        bufnr = data.bufnr,
        source_range = data.range,
      })
      if not anchor_bufnr then
        return
      end
      local record = current.state:source('native')
      if record and record.active and record.layout == 'inline' then
        record.anchor_bufnr = anchor_bufnr
        record.anchor_row = anchor_row
      end
      if current.cfg.visual.eval_inline == false then
        return
      end
      local code = data.code or (current.anchor and current.anchor.code)
      if not code then
        return
      end
      local range = data.range or (current.anchor and current.anchor.range)
      local base_row = anchor_row
      if type(range) == 'table' and type(range.start_row) == 'number' then
        base_row = range.start_row
      end
      local sections = current.inline:from_code_sections(code, {
        width = current.cfg.visual.native and current.cfg.visual.native.width or 32,
      })
      for _, section in ipairs(sections) do
        section.row = math.max(0, base_row + section.row)
      end
      current.inline:render_at(anchor_bufnr, sections, {
        highlight = 'StrdlVisualNote',
      })
      pcall(runtime_visual.note_widgets, anchor_bufnr, sections)
      -- Inline widgets need a native event stream to animate. Starting it here
      -- keeps eval-only workflows animated without an explicit :StrdlVisual.
      local native_record = current.state:source('native')
      if not native_record.active then
        M.ensure_inline_stream(anchor_bufnr)
      end
    end,
    desc = 'strdl.nvim inline visual eval refresh',
  })

  vim.api.nvim_create_augroup('strdl_visual_cleanup', { clear = true })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = 'strdl_visual_cleanup',
    callback = function()
      M.cleanup('VimLeavePre')
      return nil
    end,
    desc = 'strdl.nvim visual cleanup',
  })

  return M
end

function M.is_setup()
  return current ~= nil
end

function M._current()
  return current
end

function M.tick()
  if not current or not current.enabled then
    return false
  end

  local pause_when_hidden = current.cfg.visual.image.pause_when_hidden ~= false
  if current.selector and current.selector.enabled then
    for _, source in ipairs(visual_state.IMAGE_SOURCES) do
      local record = current.state:source(source)
      if record.active and not (pause_when_hidden and record.paused) then
        local frame = current.state:pop_frame(source)
        if frame then
          local context = {
            bufnr = record.bufnr,
            win = record.win,
            layout = record.layout,
            source = source,
            view = record.view,
          }
          local ok, result, failures = image.render(current.selector, frame, context, function(failure)
            current.state:record_diagnostic(failure.code, failure.message, {
              source = source,
              stream_id = frame.stream_id,
              seq = frame.seq,
            })
            notify('strdl visual backend ' .. failure.name .. ': ' .. failure.message, vim.log.levels.WARN)
          end)
          if ok then
            current.state:mark_rendered(source)
          else
            current.state:record_diagnostic(result.code or 'backend_failed', result.message, {
              source = source,
              stream_id = frame.stream_id,
              seq = frame.seq,
            })
            if #failures == 0 then
              notify('strdl visual frame dropped: ' .. (result.message or 'render failed'), vim.log.levels.WARN)
            end
          end
        end
      end
    end
  end

  local native_record = current.state:source('native')
  if native_record.active and not (pause_when_hidden and native_record.paused) then
    local batch = current.state:pop_batch('native')
    if batch then
      local rendered, err
      if native_record.layout == 'inline' then
        local lines = current.native:build(batch, native_record.view)
        local highlight = accessibility.highlight(
          current.accessible, 'StrdlVisualNote', 'StrdlVisualNoteColorblind'
        )
        rendered, err = current.inline:render(
          native_record.anchor_bufnr, native_record.anchor_row, lines,
          { highlight = highlight }
        )
      else
        rendered, err = current.native:render(native_record.bufnr, batch, {
          view = native_record.view,
          accessible = current.accessible,
        })
      end
      if rendered then
        current.state:mark_rendered('native')
      else
        current.state:record_diagnostic(err.code, err.message, {
          source = 'native',
          stream_id = batch.stream_id,
          seq = batch.seq,
        })
      end
    end
  end

  return true
end

function M.show(opts)
  opts = option_table(opts)
  if not current then
    M.setup()
  end
  if not current.enabled then
    return nil, visual_error('visuals_disabled', 'Visual features are disabled in this configuration')
  end

  local sources, source_err = requested_sources(opts, current.cfg.visual.default_source)
  if source_err then
    return nil, source_err
  end
  local layout = opts.layout or current.cfg.visual.layout
  if not visual_state.is_layout(layout) then
    return nil, visual_error('invalid_layout', 'layout must be float, split, buffer, focus, or inline')
  end
  if layout == 'inline' and opts.source == nil then
    opts.source = 'native'
    sources, source_err = requested_sources(opts, current.cfg.visual.default_source)
    if source_err then
      return nil, source_err
    end
  elseif opts.layout == nil and layout == 'inline' then
    -- Inline is the default, but an explicitly requested image source still
    -- needs a window because PNG frames cannot live in virtual lines.
    for _, source in ipairs(sources or {}) do
      if source ~= 'native' then
        layout = 'float'
        break
      end
    end
  end
  if layout == 'inline' then
    for _, source in ipairs(sources or {}) do
      if source ~= 'native' then
        return nil, visual_error('inline_source_unsupported',
          'inline layout supports the native source only; PNG draw/hydra frames cannot render in virtual lines')
      end
    end
  end
  if opts.session and current.session and opts.session ~= current.session.name then
    return nil, visual_error('session_mismatch', 'visual supports only the active runtime session')
  end

  local fps = opts.fps or current.cfg.visual.image.fps
  if not is_integer(fps) or fps <= 0 then
    return nil, visual_error('invalid_fps', 'fps must be a positive integer')
  end
  local max_frame_bytes = opts.max_frame_bytes or current.cfg.visual.image.max_frame_bytes
  if not is_integer(max_frame_bytes) or max_frame_bytes <= 0 then
    return nil, visual_error('invalid_frame_size', 'max_frame_bytes must be a positive integer')
  end
  local pause_when_hidden = opts.pause_when_hidden
  if pause_when_hidden == nil then
    pause_when_hidden = current.cfg.visual.image.pause_when_hidden ~= false
  end

  local views = {}
  for _, source in ipairs(sources) do
    local view = view_for(source, opts)
    if not visual_state.is_view(source, view) then
      return nil, visual_error('invalid_view', 'invalid view for ' .. source .. ': ' .. tostring(view))
    end
    views[source] = view
  end

  if opts.backend ~= nil then
    local selector, err = backend_module.new({
      backend = opts.backend,
      features = current.features,
      executable = current.executable,
      write_lines = write_lines,
      accessible = current.accessible,
    })
    if err then
      return nil, err
    end
    current.selector = selector
    current.selector_err = nil
  end
  if not current.selector and current.selector_err then
    return nil, current.selector_err
  end

  current.cfg.visual.image.fps = fps
  current.cfg.visual.image.max_frame_bytes = max_frame_bytes
  current.cfg.visual.image.pause_when_hidden = pause_when_hidden
  current.stream.max_frame_bytes = max_frame_bytes
  current.stream.pause_when_hidden = pause_when_hidden
  current.stream:sync_pause_flags()
  if current.stream.unsubscribe == nil and current.session then
    current.stream:attach(current.session)
  end
  current.origin_win = current.origin_win or vim.api.nvim_get_current_win()
  current.origin_bufnr = current.origin_bufnr or vim.api.nvim_get_current_buf()

  control('configure_visual', {
    fps = fps,
    max_frame_bytes = max_frame_bytes,
    layout = wire_layout(layout),
    pause_when_hidden = pause_when_hidden,
    accessible = vim.deepcopy(current.accessible),
    sources = {
      draw = { enabled = current.state:source('draw').active or vim.tbl_contains(sources, 'draw') },
      hydra = { enabled = current.state:source('hydra').active or vim.tbl_contains(sources, 'hydra') },
      native = { enabled = current.state:source('native').active or vim.tbl_contains(sources, 'native') },
    },
  }, function(err)
    if err then
      current.state:record_diagnostic('capture_unavailable', err.message or 'configure_visual failed')
    end
  end)

  local anchor_bufnr, anchor_row = resolve_anchor(opts)
  for _, source in ipairs(sources) do
    local view = views[source]
    local record = current.state:source(source)
    if record.active and record.layout ~= layout then
      close_source(source)
    end
    if not record.active then
      local bufnr, win, focus_origin = open_source(source, layout)
      if not bufnr then
        return nil, win
      end
      current.state:activate(source, {
        view = view,
        layout = layout,
        bufnr = bufnr,
        win = win,
        focus_origin_win = focus_origin,
        anchor_bufnr = layout == 'inline' and anchor_bufnr or nil,
        anchor_row = layout == 'inline' and anchor_row or nil,
      })
      if layout == 'inline' then
        record = current.state:source(source)
        record.visible = true
        record.paused = false
        local rendered, render_err = current.inline:render(record.anchor_bufnr, record.anchor_row, {
          'strdl native ' .. view .. ' waiting for pattern events',
        }, { highlight = 'Comment' })
        if not rendered then
          return nil, render_err
        end
      elseif source == 'native' then
        current.native:render(bufnr, {
          stream_id = '',
          source = 'native',
          view = view,
          window = visual_state.WINDOWS.native,
          seq = 0,
          cycle = 0,
          events = {},
        }, { view = view })
      else
        write_lines(bufnr, {
          'strdl ' .. source .. ' ' .. view,
          'waiting for frames from ' .. visual_state.WINDOWS[source],
        })
      end
    else
      record.view = view
      record.layout = layout
      if layout == 'inline' then
        record.anchor_bufnr = anchor_bufnr
        record.anchor_row = anchor_row
        record.visible = true
        record.paused = false
        current.inline:render(anchor_bufnr, anchor_row, {
          'strdl native ' .. view .. ' waiting for pattern events',
        }, { highlight = 'Comment' })
      end
      if record.win and vim.api.nvim_win_is_valid(record.win) then
        vim.w[record.win].strdl_layout = layout
        if layout == 'focus' then
          local origin = current.origin_win or vim.api.nvim_get_current_win()
          record.focus_origin_win = focus.remember(record.win, source, origin)
          pcall(vim.api.nvim_set_current_win, record.win)
        else
          vim.w[record.win][focus.ORIGIN_KEY] = nil
          record.focus_origin_win = nil
        end
      end
    end

    local active = current.state:source(source)
    control('start_visual', {
      source = source,
      view = active.view,
      fps = fps,
      window = active.window,
    }, function(err, result)
      if err then
        current.state:record_diagnostic('capture_unavailable', err.message or 'start_visual failed', {
          source = source,
        })
        return
      end
      if result and result.stream_id then
        current.state:register_stream(source, result.stream_id, {
          view = active.view,
          window = active.window,
        })
      end
    end)
  end

  schedule_tick()
  return M.status({ source = #sources == 1 and sources[1] or 'all' }), nil
end

function M.stop(opts)
  opts = option_table(opts)
  if not current then
    return nil, visual_error('visuals_not_setup', 'visual subsystem is not set up')
  end

  local sources
  if opts.stream_id then
    local found = nil
    for _, name in ipairs(visual_state.SOURCES) do
      if current.state:source(name).stream_id == opts.stream_id then
        found = name
        break
      end
    end
    if not found then
      return nil, visual_error('unknown_stream', 'unknown visual stream_id: ' .. tostring(opts.stream_id))
    end
    sources = { found }
  else
    local source_err
    sources, source_err = requested_sources(opts, 'all')
    if source_err then
      return nil, source_err
    end
  end

  for _, source in ipairs(sources) do
    local record = current.state:source(source)
    local stream_id = record.stream_id
    if record.active then
      control('stop_visual', { stream_id = stream_id, source = source }, function(err)
        if err then
          current.state:record_diagnostic('capture_stop_failed', err.message or 'stop_visual failed', {
            source = source,
          })
        end
      end)
    end
    close_source(source)
  end

  if not any_active() then
    stop_timer()
    current.stream:detach()
  end
  return M.status({ source = #sources == 1 and sources[1] or 'all' }), nil
end

function M.status(opts)
  opts = option_table(opts)
  if not current then
    return {
      sources = {},
      visibility = {},
      diagnostics = {},
      counters = {},
      enable = false,
    }
  end

  local result = current.state:status({ source = opts.source or 'all' })
  result.session = current.session and current.session.name
    or current.cfg.runtime and current.cfg.runtime.default_session
    or 'default'
  result.enable = current.enabled
  result.pause_when_hidden = current.cfg.visual.image.pause_when_hidden ~= false
  result.backend = current.selector and current.selector:select()
    or { name = 'disabled', enabled = false, explicit = false, candidates = {} }
  result.cleanups = vim.deepcopy(current.cleanups)
  if current.selector_err then
    result.error = vim.deepcopy(current.selector_err)
  end
  return result
end

function M.summary(opts)
  opts = option_table(opts)
  if not current then
    return nil, visual_error('visuals_not_setup', 'visual subsystem is not set up')
  end

  local source = opts.source or 'all'
  if source ~= 'all' and not visual_state.is_source(source) then
    return nil, visual_error('invalid_source', 'visual source must be draw, hydra, native, or all')
  end

  if source == 'native' or source == 'all' then
    local record = current.state:source('native')
    local summary = current.native:summary(current.state, {
      view = opts.view or record.view,
      cycle_window = opts.cycle_window or current.cfg.visual.native.event_window_cycles,
      accessible = opts.accessible or current.accessible,
    })
    if source == 'all' then
      for _, name in ipairs(visual_state.IMAGE_SOURCES) do
        local image_record = current.state:source(name)
        table.insert(summary.text, 1, string.format('%s frames=%d last_seq=%d window=%s',
          name, image_record.received, image_record.last_seq, image_record.window))
      end
      summary.source = 'all'
    end
    return summary, nil
  end

  local record = current.state:source(source)
  return {
    source = source,
    view = record.view or (source == 'draw' and 'pianoroll' or 'hydra'),
    window = record.window,
    cycle = record.last_seq,
    events = {},
    text = {
      string.format('%s frames=%d last_seq=%d window=%s',
        source, record.received, record.last_seq, record.window),
    },
  }, nil
end

function M.snapshot(opts)
  opts = option_table(opts)
  if not current then
    return nil, visual_error('visuals_not_setup', 'visual subsystem is not set up')
  end
  if not current.enabled then
    return nil, visual_error('visuals_disabled', 'Visual features are disabled in this configuration')
  end

  local source = opts.source or 'draw'
  if source ~= 'all' and not visual_state.is_source(source) then
    return nil, visual_error('invalid_source', 'visual source must be draw, hydra, native, or all')
  end
  if source == 'native' then
    return nil, visual_error('unsupported_source',
      'Native visuals are textual; use strdl.visual.summary() instead')
  end
  if not vim.tbl_contains(visual_state.IMAGE_SOURCES, source) and source ~= 'all' then
    return nil, visual_error('unsupported_source', 'Snapshots require draw or hydra frames')
  end

  local selected = source
  if source == 'all' then
    selected = nil
    for _, name in ipairs(visual_state.IMAGE_SOURCES) do
      if current.state:source(name).latest_frame then
        selected = name
        break
      end
    end
    selected = selected or current.state:source('draw').active and 'draw'
      or current.state:source('hydra').active and 'hydra' or nil
    if not selected then
      return nil, visual_error('snapshot_unavailable', 'No captured PNG frame is available')
    end
  end

  local record = current.state:source(selected)
  local frame = record.latest_frame
  local window = opts.window or (frame and frame.window) or visual_state.WINDOWS[selected]
  if window ~= visual_state.WINDOWS[selected] or (frame and window ~= frame.window) then
    return nil, visual_error('invalid_window', 'snapshot window does not match the visual source')
  end

  local path = opts.path
  if not path or path == '' then
    path = vim.fn.stdpath('data') .. '/strdl/' .. selected .. '.png'
    vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
  end

  local helper_result, helper_err, completed = snapshot_module.helper(current.session, {
    path = path,
    source = selected,
    window = window,
  })
  if completed then
    if helper_result and helper_result.path and not helper_err then
      helper_result.path = path
      helper_result.source = selected
      helper_result.window = window
      helper_result.helper = true
      return helper_result, nil
    end
    if helper_err and not snapshot_module.should_fallback(helper_err) then
      return nil, helper_err
    end
  end

  if not frame then
    return nil, visual_error('snapshot_unavailable', 'No captured PNG frame is available for ' .. selected)
  end
  return snapshot_module.fallback(frame, path, selected, window)
end

function M.visibility(opts)
  opts = option_table(opts)
  if not current then
    return nil, visual_error('visuals_not_setup', 'visual subsystem is not set up')
  end
  if not current.enabled then
    return nil, visual_error('visuals_disabled', 'Visual features are disabled in this configuration')
  end

  local result, err = current.stream:set_visibility(opts)
  if err then
    return nil, err
  end

  control('visual.visibility', result, function(control_err)
    if control_err then
      current.state:record_diagnostic('visibility_failed', control_err.message or 'visibility update failed', {
        source = result.source,
      })
    end
  end)

  if current.stream.unsubscribe == nil and current.session then
    current.stream:attach(current.session)
  end
  schedule_tick()
  return result, nil
end

function M.cleanup(reason)
  if not current then
    return false
  end
  for _, source in ipairs(visual_state.SOURCES) do
    if current.state:source(source).active then
      close_source(source)
    end
  end
  current.stream:detach()
  current.state:reset()
  stop_timer()
  current.cleanups[#current.cleanups + 1] = reason or 'explicit'
  while #current.cleanups > MAX_CLEANUPS do
    table.remove(current.cleanups, 1)
  end
  return true
end

function M.shutdown()
  if not current then
    return false
  end
  M.cleanup('shutdown')
  if current.restore_transition then
    current.restore_transition()
  end
  local ok = pcall(vim.api.nvim_clear_autocmds, { group = 'strdl_visual_cleanup' })
  if not ok then
    vim.api.nvim_create_augroup('strdl_visual_cleanup', { clear = true })
  end
  pcall(vim.api.nvim_clear_autocmds, { group = INLINE_GROUP })
  current = nil
  return true
end

return M
