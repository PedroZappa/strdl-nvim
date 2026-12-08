local M = {}

local editing = require('strdl.editor.editing')
local source_map = require('strdl.source_map')

local PROVIDER = 'semantic'
local MAX_ENTRIES = 64
local enabled = false

local HIGHLIGHTS = {
  StrdlEditorMini = { link = 'Comment', default = true },
  StrdlEditorActive = { link = 'Search', default = true },
  StrdlEditorDiagnostic = { link = 'DiagnosticWarn', default = true },
}

function M.setup(opts, decoration_api)
  enabled = type(opts) == 'table' and opts.enable == true
  if decoration_api then
    M._decorations = decoration_api
  end
  return enabled
end

function M.is_enabled()
  return enabled
end

local function ensure_enabled()
  if not enabled then
    error('strdl.editor: enable semantic highlights before using them', 2)
  end
end

local function decorations()
  return M._decorations or require('strdl.editor.decorations')
end

local function define_highlights()
  for name, opts in pairs(HIGHLIGHTS) do
    decorations().highlight(name, opts)
  end
end

-- Advisory, colorscheme-friendly layers from local information only. This is
-- not a second semantic engine and never blocks evaluation or playback.
function M.refresh(bufnr)
  ensure_enabled()
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  define_highlights()
  local entries = {}
  local line_count = vim.api.nvim_buf_line_count(bufnr)

  for _, diagnostic in ipairs(type(vim.diagnostic.get) == 'function'
      and vim.diagnostic.get(bufnr) or {}) do
    if #entries >= MAX_ENTRIES then
      break
    end
    local row = diagnostic.lnum
    if type(row) == 'number' and row >= 0 and row < line_count then
      local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
      entries[#entries + 1] = {
        row = row,
        col = math.min(diagnostic.col or 0, #line),
        end_row = row,
        end_col = #line,
        hl_group = 'StrdlEditorDiagnostic',
        priority = decorations().PRIORITY.background,
      }
    end
  end

  for _, span in ipairs(editing.mini_spans(bufnr)) do
    if #entries >= MAX_ENTRIES then
      break
    end
    entries[#entries + 1] = {
      row = span.start_row,
      col = span.start_col,
      end_row = span.end_row,
      end_col = span.end_col,
      hl_group = 'StrdlEditorMini',
      priority = decorations().PRIORITY.background,
    }
  end

  local anchor = source_map.resolve({ bufnr = bufnr })
  if anchor and type(anchor.range) == 'table' and anchor.range.start_row ~= nil
    and #entries < MAX_ENTRIES then
    entries[#entries + 1] = {
      row = anchor.range.start_row,
      col = anchor.range.start_col or 0,
      end_row = anchor.range.end_row or anchor.range.start_row,
      end_col = anchor.range.end_col or (anchor.range.start_col or 0) + 1,
      hl_group = 'StrdlEditorActive',
      priority = decorations().PRIORITY.content,
    }
  end

  decorations().apply(bufnr, PROVIDER, entries)
  return true
end

function M.clear(bufnr)
  if type(bufnr) == 'number' then
    decorations().clear(bufnr, PROVIDER)
  end
end

function M.clear_all()
  decorations().clear_provider(PROVIDER)
end

function M.shutdown()
  M.clear_all()
  decorations().clear_highlights()
  enabled = false
end

return M
