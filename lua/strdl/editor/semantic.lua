--- Advisory semantic-style highlights from local information only.
--
-- Derives diagnostic, mini-notation and active-source extmarks from editor
-- state. This is not a second semantic engine and never blocks evaluation or
-- playback. Opt-in via `config.editor.advanced.semantic_highlights`; buffer
-- contents are never mutated for highlighting, and these highlights stay
-- separate from the `strudel-lsp-server` contract.
---@module 'strdl.editor.semantic'

local M = {}

local editing = require('strdl.editor.editing')
local source_map = require('strdl.source_map')

--- Decoration namespace owned by semantic highlights.
local PROVIDER = 'semantic'
--- Maximum number of highlight extmarks applied in one refresh.
local MAX_ENTRIES = 64
local enabled = false

--- Highlight groups defined for the semantic layers.
---@class strdl.editor.SemanticHighlights
---@field StrdlEditorMini table Linked to `Comment` for mini spans.
---@field StrdlEditorActive table Linked to `Search` for the active source.
---@field StrdlEditorDiagnostic table Linked to `DiagnosticWarn`.
local HIGHLIGHTS = {
  StrdlEditorMini = { link = 'Comment', default = true },
  StrdlEditorActive = { link = 'Search', default = true },
  StrdlEditorDiagnostic = { link = 'DiagnosticWarn', default = true },
}

--- Enable or disable semantic highlights and bind a decoration facade.
--
-- Stores `decoration_api` as `M._decorations`; when omitted,
-- `strdl.editor.decorations` is resolved lazily when highlights are applied.
---@param opts table|nil Options; `enable == true` activates highlights.
---@param decoration_api table|nil Decoration facade used for highlights.
---@return boolean The resulting enabled state.
function M.setup(opts, decoration_api)
  enabled = type(opts) == 'table' and opts.enable == true
  if decoration_api then
    M._decorations = decoration_api
  end
  return enabled
end

--- Report whether semantic highlights are enabled.
---@return boolean True while semantic highlights are enabled.
function M.is_enabled()
  return enabled
end

--- Guard that semantic highlights have been enabled before use.
---@throws Error when called before `setup` enabled highlights.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_enabled()
  if not enabled then
    error('strdl.editor: enable semantic highlights before using them', 2)
  end
end

--- Resolve the decoration facade to use.
---@return table The injected facade, or `strdl.editor.decorations`.
---@private
local function decorations()
  return M._decorations or require('strdl.editor.decorations')
end

--- Define all plugin-owned semantic highlight groups.
---@note Side effect: creates highlight groups through the decoration facade.
---@private
---@return nil Nothing; the function acts through side effects.
local function define_highlights()
  for name, opts in pairs(HIGHLIGHTS) do
    decorations().highlight(name, opts)
  end
end

--- Convert an LSP UTF-16 column into a zero-based byte column for extmarks.
---@param line string Buffer line text.
---@param utf16 number Zero-based UTF-16 code-unit offset.
---@return number Zero-based byte column clamped to the line.
---@private
local function byte_column(line, utf16)
  local units = math.max(0, math.floor(utf16 or 0))
  if type(vim.str_byteindex) == 'function' then
    local ok, byte = pcall(vim.str_byteindex, line, units, true)
    if ok and type(byte) == 'number' then
      return math.min(byte, #line)
    end
  end
  return math.min(units, #line)
end

--- Recompute and apply semantic extmarks for a buffer.
--
-- Advisory, colorscheme-friendly layers from local information only: diagnostic
-- ranges, mini-notation spans and the active source range from
-- `source_map.resolve`, capped at `MAX_ENTRIES`. Not a second semantic engine;
-- it never blocks evaluation or playback.
---@param bufnr bufnr Buffer to decorate.
---@return boolean `true` when decorations were applied, `false` for an invalid
--   buffer.
---@note Side effect: replaces the `semantic` namespace via
--   `decorations.apply`; buffer lines are unchanged.
---@see strdl.editor.decorations.apply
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
        col = byte_column(line, diagnostic.col or 0),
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

--- Clear semantic decorations on one buffer.
---@param bufnr bufnr Buffer to clear; ignored when not a number.
---@return nil Nothing; the function acts through side effects.
function M.clear(bufnr)
  if type(bufnr) == 'number' then
    decorations().clear(bufnr, PROVIDER)
  end
end

--- Clear semantic decorations across all buffers.
---@note Side effect: clears the `semantic` provider namespace everywhere.
---@return nil Nothing; the function acts through side effects.
function M.clear_all()
  decorations().clear_provider(PROVIDER)
end

--- Disable highlights and clear their decorations and highlight groups.
---@note Side effect: clears all semantic state.
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  M.clear_all()
  decorations().clear_highlights()
  enabled = false
end

return M
