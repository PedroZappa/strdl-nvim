local M = {}

local reference = require('strdl.reference')
local sidebar = require('strdl.sidebar')
local notify = require('strdl.notify')

local PICKER_NS = vim.api.nvim_create_namespace('strdl_reference_picker')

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

-- Built-in fallback: an incremental fuzzy float picker. Telescope stays the
-- preferred UI when installed, but the fallback must also let the user type a
-- query instead of choosing a numbered result.
function M.matches_query(entry, query)
  local needle = type(query) == 'string' and query:lower() or ''
  if needle == '' then
    return true
  end
  -- Same contract as the sidebar filter: names, synonyms and tags.
  return reference.matches(entry, needle)
end

function M.fuzzy_entries(query)
  local out = {}
  for _, entry in ipairs(reference.entries() or {}) do
    if M.matches_query(entry, query) then
      out[#out + 1] = {
        id = 'reference:' .. tostring(entry.name),
        name = tostring(entry.name or ''),
        longname = tostring(entry.longname or entry.name),
        description = tostring(entry.description or ''),
        category = tostring(entry.category or 'Pattern'),
        examples = entry.examples or {},
        path = 'reference/' .. tostring(entry.name),
      }
    end
  end
  return out
end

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

function M.fuzzy_pick(opts)
  opts = type(opts) == 'table' and opts or {}
  local query = type(opts.filter) == 'string' and opts.filter or ''
  local entries = M.fuzzy_entries(query)
  if #entries == 0 then
    notify.safe('strdl.nvim: no reference entries found', vim.log.levels.INFO,
      { title = 'strdl.nvim' })
    return false
  end
  local source_bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  local selected = 1
  local width = math.max(30, math.min(70, math.floor((vim.o.columns - 6) / 2)))
  local height = math.max(8, math.min(20, vim.o.lines - 6))
  local row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1)
  local col = math.max(0, math.floor((vim.o.columns - width * 2 - 2) / 2))

  local picker_buf = vim.api.nvim_create_buf(false, true)
  local preview_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(picker_buf, 'strdl://reference/picker')
  vim.api.nvim_buf_set_name(preview_buf, 'strdl://reference/picker-preview')
  local picker_win = vim.api.nvim_open_win(picker_buf, true, {
    relative = 'editor', row = row, col = col, width = width, height = height,
    border = 'rounded', style = 'minimal', focusable = true,
  })
  local preview_win = vim.api.nvim_open_win(preview_buf, false, {
    relative = 'editor', row = row, col = col + width + 2,
    width = width, height = height,
    border = 'rounded', style = 'minimal', focusable = false,
  })
  vim.wo[picker_win].wrap = false
  vim.wo[preview_win].wrap = true
  vim.wo[preview_win].linebreak = true
  local windows = { picker_win, preview_win }
  local buffers = { picker_buf, preview_buf }
  local state_group

  local function close()
    if vim.fn.mode():find('i') then
      vim.cmd('stopinsert')
    end
    close_floats(windows, buffers, state_group)
  end

  local function render()
    local lines = { '> ' .. query }
    for _, entry in ipairs(entries) do
      lines[#lines + 1] = M.format_item(entry)
    end
    -- The query line stays editable; only the preview is read-only.
    vim.api.nvim_buf_set_lines(picker_buf, 0, -1, false, lines)
    vim.api.nvim_buf_clear_namespace(picker_buf, PICKER_NS, 0, -1)
    if selected > 0 and lines[selected + 1] then
      vim.api.nvim_buf_set_extmark(picker_buf, PICKER_NS, selected, 0, {
        end_col = #lines[selected + 1], hl_group = 'StrdlHoverTitle',
      })
    end
    local lines = M.preview_lines(entries[selected]) or { 'No reference detail.' }
    vim.bo[preview_buf].modifiable = true
    vim.api.nvim_buf_set_lines(preview_buf, 0, -1, false, lines)
    vim.bo[preview_buf].modifiable = false
    -- The preview is plain reference docs, so give its labels the same key
    -- highlight as the sidebar's float docs. Clear marks first because the
    -- preview buffer is reused as the selection changes.
    vim.api.nvim_buf_clear_namespace(preview_buf, -1, 0, -1)
    local skip = {}
    for index, line in ipairs(lines) do
      if line == 'Examples' or line == 'examples:' then
        skip[#skip + 1] = { index + 1, #lines }
        break
      end
    end
    sidebar.highlight_key_values(preview_buf, lines, skip)
    if vim.api.nvim_win_is_valid(picker_win) then
      vim.api.nvim_win_set_cursor(picker_win, { 1, #query + 2 })
    end
  end

  local opts_map = { buffer = picker_buf, silent = true, nowait = true }
  local function finish(action)
    local entry = entries[selected]
    close()
    if not entry then
      return false
    end
    local result = M.load(entry, { action = action, bufnr = source_bufnr })
    return result ~= false
  end
  vim.keymap.set('i', '<CR>', function() finish(opts.action or 'show') end,
    vim.tbl_extend('force', opts_map, { desc = 'Show the selected reference entry' }))
  vim.keymap.set('i', '<C-i>', function() finish('insert_example') end,
    vim.tbl_extend('force', opts_map, { desc = 'Insert the selected example' }))
  local function move(delta)
    if #entries == 0 then
      return
    end
    selected = ((selected - 1 + delta) % #entries) + 1
    render()
  end
  vim.keymap.set('i', '<Down>', function() move(1) end,
    vim.tbl_extend('force', opts_map, { desc = 'Next reference result' }))
  vim.keymap.set('i', '<Up>', function() move(-1) end,
    vim.tbl_extend('force', opts_map, { desc = 'Previous reference result' }))
  vim.keymap.set('i', '<C-j>', function() move(1) end,
    vim.tbl_extend('force', opts_map, { desc = 'Next reference result' }))
  vim.keymap.set('i', '<C-k>', function() move(-1) end,
    vim.tbl_extend('force', opts_map, { desc = 'Previous reference result' }))
  vim.keymap.set('i', '<Esc>', function()
    close()
    return false
  end, vim.tbl_extend('force', opts_map, { nowait = false, desc = 'Close the reference picker' }))

  state_group = vim.api.nvim_create_augroup('strdl_reference_picker', { clear = true })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = state_group, buffer = picker_buf,
    callback = function()
      local line = vim.api.nvim_buf_get_lines(picker_buf, 0, 1, false)[1] or '> '
      query = line:match('^> (.*)$') or ''
      entries = M.fuzzy_entries(query)
      selected = #entries > 0 and 1 or 0
      render()
    end,
  })
  vim.cmd('startinsert')
  render()
  return true
end

function M.pick(opts)
  opts = type(opts) == 'table' and opts or {}
  local telescope = require('strdl.telescope')
  if telescope.available() then
    return telescope.reference_pick(opts)
  end
  return M.fuzzy_pick(opts)
end

return M
