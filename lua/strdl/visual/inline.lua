local M = {}

M.NAMESPACE = 'strdl_visual_inline'

-- Turn a Strudel mini-notation string from the evaluated code into a compact
-- text widget. This keeps inline visuals independent of helper frame/event
-- delivery: the widget appears as soon as the evaluation is posted.
local function code_lines(code, opts)
  opts = opts or {}
  local width = math.max(8, math.min(opts.width or 32, 64))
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

  local steps = {}
  for token in best:gmatch('%S+') do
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
    return { 'strdl inline: empty mini-notation string' }
  end

  local row = table.concat(steps, ' ')
  local beats = {}
  for index = 1, #steps do
    beats[index] = (index - 1) % 4 == 0 and '|' or ' '
  end
  return {
    'strdl inline steps  pattern=' .. best,
    table.concat(beats),
    row,
  }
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

  function renderer:render(bufnr, row, lines, opts)
    if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
      return false, { code = 'invalid_buffer', message = 'inline visual needs a valid source buffer' }
    end
    opts = opts or {}
    local chunks = {}
    local source_lines = lines or {}
    local first = 1
    if not self.show_header and source_lines[1] and tostring(source_lines[1]):find('strdl native ', 1, true) == 1 then
      first = 2
    end
    for index = first, #source_lines do
      if #chunks >= self.max_lines then
        break
      end
      local text = tostring(source_lines[index])
      local hl = (#chunks == 0) and 'Comment' or (opts.highlight or 'StrdlVisualNote')
      chunks[#chunks + 1] = { { text, hl } }
    end
    if #chunks == 0 then
      chunks[#chunks + 1] = { { 'strdl native: waiting for pattern events', 'Comment' } }
    end

    local anchor = math.max(0, math.floor(tonumber(row) or 0))
    local line_count = vim.api.nvim_buf_line_count(bufnr)
    if anchor >= line_count then
      anchor = math.max(0, line_count - 1)
    end

    local immediate = defer(function()
      vim.api.nvim_buf_clear_namespace(bufnr, self.ns, 0, -1)
      vim.api.nvim_buf_set_extmark(bufnr, self.ns, anchor, 0, {
        virt_lines = chunks,
        virt_lines_above = false,
        virt_lines_overflow = 'trunc',
        priority = 100,
      })
    end)
    return immediate, nil
  end

  function renderer:from_code(code, opts)
    return code_lines(code, opts)
  end

  return renderer
end

return M
