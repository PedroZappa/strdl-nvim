local M = {}

local DEFAULT_PATH = 'lua/strdl/data/reference.json'
local MAX_LINES = 10
local MAX_LINE_WIDTH = 72
local MAX_PARAMS = 4

local state = {
  path = nil,
  data = nil,
  index = {},
  error = nil,
  notified = false,
}

local function default_path()
  local found = vim.api.nvim_get_runtime_file(DEFAULT_PATH, false)
  return found[1]
end

local function notify_once(message)
  if state.notified then
    return
  end
  state.notified = true
  vim.notify('strdl.nvim: reference data unavailable: ' .. tostring(message),
    vim.log.levels.WARN, { title = 'strdl.nvim' })
end

local function add_index(key, entry)
  if type(key) ~= 'string' or key == '' then
    return
  end
  local lowered = key:lower()
  if not state.index[lowered] then
    state.index[lowered] = entry
  end
end

function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  state.path = type(opts.path) == 'string' and opts.path or nil
  state.data = nil
  state.index = {}
  state.error = nil
  state.notified = false
  return true
end

function M.load()
  if state.data then
    return true
  end
  if state.error then
    return false
  end
  local path = state.path or default_path()
  if type(path) ~= 'string' or path == '' then
    state.error = 'data file not found'
    notify_once(state.error)
    return false
  end
  local ok, file = pcall(io.open, path, 'r')
  if not ok or not file then
    state.error = 'cannot open data file'
    notify_once(state.error)
    return false
  end
  local content = file:read('*a')
  file:close()
  local decoded_ok, decoded = pcall(vim.json.decode, content)
  if not decoded_ok or type(decoded) ~= 'table' or decoded.version ~= 1
    or type(decoded.entries) ~= 'table' then
    state.error = 'invalid data file'
    notify_once(state.error)
    return false
  end
  state.data = decoded
  for _, entry in ipairs(decoded.entries) do
    if type(entry) == 'table' and type(entry.name) == 'string' then
      add_index(entry.name, entry)
      for _, synonym in ipairs(entry.synonyms or {}) do
        add_index(synonym, entry)
      end
    end
  end
  return true
end

function M.lookup(word)
  if type(word) ~= 'string' or word == '' or not M.load() then
    return nil
  end
  return state.index[word:lower()]
end

function M.entries()
  if not M.load() then
    return {}
  end
  local out = {}
  for index, entry in ipairs(state.data.entries) do
    out[index] = entry
  end
  return out
end

function M.categories()
  local counts = {}
  for _, entry in ipairs(M.entries()) do
    local name = type(entry.category) == 'string' and entry.category or 'Pattern'
    counts[name] = (counts[name] or 0) + 1
  end
  local out = {}
  for name, count in pairs(counts) do
    out[#out + 1] = { name = name, count = count }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

function M.word_at(bufnr, row, col)
  if not vim.api.nvim_buf_is_valid(bufnr) or type(row) ~= 'number' then
    return nil
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)
  local line = lines[1]
  if type(line) ~= 'string' then
    return nil
  end
  local position = math.max(0, math.min(#line, math.floor(tonumber(col) or 0)))
  local start = position
  while start > 1 and line:sub(start - 1, start - 1):match('[%w_]') do
    start = start - 1
  end
  local finish = position
  while finish < #line and line:sub(finish + 1, finish + 1):match('[%w_]') do
    finish = finish + 1
  end
  local word = line:sub(start, finish)
  return word ~= '' and word or nil
end

local function wrap(text, width)
  local words = {}
  for word in tostring(text or ''):gmatch('%S+') do
    words[#words + 1] = word
  end
  local lines = {}
  local current = ''
  for _, word in ipairs(words) do
    if current == '' then
      current = word
    elseif #current + 1 + #word <= width then
      current = current .. ' ' .. word
    else
      lines[#lines + 1] = current
      current = word
    end
  end
  if current ~= '' then
    lines[#lines + 1] = current
  end
  return lines
end

local function push(lines, value)
  if #lines < MAX_LINES then
    lines[#lines + 1] = value
  end
end

-- Appended to editor hover by the opt-in reference provider. LSP remains
-- authoritative; this never replaces or overrides its result.
function M.context(bufnr, row, col)
  local word = M.word_at(bufnr, row, col)
  local entry = M.lookup(word)
  if not entry then
    return nil
  end
  local lines = {}
  push(lines, 'strdl reference: ' .. tostring(entry.longname or entry.name)
    .. ' (' .. tostring(entry.source or 'core') .. ')')
  for _, line in ipairs(wrap(entry.description, MAX_LINE_WIDTH)) do
    push(lines, line)
  end
  for index, param in ipairs(entry.params or {}) do
    if index > MAX_PARAMS then
      break
    end
    push(lines, '  ' .. tostring(param.name) .. (param.description and (': ' .. param.description) or ''))
  end
  if entry.synonyms and #entry.synonyms > 0 then
    push(lines, '  alias: ' .. table.concat(entry.synonyms, ', '))
  end
  if entry.examples and #entry.examples > 0 then
    local example = tostring(entry.examples[1]):gsub('\n', ' ')
    push(lines, '  example: ' .. example:sub(1, MAX_LINE_WIDTH))
  end
  return #lines > 0 and lines or nil
end

function M.detail(word)
  local entry = M.lookup(word)
  if not entry then
    return nil
  end
  local lines = {}
  local function add(value)
    if #lines < 24 then
      lines[#lines + 1] = value
    end
  end
  add('strdl reference: ' .. tostring(entry.longname or entry.name))
  add('source: ' .. tostring(entry.source or 'core'))
  for _, line in ipairs(wrap(entry.description, MAX_LINE_WIDTH)) do
    add(line)
  end
  if entry.params and #entry.params > 0 then
    add('params:')
    for _, param in ipairs(entry.params) do
      add('  ' .. tostring(param.name) .. (param.description and (': ' .. param.description) or ''))
    end
  end
  if entry.synonyms and #entry.synonyms > 0 then
    add('aliases: ' .. table.concat(entry.synonyms, ', '))
  end
  if entry.examples and #entry.examples > 0 then
    add('examples:')
    for _, example in ipairs(entry.examples) do
      add('  ' .. tostring(example):gsub('\n', ' '))
    end
  end
  return lines
end

function M.status()
  return {
    loaded = state.data ~= nil,
    entries = state.data and #state.data.entries or 0,
    indexed = vim.tbl_count(state.index),
    error = state.error,
  }
end

function M.shutdown()
  M.setup({})
end

return M
