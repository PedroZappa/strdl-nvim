--- Built-in fuzzy float picker for the song-setup wizard.
--
-- Renders a focusable query float beside a live preview float using only
-- Neovim's native windows and buffers (no Telescope or external dependency).
-- Used for both option lists and numeric inputs so prompts never stack in the
-- command line. Pure matching/preview helpers are exported for deterministic
-- specs; float lifecycle uses guarded teardown on confirm, cancel and close.
---@module 'strdl.scaffold_picker'

local M = {}

M.NAME = 'strdl_scaffold_picker'
M.NS = vim.api.nvim_create_namespace('strdl_scaffold_picker')

--- Test a label against a case-insensitive fuzzy subsequence query.
---
--- An empty query matches every label. Returns true when every query
--- character appears in order in the label; pure and dependency-free.
---@param label string Option label to test.
---@param query string|nil Typed filter text.
---@return boolean True when the label matches the query.
function M.matches(label, query)
  local needle = (tostring(query or '')):lower():gsub('%s+', '')
  if needle == '' then
    return true
  end
  local haystack = tostring(label or ''):lower()
  local cursor = 1
  for index = 1, #needle do
    local char = needle:sub(index, index)
    local found = haystack:find(char, cursor, true)
    if not found then
      return false
    end
    cursor = found + 1
  end
  return true
end

