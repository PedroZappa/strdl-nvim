--- Readability aids for opt-in full-window background visuals (ADR-0080).
---
--- Supplies a bounded translucent dark PNG placed just behind buffer text and
--- a high-contrast window highlight profile. Both stay within the image-only,
--- no-managed-window contract: the scrim is another `vim.ui.img` placement,
--- and the profile only changes window-local foreground highlights.
---@module 'strdl.visual.scrim'

local M = {}

--- Base64-encoded 1x1 RGBA PNG: #0a0c12 with alpha 140 (~0.55).
--- Neovim's vim.ui.img scales it to the background window geometry.
local SCRIM_PNG_B64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGPg4hHqAQABAQC1/ykrswAAAABJRU5ErkJggg=='

--- Window-local highlight mapping for a bright foreground over dark scrim.
M.WIN_HIGHLIGHT = table.concat({
  'Normal:StrdlVisualOnBg',
  'Comment:StrdlVisualOnBgComment',
  'Identifier:StrdlVisualOnBgIdentifier',
  'String:StrdlVisualOnBgString',
  'Number:StrdlVisualOnBgNumber',
  'Function:StrdlVisualOnBgFunction',
  'Operator:StrdlVisualOnBgOperator',
}, ',')

local GROUPS = {
  StrdlVisualOnBg = { fg = '#f2f5ff', ctermfg = 231 },
  StrdlVisualOnBgComment = { fg = '#c6d2ec', ctermfg = 251 },
  StrdlVisualOnBgIdentifier = { fg = '#dbe7ff', ctermfg = 255 },
  StrdlVisualOnBgString = { fg = '#ffd79a', ctermfg = 223 },
  StrdlVisualOnBgNumber = { fg = '#9be7ff', ctermfg = 117 },
  StrdlVisualOnBgFunction = { fg = '#b8ffc9', ctermfg = 159 },
  StrdlVisualOnBgOperator = { fg = '#ffb8dc', ctermfg = 218 },
}

local state = { bytes = nil, saved = {} }

--- Configure scrim availability from plugin config.
---@param opts table|nil Options: `scrim` and `high_contrast` booleans.
---@return nil Nothing; stores runtime flags.
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  state.scrim = opts.scrim ~= false
  state.high_contrast = opts.high_contrast ~= false
  return nil
end

--- Return cached PNG bytes for the translucent scrim.
---@return string|nil Decoded PNG bytes, or nil when decoding is unavailable.
function M.png()
  if state.bytes then return state.bytes end
  if type(vim.base64) ~= 'table' or type(vim.base64.decode) ~= 'function' then
    return nil
  end
  local ok, decoded = pcall(vim.base64.decode, SCRIM_PNG_B64)
  if not ok or type(decoded) ~= 'string' then return nil end
  state.bytes = decoded
  return decoded
end

--- Define the high-contrast foreground highlight groups once.
---@return nil Nothing; sets global highlight groups.
---@private
local function define_groups()
  for name, spec in pairs(GROUPS) do
    pcall(vim.api.nvim_set_hl, 0, name, spec)
  end
end

--- Apply the high-contrast profile to one window, saving its previous value.
---@param win window Target window.
---@return nil Nothing; mutates `winhighlight` once per window.
function M.highlight(win)
  if not state.high_contrast or not vim.api.nvim_win_is_valid(win) then return nil end
  if state.saved[win] ~= nil then return nil end
  define_groups()
  state.saved[win] = vim.wo[win].winhighlight or ''
  local current = state.saved[win]
  local merged = current == '' and M.WIN_HIGHLIGHT or current .. ',' .. M.WIN_HIGHLIGHT
  pcall(vim.api.nvim_set_option_value, 'winhighlight', merged, { win = win, scope = 'local' })
  return nil
end

--- Restore the previous `winhighlight` for one window.
---@param win window Target window.
---@return nil Nothing; restores window-local highlight mapping.
function M.clear_highlight(win)
  local previous = state.saved[win]
  if previous == nil then return nil end
  state.saved[win] = nil
  if vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_set_option_value, 'winhighlight', previous, { win = win, scope = 'local' })
  end
  return nil
end

--- Report whether the scrim placement is enabled.
---@return boolean True when enabled.
function M.enabled()
  return state.scrim ~= false
end

--- Release cached bytes and highlight state.
---@return nil Nothing; clears module state.
function M.shutdown()
  for win in pairs(state.saved) do
    M.clear_highlight(win)
  end
  state.bytes = nil
  return nil
end

return M
