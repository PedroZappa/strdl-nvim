--- In-editor command and shortcut cheatsheet for strdl.nvim.
--
-- Renders one grouped, compact reference through `strdl.ui`, so the sidebar
-- Tutorial float and the `:StrdlTutorial` scratch buffer show the same text.
-- The content is static and offline: display never evaluates Strudel code,
-- starts the runtime or grants consent. `tests/ux/onboarding_spec.lua` checks
-- the rows against the commands and keymaps registered by the plugin so the
-- cheatsheet cannot silently drift from what is actually available.
---@module 'strdl.tutorial'

local M = {}

local ui = require('strdl.ui')

local TITLE = 'strdl.nvim cheatsheet'
local FOOTER = 'See :help strdl.txt for the full command and API reference.'

--- Cheatsheet groups in display order.
--
-- Each row is a `{ keys, description }` pair. `keys` may pair a command with
-- its default shortcut; descriptions stay short so one row is one lookup. The
-- list covers every registered `:Strdl` command, every default buffer mapping
-- and the opt-in text objects. Sidebar keys are intentionally omitted; the
-- cheatsheet keeps only the `?` pointer to the sidebar's own key list.
---@class strdl.tutorial.Row
---@field [1] string Command and/or shortcut column.
---@field [2] string Short description of the action.
---@class strdl.tutorial.Section
---@field title string Group heading.
---@field rows strdl.tutorial.Row[] Rows in the group.
---@type strdl.tutorial.Section[]
M.sections = {
  {
    title = 'First set',
    rows = {
      { ':StrdlBootstrap', 'once: pinned LSP + parser + helper deps' },
      { ':checkhealth strdl', 'clear WARN before audio or visuals' },
      { ':StrdlGo / <leader>sg', 'first set; visuals need 0.13+ Kitty' },
      { ':StrdlStart', 'start hidden runtime, no audio' },
      { '<leader>ss', 'start + grant session audio' },
      { '<leader>sl', 'start + audio + inline visuals' },
      { ':StrdlEnableAudio', 'grant session audio consent' },
      { ':StrdlEval [scope] / <leader>se', 'eval scope (default: buffer; v: selection)' },
      { '<leader>sE', 'eval whole buffer' },
      { ':StrdlPanic / <leader>sH', 'stop + hush + mute' },
    },
  },
  {
    title = 'Transport',
    rows = {
      { ':StrdlStop / <leader>sS', 'stop the scheduler' },
      { ':StrdlPause', 'pause, keeping phase' },
      { ':StrdlHush', 'clear patterns and transforms' },
      { ':StrdlTempo <bpm> / <leader>st', 'set tempo / prefill from buffer' },
      { ':StrdlMute / <leader>sm', 'toggle mute' },
      { ':StrdlConnect / :StrdlDisconnect', 'attach / detach runtime transport' },
      { ':StrdlQuit', 'stop and clean up the runtime' },
    },
  },
  {
    title = 'Visuals and export',
    rows = {
      { ':StrdlVisual <action> / <leader>sv', 'on|off|toggle|hydra [background]' },
      { ':StrdlVisualStop [source]', 'stop streams (retired no-op)' },
      { ':StrdlVisualSummary', 'print summary (retired no-op)' },
      { ':StrdlVisualSnapshot [path]', 'save PNG (retired no-op)' },
      { ':StrdlExportPng [path]', 'export active visual source to PNG' },
      { ':StrdlExportWav [path]', 'export active pattern to WAV' },
      { ':StrdlExportEvents [path]', 'export redacted events to JSONL' },
      { ':StrdlPreview [path]', 'preview exported PNG/WAV locally' },
      { ':StrdlConfigureOsc on|off', 'OSC output; [host] [port] (off)' },
      { ':StrdlConfigureMidi on|off', 'WebMIDI output (off)' },
    },
  },
  {
    title = 'Editor and LSP',
    rows = {
      { 'K / <leader>sh', 'hover' },
      { 'gd', 'goto definition; no target for injected runtime names' },
      { 'runtime names', 'initHydra/H/o0-o3/setCps; :StrdlReference has LSP facts' },
      { '<leader>si / <leader>sr', 'signature help / rename' },
      { '<leader>sc / <leader>sy', 'code action / document symbols' },
      { '<leader>sY / <leader>sx', 'workspace symbols / doc highlight' },
      { '<leader>sF / <leader>sci', 'format / incoming calls' },
      { '<leader>sco / ic / ac', 'outgoing calls / opt-in objects' },
      { ':StrdlDiagnostics <action>', 'mute|unmute|toggle diagnostics' },
      { '<leader>sd', 'toggle diagnostics' },
      { ':StrdlRestartLsp', 'restart the Strudel LSP' },
      { ':StrdlMcpLookup <query>', 'read-only docs lookup via opt-in MCP client' },
      { ':StrdlMcpInspect <source>', 'read-only structural parse via opt-in MCP' },
      { ':StrdlMcpDoc <id|uri>', 'read full guide prose via opt-in MCP' },
      { ':StrdlGrantMcpEval', 'grant short-lived muted runtime eval (off)' },
      { ':StrdlRevokeMcpEval', 'revoke muted runtime eval' },
    },
  },
  {
    title = 'Automation and feedback',
    rows = {
      { ':StrdlToggleAutoEval / <leader>sa', 'toggle debounced auto-eval' },
      { ':StrdlToggleSaveEval', 'toggle eval after save' },
      { ':StrdlHistory', 'show bounded evaluation history' },
      { ':StrdlLogs', 'open runtime logs and errors' },
      { ':StrdlConsole', 'toggle the bottom-right live console float' },
      { ':StrdlPerf', 'show evaluation and frame budgets' },
    },
  },
  {
    title = 'Browse and edit',
    rows = {
      { ':StrdlSnippets [filter] / <leader>sn', 'browse snippets' },
      { ':StrdlSamples [filter]', 'browse local + network samples' },
      { ':StrdlVoices [filter]', 'browse offline voice handles' },
      { ':StrdlReference [filter]', 'search offline reference' },
      { ':StrdlNew', 'new unnamed Strudel buffer to edit before saving' },
      { ':StrdlMetadata / <leader>sM', 'add/update @strdl header' },
      { '<leader>sW then <leader>sg', 'setup scaffold, then start the set' },
      { ':StrdlScaffold / <leader>sC', 'insert song scaffold' },
      { ':StrdlScaffoldWizard / <leader>sW', 'configure key, tempo and layers' },
      { ':StrdlScaffoldRetune / <leader>sU', 'retune key and tempo in place' },
      { ':StrdlScaffoldTempo {bpm}', 'set scaffold BPM without prompts' },
      { ':StrdlScaffoldLayer {layer}', 'mute/unmute a scaffold layer' },
      { ':StrdlScaffoldHarmony', 'cycle scaffold chord progression' },
      { ':StrdlScaffoldSection [cycle]', 'active arrange section for a cycle' },
      { ':StrdlEffect [chain] / <leader>sp',
        'apply/toggle effect chain under cursor' },
      { ':StrdlMixer [preset|off|toggle] / <leader>sP',
        'apply/refresh/toggle a global mixer preset' },
      { ':StrdlMixerBus [effect]', 'add vetted effect bus to every mixer track' },
      { '<leader>s1 <leader>s2 <leader>s3 <leader>s4 <leader>s5',
        'toggle drums/bass/synth/counter/chords' },
      { ':StrdlSidebar [arg] / <leader>sb', 'toggle/focus; arg: section or word' },
      { '?', 'sidebar key list (in the sidebar)' },
    },
  },
  {
    title = 'Help and setup',
    rows = {
      { ':StrdlTutorial', 'this cheatsheet in a buffer' },
      { ':Strdl / :StrdlInfo', 'dashboard / session and state' },
      { ':StrdlHealth', 'run :checkhealth strdl' },
      { ':StrdlBootstrap', 'one-step opt-in LSP, parser and helper deps' },
      { ':StrdlInstallRuntime', 'opt-in hidden-runtime helper deps install' },
      { ':StrdlSlider', 'toggle live sliders; <Left>/<Right> adjust' },
      { ':StrdlEnableAudioCapture', 'consent for hidden audio device enumeration' },
    },
  },
}

