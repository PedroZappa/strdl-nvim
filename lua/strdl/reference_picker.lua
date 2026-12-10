local M = {}

local reference = require('strdl.reference')
local sidebar = require('strdl.sidebar')
local notify = require('strdl.notify')

M.ACTIONS = {
  { action = 'show', key = '<CR>', label = 'Show reference detail' },
  { action = 'insert_example', key = '<C-i>', label = 'Insert the first example at the cursor' },
}

local ACTION_SET = { show = true, insert_example = true }

function M.normalize_action(action)
  local name = action or 'show'
  if ACTION_SET[name] then
    return name, nil
  end
  return nil, { code = 'invalid_action', message = 'Unknown reference action: ' .. tostring(action) }
end

function M.format_action(action)
  local value = type(action) == 'table' and action.action or action
  local name = M.normalize_action(value)
  for _, candidate in ipairs(M.ACTIONS) do
    if candidate.action == name then
      return candidate.key .. '  ' .. candidate.label
    end
  end
  return ''
end

function M.available(opts)
  opts = type(opts) == 'table' and opts or {}
  local filter = type(opts.filter) == 'string' and opts.filter:lower() or ''
  local out = {}
  for _, entry in ipairs(reference.entries() or {}) do
    local name = tostring(entry.name or '')
    local aliases = type(entry.synonyms) == 'table' and table.concat(entry.synonyms, ' ') or ''
    local haystack = (name .. ' ' .. aliases .. ' ' .. tostring(entry.description or '')):lower()
    if filter == '' or haystack:find(filter, 1, true) then
      out[#out + 1] = {
        id = 'reference:' .. name,
        name = name,
        longname = tostring(entry.longname or name),
        description = tostring(entry.description or ''),
        category = tostring(entry.category or 'Pattern'),
        examples = entry.examples or {},
        path = 'reference/' .. name,
      }
    end
  end
  return out
end

function M.format_item(entry)
  if not entry then
    return ''
  end
  return string.format('%-24s %s', entry.name, entry.category)
end

-- The Telescope preview is plain reference documentation, not Strudel code.
function M.preview_lines(entry)
  if not entry then
    return nil
  end
  local lines = reference.detail(entry.name)
  if not lines then
    return { tostring(entry.name), '', entry.description }
  end
  local copy = vim.deepcopy(lines)
  copy[1] = tostring(entry.longname or entry.name)
  return copy
end

local function insert_example(entry, bufnr)
  local example = entry and type(entry.examples) == 'table' and entry.examples[1] or nil
  if type(example) ~= 'string' or example == '' then
    notify.safe('strdl.nvim: no example is available for ' .. tostring(entry and entry.name),
      vim.log.levels.INFO, { title = 'strdl.nvim' })
    return false
  end
  local target = type(bufnr) == 'number' and bufnr or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(target) then
    return false
  end
  local win = vim.fn.win_findbuf(target)[1]
  local cursor = win and vim.api.nvim_win_get_cursor(win) or nil
  local row = cursor and math.max(0, cursor[1] - 1) or vim.api.nvim_buf_line_count(target)
  local lines = vim.split(example, '\n')
  vim.api.nvim_buf_set_lines(target, row, row, false, lines)
  if win then
    local target_row = math.min(row + #lines - 1, vim.api.nvim_buf_line_count(target) - 1)
    pcall(vim.api.nvim_win_set_cursor, win, { target_row + 1, #lines[#lines] })
  end
  return true
end

function M.load(entry, opts)
  opts = type(opts) == 'table' and opts or {}
  local action, err = M.normalize_action(opts.action or 'show')
  if not action then
    notify.safe(err and err.message or 'Unknown reference action', vim.log.levels.WARN,
      { title = 'strdl.nvim' })
    return false
  end
  if action == 'insert_example' then
    return insert_example(entry, opts.bufnr)
  end
  return sidebar.show_word(entry and entry.name)
end

function M.pick(opts)
  return require('strdl.telescope').reference_pick(opts)
end

return M
