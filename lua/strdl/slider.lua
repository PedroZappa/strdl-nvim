--- Editor-side live slider controls for Strudel buffers.
--
-- Detects `slider(value, min, max, step)` calls outside comments and strings,
-- renders inline virtual-text bars through extmarks without mutating buffer
-- text, and pushes live value changes to the hidden runtime via
-- `strdl.api.set_slider()`. The hidden page reads `sliderValues` at query time,
-- so a playing set responds without re-evaluation (ADR-0070).
---@module 'strdl.slider'

local M = {}

local NS = vim.api.nvim_create_namespace('strdl_slider')
local AUGROUP = 'strdl_slider'
local SLIDER_ID_PREFIX = 'slider_buf_'
local BAR_WIDTH = 10
local DEFAULT_MIN = 0
local DEFAULT_MAX = 1
local DEFAULT_STEP_DIVISOR = 1000
local MAX_SLIDERS = 32
local refresh_extmark_warned = false

local state = {
  enabled = true,
  mouse_enabled = false,
  augroup = nil,
  buffers = {}, -- bufnr -> { [id] = { slider, extmark } }
  drag = nil, -- { bufnr, id } while an opt-in mouse drag is active
}

--- Coerce a value to a finite number or fall back.
---@param value any Candidate value.
---@param fallback number Fallback number.
---@return number Finite number.
---@private
local function finite_or(value, fallback)
  local number = tonumber(value)
  return type(number) == 'number' and number == number
    and number ~= math.huge and number ~= -math.huge and number or fallback
end

--- Clamp a number to an inclusive range.
---@param value number Number to clamp.
---@param min number Lower bound.
---@param max number Upper bound.
---@return number Clamped number.
---@private
local function clamp(value, min, max)
  return math.min(max, math.max(min, value))
end

--- Count UTF-16 code units in a UTF-8 string.
---
--- Hidden-page slider keys use the UTF-16 offset of the first argument, so
--- non-ASCII prefixes before a slider must advance the Lua counter by two for
--- astral codepoints and one otherwise.
---@param text string UTF-8 text.
---@return number UTF-16 code unit count.
---@private
local function utf16_len(text)
  local units = 0
  local index = 1
  while index <= #text do
    local byte = text:byte(index)
    if byte < 0x80 then
      units = units + 1
      index = index + 1
    elseif byte < 0xe0 then
      units = units + 1
      index = index + 2
    elseif byte < 0xf0 then
      units = units + 1
      index = index + 3
    else
      units = units + 2
      index = index + 4
    end
  end
  return units
end

