local M = {}

local config = require('strdl.config')
local ts = require('strdl.ts')

local configured = false

local function cfg()
  return config.get() or config.defaults()
end

local function matches_extension(name, extensions)
  local lower = name:lower()
  for _, extension in ipairs(extensions) do
    if lower:sub(-(#extension + 1)) == '.' .. extension:lower() then
      return true
    end
  end
  return false
end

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

function M.detect()
  local opts = cfg()
  vim.filetype.add({
    extension = {
      strudel = opts.filetype,
      strdl = opts.filetype,
    },
  })
end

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
