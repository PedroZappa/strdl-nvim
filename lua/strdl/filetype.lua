--- Filetype detection and buffer-local editing setup for Strudel sources.
--
-- Registers `.strudel` / `.strdl`, configures commentstring, Tree-sitter
-- folding and buffer-local keymaps, and starts the pinned parser. Detection
-- and highlighting only change options: buffer contents are never mutated.
---@module 'strdl.filetype'

local M = {}

local config = require('strdl.config')
local ts = require('strdl.ts')

local configured = false

--- Resolve the effective configuration table.
---@return table The active config or the canonical defaults.
---@private
local function cfg()
  return config.get() or config.defaults()
end

--- Test whether a file name ends with a configured extension.
--
-- Matching is case-insensitive and requires a leading dot separator.
---@param name string File name or path to test.
---@param extensions string[] Extension names without a leading dot.
---@return boolean True when `name` has one of the extensions.
---@private
local function matches_extension(name, extensions)
  local lower = name:lower()
  for _, extension in ipairs(extensions) do
    if lower:sub(-(#extension + 1)) == '.' .. extension:lower() then
      return true
    end
  end
  return false
end

--- Register Strudel filetypes and attach matching buffers already open.
--
-- Adds `.strudel` and `.strdl` to `vim.filetype` and marks the module as
-- configured, so a later parser failure is reported as a warning. Loaded
-- buffers without a filetype whose names match `opts.extensions` are assigned
-- the configured filetype and attached. Only options change; buffer text is
-- never mutated.
---@param opts table|nil Options: `filetype` and `extensions`; defaults to the active config.
---@see strdl.filetype.on_attach
---@return nil Nothing; the function acts through side effects.
function M.setup(opts)
  opts = opts or cfg()
  configured = true

  vim.filetype.add({
    extension = {
      strudel = opts.filetype or 'strudel',
      strdl = opts.filetype or 'strudel',
    },
  })

  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].filetype == '' then
      local name = vim.api.nvim_buf_get_name(bufnr)
      if matches_extension(name, opts.extensions or { 'strudel', 'strdl' }) then
        vim.bo[bufnr].filetype = opts.filetype or 'strudel'
        M.on_attach(bufnr)
      end
    end
  end
end

--- Register Strudel extensions without attaching existing buffers.
--
-- Uses the active configuration's filetype name. This is the lightweight
-- ftdetect path; it never edits buffer contents or options beyond the filetype
-- registration itself.
---@see strdl.filetype.setup
---@return nil Nothing; the function acts through side effects.
function M.detect()
  local opts = cfg()
  vim.filetype.add({
    extension = {
      strudel = opts.filetype,
      strdl = opts.filetype,
    },
  })
end

--- Apply buffer-local Strudel editing features.
--
-- Sets `commentstring` and the incremental-selection buffer flag, configures
-- Tree-sitter expression folding in every window showing the buffer, and
-- starts the pinned parser. A parser failure warns only after `setup()` has
-- marked the module configured. Buffer-local keymaps are installed through
-- `strdl.keymaps` when available, independently of LSP attachment. Buffer
-- contents are never modified.
---@param bufnr bufnr|nil Target buffer; 0 or nil means the current buffer.
---@see strdl.filetype.setup
---@return nil Nothing; the function acts through side effects.
function M.on_attach(bufnr)
  bufnr = bufnr or 0
  if bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  local opts = cfg()

  vim.bo[bufnr].commentstring = '//%s'
  vim.b[bufnr].strdl_incremental_selection = true

  for _, winid in ipairs(vim.fn.win_findbuf(bufnr)) do
    vim.api.nvim_set_option_value('foldmethod', 'expr', { scope = 'local', win = winid })
    vim.api.nvim_set_option_value('foldexpr', 'v:lua.vim.treesitter.foldexpr()', { scope = 'local', win = winid })
    vim.api.nvim_set_option_value('foldtext', 'v:lua.vim.treesitter.foldtext()', { scope = 'local', win = winid })
  end

  local ok, err = ts.start(bufnr)
  if not ok and configured then
    vim.notify('strdl.nvim Tree-sitter not active: ' .. tostring(err), vim.log.levels.WARN, { title = 'strdl.nvim' })
  end

  -- Install buffer-local mappings on FileType rather than LSP attach so they
  -- exist even when the language server is unavailable. LSP on_attach later
  -- adds only the capability-gated mappings that are still missing.
  local keymaps_ok, keymaps = pcall(require, 'strdl.keymaps')
  if keymaps_ok then
    keymaps.setup(bufnr, nil)
  end
end

return M
