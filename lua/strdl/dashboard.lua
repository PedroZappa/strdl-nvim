--- In-editor overview dashboard for strdl.nvim.
--
-- Renders read-only session, runtime and consent information together with
-- common commands in a scratch buffer, using default-only highlight groups so
-- user and colorscheme definitions win. Opening the dashboard never mutates
-- source buffers or runtime state, and emits no telemetry.
---@module 'strdl.dashboard'

local M = {}

local config = require('strdl.config')
local runtime = require('strdl.runtime')
local status = require('strdl.status')
local ui = require('strdl.ui')

local TITLE = 'strdl.nvim dashboard'
local SECTION = 'Common actions:'
local FOOTER_PREFIX = 'See :help '

--- Namespace used for dashboard extmarks, cleared before each re-render.
M.NS = vim.api.nvim_create_namespace('strdl_dashboard')

-- Same convention as the sidebar: define Strdl* groups once with default=true
-- so a colorscheme or the user's own hi definitions always win.
--- Default-only highlight definitions for dashboard text elements.
local PALETTE = {
  StrdlDashboardTitle = { bold = true, fg = '#7ec8e3' },
  StrdlDashboardSection = { bold = true, fg = '#98c379' },
  StrdlDashboardKey = { bold = true, fg = '#d19a66' },
  StrdlDashboardValue = { fg = '#abb2bf' },
  StrdlDashboardGood = { fg = '#98c379' },
  StrdlDashboardWarn = { fg = '#e5c07b' },
  StrdlDashboardBad = { fg = '#e06c75' },
  StrdlDashboardOff = { fg = '#7f848e' },
  StrdlDashboardCommand = { fg = '#61afef' },
  StrdlDashboardNote = { italic = true, fg = '#7f848e' },
}

--- Maps session state names to good, off, warn or bad highlight groups.
local STATE_GROUPS = {
  ready = 'StrdlDashboardGood', running = 'StrdlDashboardGood',
  active = 'StrdlDashboardGood',
  absent = 'StrdlDashboardOff', stopped = 'StrdlDashboardOff', idle = 'StrdlDashboardOff',
  starting = 'StrdlDashboardWarn', connecting = 'StrdlDashboardWarn',
  reconnecting = 'StrdlDashboardWarn', pending = 'StrdlDashboardWarn',
  error = 'StrdlDashboardBad', failed = 'StrdlDashboardBad',
}
--- Maps audio autoplay consent values to their highlight groups.
local CONSENT_GROUPS = {
  granted = 'StrdlDashboardGood',
  ['not granted'] = 'StrdlDashboardWarn',
  ['prompt configured'] = 'StrdlDashboardWarn',
}

--- Define dashboard highlight groups as defaults.
--
-- Only groups that do not already exist are set, and each definition is
-- marked `default = true` so colorschemes and user highlights take precedence.
---@see strdl.dashboard.apply_highlights
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_highlights()
  for name, spec in pairs(PALETTE) do
    if vim.fn.hlexists(name) == 0 then
      local hl = vim.deepcopy(spec)
      hl.default = true
      vim.api.nvim_set_hl(0, name, hl)
    end
  end
end

--- Resolve the effective configuration table.
---@return table The active config or the canonical defaults.
---@private
local function cfg()
  return config.get() or config.defaults()
end

--- Read the current plugin state for the dashboard.
--
-- Delegates to `strdl.status.build` with the active config and session,
-- holding auto-eval and mute at false because the dashboard reports runtime
-- state only. Read-only.
---@return table A status object describing session and runtime state.
---@see strdl.status.build
function M.state()
  local current_cfg = cfg()
  local session = runtime.instance and runtime.instance() or nil
  local built = status.build({ config = current_cfg, session = session, auto_eval = false, muted = false })
  return built
end

--- Render the dashboard text lines.
--
-- Produces the title, state summary, common actions and help footer lines.
---@return string[] Rendered dashboard lines.
---@see strdl.dashboard.state
function M.lines()
  local st = M.state()
  local lines = {
    TITLE,
    '',
    'Session: ' .. tostring(st.session),
    'State: ' .. tostring(st.state),
    'Provider: ' .. tostring(st.provider),
    'Consent: ' .. tostring(st.consent),
    'Attached: ' .. tostring(st.attached),
    'Evaluating: ' .. tostring(st.evaluating),
    'Auto-eval: ' .. tostring(st.auto_eval),
    'Muted: ' .. tostring(st.muted),
    'Visual: ' .. tostring(cfg().visual.enable),
    '',
    SECTION,
    '  :StrdlStart / :StrdlQuit / :StrdlConnect / :StrdlDisconnect',
    '  :StrdlEnableAudio / :StrdlEval / :StrdlPanic',
    '  :StrdlVisual on|off|toggle / :StrdlSidebar / :StrdlReference',
    '  :StrdlSnippets / :StrdlSamples / :StrdlHistory / :StrdlLogs',
    '  :StrdlPerf / :StrdlInfo / :StrdlHealth',
    '',
    'See :help strdl.txt for the full command and API reference.',
  }
  return lines
