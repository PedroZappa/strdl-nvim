local M = {}

local config = require('strdl.config')
local api = require('strdl.api')
local commands = require('strdl.commands')
local filetype = require('strdl.filetype')
local ts = require('strdl.ts')
local lsp = require('strdl.lsp')
local runtime = require('strdl.runtime')
local editor = require('strdl.editor')
local sync = require('strdl.sync')
local workspace = require('strdl.workspace')
local health = require('strdl.health')

M.config = config
M.filetype = filetype
M.ts = ts
M.lsp = lsp
M.runtime = runtime
M.visual = api.visual
M.snippets = api.snippets
M.samples = api.samples
M.samples_available = api.samples_available
M.workspace = api.workspace
M.textobjects = require('strdl.textobjects')
M.editor = editor
M.sync = sync
M.session = require('strdl.session')
M.persistence = require('strdl.persistence')
M.export = api.export
M.ui = api.ui
M.sidebar = api.sidebar
M.health = health

local api_names = {
  'eval', 'stop', 'pause', 'hush', 'panic', 'tempo', 'mute', 'muted',
  'start', 'quit', 'connect', 'disconnect', 'grant_autoplay', 'go',
  'logs', 'status', 'sessions', 'perf', 'restart_lsp', 'diagnostics',
  'toggle_auto_eval', 'auto_eval_enabled', 'set_save_eval', 'toggle_save_eval',
  'save_eval_enabled', 'history', 'info', 'show_info',
  'overview', 'dashboard', 'tutorial', 'reference_pick', 'set_visual', 'toggle_visual', 'health', 'health_report', 'bootstrap',
  'samples_available',
  'export_wav', 'export_png', 'export_events', 'configure_osc', 'configure_midi',
  'checkhealth', 'on_filetype',
}
for _, name in ipairs(api_names) do
  M[name] = api[name]
end

local setup_complete = false

local function version_supported()
  local v = vim.version()
  return v.major > 0 or v.minor >= 11
end

function M.setup(opts)
  if not version_supported() then
    vim.notify('strdl.nvim requires Neovim 0.11 or newer', vim.log.levels.ERROR, { title = 'strdl.nvim' })
    return false
  end

  local ok, cfg = workspace.setup(opts or {})
  if not ok then
    return false
  end

  filetype.setup(config.get())

  local ts_ok, ts_err = ts.setup(config.get())
  if not ts_ok then
    vim.notify('strdl.nvim parser not registered: ' .. tostring(ts_err), vim.log.levels.WARN, { title = 'strdl.nvim' })
  end

  local lsp_ok, lsp_err = pcall(lsp.setup)
  if not lsp_ok then
    vim.notify('strdl.nvim LSP not registered: ' .. tostring(lsp_err), vim.log.levels.ERROR, { title = 'strdl.nvim' })
    return false
  end
  lsp.sync_settings()

  local runtime_ok, runtime_err = pcall(runtime.setup, {
    config = cfg,
    helper_path = type(cfg.runtime.helper) == 'table' and cfg.runtime.helper.path or nil,
  })
  if not runtime_ok then
    vim.notify('strdl.nvim runtime not initialized: ' .. tostring(runtime_err), vim.log.levels.ERROR, {
      title = 'strdl.nvim',
    })
    return false
  end

  -- Eval anchors are the shared source of truth for every runtime consumer
  -- (image widgets and source highlight). Install the listener before eval.
  require('strdl.source_map').setup()
  api.setup(cfg)
  editor.setup(cfg.editor)
  editor.advanced.setup(cfg.editor)
  sync.setup()
  require('strdl.sidebar').setup(cfg.reference and cfg.reference.sidebar or nil)
  require('strdl.visual').setup(cfg)
  require('strdl.visual.runtime').setup({
    editor = editor,
    session = runtime.instance(),
    enable = cfg.editor.runtime_visual == true and cfg.visual.enable ~= false,
    image_backend = cfg.visual.inline and cfg.visual.inline.image_backend or false,
  })
  -- Source-range highlighting is opt-in with the Editor Engine and reuses its
  -- decorations, source_map and mini-notation spans. It adds no visual window.
  require('strdl.visualization.editor').setup({
    enable = cfg.editor.enable == true and cfg.editor.runtime_visual == true
      and cfg.visual.enable ~= false,
    session = runtime.instance(),
  })
  -- The current-note highlight is a standalone editor decoration: it works
  -- without the Editor Engine and follows :StrdlVisual and visual.enable.
  require('strdl.visual.source_highlight').setup({
    enable = cfg.visual.enable ~= false and cfg.visual.source_highlight.enable == true,
    session = runtime.instance(),
    highlight = cfg.visual.source_highlight.highlight,
    max_entries = cfg.visual.source_highlight.max_entries,
  })
  commands.setup(M)
  setup_complete = true
  return M
end

function M.is_setup()
  return setup_complete
end

return M
