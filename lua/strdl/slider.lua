--- Editor-side live slider controls for Strudel buffers.
--
-- Detects `slider(value, min, max, step)` calls outside comments and strings,
-- renders inline virtual-text bars through extmarks without mutating buffer
-- text, and pushes live value changes to the hidden runtime via
-- `strdl.api.set_slider()`. The hidden page reads `sliderValues` at query time,
-- so a playing set responds without re-evaluation (ADR-0070). Shared lines
-- name each bar after its enclosing effect method (ADR-0090), and place bars
-- on one aligned virtual row below long lines (ADR-0095), and tinted by the
-- vetted effect of their mixer bus (ADR-0096). Bus chain lines carry the vetted
-- effect name as virtual text after their last slider widget, on the same EOL
-- row when it fits and otherwise at the end of the extra virtual row.
---@module 'strdl.slider'

local M = {}

local NS = vim.api.nvim_create_namespace('strdl_slider')
local NS_IDS = vim.api.nvim_create_namespace('strdl_slider_ids')
local AUGROUP = 'strdl_slider'
local SLIDER_ID_PREFIX = 'slider_buf_'
local STABLE_ID_PREFIX = 'strdl_slider_'
local BAR_WIDTH = 10
--- Display-column budget for EOL slider bars; wider lines use virtual rows.
local VIRT_LINE_THRESHOLD = 80
local DEFAULT_MIN = 0
local DEFAULT_MAX = 1
local DEFAULT_STEP_DIVISOR = 1000
local MAX_SLIDERS = 128
local refresh_extmark_warned = false

