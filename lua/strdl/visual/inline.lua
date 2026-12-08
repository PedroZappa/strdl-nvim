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

local function widget_calls(code)
  local calls = {}
  local row = 0
  for line in tostring(code or ''):gmatch('([^\n]*)\n?') do
    for name, body in line:gmatch('_(%w+)%s*%(([^)]*)%)') do
      local value = body:match('"([^"]*)"') or body:match("'([^']*)'")
      if value and value ~= '' then
        calls[#calls + 1] = { name = name, text = value, row = row }
      end
    end
    row = row + 1
  end
  return calls
end

local function code_lines(code, opts)
  opts = opts or {}
  local width = math.max(8, math.min(opts.width or 32, 64))
  local calls = widget_calls(code)
  if #calls == 0 then
    local best = ''
    for _, quoted in ipairs({ '"([^"]*)"', "'([^']*)'" }) do
      for value in tostring(code or ''):gmatch(quoted) do
        if #value > #best then
          best = value
        end
      end
    end
    if best == '' then
      return { 'strdl inline: no mini-notation string in the evaluated code' }
    end
    local body = pattern_lines(best, width)
    if not body then
      return { 'strdl inline: empty mini-notation string' }
    end
    return { 'strdl inline steps  pattern=' .. best, body[1], body[2] }
  end

  local lines = {}
  for _, call in ipairs(calls) do
    local body = pattern_lines(call.text, width)
    if body then
      lines[#lines + 1] = 'strdl inline ' .. call.name .. '  pattern=' .. call.text
      lines[#lines + 1] = body[1]
      lines[#lines + 1] = body[2]
    end
  end
  if #lines == 0 then
    return { 'strdl inline: no usable mini-notation in widget calls' }
  end
  return lines
end

-- One section per widget call, keeping the source line it came from so the
-- renderer can place each widget directly below that line.
local function code_sections(code, opts)
  local width = math.max(8, math.min(opts and opts.width or 32, 64))
  local calls = widget_calls(code)
  if #calls == 0 then
    return { { row = 0, lines = code_lines(code, opts) } }
  end
  local sections = {}
  for _, call in ipairs(calls) do
    local body = pattern_lines(call.text, width)
    if body then
      sections[#sections + 1] = {
        row = call.row,
        lines = {
          'strdl inline ' .. call.name .. '  pattern=' .. call.text,
          body[1],
          body[2],
        },
      }
    end
  end
  if #sections == 0 then
    sections[1] = { row = 0, lines = { 'strdl inline: no usable mini-notation in widget calls' } }
  end
  return sections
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
        sections = { { row = 0, lines = { 'strdl native: waiting for pattern events' } } }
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
