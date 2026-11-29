local M = {}

local unpack_fn = table.unpack or unpack

M.NAMESPACE = 'strdl_visual_native'
M.HIGHLIGHT = 'StrdlVisualNote'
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
  return label:sub(1, 1)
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

function M.new(options)
  options = options or {}
  return setmetatable({
    width = options.width or 64,
    height = options.height or 16,
    event_window_cycles = options.event_window_cycles or 4,
    no_color = options.no_color == true or options.accessible_no_color == true,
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
      local radius = (((event.cycle or cycle or 0) % self.event_window_cycles) + 1)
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
      char = label_char(label),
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
  local highlight = self.no_color and '' or M.HIGHLIGHT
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
  local view = options.view or (record and record.view) or 'steps'
  local batch = record and record.latest_batch or nil
  local cycle = batch and batch.cycle or (record and record.last_seq or 0)
  local cycle_window = options.cycle_window or self.event_window_cycles
  local min_cycle = cycle - cycle_window + 1
  local events = {}
  local batches = record and record.history or {}
  if #batches > 0 then
    for _, retained in ipairs(batches) do
      if #events >= 256 then
        break
      end
      if (retained.cycle or 0) >= min_cycle then
        for _, event in ipairs(retained.events or {}) do
          if #events >= 256 then
            break
          end
          events[#events + 1] = event
        end
      end
    end
  elseif batch then
    events = batch.events or {}
  end

  local text = {
    'native ' .. view .. ' window=' .. M.WINDOW .. ' cycle=' .. tostring(cycle)
      .. ' events=' .. tostring(#events),
  }
  for index, event in ipairs(events) do
    text[#text + 1] = string.format(
      '  %d onset=%.3f duration=%.3f %s%s%s',
      index,
      event.onset or 0,
      event.duration or 0,
      label_of(event, index),
      event.note and (' note=' .. tostring(event.note)) or '',
      event.velocity and (' velocity=' .. tostring(event.velocity)) or ''
    )
  end
  if #events == 0 then
    text[#text + 1] = '  no pattern events'
  end

  return {
    source = 'native',
    view = view,
    window = M.WINDOW,
    cycle = cycle,
    events = vim.deepcopy(events),
    text = text,
  }
end

return M