end

-- Status values get a second color layer: green for a good state, yellow for
-- something active or needing attention, gray for inactive, red for errors.
--- Choose a highlight group for a displayed value.
--
-- Maps known session states and consent values to good/warn/off/bad groups,
-- then falls back to boolean-like, error-like and neutral text heuristics.
---@param key string Lowercase field name, e.g. `state` or `consent`.
---@param value any Value to classify.
---@return string Name of a `StrdlDashboard*` highlight group.
function M.value_group(key, value)
  local text = tostring(value):lower()
  if key == 'state' and STATE_GROUPS[text] then
    return STATE_GROUPS[text]
  end
  if key == 'consent' and CONSENT_GROUPS[text] then
    return CONSENT_GROUPS[text]
  end
  if text == 'true' or text == 'yes' or text == 'on' then
    return 'StrdlDashboardWarn'
  end
  if text == 'false' or text == 'no' or text == 'off' or text == 'none' then
    return 'StrdlDashboardOff'
  end
  if text:find('error', 1, true) or text:find('fail', 1, true) then
    return 'StrdlDashboardBad'
  end
  return 'StrdlDashboardValue'
end

--- Add a single dashboard highlight extmark.
---@param bufnr bufnr Valid target buffer.
---@param row number Zero-based line index.
---@param start_col number Zero-based start column.
---@param end_col number Zero-based end column.
---@param group string Highlight group name.
---@private
---@return nil Nothing; the function acts through side effects.
local function mark(bufnr, row, start_col, end_col, group)
  vim.api.nvim_buf_set_extmark(bufnr, M.NS, row, start_col, {
    end_col = end_col,
    hl_group = group,
  })
end

--- Apply dashboard-style highlights to a rendered buffer.
--
-- Returns false for a missing or invalid buffer. Otherwise clears the
-- dashboard namespace and marks the title, section, footer note, indented or
-- flush-left key/value pairs and `:Strdl*` commands. Callers rendering another
-- read-only report, such as `strdl.api.show_info`, can pass their own title.
---@param bufnr bufnr|nil Target buffer.
---@param lines string[] Rendered lines to highlight.
---@param title string|nil Title line; defaults to the dashboard title.
---@return boolean True when highlights were applied, false for an invalid buffer.
---@see strdl.dashboard.lines
function M.apply_highlights(bufnr, lines, title)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  ensure_highlights()
  vim.api.nvim_buf_clear_namespace(bufnr, M.NS, 0, -1)

  for row, line in ipairs(lines) do
    local index = row - 1
    if line == (title or TITLE) then
      mark(bufnr, index, 0, #line, 'StrdlDashboardTitle')
    elseif line == SECTION then
      mark(bufnr, index, 0, #line, 'StrdlDashboardSection')
    elseif line:sub(1, #FOOTER_PREFIX) == FOOTER_PREFIX then
      mark(bufnr, index, 0, #line, 'StrdlDashboardNote')
    else
      local indent, key, value = line:match('^(%s*)(%a[%a%-]*:) (.*)$')
      if key then
        mark(bufnr, index, #indent, #indent + #key, 'StrdlDashboardKey')
        mark(bufnr, index, #indent + #key + 1, #line,
          M.value_group(key:sub(1, -2):lower(), value))
      else
        local from = 1
        while true do
          local start_col, end_col = line:find(':%w+', from)
          if not start_col then
            break
          end
          if line:sub(start_col + 1, start_col + 5) == 'Strdl' then
            mark(bufnr, index, start_col - 1, end_col, 'StrdlDashboardCommand')
          end
          from = end_col + 1
        end
      end
    end
  end
  return true
end

--- Open the dashboard buffer and highlight it.
--
-- Opens `strdl://dashboard` through `ui.open_buffer`. If that fails from a
-- fast event context, highlighting is scheduled for the main loop once the
-- buffer exists.
---@param opts table|nil Reserved open options.
---@return bufnr|nil The dashboard buffer number, or nil when it could not open.
---@see strdl.dashboard.apply_highlights
function M.open(opts)
  opts = type(opts) == 'table' and opts or {}
  local lines = M.lines()
  local bufnr = ui.open_buffer('strdl://dashboard', lines, nil)
  if bufnr then
    M.apply_highlights(bufnr, lines)
  elseif type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(function()
      local target = vim.fn.bufnr('strdl://dashboard')
      if target > 0 then
        M.apply_highlights(target, M.lines())
      end
    end)
  end
  return bufnr
end

M.show = M.open

return M
