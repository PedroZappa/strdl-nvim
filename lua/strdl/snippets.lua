local M = {}

local config = require('strdl.config')
local filetype = require('strdl.filetype')
local workspace = require('strdl.workspace')

M.ACTIONS = {
  { key = '1', action = 'new_buffer', label = 'new buffer (default)' },
  { key = '2', action = 'insert_at_cursor', label = 'insert at cursor' },
  { key = '3', action = 'preview_only', label = 'preview only' },
}

local ACTION_NAMES = {
  default = 'new_buffer',
  new_buffer = 'new_buffer',
  insert = 'insert_at_cursor',
  insert_at_cursor = 'insert_at_cursor',
  preview = 'preview_only',
  preview_only = 'preview_only',
}

local METADATA_KEYS = { title = true, tags = true, description = true }

local registered_dirs = {}
local last_errors = {}
local preview_win = nil

local function cfg()
  return config.get() or config.defaults()
end

local function normalize_path(path)
  if type(path) ~= 'string' or path == '' then
    return nil
  end
  if vim.fs.abspath then
    return vim.fs.normalize(vim.fs.abspath(path))
  end
  return vim.fs.normalize(vim.fn.fnamemodify(path, ':p'))
end

local function record_error(path, message)
  last_errors[#last_errors + 1] = { path = path, message = message }
  vim.notify('strdl.nvim snippet skipped (' .. path .. '): ' .. message, vim.log.levels.WARN, {
    title = 'strdl.nvim',
  })
end

local function split_tags(value)
  local tags = {}
  for tag in (value or ''):gmatch('[^,]+') do
    local trimmed = tag:match('^%s*(.-)%s*$')
    if trimmed ~= '' then
      tags[#tags + 1] = trimmed
    end
  end
  return tags
end

local function stable_id(path)
  local root = workspace.root()
  local relative = root and path:sub(1, #root + 1) == root .. '/' and path:sub(#root + 2) or nil
  return 'snippet:' .. (relative or path)
end

local function parse_lines(path, lines)
  local meta = {}
  for _, line in ipairs(lines) do
    if line:match('^%s*//%s*@strdl') or line:match('^%s*%-%-%s*@strdl') then
      local key, value = line:match('^%s*//%s*@strdl%s+([%w_]+)%s*:%s*(.-)%s*$')
      if not key then
        key, value = line:match('^%s*%-%-%s*@strdl%s+([%w_]+)%s*:%s*(.-)%s*$')
      end
      if not key or not METADATA_KEYS[key] or not value or value == '' then
        return nil, 'malformed @strdl metadata'
      end
      meta[key] = value
    end
  end

  local name = vim.fs.basename(path):gsub('%.[^%.]+$', '')
  return {
    path = path,
    id = stable_id(path),
    name = meta.title or name,
    description = meta.description or '',
    tags = split_tags(meta.tags),
    lines = vim.deepcopy(lines),
  }
end

local function read_entry(path)
  local file = io.open(path, 'r')
  if not file then
    return nil, 'file is not readable'
  end
  local content = file:read('*a')
  file:close()
  if not content then
    return nil, 'file is empty or unreadable'
  end

  local normalized = content:gsub('\r\n', '\n')
  if normalized:sub(-1) ~= '\n' then
    normalized = normalized .. '\n'
  end
  local lines = {}
  for line in normalized:gmatch('([^\n]*)\n') do
    lines[#lines + 1] = line
  end
  return parse_lines(path, lines)
end

local function configured_dirs()
  local current_cfg = cfg()
  local dirs = {}
  local seen = {}
  for _, source in ipairs({ registered_dirs, current_cfg.snippets and current_cfg.snippets.dirs or {} }) do
    for _, path in ipairs(source) do
      local normalized = normalize_path(path)
      if normalized and not seen[normalized] then
        seen[normalized] = true
        dirs[#dirs + 1] = normalized
      end
    end
  end
  return dirs
end

local function matches_filter(entry, filter)
  if not filter or filter == '' then
    return true
  end
  local needle = filter:lower()
  if entry.name:lower():find(needle, 1, true) or entry.path:lower():find(needle, 1, true) then
    return true
  end
  if entry.description:lower():find(needle, 1, true) then
    return true
  end
  for _, tag in ipairs(entry.tags) do
    if tag:lower():find(needle, 1, true) then
      return true
    end
  end
  return false
end

function M.errors()
  return vim.deepcopy(last_errors)
end

function M.register_dirs(dirs)
  if type(dirs) == 'string' then
    dirs = { dirs }
  end
  if type(dirs) ~= 'table' then
    return false, { code = 'invalid_dirs', message = 'snippet dirs must be a list of paths' }
  end

  local added = {}
  for _, path in ipairs(dirs) do
    if type(path) ~= 'string' or path == '' then
      return false, { code = 'invalid_dirs', message = 'snippet dirs must be non-empty strings' }
    end
    local normalized = normalize_path(path)
    if normalized then
      local accepted, accept_err = workspace.accept_external(normalized, { context = 'snippet_dir' })
      if not accepted then
        return false, accept_err
      end
      added[#added + 1] = normalized
    end
  end

  local seen = {}
  for _, path in ipairs(registered_dirs) do
    seen[path] = true
  end
  for _, path in ipairs(added) do
    if not seen[path] then
      seen[path] = true
      registered_dirs[#registered_dirs + 1] = path
    end
  end
  return true, nil
end

function M.available(opts)
  opts = type(opts) == 'table' and opts or {}
  last_errors = {}

  local by_path = {}
  for _, dir in ipairs(configured_dirs()) do
    local readable, trust_err = workspace.ensure_readable(dir, 'snippet_dir')
    if not readable then
      record_error(dir, trust_err.message)
    elseif vim.fn.isdirectory(dir) ~= 1 then
      record_error(dir, 'directory is missing')
    else
      local paths = vim.fn.glob(vim.fs.joinpath(dir, '*'), true, true)
      table.sort(paths)
      for _, path in ipairs(paths) do
        local normalized = normalize_path(path)
        local lower = normalized and normalized:lower() or ''
        if normalized and not by_path[normalized]
          and (lower:match('%.strudel$') ~= nil or lower:match('%.strdl$') ~= nil) then
          by_path[normalized] = true
          if not workspace.is_trusted(normalized) then
            record_error(normalized, 'file is outside trusted roots')
          elseif vim.fn.filereadable(normalized) ~= 1 then
            record_error(normalized, 'file is not readable')
          else
            local entry, err = read_entry(normalized)
            if err then
              record_error(normalized, err)
            elseif entry then
              by_path[normalized] = entry
            end
          end
        end
      end
    end
  end

  local entries = {}
  for _, value in pairs(by_path) do
    if type(value) == 'table' then
      entries[#entries + 1] = value
    end
  end
  table.sort(entries, function(left, right)
    return left.path < right.path
  end)

  local out = {}
  for _, entry in ipairs(entries) do
    if matches_filter(entry, opts.filter) then
      out[#out + 1] = entry
    end
  end
  return out
end

function M.normalize_action(action)
  local name = ACTION_NAMES[action or 'new_buffer']
  if name then
    return name, nil
  end
  return nil, { code = 'invalid_action', message = 'Unknown snippet action: ' .. tostring(action) }
end

function M.format_item(entry)
  return entry and entry.name or ''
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

local function entry_from(value)
  if type(value) == 'table' and type(value.path) == 'string' then
    return value
  end
  if type(value) == 'string' then
    local path = normalize_path(value)
    if path then
      return { path = path, name = vim.fs.basename(path), lines = nil }
    end
  end
  return nil
end

local function entry_lines(entry)
  local readable, trust_err = workspace.ensure_readable(entry.path, 'snippet_load')
  if not readable then
    return nil, trust_err
  end
  if type(entry.lines) == 'table' then
    return vim.deepcopy(entry.lines)
  end
  local lines, err = read_entry(entry.path)
  if not lines then
    return nil, { code = 'unreadable_snippet', message = err or 'snippet is not readable' }
  end
  return vim.deepcopy(lines.lines)
end

local function set_filetype(bufnr)
  local current_cfg = cfg()
  vim.bo[bufnr].filetype = current_cfg.filetype or 'strudel'
end

local function attach_lsp(bufnr)
  if type(vim.lsp.get_clients) ~= 'function' or type(vim.lsp.buf_attach_client) ~= 'function' then
    return
  end
  local filetype_name = cfg().filetype or 'strudel'
  local ok, clients = pcall(vim.lsp.get_clients)
  if not ok then
    return
  end
  for _, client in ipairs(clients or {}) do
    local client_filetypes = client.config and client.config.filetypes or {}
    if vim.tbl_contains(client_filetypes, filetype_name) then
      pcall(vim.lsp.buf_attach_client, bufnr, client.id)
    end
  end
end

local function open_new_buffer(entry, lines)
  local bufnr = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(bufnr, entry.path)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  set_filetype(bufnr)
  filetype.on_attach(bufnr)
  attach_lsp(bufnr)
  return bufnr
end

local function insert_at_cursor(entry, lines, bufnr)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    return false, { code = 'invalid_bufnr', message = 'insert requires a valid buffer' }
  end

  local win = vim.fn.win_findbuf(bufnr)[1]
  local cursor = win and vim.api.nvim_win_get_cursor(win) or { 1, 0 }
  local row = math.max(0, cursor[1] - 1)
  local col = math.max(0, cursor[2] or 0)

  vim.api.nvim_buf_set_lines(bufnr, row, row, false, lines)
  if win then
    local target_row = math.min(row + #lines - 1, vim.api.nvim_buf_line_count(bufnr) - 1)
    local target_col = #lines > 0 and #lines[#lines] or col
    pcall(vim.api.nvim_win_set_cursor, win, { target_row + 1, target_col })
  end
  return true, nil
end

local function preview_only(entry, lines)
  local name = 'strdl://snippet-preview/' .. vim.fs.basename(entry.path)
  local bufnr
  for _, candidate in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(candidate) == name then
      bufnr = candidate
      break
    end
  end
  if not bufnr then
    bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(bufnr, name)
  end

  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'hide'
  vim.bo[bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].modifiable = false
  set_filetype(bufnr)

  if preview_win and vim.api.nvim_win_is_valid(preview_win) then
    pcall(vim.api.nvim_win_close, preview_win, false)
  end
  preview_win = nil
  pcall(function()
    preview_win = vim.api.nvim_open_win(bufnr, false, {
      relative = 'editor',
      width = math.min(80, math.max(20, vim.o.columns - 4)),
      height = math.min(20, math.max(5, vim.o.lines - 4)),
      row = 1,
      col = 1,
      border = 'rounded',
    })
  end)
  return { bufnr = bufnr, win = preview_win }
end

function M.preview_lines(entry)
  local candidate = entry_from(entry)
  if not candidate then
    return nil, { code = 'invalid_entry', message = 'snippet entry is missing a path' }
  end
  return entry_lines(candidate)
end

function M.apply_lines(entry, lines, opts)
  opts = type(opts) == 'table' and opts or {}
  local candidate = entry_from(entry)
  if not candidate then
    return false, { code = 'invalid_entry', message = 'snippet entry is missing a path' }
  end
  local action, action_err = M.normalize_action(opts.action or 'new_buffer')
  if not action then
    return false, action_err
  end
  if type(lines) ~= 'table' then
    return false, { code = 'invalid_lines', message = 'snippet lines must be a list' }
  end

  if action == 'new_buffer' then
    return open_new_buffer(candidate, lines)
  end
  if action == 'insert_at_cursor' then
    return insert_at_cursor(candidate, lines, opts.bufnr or vim.api.nvim_get_current_buf())
  end
  return preview_only(candidate, lines)
end

function M.load(entry, opts)
  local candidate = entry_from(entry)
  if not candidate then
    return false, { code = 'invalid_entry', message = 'snippet entry is missing a path' }
  end
  local lines, read_err = entry_lines(candidate)
  if not lines then
    return false, read_err or { code = 'unreadable_snippet', message = 'snippet is not readable' }
  end
  return M.apply_lines(candidate, lines, opts)
end

function M.fallback_pick(opts)
  opts = type(opts) == 'table' and opts or {}
  local source = opts.source or M
  local available = source.available or M.available
  local normalize_action = source.normalize_action or M.normalize_action
  local format_item = source.format_item or M.format_item
  local format_action = source.format_action or M.format_action
  local actions = source.ACTIONS or M.ACTIONS
  local prompt = opts.prompt or 'Strdl snippets'
  local empty_message = opts.empty_message or 'strdl.nvim: no snippets found'

  local entries = available({ filter = opts.filter })
  if #entries == 0 then
    vim.notify(empty_message, vim.log.levels.INFO, { title = 'strdl.nvim' })
    return false
  end

  local source_bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  local function load_entry(entry, action)
    local result = source.load(entry, { action = action, bufnr = source_bufnr })
    if result ~= false and opts.record_recent ~= false then
      workspace.record_recent(entry)
    end
  end

  local function choose_entry(action)
    vim.ui.select(entries, {
      prompt = prompt,
      format_item = format_item,
    }, function(entry)
      if entry then
        load_entry(entry, action)
      end
    end)
  end

  if opts.action then
    local action, err = normalize_action(opts.action)
    if not action then
      vim.notify(err and err.message or 'Unknown action', vim.log.levels.WARN, { title = 'strdl.nvim' })
      return false
    end
    choose_entry(action)
  else
    vim.ui.select(actions, {
      prompt = prompt .. ' action',
      format_item = format_action,
    }, function(choice)
      if choice then
        choose_entry(choice.action)
      end
    end)
  end
  return true
end

function M.pick(opts)
  opts = type(opts) == 'table' and opts or {}
  local telescope = require('strdl.telescope')
  if telescope.available() then
    return telescope.pick(opts)
  end
  return M.fallback_pick(opts)
end

function M.setup(_)
  local telescope = require('strdl.telescope')
  telescope.load()
end

function M._reset()
  registered_dirs = {}
  last_errors = {}
  if preview_win and vim.api.nvim_win_is_valid(preview_win) then
    pcall(vim.api.nvim_win_close, preview_win, false)
  end
  preview_win = nil
end

return M
