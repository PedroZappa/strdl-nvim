local M = {}

local config = require('strdl.config')
local snippets = require('strdl.snippets')
local workspace = require('strdl.workspace')

M.ACTIONS = snippets.ACTIONS

local EXTENSIONS = { '.wav', '.wave', '.flac', '.mp3', '.ogg', '.aiff', '.aif' }
local last_errors = {}

local function cfg()
  return config.get() or config.defaults()
end

local function normalize(path, base)
  if type(path) ~= 'string' or path == '' then
    return nil
  end
  local target = base and not path:match('^[/]') and vim.fs.joinpath(base, path) or path
  if vim.fs.abspath then
    return vim.fs.normalize(vim.fs.abspath(target))
  end
  return vim.fs.normalize(vim.fn.fnamemodify(target, ':p'))
end

local function record_error(path, message)
  last_errors[#last_errors + 1] = { path = path, message = message }
  vim.notify('strdl.nvim sample skipped (' .. path .. '): ' .. message, vim.log.levels.WARN, {
    title = 'strdl.nvim',
  })
end

local function extension(path)
  return vim.fs.basename(path):lower():match('%.[^%.]+$') or ''
end

local function is_sample(path)
  local ext = extension(path)
  for _, candidate in ipairs(EXTENSIONS) do
    if ext == candidate then
      return true
    end
  end
  return false
end

local function relative_path(root, path)
  if root and path:sub(1, #root + 1) == root .. '/' then
    return path:sub(#root + 2)
  end
  return vim.fs.basename(path)
end

local function entry_for(root, path)
  local relative = relative_path(root, path)
  return {
    id = 'sample:' .. relative,
    path = path,
    name = vim.fs.basename(path),
    description = 'local sample: ' .. relative,
    tags = { 'sample' },
    lines = { relative },
    source = 'sample',
    trusted = true,
  }
end

local function resolve_root(opts)
  local root = workspace.root()
  local requested = opts.root or cfg().workspace.sample_root
  if type(requested) ~= 'string' or requested == '' then
    return nil, { code = 'invalid_sample_root', message = 'sample root must be a non-empty string' }
  end
  local resolved = normalize(requested, root)
  if not resolved then
    return nil, { code = 'invalid_sample_root', message = 'sample root could not be resolved' }
  end
  local trusted, trust_err = workspace.ensure_readable(resolved, 'sample_root')
  if not trusted then
    return nil, trust_err
  end
  return resolved, nil
end

function M.errors()
  return vim.deepcopy(last_errors)
end

function M.available(opts)
  opts = type(opts) == 'table' and opts or {}
  last_errors = {}
  local root, root_err = resolve_root(opts)
  if not root then
    record_error(tostring(opts.root or cfg().workspace.sample_root), root_err.message)
    return {}
  end
  if vim.fn.isdirectory(root) ~= 1 then
    record_error(root, 'directory is missing')
    return {}
  end

  local paths = vim.fn.glob(vim.fs.joinpath(root, '**', '*'), true, true)
  table.sort(paths)
  local entries = {}
  local seen = {}
  for _, path in ipairs(paths) do
    local normalized = normalize(path)
    if normalized and not seen[normalized] and is_sample(normalized) then
      seen[normalized] = true
      if not workspace.is_trusted(normalized) then
        record_error(normalized, 'file is outside trusted roots')
      elseif vim.fn.filereadable(normalized) ~= 1 then
        record_error(normalized, 'file is not readable')
      else
        entries[#entries + 1] = entry_for(workspace.root(), normalized)
      end
    end
  end
  table.sort(entries, function(left, right)
    return left.path < right.path
  end)

  if not opts.filter or opts.filter == '' then
    return entries
  end
  local needle = opts.filter:lower()
  local filtered = {}
  for _, entry in ipairs(entries) do
    if entry.name:lower():find(needle, 1, true)
      or entry.path:lower():find(needle, 1, true)
      or entry.description:lower():find(needle, 1, true) then
      filtered[#filtered + 1] = entry
    end
  end
  return filtered
end

function M.normalize_action(action)
  return snippets.normalize_action(action)
end

function M.format_item(entry)
  return entry and entry.name or ''
end

function M.format_action(action)
  return snippets.format_action(action)
end

function M.preview_lines(entry)
  if type(entry) ~= 'table' or type(entry.path) ~= 'string' then
    return nil, { code = 'invalid_entry', message = 'sample entry is missing a path' }
  end
  local trusted, trust_err = workspace.ensure_readable(entry.path, 'sample_load')
  if not trusted then
    return nil, trust_err
  end
  if vim.fn.filereadable(entry.path) ~= 1 then
    return nil, { code = 'unreadable_sample', message = 'sample file is not readable' }
  end
  if type(entry.lines) == 'table' and next(entry.lines) then
    return vim.deepcopy(entry.lines)
  end
  return { relative_path(workspace.root(), entry.path) }
end

function M.load(entry, opts)
  local lines, err = M.preview_lines(entry)
  if not lines then
    return false, err
  end
  return snippets.apply_lines(entry, lines, opts)
end

local function normalize_spec(spec, opts)
  opts = type(opts) == 'table' and vim.deepcopy(opts) or {}
  if type(spec) == 'string' then
    if spec ~= 'local:' then
      return nil, { code = 'unsupported_sample_source', message = 'Only local: samples are supported' }, opts
    end
    opts.prompt = opts.prompt or 'Strdl local samples'
    opts.empty_message = opts.empty_message or 'strdl.nvim: no local samples found'
    opts.source = M
    return opts, nil
  elseif type(spec) == 'table' then
    local merged = vim.tbl_extend('force', spec, opts)
    merged.prompt = merged.prompt or 'Strdl local samples'
    merged.empty_message = merged.empty_message or 'strdl.nvim: no local samples found'
    merged.source = M
    return merged, nil
  end
  return nil, { code = 'invalid_sample_spec', message = 'Use "local:" or an options table' }, opts
end

function M.pick(spec, opts)
  local pick_opts, err = normalize_spec(spec, opts)
  if not pick_opts then
    vim.notify(err.message, vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false, err
  end
  local telescope = require('strdl.telescope')
  if telescope.available() then
    return telescope.pick(pick_opts)
  end
  return snippets.fallback_pick(pick_opts)
end

function M._reset()
  last_errors = {}
end

return M
