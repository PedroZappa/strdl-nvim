local M = {}

local runtime = require('strdl.runtime')
local widgets = require('strdl.visual.widgets')
local runtime_visual = require('strdl.visual.runtime')
local visualization_editor = require('strdl.visualization.editor')
local source_highlight = require('strdl.visual.source_highlight')

local AUGROUP = 'strdl_visual'
local WINDOW = 'strdl://visual/native'
local VIEW = 'steps'

local current = nil

local function visual_error(code, message)
  return { code = code, message = message }
end

local function notify(message, level)
  local function fire()
    vim.notify(message, level or vim.log.levels.WARN, { title = 'strdl.nvim visual' })
  end
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fire)
  else
    fire()
  end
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

-- The helper still needs a polling stream to produce visual_image events. It is
-- a transport pump only; no native/text visual is rendered from it.
function M.ensure_inline_stream(bufnr)
  if not current or not current.enabled then
    return false
  end
  return control('start_visual', {
    source = 'native',
    view = VIEW,
    window = WINDOW,
    layout = 'buffer',
    fps = current.cfg.visual.image and current.cfg.visual.image.fps or 15,
    bufnr = bufnr,
  })
end

local function anchor(bufnr, range)
  local target = type(bufnr) == 'number' and bufnr or current.anchor_bufnr
  if not target or not vim.api.nvim_buf_is_valid(target) then
    target = vim.api.nvim_get_current_buf()
  end
  local row = type(range) == 'table' and type(range.start_row) == 'number'
    and range.start_row or 0
  local line_count = vim.api.nvim_buf_line_count(target)
  return target, math.max(0, math.min(math.floor(row), math.max(0, line_count - 1)))
end

local function no_visual_notice()
  if not current or current.notice_sent then
    return
  end
  current.notice_sent = true
  notify('strdl.nvim: inline visuals require Neovim 0.13+ vim.ui.img; no visual is shown otherwise. '
    .. 'Audio is unaffected.', vim.log.levels.WARN)
end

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
      local sections = widgets.detect(code) or {}
      local descriptors = {}
      for _, section in ipairs(sections) do
        descriptors[#descriptors + 1] = {
          name = section.name,
          row = base_row + (section.row or 0),
        }
      end
      if #descriptors > 0 then
        pcall(runtime_visual.note_widgets, bufnr, descriptors)
      end
    end,
    desc = 'strdl.nvim visual refresh and source-event transport',
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = group,
    callback = function() M.shutdown() end,
    desc = 'strdl.nvim image-only visual cleanup',
  })
end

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
  }
  if current.enabled then
    current.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
    install_autocmds()
  end
  return current.enabled
end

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

local function compat_notice(name)
  notify(':' .. name .. ' is retired: strdl.nvim renders inline images only. '
    .. 'Evaluate a pattern with a graphics call to see visuals.', vim.log.levels.INFO)
  return nil, visual_error('retired', name .. ' is retired')
end

function M.show(_) return compat_notice('StrdlVisual') end
function M.stop(_) return compat_notice('StrdlVisualStop') end
function M.summary(_)
  return { text = { 'strdl.nvim uses image-only inline visuals; no textual summary.' } }
end
function M.snapshot(_) return compat_notice('StrdlVisualSnapshot') end
function M.visibility(_) return compat_notice('StrdlVisual visibility') end
function M.tick() return false end

function M.status()
  return {
    enable = current and current.enabled or false,
    backend = current and current.cfg.visual.inline and current.cfg.visual.inline.image_backend or false,
    session = current and current.session and current.session.name or nil,
    image = current and runtime_visual.status() or nil,
  }
end

function M.cleanup(_)
  return current and current.enabled or false
end

function M.shutdown()
  if current then
    pcall(vim.api.nvim_del_augroup_by_id, current.augroup)
  end
  current = nil
  return true
end

return M