--- Mask comments and strings while preserving byte offsets.
---
--- Tracks block comments and long strings across lines so detection matches
--- the hidden page's `maskNonCode()` scanner.
---@param lines string[] Buffer lines.
---@return string[] Same-length masked lines.
---@private
local function mask_lines(lines)
  local masked = {}
  local block_comment = false
  local long_string = false
  for _, line in ipairs(lines) do
    local chars = {}
    local index = 1
    local length = #line
    while index <= length do
      local ch = line:sub(index, index)
      local next_ch = line:sub(index + 1, index + 1)
      if block_comment then
        chars[#chars + 1] = ' '
        if ch == ']' and next_ch == ']' then
          block_comment = false
          chars[#chars] = ']'
          chars[#chars + 1] = ']'
          index = index + 2
        elseif ch == '*' and next_ch == '/' then
          block_comment = false
          chars[#chars] = '*'
          chars[#chars + 1] = '/'
          index = index + 2
        else
          index = index + 1
        end
      elseif long_string then
        chars[#chars + 1] = ' '
        if ch == ']' and next_ch == ']' then
          long_string = false
          chars[#chars] = ']'
          chars[#chars + 1] = ']'
          index = index + 2
        else
          index = index + 1
        end
      elseif ch == '-' and next_ch == '[' and line:sub(index + 3, index + 3) == '[' then
        block_comment = true
        chars[#chars + 1] = '   '
        index = index + 3
      elseif ch == '[' and next_ch == '[' then
        long_string = true
        chars[#chars + 1] = '  '
        index = index + 2
      elseif ch == '/' and next_ch == '*' then
        block_comment = true
        chars[#chars + 1] = '  '
        index = index + 2
      elseif (ch == '-' and next_ch == '-') or (ch == '/' and next_ch == '/') then
        for _ = index, length do chars[#chars + 1] = ' ' end
        break
      elseif ch == '"' or ch == "'" or ch == '`' then
        chars[#chars + 1] = ' '
        index = index + 1
        while index <= length do
          local inner = line:sub(index, index)
          chars[#chars + 1] = ' '
          if inner == '\\' and index < length then
            chars[#chars + 1] = ' '
            index = index + 2
          elseif inner == ch then
            index = index + 1
            break
          else
            index = index + 1
          end
        end
      else
        chars[#chars + 1] = ch
        index = index + 1
      end
    end
    masked[#masked + 1] = table.concat(chars)
  end
  return masked
end

--- Find the byte offset just past a balanced parenthesis.
---@param text string Masked text.
---@param open number One-based byte index of `(`.
---@return number|nil One-based byte index just past the matching `)`.
---@private
local function closing_paren(text, open)
  local depth = 0
  for index = open, #text do
    local ch = text:sub(index, index)
    if ch == '(' then
      depth = depth + 1
    elseif ch == ')' then
      depth = depth - 1
      if depth == 0 then return index + 1 end
    end
  end
  return nil
end

--- Split top-level comma-separated arguments.
---@param text string Raw argument text.
---@param masked string Masked argument text of equal length.
---@return string[] Raw argument parts.
---@private
local function split_args(text, masked)
  local parts = {}
  local depth = 0
  local start = 1
  for index = 1, #masked do
    local ch = masked:sub(index, index)
    if ch == '(' or ch == '[' or ch == '{' then
      depth = depth + 1
    elseif ch == ')' or ch == ']' or ch == '}' then
      depth = depth - 1
    elseif ch == ',' and depth == 0 then
      parts[#parts + 1] = text:sub(start, index - 1):match('^%s*(.-)%s*$')
      start = index + 1
    end
  end
  parts[#parts + 1] = text:sub(start):match('^%s*(.-)%s*$')
  return parts
end

--- Find slider calls in buffer lines with hidden-page-compatible ids.
---
---@param lines string[] Buffer lines.
---@return table[] Slider descriptors with `id`, `row`, `col`, `value`, `min`,
---   `max` and `step`.
---@private
local function find_slider_calls(lines)
  local masked = mask_lines(lines)
  local found = {}
  local utf16_offset = 0
  for row, line in ipairs(lines) do
    local mask = masked[row]
    local search_from = 1
    while search_from <= #mask do
      local from, to = mask:find('%f[%w]slider%s*%(', search_from)
      if not from then break end
      -- `to` is just past the '(' matched by the pattern; step back one byte.
      local open_mask = mask:find('(', to - 1, true)
      local close = open_mask and closing_paren(mask, open_mask) or nil
      if not close then break end
      local args_start = open_mask + 1
      local args_end = close - 2
      local args = split_args(line:sub(args_start, args_end),
        mask:sub(args_start, args_end))
      if args[1] and args[1] ~= '' then
        local min = finite_or(args[2], DEFAULT_MIN)
        local max = finite_or(args[3], DEFAULT_MAX)
        local low, high = math.min(min, max), math.max(min, max)
        local span = high - low
        local default_step = math.max(span / DEFAULT_STEP_DIVISOR, 0)
        local step = args[4] and math.max(default_step,
          math.abs(finite_or(args[4], default_step))) or default_step
        local id_offset = utf16_offset + utf16_len(line:sub(1, args_start - 1))
        found[#found + 1] = {
          id = SLIDER_ID_PREFIX .. tostring(id_offset),
          row = row - 1,
          col = from - 1,
          value = clamp(finite_or(args[1], low), low, high),
          initial = clamp(finite_or(args[1], low), low, high),
          min = low,
          max = high,
          step = step,
        }
        if #found >= MAX_SLIDERS then return found end
      end
      search_from = close
    end
    utf16_offset = utf16_offset + utf16_len(line) + 1
  end
  return found
end

--- Format the virtual-text bar label for one slider.
---@param slider table Slider descriptor.
---@return string Bar and value label.
---@private
local function format_bar(slider)
  local span = slider.max - slider.min
  local ratio = span > 0 and (slider.value - slider.min) / span or 0
  local filled = math.floor(clamp(ratio, 0, 1) * BAR_WIDTH + 0.5)
  local bar = string.rep('━', filled) .. '●' .. string.rep('─', BAR_WIDTH - filled)
  return string.format('[%s] %.3g', bar, slider.value)
end

--- Pick the slider closest to a column on a given 0-based row.
---
--- Ties resolve to the leftmost slider column so multi-slider lines behave
--- deterministically regardless of `pairs()` iteration order (R-134).
---@param tracked table Active slider entries for one buffer.
---@param row number 0-based buffer row.
---@param col number 0-based byte column, or nil to ignore column distance.
---@return table|nil Nearest slider entry on that row.
---@private
local function nearest_on_row(tracked, row, col)
  local hit, best_distance = nil, nil
  for _, entry in pairs(tracked) do
    if entry.slider.row == row then
      local distance = col and math.abs((col or 0) - entry.slider.col) or 0
      if not hit or distance < best_distance
        or (distance == best_distance and entry.slider.col < hit.slider.col) then
        hit, best_distance = entry, distance
      end
    end
  end
  return hit
end

--- Clear slider extmarks and mappings for one buffer.
---@param bufnr bufnr Target buffer.
---@return nil Nothing; removes extmarks and buffer-local mappings.
---@private
local function clear_buffer(bufnr)
  local tracked = state.buffers[bufnr]
  if tracked then
    for _, entry in pairs(tracked) do
      if entry.extmark then
        pcall(vim.api.nvim_buf_del_extmark, bufnr, NS, entry.extmark)
      end
    end
  end
  state.buffers[bufnr] = {}
  if state.drag and state.drag.bufnr == bufnr then state.drag = nil end
  for _, key in ipairs({
    '<Left>', '<Right>', '<C-Left>', '<C-Right>',
    '<LeftMouse>', '<LeftDrag>', '<LeftRelease>',
  }) do
    pcall(vim.keymap.del, 'n', key, { buffer = bufnr })
  end
end

--- Refresh slider extmarks and mappings for one buffer.
---
--- Preserves live slider values across unrelated edits, but adopts edited
--- source values or bounds and forwards them to the runtime.
---@param bufnr bufnr Target buffer.
---@return table[] Detected slider descriptors.
---@note Side effect: creates extmarks and buffer-local mappings; never edits buffer text.
function M.refresh(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then return {} end
  local tracked = state.buffers[bufnr] or {}
  state.buffers[bufnr] = tracked
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local sliders = find_slider_calls(lines)
  local active = {}
  local edited = {}
  --- @type table<number, number> Cumulative EOL virtual-text width per row.
  local row_offsets = {}
  for _, slider in ipairs(sliders) do
    active[slider.id] = true
    local previous = tracked[slider.id]
    local current = previous and previous.slider or slider
    if previous then
      local source_changed = current.initial ~= slider.value
        or current.min ~= slider.min or current.max ~= slider.max
        or current.step ~= slider.step
      current.row = slider.row
      current.col = slider.col
      current.min = slider.min
      current.max = slider.max
      current.step = slider.step
      if source_changed then
        current.initial = slider.value
        current.value = slider.value
        edited[#edited + 1] = { id = slider.id, value = slider.value }
      else
        current.value = clamp(current.value, current.min, current.max)
      end
    end
    local label = format_bar(current)
    local opts = {
      virt_text = { { label, 'StrdlSlider' } },
      virt_text_pos = 'eol',
      hl_mode = 'combine',
    }
    if previous and previous.extmark then opts.id = previous.extmark end
    local ok, mark = pcall(vim.api.nvim_buf_set_extmark, bufnr, NS, slider.row, 0, opts)
    if ok then
      local eol = vim.fn.strdisplaywidth(lines[slider.row + 1] or '')
      local bar_col = eol + (row_offsets[slider.row] or 0)
      row_offsets[slider.row] = (row_offsets[slider.row] or 0)
        + vim.fn.strdisplaywidth(label) + 1
      tracked[slider.id] = { slider = current, extmark = mark, bar_col = bar_col }
    elseif not ok and not refresh_extmark_warned then
      refresh_extmark_warned = true
      vim.notify('strdl.nvim: slider bar extmark failed: ' .. tostring(mark),
        vim.log.levels.WARN, { title = 'strdl.nvim' })
    end
  end
  for id, entry in pairs(tracked) do
    if not active[id] then
      if entry.extmark then
        pcall(vim.api.nvim_buf_del_extmark, bufnr, NS, entry.extmark)
      end
      tracked[id] = nil
    end
  end
  if not state.enabled or #sliders == 0 then
    clear_buffer(bufnr)
    state.buffers[bufnr] = tracked
    return sliders
  end
  for _, spec in ipairs({
    { '<Left>', -1, 1 }, { '<Right>', 1, 1 },
    { '<C-Left>', -1, 10 }, { '<C-Right>', 1, 10 },
  }) do
    vim.keymap.set('n', spec[1], function()
      if not M.adjust(bufnr, spec[2], spec[3]) then
        vim.cmd('normal! ' .. (spec[2] < 0 and 'h' or 'l'))
      end
    end, { buffer = bufnr, silent = true, desc = 'Adjust strdl.nvim live slider' })
  end
  if state.mouse_enabled then
    vim.keymap.set('n', '<LeftMouse>', function() M.mouse_down(bufnr) end,
      { buffer = bufnr, silent = true, desc = 'Start strdl.nvim slider drag' })
    vim.keymap.set('n', '<LeftDrag>', function() M.mouse_drag(bufnr) end,
      { buffer = bufnr, silent = true, desc = 'Drag strdl.nvim live slider' })
    vim.keymap.set('n', '<LeftRelease>', function() M.mouse_release(bufnr) end,
      { buffer = bufnr, silent = true, desc = 'Finish strdl.nvim slider drag' })
  end
  for _, item in ipairs(edited) do
    M.set_value(bufnr, item.id, item.value)
  end
  return sliders
end

--- Send a bounded value update for one tracked slider to the hidden runtime.
---
--- Non-finite values are rejected before any extmark or protocol update; the
--- runtime's `slider.set` validation remains authoritative (R-134).
---@param bufnr bufnr Target buffer.
---@param id string Slider id from `find_slider_calls()`.
---@param raw_value any Candidate numeric value.
---@return boolean True when the value was finite, applied and forwarded.
---@note Side effect: updates the extmark and sends `slider.set` to the runtime.
function M.set_value(bufnr, id, raw_value)
  if not state.enabled or not vim.api.nvim_buf_is_valid(bufnr) then return false end
  local entry = (state.buffers[bufnr] or {})[id]
  if not entry then return false end
  local number = tonumber(raw_value)
  if type(number) ~= 'number' or number ~= number
    or number == math.huge or number == -math.huge then
    return false
  end
  local slider = entry.slider
  local next_value = clamp(number, slider.min, slider.max)
  slider.value = next_value
  local ok, mark = pcall(vim.api.nvim_buf_set_extmark, bufnr, NS, slider.row, 0, {
    id = entry.extmark,
    virt_text = { { format_bar(slider), 'StrdlSlider' } },
    virt_text_pos = 'eol',
    hl_mode = 'combine',
  })
  if ok and mark then
    entry.extmark = mark
  elseif not ok then
    vim.notify('strdl.nvim: slider extmark update failed: ' .. tostring(mark),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
  end
  local loaded, load_err = pcall(require, 'strdl.api')
  if not loaded then
    vim.notify('strdl.nvim: slider update failed: ' .. tostring(load_err),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  local api = loaded and package.loaded['strdl.api'] or nil
  if type(api) ~= 'table' or type(api.set_slider) ~= 'function' then
    vim.notify('strdl.nvim: slider update failed: strdl.api.set_slider unavailable',
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  local sent, send_err = pcall(api.set_slider, slider.id, next_value, function(cb_err)
    if cb_err then
      vim.notify('strdl.nvim: slider update failed: '
        .. tostring(cb_err.message or cb_err), vim.log.levels.WARN, { title = 'strdl.nvim' })
    end
  end)
  if not sent then
    vim.notify('strdl.nvim: slider update failed: '
      .. tostring(send_err), vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  return true
end

--- Find the nearest slider to a 0-based buffer position.
---@param bufnr bufnr Target buffer.
---@param row number 0-based row.
---@param col number 0-based byte column.
---@return table|nil Slider descriptor, or nil when no slider is on that row.
function M.hit_test(bufnr, row, col)
  if not state.enabled or not vim.api.nvim_buf_is_valid(bufnr) then return nil end
  local hit = nearest_on_row(state.buffers[bufnr] or {}, row, col)
  return hit and hit.slider or nil
end

--- Adjust the slider nearest the cursor column on the current line.
---
---@param bufnr bufnr Target buffer.
---@param direction number -1 to decrease, 1 to increase.
---@param multiplier number|nil Step multiplier; defaults to 1.
---@return boolean True when a slider on the current line was adjusted.
---@note Side effect: updates the extmark and sends `slider.set` to the runtime.
function M.adjust(bufnr, direction, multiplier)
  if not state.enabled or not vim.api.nvim_buf_is_valid(bufnr) then return false end
  local cursor = vim.api.nvim_win_get_cursor(0)
  local hit = nearest_on_row(state.buffers[bufnr] or {}, cursor[1] - 1, cursor[2])
  if not hit then return false end
  local slider = hit.slider
  local next_value = clamp(slider.value + direction * slider.step * (multiplier or 1),
    slider.min, slider.max)
  return M.set_value(bufnr, slider.id, next_value)
end

--- Find the tracked slider whose virtual-text bar covers a screen column.
---@param bufnr bufnr Target buffer.
---@param row number 0-based row.
---@param col number 0-based screen column from `getmousepos()`.
---@return table|nil Tracked entry with `bar_col`, or nil outside any bar.
function M.hit_test_bar(bufnr, row, col)
  if not state.enabled or not vim.api.nvim_buf_is_valid(bufnr) then return nil end
  local hit, best_distance = nil, nil
  for _, entry in pairs(state.buffers[bufnr] or {}) do
    if entry.slider.row == row and entry.bar_col then
      local center = entry.bar_col + BAR_WIDTH / 2
      local in_bar = col >= entry.bar_col - 2 and col <= entry.bar_col + BAR_WIDTH + 3
      local distance = math.abs(col - center)
      if in_bar and (not hit or distance < best_distance
        or (distance == best_distance and entry.bar_col < hit.bar_col)) then
        hit, best_distance = entry, distance
      end
    end
  end
  return hit
end

--- Map a 0-based screen column on the virtual-text bar to a stepped value.
---@param slider table Slider descriptor.
---@param bar_col number 0-based screen column of the bar start.
---@param col number 0-based screen column.
---@return number Clamped and step-quantized value.
---@private
local function value_from_col(slider, bar_col, col)
  local span = slider.max - slider.min
  local ratio = clamp((col - bar_col) / BAR_WIDTH, 0, 1)
  local value = slider.min + ratio * span
  if slider.step > 0 then
    local steps = math.floor((value - slider.min) / slider.step + 0.5)
    value = slider.min + steps * slider.step
  end
  return clamp(value, slider.min, slider.max)
end

--- Feed a built-in mouse key without re-entering the buffer mapping.
---@param key string Key name such as `<LeftMouse>`.
---@return nil Nothing; feeds the termcode directly.
---@private
local function feed_native(key)
  local term = vim.api.nvim_replace_termcodes(key, true, false, true)
  vim.api.nvim_feedkeys(term, 'n!', false)
end

--- Resolve the mouse pointer's 0-based display column within its window.
---
--- `getmousepos().column` stays on the last real character while the pointer
--- moves across EOL virtual text; `screencol` and `coladd` carry the motion.
---@param pos table Dictionary returned by `vim.fn.getmousepos()`.
---@param win window Window containing the pointer.
---@return number 0-based display column relative to the window's text start.
---@private
local function mouse_display_col(pos, win)
  local first_col = vim.fn.screenpos(win, pos.line or 1, 1).col
  return (pos.screencol or pos.wincol or 1) - first_col
end

--- Begin an opt-in mouse drag on the virtual-text bar under the click.
---@param bufnr bufnr Target buffer.
---@return boolean True when a slider drag started.
function M.mouse_down(bufnr)
  if not state.enabled or not state.mouse_enabled then
    feed_native('<LeftMouse>')
    return false
  end
  local pos = vim.fn.getmousepos()
  local win = pos.winid and vim.api.nvim_win_is_valid(pos.winid)
    and pos.winid or vim.api.nvim_get_current_win()
  local target = vim.api.nvim_win_get_buf(win)
  if not state.buffers[target] then target = bufnr end
  local row, col = (pos.line or 1) - 1, mouse_display_col(pos, win)
  local hit = M.hit_test_bar(target, row, col)
  if not hit then
    feed_native('<LeftMouse>')
    return false
  end
  state.drag = { bufnr = target, id = hit.slider.id }
  return M.set_value(target, hit.slider.id, value_from_col(hit.slider, hit.bar_col, col))
end

--- Continue an active mouse drag, passing through when no drag is active.
---@param bufnr bufnr Target buffer.
---@return boolean True when a slider value was updated.
function M.mouse_drag(bufnr)
  if not state.drag or state.drag.bufnr ~= bufnr then
    feed_native('<LeftDrag>')
    return false
  end
  local entry = (state.buffers[bufnr] or {})[state.drag.id]
  if not entry or not entry.bar_col then return false end
  local pos = vim.fn.getmousepos()
  local win = pos.winid and vim.api.nvim_win_is_valid(pos.winid)
    and pos.winid or vim.api.nvim_get_current_win()
  return M.set_value(bufnr, state.drag.id,
    value_from_col(entry.slider, entry.bar_col, mouse_display_col(pos, win)))
end

--- Finish an active mouse drag, passing through when no drag is active.
---@param bufnr bufnr Target buffer.
---@return boolean True when an active drag ended.
function M.mouse_release(bufnr)
  if state.drag and state.drag.bufnr == bufnr then
    state.drag = nil
    return true
  end
  feed_native('<LeftRelease>')
  return false
end

--- Enable or disable live slider controls.
---
---@param enabled boolean Whether slider controls are active.
---@return boolean The resulting enabled state.
---@note Side effect: refreshes or clears all tracked buffers.
function M.set_enabled(enabled)
  state.enabled = enabled == true
  for bufnr in pairs(state.buffers) do
    if vim.api.nvim_buf_is_valid(bufnr) then
      M.refresh(bufnr)
    end
  end
  return state.enabled
end

--- Report whether slider controls are enabled.
---@return boolean True when enabled.
function M.is_enabled()
  return state.enabled
end

--- Install slider autocmds and highlight group.
---
---@param opts table|nil Options: `enabled` (defaults true), `mouse` (defaults false).
---@return boolean The resulting enabled state.
---@note Side effect: creates the `strdl_slider` augroup and highlight group.
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  state.enabled = opts.enabled ~= false
  state.mouse_enabled = opts.mouse == true
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  vim.api.nvim_set_hl(0, 'StrdlSlider', { link = 'Special' })
  state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = state.augroup,
    pattern = 'StrdlEvalPost',
    callback = function(args)
      local bufnr = (args.data or {}).bufnr or vim.api.nvim_get_current_buf()
      M.refresh(bufnr)
    end,
  })
  -- R-134: keep extmarks synchronized with live editing, not just evaluation.
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI', 'FileType' }, {
    group = state.augroup,
    callback = function(args)
      if vim.bo[args.buf].filetype == 'strudel' then M.refresh(args.buf) end
    end,
  })
  vim.api.nvim_create_autocmd({ 'BufWipeout', 'BufDelete' }, {
    group = state.augroup,
    callback = function(args)
      clear_buffer(args.buf)
      state.buffers[args.buf] = nil
    end,
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = state.augroup,
    callback = function()
      for bufnr in pairs(state.buffers) do
        if vim.api.nvim_buf_is_valid(bufnr) then clear_buffer(bufnr) end
      end
      state.buffers = {}
    end,
  })
  return state.enabled
end

--- Tear down slider state and autocmds.
---@return nil Nothing; clears extmarks and mappings.
---@note Side effect: removes the augroup and renders.
function M.shutdown()
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  for bufnr in pairs(state.buffers) do
    if vim.api.nvim_buf_is_valid(bufnr) then clear_buffer(bufnr) end
  end
  state.drag = nil
  state.buffers = {}
end

return M
