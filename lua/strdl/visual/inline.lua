local M = {}

M.NAMESPACE = 'strdl_visual_inline'

-- Turn Strudel mini-notation from the evaluated code into compact text
-- widgets. Widget calls are detected syntax-only from the evaluated text;
-- the renderer stays independent of helper frame/event delivery so output
-- appears as soon as the evaluation is posted.
local function pattern_lines(text, width)
  local steps = {}
  for token in text:gmatch('%S+') do
    local name, count = token:match('^(.-)%*(%d+)$')
    name = name or token
    count = math.min(tonumber(count or '1') or 1, width)
    local glyph = name:sub(1, 1)
    for _ = 1, count do
      if #steps >= width then
        break
      end
      steps[#steps + 1] = glyph
    end
    if #steps >= width then
      break
    end
  end
  if #steps == 0 then
    return nil
  end
  local beats = {}
  for index = 1, #steps do
    beats[index] = (index - 1) % 4 == 0 and '|' or ' '
  end
  return { table.concat(beats), table.concat(steps, ' ') }
end

local widgets = require('strdl.visual.widgets')

-- Detection lives in strdl.visual.widgets: ABI 15 parser nodes first, text
-- fallback second. The renderer only turns descriptors into virtual lines.
local function widget_calls(code)
  return widgets.detect(code)
end

-- One section per widget call, keeping the source line it came from so the
-- renderer can place each widget directly below that line.
local function code_sections(code, opts)
  local width = math.max(8, math.min(opts and opts.width or 32, 64))
  local sections = {}
  for _, call in ipairs(widget_calls(code)) do
    local body = pattern_lines(call.text, width)
    if body then
      sections[#sections + 1] = {
        row = call.row,
        name = call.name,
        text = call.text,
        source = call.source,
        options = call.options,
        source_range = call.source_range,
        lines = {
          'strdl inline ' .. call.name .. '  pattern=' .. call.text,
          body[1],
          body[2],
        },
      }
    end
  end
  return sections
end

local function code_lines(code, opts)
  local lines = {}
  for _, section in ipairs(code_sections(code, opts)) do
    for _, line in ipairs(section.lines) do
      lines[#lines + 1] = line
    end
  end
  return lines
end

local function defer(fn)
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fn)
    return false
  end
  fn()
  return true
end

function M.new(options)
  options = options or {}
  local ns = vim.api.nvim_create_namespace(M.NAMESPACE)
  local renderer = {
    ns = ns,
    max_lines = options.max_lines or 12,
    show_header = options.show_header ~= false,
  }

  function renderer:clear(bufnr)
    if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
      return false
    end
    return defer(function()
      vim.api.nvim_buf_clear_namespace(bufnr, self.ns, 0, -1)
    end)
  end

  function renderer:render_at(bufnr, sections, opts)
    if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
      return false, { code = 'invalid_buffer', message = 'inline visual needs a valid source buffer' }
    end
    opts = opts or {}
    local line_count = vim.api.nvim_buf_line_count(bufnr)
    local placed = 0
    local immediate = defer(function()
      vim.api.nvim_buf_clear_namespace(bufnr, self.ns, 0, -1)
      if type(sections) ~= 'table' or #sections == 0 then
        return
      end
      for _, section in ipairs(sections) do
        if placed >= self.max_lines then
          break
        end
        local chunks = {}
        local source_lines = section.lines or {}
        local first = 1
        if not self.show_header and source_lines[1]
          and tostring(source_lines[1]):find('strdl native ', 1, true) == 1 then
          first = 2
        end
        for index = first, #source_lines do
          if placed >= self.max_lines then
            break
          end
          local text = tostring(source_lines[index])
          local hl = (#chunks == 0) and 'Comment' or (opts.highlight or 'StrdlVisualNote')
          chunks[#chunks + 1] = { { text, hl } }
          placed = placed + 1
        end
        if #chunks == 0 then
          chunks[#chunks + 1] = { { 'strdl native: waiting for pattern events', 'Comment' } }
          placed = placed + 1
        end
        local anchor = math.max(0, math.floor(tonumber(section.row) or 0))
        if anchor >= line_count then
          anchor = math.max(0, line_count - 1)
        end
        vim.api.nvim_buf_set_extmark(bufnr, self.ns, anchor, 0, {
          virt_lines = chunks,
          virt_lines_above = false,
          virt_lines_overflow = 'trunc',
          priority = 100,
        })
      end
    end)
    return immediate, nil
  end

  -- Animated frames carry explicit highlight chunks instead of plain lines.
  function renderer:render_frames(bufnr, frames, opts)
    if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
      return false, { code = 'invalid_buffer', message = 'inline visual needs a valid source buffer' }
    end
    local line_count = vim.api.nvim_buf_line_count(bufnr)
    local placed = 0
    local immediate = defer(function()
      vim.api.nvim_buf_clear_namespace(bufnr, self.ns, 0, -1)
      if type(frames) ~= 'table' then
        return
      end
      for _, frame in ipairs(frames) do
        if placed >= self.max_lines or type(frame.chunks) ~= 'table' then
          break
        end
        local chunks = {}
        for _, line in ipairs(frame.chunks) do
          if placed >= self.max_lines then
            break
          end
          chunks[#chunks + 1] = line
          placed = placed + 1
        end
        if #chunks > 0 then
          local anchor = math.max(0, math.floor(tonumber(frame.row) or 0))
          if anchor >= line_count then
            anchor = math.max(0, line_count - 1)
          end
          vim.api.nvim_buf_set_extmark(bufnr, self.ns, anchor, 0, {
            virt_lines = chunks,
            virt_lines_above = false,
            virt_lines_overflow = 'trunc',
            priority = 100,
          })
        end
      end
    end)
    return immediate, nil
  end

  function renderer:render(bufnr, row, lines, opts)
    return self:render_at(bufnr, { { row = row, lines = lines or {} } }, opts)
  end

  function renderer:from_code(code, opts)
    return code_lines(code, opts)
  end

  function renderer:from_code_sections(code, opts)
    return code_sections(code, opts)
  end

  return renderer
end

return M
