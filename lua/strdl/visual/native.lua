local M = {}

local unpack_fn = table.unpack or unpack
local accessibility = require('strdl.visual.accessibility')
local summary_module = require('strdl.visual.summary')

M.NAMESPACE = 'strdl_visual_native'
M.HIGHLIGHT = 'StrdlVisualNote'
M.COLORBLIND_HIGHLIGHT = 'StrdlVisualNoteColorblind'
M.WINDOW = 'strdl://visual/native'

local Renderer = {}
Renderer.__index = Renderer

local function label_of(event, index)
  if event.label and event.label ~= '' then
    return event.label
  end
  if event.value and event.value ~= '' then
    return event.value
  end
  return 'e' .. tostring(index)
end

local function label_char(label)
  local first = label:byte(1)
  if not first then
    return ''
  elseif first < 0x80 then
    return label:sub(1, 1)
  elseif first < 0xe0 then
    return label:sub(1, 2)
  elseif first < 0xf0 then
    return label:sub(1, 3)
  end
  return label:sub(1, 4)
end

local function clamp(value, low, high)
  return math.max(low, math.min(high, value))
end

local function make_grid(width, height, fill)
  local rows = {}
  for _ = 1, height do
    rows[#rows + 1] = string.rep(fill, width)
  end
  return rows
end

local function put(rows, row, col, char)
  if not rows[row] then
    return
  end
  local before = rows[row]:sub(1, col - 1)
  local after = rows[row]:sub(col + 1)
  rows[row] = before .. char .. after
end

local function hash_label(label)
  local hash = 0
  for i = 1, #label do
    hash = (hash * 31 + string.byte(label, i)) % 997
  end
  return hash
end

function M.define_highlights()
  pcall(vim.api.nvim_set_hl, 0, M.HIGHLIGHT, { default = true, fg = '#a3be8c' })
  pcall(vim.api.nvim_set_hl, 0, M.COLORBLIND_HIGHLIGHT, { default = true, fg = '#56b4e9', bold = true })
end

function M.new(options)
  options = options or {}
  local accessible_source = type(options.accessible) == 'table' and options.accessible or {
    no_color = options.no_color == true or options.accessible_no_color == true,
  }
  local accessible = accessibility.normalize(accessible_source)
  M.define_highlights()
  return setmetatable({
    width = options.width or 64,
    height = options.height or 16,
    event_window_cycles = options.event_window_cycles or 4,
    accessible = accessible,
    no_color = accessible.no_color,
    ns = vim.api.nvim_create_namespace(M.NAMESPACE),
  }, Renderer)
end

function Renderer:positions(events, view, cycle)
  local positions = {}
  local width = math.max(1, self.width)
  local height = math.max(1, self.height)

  for index, event in ipairs(events or {}) do
    local label = label_of(event, index)
    local col = clamp(math.floor((event.onset or 0) * width) + 1, 1, width)
    local row = 1

    if view == 'pianoroll' then
      row = clamp(((event.note or hash_label(label)) % height) + 1, 1, height)
    elseif view == 'spiral' then
      local angle = (event.onset or 0) * math.pi * 2
      local radius = self.accessible.reduce_motion and 0.65
        or (((event.cycle or cycle or 0) % self.event_window_cycles) + 1)
          / self.event_window_cycles
      local x = math.cos(angle) * radius * (width / 2 - 1)
      local y = math.sin(angle) * radius * (height / 2 - 1)
      col = clamp(math.floor(width / 2 + x) + 1, 1, width)
      row = clamp(math.floor(height / 2 + y) + 1, 1, height)
    else
      row = clamp(((event.note or hash_label(label)) % height) + 1, 1, height)
    end

    positions[#positions + 1] = {
      row = row,
      col = col,
      label = label,
      char = accessibility.glyph(self.accessible, label, label_char(label)),
      event = event,
    }
  end
  return positions
end

function Renderer:build(batch, view)
  view = view or (batch and batch.view) or 'steps'
  local width = math.max(1, self.width)
  local height = math.max(1, self.height)
  local events = batch and batch.events or {}
  local cycle = batch and batch.cycle or 0
  local fill = view == 'pianoroll' and '-' or '.'
  if view == 'spiral' then
    fill = ' '
  end

  local rows = make_grid(width, height, fill)
  local positions = self:positions(events, view, cycle)
  for _, position in ipairs(positions) do
    local char = view == 'steps' and position.char or (view == 'pianoroll' and '#' or '*')
    put(rows, position.row, position.col, char)
  end

  local header = 'strdl native ' .. view .. ' cycle=' .. tostring(cycle)
    .. ' events=' .. tostring(#events) .. ' window=' .. M.WINDOW
  local tags = accessibility.tags(self.accessible)
  if tags ~= '' then
    header = header .. ' ' .. tags
  end
  return { header, unpack_fn(rows) }, positions
end

function Renderer:render(bufnr, batch, options)
  options = options or {}
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil, { code = 'invalid_buffer', message = 'native renderer needs a valid visual buffer' }
  end
  local view = options.view or (batch and batch.view) or 'steps'
  if view ~= 'steps' and view ~= 'pianoroll' and view ~= 'spiral' then
    return nil, { code = 'invalid_view', message = 'unknown native view: ' .. tostring(view) }
  end

  local lines, positions = self:build(batch, view)
  vim.api.nvim_buf_clear_namespace(bufnr, self.ns, 0, -1)
  local modifiable = vim.api.nvim_buf_get_option(bufnr, 'modifiable')
  if not modifiable then
    vim.api.nvim_buf_set_option(bufnr, 'modifiable', true)
  end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.api.nvim_buf_set_option(bufnr, 'modifiable', modifiable)

  local marks = {}
  local highlight = accessibility.highlight(self.accessible, M.HIGHLIGHT, M.COLORBLIND_HIGHLIGHT)
  for _, position in ipairs(positions) do
    local virt_text = { { position.char, highlight } }
    local ok, mark_id = pcall(vim.api.nvim_buf_set_extmark, bufnr, self.ns, position.row, position.col - 1, {
      virt_text = virt_text,
      virt_text_pos = 'overlay',
      hl_mode = 'combine',
    })
    if ok then
      marks[#marks + 1] = {
        id = mark_id,
        row = position.row,
        col = position.col,
        label = position.label,
      }
    end
  end

  return {
    source = 'native',
    view = view,
    window = M.WINDOW,
    cycle = batch and batch.cycle or 0,
    event_count = #(batch and batch.events or {}),
    highlight = highlight,
    accessible = self.accessible,
    lines = lines,
    marks = marks,
  }
end

function Renderer:clear(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  vim.api.nvim_buf_clear_namespace(bufnr, self.ns, 0, -1)
  return true
end

function Renderer:summary(visual_state, options)
  options = options or {}
  local record = nil
  if visual_state and type(visual_state.source) == 'function' then
    record = visual_state:source('native')
  end
  local batch = record and record.latest_batch or nil
  return summary_module.from_batches(record and record.history or {}, {
    view = options.view or (record and record.view) or 'steps',
    cycle = batch and batch.cycle or (record and record.last_seq or 0),
    cycle_window = options.cycle_window or self.event_window_cycles,
    accessible = options.accessible or self.accessible,
    latest = batch,
  })
end

return M