local state = {
  enabled = true,
  mouse_enabled = false,
  augroup = nil,
  buffers = {}, -- bufnr -> { [id] = { slider, extmark } }
  labels = {}, -- bufnr -> { [row] = effect name }
  ids = {}, -- bufnr -> { next, by_key, by_mark } persistent slug identities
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

--- Resolve the effect method that owns a `slider(...)` call.
---
--- Scans backwards from the slider to the nearest enclosing open parenthesis
--- at depth zero and reads the preceding `.method` name and the zero-based
--- byte column where that name starts (just after the dot).
---@param mask string Masked line text.
---@param from number One-based byte index where `slider` starts.
---@return string|nil Enclosing method name, or nil.
---@return number|nil Zero-based byte column of the method name, or nil.
---@private
local function enclosing_method(mask, from)
  local depth = 0
  for index = from - 1, 1, -1 do
    local ch = mask:sub(index, index)
    if ch == ')' then
      depth = depth + 1
    elseif ch == '(' then
      if depth == 0 then
        local head, name = mask:sub(1, index - 1)
          :match('^(.*)%.([%w_]+)%s*$')
        return name, head and #head + 1 or nil
      end
      depth = depth - 1
    end
  end
  return nil, nil
end

--- Find slider calls in buffer lines with hidden-page-compatible ids.
---
---@param lines string[] Buffer lines.
---@return table[] Slider descriptors with `id`, `row`, `col`, `value`, `min`,
---   `max`, `step` and optional enclosing `effect` name and `parent_col`.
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
        local effect, parent_col = enclosing_method(mask, from)
        found[#found + 1] = {
          id = SLIDER_ID_PREFIX .. tostring(id_offset),
          row = row - 1,
          col = from - 1,
          value = clamp(finite_or(args[1], low), low, high),
          initial = clamp(finite_or(args[1], low), low, high),
          min = low,
          max = high,
          step = step,
          effect = effect,
          parent_col = parent_col,
        }
        if #found >= MAX_SLIDERS then return found end
      end
      search_from = close
    end
    utf16_offset = utf16_offset + utf16_len(line) + 1
  end
  return found
end

--- Resolve the optional effect-name prefix for one bar label.
---@param name string|nil Enclosing effect name.
---@return string Prefix including its trailing space, or ''.
---@private
local function bar_prefix(name)
  return name and name ~= '' and name .. ' ' or ''
end

--- Resolve the slider highlight group from a line's mixer bus context.
---
--- Bus chain bars take the vetted effect on that bus; instrument send stems
--- take the effect of the bus they feed; dry-stem `.gain(...)` bars take the
--- warm colour. Unrelated lines keep `StrdlSlider`.
---@param line string Buffer line containing the slider call.
---@param buses table<number,string> Effect name per numeric bus id.
---@return string Highlight group name.
---@private
local function row_highlight(line, buses)
  local effects = require('strdl.effects')
  local bus_id = line:match('^s%("bus"%)%.n%((%d+)%)')
  local name
  if bus_id then
    name = buses[tonumber(bus_id)]
  else
    local send_bus = line:match('^%s*%w+%.bus%((%d+)%)%.busgain%(')
    if send_bus then
      name = buses[tonumber(send_bus)]
    elseif line:match('^%s*%w+%.gain%(') then
      return effects.highlight('warm')
    end
  end
  return effects.highlight(name)
end

--- Format the virtual-text bar label for one slider.
---
--- When several sliders share one line, an optional effect name prefixes the
--- bar so each control is identifiable (ADR-0090).
---@param slider table Slider descriptor.
---@param name string|nil Enclosing effect name, or nil for single-slider lines.
---@return string Bar and value label.
---@private
local function format_bar(slider, name)
  local span = slider.max - slider.min
  local ratio = span > 0 and (slider.value - slider.min) / span or 0
  local filled = math.floor(clamp(ratio, 0, 1) * BAR_WIDTH + 0.5)
  local bar = string.rep('━', filled) .. '●' .. string.rep('─', BAR_WIDTH - filled)
  return bar_prefix(name) .. string.format('[%s] %.3g', bar, slider.value)
end

--- Render one aligned virtual row below a long definition line.
---
--- Packs every tracked slider on `row` into a shared virtual line, padding
--- each bar to the display column of its enclosing effect method name (falling
--- back to the `slider(...)` call). Bars that would overlap move to an
--- additional virtual row below, and a mixer bus effect name is appended to the
--- last virtual row as `StrdlMixerEffect` virtual text.
---@param bufnr bufnr Target buffer.
---@param row number 0-based definition row.
---@param tracked table Active slider entries for `bufnr`.
---@param lines string[] Buffer lines.
---@param mark_id number|nil Existing extmark id to reuse.
---@return number|nil Extmark id when creation succeeded.
---@private
local function render_below_line(bufnr, row, tracked, lines, mark_id)
  local line = lines[row + 1] or ''
  local entries = {}
  for _, entry in pairs(tracked) do
    if entry.slider.row == row then
      entries[#entries + 1] = entry
    end
  end
  table.sort(entries, function(a, b) return a.slider.col < b.slider.col end)
  --- @type table<number, table[]> Virtual rows of display chunks.
  local virt_lines = {}
  local chunks = {}
  local cursor = 0
  for _, entry in ipairs(entries) do
    local anchor = entry.slider.parent_col or entry.slider.col
    local target = vim.fn.strdisplaywidth(line:sub(1, anchor))
    if #chunks > 0 and target < cursor + 1 then
      virt_lines[#virt_lines + 1] = chunks
      chunks = {}
      cursor = 0
    end
    local pad = math.max(0, target - cursor)
    if pad > 0 then
      chunks[#chunks + 1] = { string.rep(' ', pad), 'None' }
    end
    local label = format_bar(entry.slider, entry.name)
    local label_width = vim.fn.strdisplaywidth(label)
    local prefix_width = vim.fn.strdisplaywidth(bar_prefix(entry.name))
    chunks[#chunks + 1] = { label, entry.highlight or 'StrdlSlider' }
    entry.label_col = target
    entry.bar_col = target + prefix_width + 1
    entry.virt_row = #virt_lines + 1
    entry.below_line = true
    cursor = target + label_width
  end
  if #chunks > 0 then
    virt_lines[#virt_lines + 1] = chunks
  end
  local trailing = (state.labels[bufnr] or {})[row]
  if trailing and #virt_lines > 0 then
    local last = virt_lines[#virt_lines]
    last[#last + 1] = { ' ' .. trailing, 'StrdlMixerEffect' }
  end
  local opts = { virt_lines = virt_lines, virt_lines_above = false }
  if mark_id then opts.id = mark_id end
  local ok, mark = pcall(vim.api.nvim_buf_set_extmark, bufnr, NS, row, 0, opts)
  if ok then
    for _, entry in ipairs(entries) do
      entry.extmark = mark
    end
    return mark
  end
  if not refresh_extmark_warned then
    refresh_extmark_warned = true
    vim.notify('strdl.nvim: slider bar extmark failed: ' .. tostring(mark),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
  end
  return nil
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
  state.labels[bufnr] = nil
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
--- source values or bounds and forwards them to the runtime. When EOL bars and
--- any mixer bus effect label would exceed 80 display columns, sliders on that
--- row share one aligned virtual row below the definition (ADR-0095).
---@param bufnr bufnr Target buffer.
---@return table[] Detected slider descriptors.
---@note Side effect: creates extmarks and buffer-local mappings; never edits buffer text.
function M.refresh(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then return {} end
  local tracked = state.buffers[bufnr] or {}
  state.buffers[bufnr] = tracked
  state.labels[bufnr] = {}
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local sliders = find_slider_calls(lines)
  local stable_ids = M.stable_ids(bufnr)
  local previous_by_stable = {}
  for _, entry in pairs(tracked) do
    if entry.stable_id then
      previous_by_stable[entry.stable_id] = entry.slider.value
    end
  end
  local buses = require('strdl.mixer').bus_effects(lines)
  local active = {}
  local edited = {}
  --- @type table<number, table[]> Slider descriptors grouped by row.
  local row_sliders = {}
  --- @type table<number, number> Existing extmark id per row, when present.
  local row_extmarks = {}
  for _, entry in pairs(tracked) do
    if entry.extmark and not row_extmarks[entry.slider.row] then
      row_extmarks[entry.slider.row] = entry.extmark
    end
  end
  for _, slider in ipairs(sliders) do
    active[slider.id] = true
    local list = row_sliders[slider.row] or {}
    list[#list + 1] = slider
    row_sliders[slider.row] = list
    local previous = tracked[slider.id]
    local current = previous and previous.slider or slider
    local stable = stable_ids[slider.id]
    if not previous and stable and previous_by_stable[stable] then
      current.value = clamp(previous_by_stable[stable], current.min, current.max)
    end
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
  end
  for row, row_list in pairs(row_sliders) do
    local line = lines[row + 1] or ''
    local bus_id = line:match('^s%("bus"%)%.n%((%d+)%)')
    local trailing = bus_id and buses[tonumber(bus_id)] or nil
    state.labels[bufnr][row] = trailing
    local trailing_width = trailing
      and vim.fn.strdisplaywidth(' ' .. trailing) or 0
    local count = #row_list
    local eol_total = 0
    --- @type table<string, table> Prepared bar entries for this row.
    local prepared = {}
    for _, slider in ipairs(row_list) do
      local previous = tracked[slider.id]
      local current = previous and previous.slider or slider
      local name = count > 1 and current.effect or nil
      local label_width = vim.fn.strdisplaywidth(format_bar(current, name))
      eol_total = eol_total + label_width + 1
      prepared[slider.id] = {
        slider = current, name = name, label_width = label_width,
        prefix_width = vim.fn.strdisplaywidth(bar_prefix(name)),
        extmark = previous and previous.extmark or nil,
        highlight = row_highlight(lines[row + 1] or '', buses),
      }
    end
    local eol = vim.fn.strdisplaywidth(line)
    if eol + eol_total + trailing_width > VIRT_LINE_THRESHOLD then
      for _, slider in ipairs(row_list) do
        local item = prepared[slider.id]
        local entry = tracked[slider.id] or {}
        entry.slider = item.slider
        -- Aligned virtual rows omit the effect prefix; column position already
        -- identifies the slider's purpose (ADR-0095).
        entry.name = nil
        entry.highlight = item.highlight
        entry.stable_id = stable_ids[slider.id]
        entry.label_width = vim.fn.strdisplaywidth(format_bar(item.slider, nil))
        tracked[slider.id] = entry
      end
      render_below_line(bufnr, row, tracked, lines, row_extmarks[row])
    else
      local row_offset = 0
      for _, slider in ipairs(row_list) do
        local item = prepared[slider.id]
        local label = format_bar(item.slider, item.name)
        local virt_text = { { label, item.highlight } }
        local entry_trailing = nil
        if trailing and slider == row_list[#row_list] then
          entry_trailing = trailing
          virt_text[#virt_text + 1] = { ' ' .. trailing, 'StrdlMixerEffect' }
        end
        local opts = {
          virt_text = virt_text,
          virt_text_pos = 'eol',
          hl_mode = 'combine',
        }
        if item.extmark then opts.id = item.extmark end
        local ok, mark = pcall(vim.api.nvim_buf_set_extmark, bufnr, NS, row, 0, opts)
        if ok then
          local label_col = eol + row_offset
          -- `bar_col` is the first bar cell after the name prefix and '['; the
          -- dot sits at `bar_col + filled`, matching value_from_col().
          tracked[slider.id] = {
            slider = item.slider, extmark = mark, label_col = label_col,
            bar_col = label_col + item.prefix_width + 1,
            label_width = item.label_width, name = item.name,
            highlight = item.highlight, trailing = entry_trailing,
            stable_id = stable_ids[slider.id],
            below_line = false, virt_row = nil,
          }
          row_offset = row_offset + item.label_width + 1
        elseif not refresh_extmark_warned then
          refresh_extmark_warned = true
          vim.notify('strdl.nvim: slider bar extmark failed: ' .. tostring(mark),
            vim.log.levels.WARN, { title = 'strdl.nvim' })
        end
      end
    end
  end
  for id, entry in pairs(tracked) do
    if not active[id] then
      local shared = false
      for other_id, other in pairs(tracked) do
        if other_id ~= id and active[other_id] and other.extmark == entry.extmark then
          shared = true
          break
        end
      end
      if entry.extmark and not shared then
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
  if entry.below_line then
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    render_below_line(bufnr, slider.row, state.buffers[bufnr], lines, entry.extmark)
  else
    local virt_text = { { format_bar(slider, entry.name),
      entry.highlight or 'StrdlSlider' } }
    if entry.trailing then
      virt_text[#virt_text + 1] = { ' ' .. entry.trailing, 'StrdlMixerEffect' }
    end
    local ok, mark = pcall(vim.api.nvim_buf_set_extmark, bufnr, NS, slider.row, 0, {
      id = entry.extmark,
      virt_text = virt_text,
      virt_text_pos = 'eol',
      hl_mode = 'combine',
    })
    if ok and mark then
      entry.extmark = mark
    elseif not ok then
      vim.notify('strdl.nvim: slider extmark update failed: ' .. tostring(mark),
        vim.log.levels.WARN, { title = 'strdl.nvim' })
    end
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
---
--- EOL bars live on the real line (`virtnum == 0`); aligned virtual rows below
--- a definition line require the negative `v:virtnum` of that exact row, so
--- adjacent definitions never share mouse hit regions.
---@param bufnr bufnr Target buffer.
---@param row number 0-based definition row from `getmousepos()`.
---@param col number 0-based screen column from `getmousepos()`.
---@param virtnum number|nil `v:virtnum` for the click (0 for a real line).
---@return table|nil Tracked entry with `bar_col`, or nil outside any bar.
function M.hit_test_bar(bufnr, row, col, virtnum)
  if not state.enabled or not vim.api.nvim_buf_is_valid(bufnr) then return nil end
  local virtual_index = type(virtnum) == 'number' and virtnum < 0
    and -virtnum or nil
  local hit, best_distance = nil, nil
  for _, entry in pairs(state.buffers[bufnr] or {}) do
    if entry.slider.row == row and entry.bar_col then
      local on_row = entry.below_line
        and virtual_index ~= nil and virtual_index == entry.virt_row
        or not entry.below_line and virtual_index == nil
      if on_row then
        local center = entry.bar_col + BAR_WIDTH / 2
        local in_bar = col >= (entry.label_col or entry.bar_col) - 1
          and col <= entry.bar_col + BAR_WIDTH + 3
        local distance = math.abs(col - center)
        if in_bar and (not hit or distance < best_distance
          or (distance == best_distance and entry.bar_col < hit.bar_col)) then
          hit, best_distance = entry, distance
        end
      end
    end
  end
  return hit
end

--- Map a 0-based screen column on the virtual-text bar to a stepped value.
---
--- `bar_col` is the first bar cell after any effect-name prefix and '['; the
--- dot sits at `bar_col + floor(ratio * BAR_WIDTH + 0.5)`, so clicking a dot
--- cell reproduces the value it displays (ADR-0091).
---@param slider table Slider descriptor.
---@param bar_col number 0-based display column of the first bar cell.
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
  local line_count = vim.api.nvim_buf_line_count(vim.api.nvim_win_get_buf(win))
  local row = math.min(math.max(pos.line or 1, 1), line_count)
  local first_col = vim.fn.screenpos(win, row, 1).col
  return (pos.screencol or pos.wincol or 1) - first_col
end

--- Begin a mouse drag on the virtual-text bar under the click.
---
--- Passes through to native mouse when `mouse` is disabled or no bar is hit.
---@param bufnr bufnr Target buffer.
---@param virtnum number|nil Override for `v:virtnum` in deterministic tests.
---@return boolean True when a slider drag started.
function M.mouse_down(bufnr, virtnum)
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
  local hit = M.hit_test_bar(target, row, col,
    virtnum == nil and (vim.v.virtnum or 0) or virtnum)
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

--- Report live slider values for one buffer, keyed by slider id.
---@param bufnr bufnr Target buffer.
---@return table<string,number> Live value per tracked slider id.
function M.live_values(bufnr)
  local out = {}
  for id, entry in pairs(state.buffers[bufnr] or {}) do
    out[id] = entry.slider.value
  end
  return out
end

--- Apply saved live values to tracked sliders by id.
---
--- Values are forwarded through `M.set_value` so extmarks and the hidden
--- runtime stay synchronized; unknown ids are ignored.
---@param bufnr bufnr Target buffer.
---@param values table<string,number> Saved values keyed by slider id.
---@return number Count of restored sliders.
function M.restore_values(bufnr, values)
  if type(values) ~= 'table' then return 0 end
  local tracked = state.buffers[bufnr] or {}
  local count = 0
  for id, value in pairs(values) do
    if tracked[id] and M.set_value(bufnr, id, value) then
      count = count + 1
    end
  end
  return count
end

--- Return the persistent slider-id registry for one buffer, creating it on demand.
---@param bufnr bufnr Target buffer.
---@return table Mutable `{ next, by_key, by_mark }` registry.
---@private
local function id_registry(bufnr)
  local registry = state.ids[bufnr]
  if not registry then
    registry = { next = 0, by_key = {}, by_mark = {}, order = {} }
    state.ids[bufnr] = registry
  end
  return registry
end

--- Bind persistent extmark ids to slider-controlled parameter slots.
---
--- Slots describe numeric parameter positions in either `slider(...)` or
--- static form as `{ row, col, key }`: zero-based row, byte column of the
--- numeric literal and a semantic key. Existing keys keep their integer
--- extmark id and stable string id across variant switches, preset swaps and
--- mixer removal; extmarks for absent slots are deleted from the buffer while
--- their reserved ids remain available for rebinding. This durable identity
--- serves mixer memory and future slider-backed presets.
---@param bufnr bufnr Target buffer.
---@param slots table[] Ordered slots `{ row, col, key }`.
---@return table<string,string> Stable id string per semantic slot key.
---@note Side effect: creates, moves or deletes invisible NS_IDS extmarks.
function M.bind_slots(bufnr, slots)
  if not vim.api.nvim_buf_is_valid(bufnr) then return {} end
  local registry = id_registry(bufnr)
  local active = {}
  for _, slot in ipairs(slots) do
    active[slot.key] = true
  end
  for key, mark in pairs(registry.by_key) do
    if not active[key] then
      pcall(vim.api.nvim_buf_del_extmark, bufnr, NS_IDS, mark)
      registry.by_mark[mark] = nil
    end
  end
  local out = {}
  for _, slot in ipairs(slots) do
    local mark = registry.by_key[slot.key]
    if not mark then
      while #registry.order >= MAX_SLIDERS * 2 do
        local oldest = table.remove(registry.order, 1)
        if oldest then
          local old_mark = registry.by_key[oldest]
          if old_mark then registry.by_mark[old_mark] = nil end
          registry.by_key[oldest] = nil
        end
      end
      registry.next = registry.next + 1
      mark = registry.next
      registry.by_key[slot.key] = mark
      registry.order[#registry.order + 1] = slot.key
    end
    local ok = pcall(vim.api.nvim_buf_set_extmark, bufnr, NS_IDS,
      slot.row, slot.col, { id = mark, right_gravity = false })
    if ok then
      registry.by_mark[mark] = slot.key
      out[slot.key] = STABLE_ID_PREFIX .. tostring(mark)
    end
  end
  return out
end

--- Map current positional slider ids to persistent stable ids.
---
--- Each NS_IDS extmark inside a `slider(...)` call identifies that control;
--- its stable id survives buffer edits, UTF-16 id shifts and variant rewrites.
---@param bufnr bufnr Target buffer.
---@return table<string,string> Stable id per positional slider id.
function M.stable_ids(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then return {} end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local descriptors = find_slider_calls(lines)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS_IDS, 0, -1, {})
  table.sort(marks, function(a, b)
    if a[2] == b[2] then return a[3] < b[3] end
    return a[2] < b[2]
  end)
  local out = {}
  local mark_index = 1
  for index, descriptor in ipairs(descriptors) do
    local next_col = #(lines[descriptor.row + 1] or '')
    for following = index + 1, #descriptors do
      if descriptors[following].row ~= descriptor.row then break end
      next_col = descriptors[following].col
      break
    end
    while mark_index <= #marks and marks[mark_index][2] < descriptor.row do
      mark_index = mark_index + 1
    end
    while mark_index <= #marks and marks[mark_index][2] == descriptor.row
      and marks[mark_index][3] < descriptor.col do
      mark_index = mark_index + 1
    end
    if mark_index <= #marks and marks[mark_index][2] == descriptor.row
      and marks[mark_index][3] >= descriptor.col
      and marks[mark_index][3] <= next_col then
      out[descriptor.id] = STABLE_ID_PREFIX .. tostring(marks[mark_index][1])
      mark_index = mark_index + 1
    end
  end
  return out
end

--- Report all reserved stable ids by semantic slot key for one buffer.
---
--- Includes keys whose extmarks are currently absent (for example while a
--- mixer is removed or another preset is active), so returning to a preset
--- rebinds its original ids.
---@param bufnr bufnr Target buffer.
---@return table<string,string> Stable id string per semantic slot key.
function M.stable_ids_by_key(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then return {} end
  local registry = state.ids[bufnr]
  if not registry then return {} end
  local out = {}
  for key, mark in pairs(registry.by_key) do
    out[key] = STABLE_ID_PREFIX .. tostring(mark)
  end
  return out
end

--- Report live slider values keyed by their persistent stable ids.
---@param bufnr bufnr Target buffer.
---@return table<string,number> Live value per stable slider id.
function M.stable_values(bufnr)
  local ids = M.stable_ids(bufnr)
  local live = M.live_values(bufnr)
  local out = {}
  for id, value in pairs(live) do
    local stable = ids[id]
    if stable then out[stable] = value end
  end
  return out
end

--- Restore saved live values by persistent stable id.
---@param bufnr bufnr Target buffer.
---@param values table<string,number> Saved values keyed by stable id.
---@return number Count of restored sliders.
function M.restore_stable_values(bufnr, values)
  if type(values) ~= 'table' then return 0 end
  local ids = M.stable_ids(bufnr)
  local targets = {}
  for id, stable in pairs(ids) do
    if values[stable] then targets[id] = values[stable] end
  end
  return M.restore_values(bufnr, targets)
end

--- Remove all persistent slider-id extmarks and registry state for one buffer.
---@param bufnr bufnr Target buffer.
---@return nil Nothing; NS_IDS extmarks and registry state are cleared.
---@note Side effect: deletes NS_IDS extmarks; caller checks buffer validity.
function M.clear_ids(bufnr)
  if vim.api.nvim_buf_is_valid(bufnr) then
    pcall(vim.api.nvim_buf_clear_namespace, bufnr, NS_IDS, 0, -1)
  end
  state.ids[bufnr] = nil
end

--- Install slider autocmds and highlight group.
---
---@param opts table|nil Options: `enabled` (defaults true), `mouse` (defaults true).
---@return boolean The resulting enabled state.
---@note Side effect: creates the `strdl_slider` augroup and highlight group.
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  state.enabled = opts.enabled ~= false
  state.mouse_enabled = opts.mouse ~= false
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  require('strdl.highlights').ensure()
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
      M.clear_ids(args.buf)
      state.buffers[args.buf] = nil
    end,
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = state.augroup,
    callback = function()
      for bufnr in pairs(state.buffers) do
        if vim.api.nvim_buf_is_valid(bufnr) then clear_buffer(bufnr) end
        M.clear_ids(bufnr)
      end
      state.buffers = {}
      state.ids = {}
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
    M.clear_ids(bufnr)
  end
  state.drag = nil
  state.buffers = {}
  state.labels = {}
  state.ids = {}
end

return M
