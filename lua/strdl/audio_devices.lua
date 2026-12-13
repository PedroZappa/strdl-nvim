local M = {}

local MAX_DEVICES = 64
local COMMAND_TIMEOUT_MS = 3000
local PICKER_NS = vim.api.nvim_create_namespace('strdl_audio_devices_picker')
local HINT = '  i: filter | j/k: move | <CR>: select | Esc: cancel'

local function trim(value)
  return (tostring(value or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

-- Local, read-only probes. No network, no plugin telemetry, no browser needed:
-- the picker works with runtime.enable = false and provider = 'noop'.
local function default_runner(cmd, callback)
  -- vim.system's exit callback is a fast event; UI work must be deferred to
  -- the main loop so opening the float never raises E5560.
  local function done(output)
    if type(vim.schedule) == 'function' then
      vim.schedule(function() callback(output) end)
    else
      callback(output)
    end
  end
  if vim.fn.executable(cmd[1]) ~= 1 then
    done(nil)
    return
  end
  local ok = pcall(vim.system, cmd, { text = true, timeout = COMMAND_TIMEOUT_MS }, function(result)
    done(result.code == 0 and result.stdout or nil)
  end)
  if not ok then
    done(nil)
  end
end

local function parse_pactl(output, add)
  for line in (output or ''):gmatch('[^\n]+') do
    local description = line:match('^%s*Description:%s*(.+)$')
    if description then
      add(description)
    end
  end
end

local function parse_aplay(output, add)
  for line in (output or ''):gmatch('[^\n]+') do
    local description = line:match('device%s+%d+:%s*([^,%[]+)')
    if description then
      add(description)
    end
  end
end

local function parse_macos(output, add)
  local name, is_output = nil, false
  local function flush()
    if name and is_output then
      add(name)
    end
    name, is_output = nil, false
  end
  for line in (output or ''):gmatch('[^\n]+') do
    local indent, label = line:match('^(%s*)(.-):%s*$')
    if indent and #indent <= 8 and label and label ~= '' then
      flush()
      name = trim(label)
    elseif name and (line:find('Default Output Device:', 1, true)
        or line:find('Output Source:', 1, true)
        or line:find('Output Channels:', 1, true)) then
      is_output = true
    end
  end
  flush()
end

-- Returns a sorted list of sink names. `runner` and `platform` are injectable
-- so the deterministic gate never probes the developer's audio hardware.
function M.available(opts, callback)
  opts = type(opts) == 'table' and opts or {}
  callback = callback or function() end
  local runner = opts.runner or default_runner
  local platform = opts.platform or (vim.fn.has('mac') == 1 and 'mac' or 'linux')
  local names, seen = {}, {}

  local function add(value)
    local name = trim(value)
    if name == '' or seen[name] then
      return
    end
    seen[name] = true
    names[#names + 1] = name
  end

  local function finish()
    table.sort(names)
    for index = #names, MAX_DEVICES + 1, -1 do
      names[index] = nil
    end
    callback(names)
  end

  if platform == 'mac' then
    runner({ 'system_profiler', 'SPAudioDataType' }, function(output)
      parse_macos(output, add)
      finish()
    end)
    return
  end

  -- pactl reports the friendly sink descriptions Chromium uses as Web Audio
  -- labels. aplay is a fallback for systems without PulseAudio/PipeWire.
  runner({ 'pactl', 'list', 'sinks' }, function(output)
    parse_pactl(output, add)
    if #names > 0 then
      finish()
      return
    end
    runner({ 'aplay', '-l' }, function(fallback)
      parse_aplay(fallback, add)
      finish()
    end)
  end)
end

local function ensure_highlight()
  if vim.fn.hlexists('StrdlHoverTitle') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlHoverTitle', {
      bold = true,
      fg = '#7ec8e3',
      default = true,
    })
  end
end

-- Normal-mode list picker: the cursor is the selection, so j/k, arrows,
-- mouse clicks and built-in scrolling all work even for long lists. `i` opens
-- the filter row for incremental typing; <CR> there returns to the list.
-- Device picking keeps Default (false) and accepts an unmatched typed name;
-- fixed choice lists set include_default/allow_typed to false instead.
function M.pick(opts, callback)
  opts = type(opts) == 'table' and opts or {}
  callback = callback or function() end

  local entries = {}
  if opts.include_default ~= false then
    entries[1] = { value = false, label = 'Default (use system default)' }
  end
  for _, item in ipairs(opts.items or {}) do
    if type(item) == 'string' and trim(item) ~= '' then
      entries[#entries + 1] = { value = trim(item), label = trim(item) }
    end
  end

  local query = ''
  local filtered = vim.deepcopy(entries)
  local selected = 1
  if opts.current ~= nil then
    for index, entry in ipairs(entries) do
      if entry.value == opts.current then
        selected = index
        break
      end
    end
  end
  -- A note sits between the filter row and the list; entry rows shift by one.
  local list_offset = opts.note and 1 or 0
  local editing = false
  local source_win = vim.api.nvim_get_current_win()
  local width = math.max(30, math.min(64, vim.o.columns - 6))
  local height = math.max(6, math.min(#filtered + 3 + list_offset, 18))
  local row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1)
  local col = math.max(0, math.floor((vim.o.columns - width) / 2))

  ensure_highlight()
  local bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, bufnr, opts.name or 'strdl://audio/devices')
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].buflisted = false
  local winid = vim.api.nvim_open_win(bufnr, true, {
    relative = 'editor', row = row, col = col, width = width, height = height,
    border = 'rounded', style = 'minimal', focusable = true,
    title = ' ' .. (opts.title or 'Audio Output Device') .. ' ', title_pos = 'center',
  })
  vim.wo[winid].wrap = false
  vim.wo[winid].cursorline = true

  local group = vim.api.nvim_create_augroup('strdl_audio_devices_picker', { clear = true })
  local closed = false
  local function close()
    if closed then
      return
    end
    closed = true
    pcall(vim.api.nvim_del_augroup_by_id, group)
    if vim.fn.mode():find('i') then
      vim.cmd('stopinsert')
    end
    if vim.api.nvim_win_is_valid(winid) then
      pcall(vim.api.nvim_win_close, winid, true)
    end
    if vim.api.nvim_buf_is_valid(bufnr) then
      pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
    end
    if vim.api.nvim_win_is_valid(source_win) then
      pcall(vim.api.nvim_set_current_win, source_win)
    end
  end

  local function render_highlight()
    vim.api.nvim_buf_clear_namespace(bufnr, PICKER_NS, 0, -1)
    local row = selected + list_offset
    local line = filtered[selected] and vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1]
    if line then
      vim.api.nvim_buf_set_extmark(bufnr, PICKER_NS, row, 2, {
        end_col = #line, hl_group = 'StrdlHoverTitle',
      })
    end
  end

  local function render_lines()
    local lines = { '> ' .. query }
    if opts.note then
      lines[#lines + 1] = '  ' .. opts.note
    end
    for _, entry in ipairs(filtered) do
      lines[#lines + 1] = '  ' .. entry.label
    end
    if #filtered == 0 then
      lines[#lines + 1] = '  ' .. (opts.empty_text
        or 'No matching outputs - type a name and press Enter')
    end
    lines[#lines + 1] = HINT
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
    render_highlight()
  end

  local function apply_query()
    filtered = {}
    for _, entry in ipairs(entries) do
      if query == '' or entry.label:lower():find(query:lower(), 1, true) then
        filtered[#filtered + 1] = entry
      end
    end
    selected = #filtered > 0 and 1 or 0
  end

  -- entry_index is 1-based into `filtered`; 0 means "no entry selected".
  -- The filter row is line 1 and an optional note pushes entries further down.
  local function set_cursor(entry_index)
    if vim.api.nvim_win_is_valid(winid) then
      local line = entry_index > 0 and (1 + list_offset + entry_index) or 1
      pcall(vim.api.nvim_win_set_cursor, winid, { line, 0 })
    end
  end

  local function finish(value)
    close()
    callback(value)
  end

  local function cancel()
    close()
    callback(nil)
  end

  local function choose()
    local entry = filtered[selected]
    if entry then
      finish(entry.value)
    elseif query ~= '' and opts.allow_typed ~= false then
      finish(query)
    end
  end

  local function move(delta)
    if #filtered == 0 then
      return
    end
    selected = math.max(1, math.min(#filtered, selected + delta))
    set_cursor(selected)
    render_highlight()
  end

  local function back_to_list()
    editing = false
    if vim.fn.mode():find('i') then
      vim.cmd('stopinsert')
    end
    local line = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or '> '
    query = line:match('^> (.*)$') or ''
    apply_query()
    render_lines()
    set_cursor(#filtered > 0 and 1 or 0)
  end

  local function start_filter()
    editing = true
    if vim.api.nvim_win_is_valid(winid) then
      pcall(vim.api.nvim_win_set_cursor, winid, { 1, 0 })
      local column = math.min(#query + 2, math.max(0, #('> ' .. query) - 1))
      pcall(vim.api.nvim_win_set_cursor, winid, { 1, column })
    end
    vim.cmd('startinsert')
  end

  local opts_map = { buffer = bufnr, silent = true, nowait = true }
  local title = opts.title or 'Item'
  vim.keymap.set('n', '<CR>', choose, vim.tbl_extend('force', opts_map, { desc = 'Select ' .. title }))
  vim.keymap.set('n', 'q', cancel, vim.tbl_extend('force', opts_map, { desc = 'Cancel the picker' }))
  vim.keymap.set('n', '<Esc>', cancel, vim.tbl_extend('force', opts_map, { desc = 'Cancel the picker' }))
  for _, key in ipairs({ 'j', '<Down>', '<C-j>' }) do
    vim.keymap.set('n', key, function() move(1) end,
      vim.tbl_extend('force', opts_map, { desc = 'Next ' .. title }))
  end
  for _, key in ipairs({ 'k', '<Up>', '<C-k>' }) do
    vim.keymap.set('n', key, function() move(-1) end,
      vim.tbl_extend('force', opts_map, { desc = 'Previous ' .. title }))
  end
  vim.keymap.set('n', '<PageDown>', function() move(10) end,
    vim.tbl_extend('force', opts_map, { desc = 'Move ten entries down' }))
  vim.keymap.set('n', '<PageUp>', function() move(-10) end,
    vim.tbl_extend('force', opts_map, { desc = 'Move ten entries up' }))
  vim.keymap.set('n', 'i', start_filter,
    vim.tbl_extend('force', opts_map, { desc = 'Filter entries' }))
  vim.keymap.set('n', '/', start_filter,
    vim.tbl_extend('force', opts_map, { desc = 'Filter entries' }))
  vim.keymap.set('n', '<LeftMouse>', function()
    local pos = vim.fn.getmousepos()
    local target = pos.line and pos.line - 1 - list_offset or selected
    if target >= 1 and target <= #filtered then
      selected = target
      choose()
    end
  end, vim.tbl_extend('force', opts_map, { desc = 'Select the clicked audio output' }))

  vim.keymap.set('i', '<CR>', back_to_list,
    vim.tbl_extend('force', opts_map, { desc = 'Apply the filter and return to the list' }))
  vim.keymap.set('i', '<Esc>', cancel,
    vim.tbl_extend('force', opts_map, { nowait = false, desc = 'Cancel the picker' }))
  vim.keymap.set('i', '<C-c>', cancel,
    vim.tbl_extend('force', opts_map, { desc = 'Cancel the picker' }))
  vim.keymap.set('i', '<Down>', function() back_to_list(); move(1) end,
    vim.tbl_extend('force', opts_map, { desc = 'Apply the filter and move down' }))
  vim.keymap.set('i', '<Up>', function() back_to_list(); move(-1) end,
    vim.tbl_extend('force', opts_map, { desc = 'Apply the filter and move up' }))

  vim.api.nvim_create_autocmd('CursorMoved', {
    group = group, buffer = bufnr, callback = function()
      if closed or editing then
        return
      end
      local line = vim.api.nvim_win_get_cursor(winid)[1]
      if line >= 2 + list_offset and line <= #filtered + 1 + list_offset then
        selected = line - 1 - list_offset
        render_highlight()
      end
    end,
  })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = group, buffer = bufnr, callback = function()
      if closed or not editing then
        return
      end
      local line = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or '> '
      query = line:match('^> (.*)$') or ''
      apply_query()
      render_lines()
      if vim.api.nvim_win_is_valid(winid) then
        pcall(vim.api.nvim_win_set_cursor, winid, { 1, 0 })
      end
    end,
  })
  vim.api.nvim_create_autocmd('WinLeave', {
    group = group, buffer = bufnr, callback = cancel,
  })

  render_lines()
  set_cursor(#filtered > 0 and 1 or 0)
  return true
end

return M
