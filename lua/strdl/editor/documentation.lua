--- Contextual documentation float for live-set editing.
--
-- Combines provider/LSP context from `strdl.editor.interactions` with a static
-- list of the most useful live-set shortcuts in a single floating window. This
-- feature is opt-in via `config.editor.advanced.documentation`; no buffer
-- contents are mutated and it stays separate from the `strudel-lsp-server`
-- contract.
---@module 'strdl.editor.documentation'

local M = {}

local interactions = require('strdl.editor.interactions')

local enabled = false

--- Default live-set shortcut lines appended to every documentation float.
local SHORTCUTS = {
  'eval buffer   <leader>sE',
  'eval fragment <leader>se',
  'stop          <leader>sS',
  'panic         <leader>sH',
  'mute          <leader>sm',
  'auto-eval     <leader>sa',
  'visuals       <leader>sv',
  'snippets      <leader>sn',
}

--- Enable or disable the documentation feature.
---@param opts table|nil Options; `enable == true` activates the feature.
---@return boolean The resulting enabled state.
function M.setup(opts)
  enabled = type(opts) == 'table' and opts.enable == true
  return enabled
end

--- Report whether the documentation feature is enabled.
---@return boolean True while documentation is enabled.
function M.is_enabled()
  return enabled
end

--- Guard that documentation has been enabled before showing it.
---@throws Error when called before `setup` enabled the feature.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_enabled()
  if not enabled then
    error('strdl.editor: enable documentation before using it', 2)
  end
end

--- Build the static shortcut section shown in the float.
--
-- Returns a fresh deep copy so callers may append provider sections without
-- mutating this module's defaults.
---@return table[] One section with title `Live-set shortcuts` and the shortcut
--   lines.
function M.sections()
  return { { title = 'Live-set shortcuts', lines = vim.deepcopy(SHORTCUTS) } }
end

--- Show the documentation float at the current cursor position.
--
-- One float combines provider/LSP context with the shortcuts most useful while
-- a set is playing. Context comes from `interactions.collect`; the static
-- shortcut section is appended and the result rendered through
-- `interactions.render`. Rendering is deferred out of fast events. No new
-- window implementation is introduced.
---@param bufnr bufnr|nil Source buffer; defaults to the current buffer.
---@throws Error when documentation is disabled or `bufnr` is invalid.
---@see strdl.editor.interactions.collect
---@see strdl.editor.interactions.render
---@return nil Nothing; the function acts through side effects.
function M.show(bufnr)
  ensure_enabled()
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    error('strdl.editor: bufnr must be a valid buffer', 2)
  end
  local win = vim.api.nvim_get_current_win()
  local cursor = vim.api.nvim_win_get_cursor(win)
  interactions.collect(bufnr, cursor[1] - 1, cursor[2], function(sections)
    for _, section in ipairs(M.sections()) do
      sections[#sections + 1] = section
    end
    --- Render the collected sections into the shared hover float.
    --
    -- Deferred callback used when `collect` completes in a fast event; it takes
    -- no arguments and returns nothing directly.
    ---@private
    local render = function()
      interactions.render(bufnr, sections)
    end
    if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
      vim.schedule(render)
    else
      render()
    end
  end)
end

--- Disable the documentation feature.
---@note Side effect: clears the local enabled flag.
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  enabled = false
end

return M
