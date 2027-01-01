--- Public entry point for strdl.nvim.
--
-- Aggregates the plugin's public API and focused subsystems under a single
-- `require` surface. `setup` orchestrates configuration, filetype, Tree-sitter,
-- LSP, runtime, editor, MCP client, visual and command registration;
-- required-stage failures are reported via `vim.notify` and returned as `false` rather than
-- raised. Re-exported names are aliases of `strdl.api` functions and subsystem
-- modules.
---@module 'strdl'

local M = {}

local config = require('strdl.config')
local api = require('strdl.api')
local commands = require('strdl.commands')
local filetype = require('strdl.filetype')
local ts = require('strdl.ts')
local lsp = require('strdl.lsp')
local runtime = require('strdl.runtime')
local editor = require('strdl.editor')
local mcp = require('strdl.mcp')
local context_writer = require('strdl.context_writer')
local mcp_runtime = require('strdl.mcp_runtime')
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
M.voices = api.voices
M.workspace = api.workspace
M.textobjects = require('strdl.textobjects')
M.editor = editor
M.mcp = mcp
M.context_writer = context_writer
M.mcp_runtime = mcp_runtime
M.session = require('strdl.session')
M.persistence = require('strdl.persistence')
M.export = api.export
M.ui = api.ui
M.sidebar = api.sidebar
M.console_float = api.console_float
M.health = health

local api_names = {
  'eval', 'stop', 'pause', 'hush', 'panic', 'tempo', 'mute', 'muted', 'set_slider',
  'start', 'quit', 'connect', 'disconnect', 'grant_autoplay', 'go',
  'grant_audio_capture', 'audio_devices',
  'logs', 'console', 'status', 'sessions', 'perf', 'restart_lsp', 'diagnostics',
  'toggle_auto_eval', 'auto_eval_enabled', 'set_save_eval', 'toggle_save_eval',
  'save_eval_enabled', 'history', 'info', 'info_lines', 'show_info',
  'overview', 'dashboard', 'tutorial', 'reference_pick', 'set_visual', 'toggle_visual',
  'set_visual_source', 'toggle_slider', 'set_slider',
  'transport_info', 'transport', 'health', 'health_report', 'bootstrap',
  'mcp_lookup', 'mcp_inspect', 'mcp_doc', 'mcp_grant_eval', 'mcp_revoke_eval',
  'install_runtime',
  'samples_available',
  'export_wav', 'export_png', 'export_events', 'configure_osc', 'configure_midi',
  'checkhealth', 'on_filetype', 'new_buffer', 'metadata', 'scaffold', 'scaffold_wizard',
  'scaffold_retune', 'scaffold_tempo', 'scaffold_layer', 'scaffold_harmony',
  'scaffold_section', 'apply_effect', 'mixer', 'mixer_toggle',
  'mixer_toggle_variant', 'mixer_bus',
  'preview',
}
for _, name in ipairs(api_names) do
  M[name] = api[name]
end

local setup_complete = false

--- Report whether the running Neovim meets the minimum version requirement.
--
-- Neovim 0.11 or newer is required: any major version above zero passes,
-- otherwise the minor version must be at least 11. Read-only.
---@return boolean True when the version requirement is satisfied.
---@private
local function version_supported()
  local v = vim.version()
  return v.major > 0 or v.minor >= 11
end

--- Initialise strdl.nvim.
--
-- Runs the setup sequence in order: check the Neovim version, resolve and
-- validate configuration through `strdl.workspace.setup`, register filetype and
-- Tree-sitter support, configure the built-in LSP client, start the runtime,
-- install source-map listeners before evaluation, set up the editor, sidebar
-- and visual layers and register user commands. A Tree-sitter registration
-- failure is a non-modal warning, while config, LSP and runtime failures are
-- reported and abort setup with `false`. On success the internal completion
-- flag is set (see `M.is_setup`) and the module table is returned.
---@param opts table|nil Explicit setup options; override project-file config.
---@return table|false The module `M` on success, `false` on a required-stage failure.
---@see strdl.workspace.setup
---@see strdl.lsp.setup
function M.setup(opts)
  if not version_supported() then
    vim.notify('strdl.nvim requires Neovim 0.11 or newer', vim.log.levels.ERROR, { title = 'strdl.nvim' })
    return false
  end

  local ok, cfg = workspace.setup(opts or {})
  if not ok then
    vim.notify('strdl.nvim setup aborted: ' .. table.concat(config.errors(), '; '),
      vim.log.levels.ERROR, { title = 'strdl.nvim' })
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
  -- MCP settings are recorded here; the server is started only on first use.
  mcp.setup(cfg.editor and cfg.editor.mcp or nil)
  -- The live context writer is opt-in and never starts the MCP server.
  context_writer.setup(cfg.editor and cfg.editor.mcp and cfg.editor.mcp.context or nil)
  if context_writer.status().enabled then
    context_writer.start()
  end
  mcp_runtime.setup(cfg.editor and cfg.editor.mcp and cfg.editor.mcp.runtime_eval or nil)
  local cleanup_group = vim.api.nvim_create_augroup('strdl_mcp_context_cleanup', { clear = true })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = cleanup_group,
    callback = function()
      context_writer.stop()
      mcp_runtime.revoke()
    end,
  })
  editor.setup(cfg.editor)
  editor.advanced.setup(cfg.editor)
  require('strdl.sidebar').setup(cfg.reference and cfg.reference.sidebar or nil)
  require('strdl.console_float').setup()
  require('strdl.visual').setup(cfg)
  require('strdl.visual.runtime').setup({
    editor = editor,
    session = runtime.instance(),
    enable = cfg.editor.runtime_visual == true and cfg.visual.enable ~= false,
    image_backend = cfg.visual.inline and cfg.visual.inline.image_backend or false,
    background = cfg.visual.background,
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
    fps = cfg.visual.source_highlight.fps,
    arrange_announce = cfg.visual.source_highlight.arrange_announce,
  })
  require('strdl.slider').setup({
    enabled = cfg.visual.slider.enable == true,
    mouse = cfg.visual.slider.mouse == true,
  })
  require('strdl.mixer_virtual').setup()
  require('strdl.effects_apply').setup()
  commands.setup(M)
  setup_complete = true
  return M
end

--- Report whether `M.setup` has completed successfully.
---@return boolean True after a successful `setup`, false otherwise.
---@see strdl.init.setup
function M.is_setup()
  return setup_complete
end

return M
