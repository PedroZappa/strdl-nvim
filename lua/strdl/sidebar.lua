local M = {}

local reference = require('strdl.reference')
local dashboard = require('strdl.dashboard')
local ui = require('strdl.ui')

local NAME = 'strdl://sidebar'
local FILETYPE = 'strdl-sidebar'
local AUGROUP = 'strdl_sidebar'
local WIN_AUGROUP = 'strdl_sidebar_window'
local STOP_STATES = { stopped = true, disconnected = true, absent = true, error = true }
local MAX_PER_CATEGORY = 12
local MAX_REFERENCE_LINES = 48

local function show_image_help()
  ui.open_buffer('strdl://image-backend', {
    'strdl.nvim inline image backend',
    '',
    'Inline pixel visuals are opt-in. Native text remains the default.',
    '',
    '1. Add 3rd/image.nvim with your plugin manager; strdl.nvim installs nothing.',
    '2. Install ImageMagick (magick_cli) or a LuaRocks magick setup.',
    '3. Use a supported backend: Kitty >= 28, ueberzugpp, or a Sixel terminal.',
    '4. Call require("image").setup({ ... }) yourself in your config.',
    '   In tmux with Ghostty use kitty_method = "unicode-placeholders".',
    '5. strdl.nvim already defaults visual.inline.image_backend to "image.nvim".',
    '',
    'Then :StrdlEval a pattern with _pianoroll() or _animate({ smear: 0.5 }).',
    'Run :checkhealth strdl to see the detected backends and current setting.',
  }, nil)
end

local RESOURCES = {
  { label = 'Tutorial', command = 'StrdlTutorial' },
  { label = 'Dashboard', command = 'Strdl' },
  { label = 'Snippets', command = 'StrdlSnippets' },
  { label = 'Samples', command = 'StrdlSamples' },
  { label = 'Visuals', command = 'StrdlVisual' },
  { label = 'Info and health', command = 'StrdlInfo' },
  { label = 'Image backend setup', action = show_image_help },
  { label = 'Help reference', command = 'help strdl.txt' },
}

local state = {
  enabled = false,
  width = 40,
  follow_cursor = false,
  pinned = nil,
  filter = '',
  winid = nil,
  bufnr = nil,
  augroup = nil,
  win_augroup = nil,
  lines = {},
  entry_at = {},
  resource_at = {},
  debounce = nil,
}

