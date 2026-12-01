local M = {}

local config = require('strdl.config')
local runtime = require('strdl.runtime')
local status = require('strdl.status')
local ui = require('strdl.ui')

local function cfg()
  return config.get() or config.defaults()
end

function M.state()
  local current_cfg = cfg()
  local session = runtime.instance and runtime.instance() or nil
  local built = status.build({ config = current_cfg, session = session, auto_eval = false, muted = false })
  return built
end

function M.lines()
  local st = M.state()
  local lines = {
    'strdl.nvim dashboard',
    '',
    'Session: ' .. tostring(st.session),
    'State: ' .. tostring(st.state),
    'Provider: ' .. tostring(st.provider),
    'Consent: ' .. tostring(st.consent),
    'Attached: ' .. tostring(st.attached),
    'Evaluating: ' .. tostring(st.evaluating),
    'Auto-eval: ' .. tostring(st.auto_eval),
    'Muted: ' .. tostring(st.muted),
    'Visual: ' .. tostring((cfg().visual or {}).default_source),
    '',
    'Common actions:',
    '  :StrdlStart / :StrdlQuit / :StrdlConnect / :StrdlDisconnect',
    '  :StrdlEnableAudio / :StrdlEval / :StrdlPanic',
    '  :StrdlVisual / :StrdlVisualStop / :StrdlVisualSummary',
    '  :StrdlSnippets / :StrdlSamples / :StrdlHistory / :StrdlLogs',
    '  :StrdlPerf / :StrdlInfo / :StrdlHealth',
    '',
    'See :help strdl.txt for the full command and API reference.',
  }
  return lines
end

function M.open(opts)
  opts = type(opts) == 'table' and opts or {}
  return ui.open_buffer('strdl://dashboard', M.lines(), nil)
end

M.show = M.open

return M