--- Filter labelled choices by a fuzzy query, preserving order.
---@param choices table[] Choices with a `label` field.
---@param query string|nil Typed filter text.
---@return table[] Matching choices in their original order.
function M.filter(choices, query)
  local out = {}
  for _, choice in ipairs(type(choices) == 'table' and choices or {}) do
    if M.matches(tostring(choice.label or ''), query) then
      out[#out + 1] = choice
    end
  end
  return out
end

--- Extract the editable text after the `> ` prompt prefix, preserving spaces.
---@param line string|nil First line of the picker buffer.
---@return string Text after the prompt prefix.
---@private
local function prompt_text(line)
  local text = tostring(line or '')
  return text:sub(1, 2) == '> ' and text:sub(3) or text:gsub('^>', '')
end

--- Clamp float geometry inside the current editor grid.
---@return table Geometry with `row`, `col`, `width` and `height`.
---@private
local function geometry()
  local columns = math.max(40, vim.o.columns)
  local lines = math.max(10, vim.o.lines)
  local width = math.max(28, math.min(56, math.floor((columns - 6) / 2)))
  local height = math.max(6, math.min(18, lines - 6))
  return {
    row = math.max(0, math.floor((lines - height) / 2) - 1),
    col = math.max(0, math.floor((columns - width * 2 - 2) / 2)),
    width = width,
    height = height,
  }
end

--- Close every float, buffer and augroup owned by one picker session.
---@param windows number[]|nil Picker and preview window ids.
---@param buffers bufnr[]|nil Picker and preview buffer numbers.
---@param group any|nil Autocmd augroup id.
---@return nil Nothing; closes windows and deletes buffers.
---@private
local function close_floats(windows, buffers, group)
  if group then
    pcall(vim.api.nvim_del_augroup_by_id, group)
  end
  for _, win in ipairs(windows or {}) do
    if vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
  end
  for _, buf in ipairs(buffers or {}) do
    if vim.api.nvim_buf_is_valid(buf) then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
  end
end

--- Open a floating fuzzy picker for one wizard prompt.
---
--- In `input` mode the query line accepts free-form text and the preview
--- shows live feedback; in choice mode the filtered options appear below the
--- prompt and the preview shows the highlighted choice. `<CR>` confirms,
--- `<Esc>` cancels, `<Up>`/`<Down>` (or `<C-p>`/`<C-n>`) navigate choices.
---@param opts table Picker options: `title`, `choices`, `preview` callback,
---   `initial`, `input` boolean, `on_choice` and `on_cancel` callbacks.
---@return boolean True when the float picker opened.
function M.open(opts)
  local config = type(opts) == 'table' and opts or {}
  local is_input = config.input == true
  local choices = M.filter(config.choices or {}, config.initial)
  local query = type(config.initial) == 'string' and config.initial or ''
  local selected = #choices > 0 and 1 or 0
  local preview = type(config.preview) == 'function' and config.preview
    or function(_current, _query) return {} end
  local on_choice = type(config.on_choice) == 'function' and config.on_choice
    or function(_value) end
  local on_cancel = type(config.on_cancel) == 'function' and config.on_cancel
    or function() end
  local geom = geometry()

  local picker_buf = vim.api.nvim_create_buf(false, true)
  local preview_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(picker_buf, 'strdl://scaffold/picker')
  vim.api.nvim_buf_set_name(preview_buf, 'strdl://scaffold/picker-preview')
  -- Highlight the generated Strudel source with the pinned Tree-sitter parser
  -- without setting filetype, which would trigger ftplugin keymaps and folds
  -- inside the read-only preview float.
  pcall(function()
    require('strdl.ts').start(preview_buf)
  end)
  local picker_win = vim.api.nvim_open_win(picker_buf, true, {
    relative = 'editor', row = geom.row, col = geom.col,
    width = geom.width, height = geom.height,
    border = 'rounded', style = 'minimal', focusable = true,
    title = config.title or ' Strdl scaffold ',
  })
  local preview_win = vim.api.nvim_open_win(preview_buf, false, {
    relative = 'editor', row = geom.row, col = geom.col + geom.width + 2,
    width = geom.width, height = geom.height,
    border = 'rounded', style = 'minimal', focusable = false,
    title = ' Preview ',
  })
  vim.wo[picker_win].wrap = false
  vim.wo[preview_win].wrap = true
  vim.wo[preview_win].linebreak = true
  vim.api.nvim_buf_set_lines(picker_buf, 0, -1, false, { '> ' .. query })
  local windows = { picker_win, preview_win }
  local buffers = { picker_buf, preview_buf }
  local group
  local render_tick = nil

  --- Dismiss the floats and leave insert mode.
  ---@private
  local function close()
    if vim.fn.mode():find('i') then
      vim.cmd('stopinsert')
    end
    close_floats(windows, buffers, group)
  end

  --- Render the filtered list, selection mark and live preview.
  ---@private
  local function render()
    local lines = {}
    if not is_input then
      for _, choice in ipairs(choices) do
        lines[#lines + 1] = tostring(choice.label or '')
      end
    end
    -- Line 0 is the editable prompt; redraw only the rows below it.
    vim.api.nvim_buf_set_lines(picker_buf, 1, -1, false, lines)
    render_tick = vim.api.nvim_buf_get_changedtick(picker_buf)
    vim.api.nvim_buf_clear_namespace(picker_buf, M.NS, 0, -1)
    if selected > 0 and lines[selected] then
      vim.api.nvim_buf_set_extmark(picker_buf, M.NS, selected, 0, {
        end_col = #lines[selected], hl_group = 'StrdlPickerSelected', priority = 100,
      })
    end
    local current = is_input and vim.trim(query)
      or (choices[selected] and choices[selected].label)
    local preview_lines = preview(current, vim.trim(query)) or { 'No preview.' }
    vim.bo[preview_buf].modifiable = true
    vim.api.nvim_buf_set_lines(preview_buf, 0, -1, false, preview_lines)
    vim.bo[preview_buf].modifiable = false
    -- Never move the cursor from TextChangedI / render: Neovim's insert-mode
    -- cursor state desynchronises and the next character lands in the wrong
    -- column. Place it once before startinsert! below instead.
  end

  --- Confirm the current query or highlighted choice.
  ---
  --- Callbacks are deferred to the next event-loop tick so the next wizard
  --- float can enter insert mode cleanly after this one's keymap finishes.
  ---@private
  local function finish()
    -- Read the prompt line directly so the final keystroke is committed even
    -- when TextChangedI has not fired yet before <CR>.
    local line = vim.api.nvim_buf_get_lines(picker_buf, 0, 1, false)[1] or ''
    local value = is_input and vim.trim(prompt_text(line))
      or (choices[selected] and choices[selected].value)
    close()
    vim.schedule(function()
      if value ~= nil then
        on_choice(value)
      else
        on_cancel()
      end
    end)
  end

  local map_opts = { buffer = picker_buf, silent = true, nowait = true }
  --- Move the highlighted choice by a wrapped offset.
  ---@param delta number Offset in rows.
  ---@private
  local function move(delta)
    if is_input or #choices == 0 then
      return
    end
    selected = ((selected - 1 + delta) % #choices) + 1
    render()
  end
  for _, key in ipairs({ '<Down>', '<C-j>', '<C-n>' }) do
    vim.keymap.set('i', key, function() move(1) end,
      vim.tbl_extend('force', map_opts, { desc = 'Next scaffold option' }))
  end
  for _, key in ipairs({ '<Up>', '<C-k>', '<C-p>' }) do
    vim.keymap.set('i', key, function() move(-1) end,
      vim.tbl_extend('force', map_opts, { desc = 'Previous scaffold option' }))
  end
  vim.keymap.set('i', '<CR>', finish,
    vim.tbl_extend('force', map_opts, { desc = 'Confirm scaffold option' }))
  vim.keymap.set('n', '<CR>', finish,
    vim.tbl_extend('force', map_opts, { desc = 'Confirm scaffold option' }))
  local function cancel()
    close()
    vim.schedule(on_cancel)
  end
  vim.keymap.set('i', '<Esc>', cancel,
    vim.tbl_extend('force', map_opts, { nowait = false, desc = 'Cancel scaffold picker' }))
  vim.keymap.set('n', '<Esc>', cancel,
    vim.tbl_extend('force', map_opts, { desc = 'Cancel scaffold picker' }))
  vim.keymap.set('n', 'q', cancel,
    vim.tbl_extend('force', map_opts, { desc = 'Cancel scaffold picker' }))
  if type(config.on_toggle) == 'function' then
    vim.keymap.set('i', '<Tab>', function()
      config.on_toggle()
      render()
    end, vim.tbl_extend('force', map_opts, { desc = 'Toggle picker variant' }))
  end

  group = vim.api.nvim_create_augroup(M.NAME, { clear = true })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = group, buffer = picker_buf,
    callback = function()
      if vim.api.nvim_buf_get_changedtick(picker_buf) == render_tick then
        return
      end
      local line = vim.api.nvim_buf_get_lines(picker_buf, 0, 1, false)[1] or ''
      query = prompt_text(line)
      if not is_input then
        choices = M.filter(config.choices or {}, vim.trim(query))
        selected = #choices > 0 and 1 or 0
      end
      render()
    end,
  })
  if vim.api.nvim_win_is_valid(picker_win) then
    vim.api.nvim_win_set_cursor(picker_win, { 1, #('> ' .. query) })
  end
  render()
  vim.cmd('startinsert!')
  return true
end

return M