--- Render the cheatsheet as aligned plain-text lines.
--
-- Pads every key column to the widest row so commands and shortcuts scan as
-- two columns. Section titles are separated by blank lines and the help
-- reference closes the buffer. The same lines feed the scratch buffer and the
-- sidebar float.
---@return string[] Lines ready for display.
function M.lines()
  local width = 0
  for _, section in ipairs(M.sections) do
    for _, row in ipairs(section.rows) do
      width = math.max(width, #row[1])
    end
  end
  local out = { TITLE, '' }
  for _, section in ipairs(M.sections) do
    out[#out + 1] = section.title
    for _, row in ipairs(section.rows) do
      out[#out + 1] = '  ' .. row[1] .. string.rep(' ', width - #row[1] + 2) .. row[2]
    end
    out[#out + 1] = ''
  end
  out[#out + 1] = FOOTER
  return out
end

--- Open the cheatsheet in a dedicated scratch buffer.
--
-- Creates or reuses the `strdl://tutorial` buffer with filetype
-- `strdl-tutorial` through `strdl.ui.open_buffer` and displays it in the
-- current window. `opts` is accepted for API compatibility but is unused.
---@param opts table|nil Reserved options (currently unused).
---@return bufnr|nil Cheatsheet buffer number, or nil when the UI call was deferred.
---@see strdl.ui.open_buffer
function M.open(opts)
  opts = type(opts) == 'table' and opts or {}
  local bufnr = ui.open_buffer('strdl://tutorial', M.lines(), 'strdl-tutorial')
  return bufnr
end

-- Alias for `M.open` retained for callers using `show`.
M.show = M.open

return M