local function ensure_enabled()
  if not state.enabled then
    vim.notify('strdl.nvim: enable reference.sidebar.enable to use the sidebar',
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  return true
end

local function first_line(value, width)
  local text = tostring(value or ''):gsub('\n', ' ')
  return #text > width and (text:sub(1, width - 1) .. '…') or text
end

function M.build()
  local lines = {}
  local entry_at = {}
  local resource_at = {}
  local function add(value)
    lines[#lines + 1] = tostring(value)
  end
  local function section(title)
    add('')
    add('## ' .. title)
  end

  section('Current')
  if state.pinned then
    local detail = reference.detail(state.pinned)
    if detail then
      for index = 1, math.min(#detail, 4) do
        add('  ' .. first_line(detail[index], math.max(24, state.width - 4)))
      end
    else
      add('  ' .. state.pinned .. ': no reference entry')
    end
  else
    add('  none — use K or :StrdlReference <word>')
  end

  section('Reference')
  if state.filter ~= '' then
    add('  filter: ' .. state.filter)
  end
  local used = 0
  for _, category in ipairs(reference.categories()) do
    if used >= MAX_REFERENCE_LINES then
      break
    end
    add('  ' .. category.name .. ' (' .. category.count .. ')')
    used = used + 1
    local shown = 0
    for _, entry in ipairs(reference.entries()) do
      if shown >= MAX_PER_CATEGORY or used >= MAX_REFERENCE_LINES then
        break
      end
      local name = entry.name or ''
      local matches = state.filter == ''
        or name:lower():find(state.filter:lower(), 1, true) ~= nil
      local in_category = (entry.category or 'Pattern') == category.name
      if in_category and matches then
        add('    ' .. name .. '  ' .. first_line(entry.description, 36))
        entry_at[#lines] = entry
        used = used + 1
        shown = shown + 1
      end
    end
  end
  if used == 0 then
    add('  no matching functions')
  end

  section('Resources')
  for _, resource in ipairs(RESOURCES) do
    add('  ' .. resource.label .. '  ' .. (resource.command and (':' .. resource.command) or '(guide)'))
    resource_at[#lines] = resource
  end

  section('Live set')
  local ok, status = pcall(function()
    return dashboard.state() or {}
  end)
  if ok then
    add('  state: ' .. tostring(status.state))
    add('  provider: ' .. tostring(status.provider))
    add('  consent: ' .. tostring(status.consent))
  else
    add('  unavailable')
  end

  return lines, entry_at, resource_at
end

local function apply_lines()
  if type(state.bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(state.bufnr) then
    return
  end
  state.lines, state.entry_at, state.resource_at = M.build()
  vim.bo[state.bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(state.bufnr, 0, -1, true, state.lines)
  vim.bo[state.bufnr].modifiable = false
end

function M.refresh()
  apply_lines()
  return state.lines
end

function M.pin(word)
  if type(word) == 'string' and word ~= '' then
    state.pinned = word
  else
    state.pinned = nil
  end
  M.refresh()
  return state.pinned
end

local function open_float(lines, filetype, name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, bufnr, name)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines)
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].modifiable = false
  if filetype then
    vim.bo[bufnr].filetype = filetype
  end
  local width = 16
  for _, line in ipairs(lines) do
    width = math.max(width, #line)
  end
  width = math.min(width + 2, math.max(20, vim.o.columns - 4))
  local winid = vim.api.nvim_open_win(bufnr, true, {
    relative = 'cursor', row = 1, col = 0,
    width = width, height = math.min(#lines, math.max(4, vim.o.lines - 4)),
    border = 'rounded', focusable = true, style = 'minimal',
  })
  for _, key in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', key, function()
      if vim.api.nvim_win_is_valid(winid) then
        vim.api.nvim_win_close(winid, true)
      end
    end, { buffer = bufnr, silent = true, nowait = true, desc = 'Close strdl reference' })
  end
  return winid
end

function M.detail(word)
  local lines = reference.detail(word or state.pinned)
  if not lines then
    return false
  end
  open_float(lines, nil, 'strdl://reference/detail')
  return true
end

function M.example(word)
  local entry = reference.lookup(word or state.pinned)
  if not entry or not entry.examples or #entry.examples == 0 then
    return false
  end
  local lines = vim.split(tostring(entry.examples[1]), '\n')
  open_float(lines, 'strudel', 'strdl://reference/example')
  return true
end

function M.filter(value)
  state.filter = type(value) == 'string' and value or ''
  M.refresh()
end

local function current_line()
  if not M.is_open() or vim.api.nvim_get_current_win() ~= state.winid then
    return nil
  end
  return vim.api.nvim_win_get_cursor(state.winid)[1]
end

local function actions()
  if not vim.api.nvim_buf_is_valid(state.bufnr) then
    return
  end
  local opts = { buffer = state.bufnr, silent = true, nowait = true }
  vim.keymap.set('n', 'q', M.close, vim.tbl_extend('force', opts, { desc = 'Close Strudel sidebar' }))
  vim.keymap.set('n', '<Esc>', M.close, vim.tbl_extend('force', opts, { desc = 'Close Strudel sidebar' }))
  vim.keymap.set('n', '<CR>', function()
    local line = current_line()
    local entry = line and state.entry_at[line] or nil
    if entry then
      M.detail(entry.name)
      return
    end
    local resource = line and state.resource_at[line] or nil
    if resource then
      if resource.action then
        resource.action()
      else
        vim.cmd(resource.command)
      end
    end
  end, vim.tbl_extend('force', opts, { desc = 'Open Strudel reference or resource' }))
  vim.keymap.set('n', 'i', function()
    local line = current_line()
    local entry = line and state.entry_at[line] or nil
    if entry then
      M.example(entry.name)
    end
  end, vim.tbl_extend('force', opts, { desc = 'Copy Strudel example to a scratch buffer' }))
  vim.keymap.set('n', '/', function()
    vim.ui.input({ prompt = 'Filter reference: ' }, function(value)
      M.filter(value)
    end)
  end, vim.tbl_extend('force', opts, { desc = 'Filter Strudel reference' }))
end

local function reposition()
  if not M.is_open() then
    return
  end
  pcall(vim.api.nvim_win_set_config, state.winid, {
    relative = 'editor', row = 0,
    col = math.max(0, vim.o.columns - state.width),
    width = state.width, height = math.max(8, vim.o.lines - 2),
  })
end

function M.is_open()
  return state.winid ~= nil and vim.api.nvim_win_is_valid(state.winid)
end

function M.open(opts)
  if not ensure_enabled() then
    return false
  end
  opts = type(opts) == 'table' and opts or {}
  if type(opts.word) == 'string' then
    state.pinned = opts.word
  end
  if M.is_open() then
    M.refresh()
    return state.winid
  end

  state.bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, state.bufnr, NAME)
  vim.bo[state.bufnr].buftype = 'nofile'
  vim.bo[state.bufnr].bufhidden = 'wipe'
  vim.bo[state.bufnr].buflisted = false
  vim.bo[state.bufnr].filetype = FILETYPE
  apply_lines()

  state.winid = vim.api.nvim_open_win(state.bufnr, false, {
    relative = 'editor', row = 0,
    col = math.max(0, vim.o.columns - state.width),
    width = state.width, height = math.max(8, vim.o.lines - 2),
    focusable = true, style = 'minimal', border = 'rounded',
  })
  vim.wo[state.winid].number = false
  vim.wo[state.winid].relativenumber = false
  vim.wo[state.winid].signcolumn = 'no'
  actions()

  state.win_augroup = vim.api.nvim_create_augroup(WIN_AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd('WinClosed', {
    group = state.win_augroup, pattern = tostring(state.winid),
    callback = function() M.close() end,
  })
  vim.api.nvim_create_autocmd('VimResized', {
    group = state.win_augroup, callback = reposition,
  })
  if state.follow_cursor then
    vim.api.nvim_create_autocmd('CursorMoved', {
      group = state.win_augroup,
      callback = function()
        if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
          return
        end
        if vim.bo.filetype ~= 'strudel' then
          return
        end
        if state.debounce then
          pcall(vim.fn.timer_stop, state.debounce)
        end
        state.debounce = vim.defer_fn(function()
          local bufnr = vim.api.nvim_get_current_buf()
          local row, col = unpack(vim.api.nvim_win_get_cursor(0))
          local word = reference.word_at(bufnr, row - 1, col)
          if word and reference.lookup(word) then
            M.pin(word)
          end
        end, 250)
      end,
    })
  end
  return state.winid
end

function M.close()
  if state.debounce then
    pcall(vim.fn.timer_stop, state.debounce)
    state.debounce = nil
  end
  if state.win_augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.win_augroup)
    state.win_augroup = nil
  end
  if state.winid and vim.api.nvim_win_is_valid(state.winid) then
    pcall(vim.api.nvim_win_close, state.winid, true)
  end
  if state.bufnr and vim.api.nvim_buf_is_valid(state.bufnr) then
    vim.api.nvim_buf_delete(state.bufnr, { force = true })
  end
  state.winid, state.bufnr = nil, nil
  return true
end

function M.toggle(word)
  if M.is_open() then
    M.close()
    return false
  end
  M.open({ word = word })
  return M.is_open()
end

function M.setup(opts)
  M.shutdown()
  opts = type(opts) == 'table' and opts or {}
  state.enabled = opts.enable == true
  state.width = type(opts.width) == 'number' and math.max(20, math.min(100, math.floor(opts.width))) or 40
  state.follow_cursor = opts.follow_cursor == true
  state.pinned = nil
  state.filter = ''
  if state.enabled then
    state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
    vim.api.nvim_create_autocmd('VimLeavePre', {
      group = state.augroup, callback = function() M.shutdown() end,
    })
    vim.api.nvim_create_autocmd('User', {
      group = state.augroup, pattern = 'StrdlStatusChanged',
      callback = function(args)
        if STOP_STATES[(args.data or {}).state] then
          M.close()
        end
      end,
    })
  end
  return state.enabled
end

function M.status()
  return {
    enable = state.enabled,
    open = M.is_open(),
    pinned = state.pinned,
    filter = state.filter,
    follow_cursor = state.follow_cursor,
    width = state.width,
  }
end

function M.shutdown()
  M.close()
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  state.enabled = false
  state.pinned = nil
  state.filter = ''
  state.lines = {}
  state.entry_at = {}
  state.resource_at = {}
end

return M
