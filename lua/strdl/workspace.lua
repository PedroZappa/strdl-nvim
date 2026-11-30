local M = {}

local config = require('strdl.config')
local log = require('strdl.log')

local STATE_VERSION = 1
local MAX_RECENT = 20
local MAX_FAVORITES = 100

local ALLOWED_KEYS = {
  snippet_dirs = true,
  sample_root = true,
  audio = true,
}
local EXECUTABLE_TOKENS = {
  'cmd', 'command', 'eval', 'code', 'exec', 'execute', 'require', 'load',
  'hook', 'callback', 'script', 'on_',
}

local explicit_opts = {}
local project_info = {
  root = nil,
  path = nil,
  opts = { config_version = 1 },
  errors = {},
  rejected = {},
  loaded = false,
}
local trusted_roots = {}
local accepted_paths = {}
local project_snippet_dirs = {}
local project_sample_roots = {}
local state = { recents = {}, favorites = {} }

local function cfg()
  return config.get() or config.defaults()
end

local function normalize(path, base)
  if type(path) ~= 'string' or path == '' then
    return nil
  end
  local target = path
  if base and not path:match('^[/]') then
    target = vim.fs.joinpath(base, path)
  end
  if vim.fs.abspath then
    return vim.fs.normalize(vim.fs.abspath(target))
  end
  return vim.fs.normalize(vim.fn.fnamemodify(target, ':p'))
end

local function realpath(path)
  if not path then
    return nil
  end
  local uv = vim.uv or vim.loop
  if uv and uv.fs_realpath then
    local resolved = uv.fs_realpath(path)
    if resolved then
      return vim.fs.normalize(resolved)
    end
  end
  return normalize(path)
end

local function under(root, path)
  if not root or not path then
    return false
  end
  if root == path then
    return true
  end
  return path:sub(1, #root + 1) == root .. '/'
end

local function sorted_keys(value)
  local keys = {}
  for key in pairs(value) do
    keys[#keys + 1] = key
  end
  table.sort(keys)
  return keys
end

local function find_root(opts)
  local defaults = config.defaults()
  local markers = (opts.lsp and opts.lsp.root_markers) or defaults.lsp.root_markers
  local dir = vim.fs.normalize(vim.fn.getcwd())
  while true do
    for _, marker in ipairs(markers) do
      local candidate = vim.fs.joinpath(dir, marker)
      if vim.fn.filereadable(candidate) == 1 or vim.fn.isdirectory(candidate) == 1 then
        return dir
      end
    end
    local parent = vim.fs.dirname(dir)
    if parent == dir then
      return vim.fs.normalize(vim.fn.getcwd())
    end
    dir = parent
  end
end

local function project_path(root, opts)
  local defaults = config.defaults()
  local file = (opts.workspace and opts.workspace.config_file) or defaults.workspace.config_file
  if type(file) ~= 'string' or file == '' then
    return nil
  end
  return normalize(file, root)
end

local function is_executable_key(key)
  local lower = key:lower()
  for _, token in ipairs(EXECUTABLE_TOKENS) do
    if lower:find(token, 1, true) then
      return true
    end
  end
  return false
end

local function record(message, errors)
  errors[#errors + 1] = message
end

local function log_project(message, reason, data)
  log.emit('warn', message, vim.tbl_extend('force', { reason = reason }, data or {}))
end

local function string_list(value)
  if type(value) ~= 'table' or #value == 0 then
    return false
  end
  for _, item in ipairs(value) do
    if type(item) ~= 'string' or item == '' then
      return false
    end
  end
  return true
end

local function translate(data, errors, rejected)
  local out = { config_version = 1 }
  for _, key in ipairs(sorted_keys(data)) do
    if key == 'config_version' then
      -- Handled by load_project before translation.
    elseif not ALLOWED_KEYS[key] then
      local executable = is_executable_key(key)
      local message = executable
          and ('Project config rejected executable-style key ' .. key)
          or ('Project config rejected unknown key ' .. key)
      record(message, errors)
      rejected[#rejected + 1] = key
      log_project(message, 'project_config_key_rejected', { key = key, executable = executable })
    elseif key == 'snippet_dirs' then
      if string_list(data[key]) then
        out.snippets = { dirs = vim.deepcopy(data[key]) }
      else
        local message = 'Project config snippet_dirs must be a non-empty string list'
        record(message, errors)
        log_project(message, 'project_config_value_rejected', { key = key })
      end
    elseif key == 'sample_root' then
      if type(data[key]) == 'string' and data[key] ~= '' then
        out.workspace = { sample_root = data[key] }
      else
        local message = 'Project config sample_root must be a non-empty string'
        record(message, errors)
        log_project(message, 'project_config_value_rejected', { key = key })
      end
    elseif key == 'audio' then
      if type(data[key]) ~= 'table' then
        local message = 'Project config audio must be a table'
        record(message, errors)
        log_project(message, 'project_config_value_rejected', { key = key })
      else
        local audio = {}
        for _, audio_key in ipairs(sorted_keys(data[key])) do
          if audio_key == 'gain' or audio_key == 'output_latency_ms' then
            local value = data[key][audio_key]
            if type(value) == 'number' then
              audio[audio_key] = value
            else
              local message = 'Project config audio.' .. audio_key .. ' must be a number'
              record(message, errors)
              log_project(message, 'project_config_value_rejected', { key = key .. '.' .. audio_key })
            end
          else
            local message = 'Project config rejected unknown key audio.' .. audio_key
            record(message, errors)
            rejected[#rejected + 1] = 'audio.' .. audio_key
            log_project(message, 'project_config_key_rejected', { key = 'audio.' .. audio_key, executable = false })
          end
        end
        if next(audio) then
          out.runtime = { audio = audio }
        end
      end
    end
  end
  return out
end

local function load_project(opts)
  local info = {
    root = find_root(opts),
    path = nil,
    opts = { config_version = 1 },
    errors = {},
    rejected = {},
    loaded = false,
  }
  info.path = project_path(info.root, opts)
  if not info.path or vim.fn.filereadable(info.path) ~= 1 then
    return info
  end

  local file = io.open(info.path, 'r')
  if not file then
    record('Project config is not readable: ' .. info.path, info.errors)
    return info
  end
  local content = file:read('*a')
  file:close()
  if not content then
    record('Project config is not readable: ' .. info.path, info.errors)
    return info
  end

  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' then
    record('Project config is not valid JSON: ' .. info.path, info.errors)
    log_project('Project config is not valid JSON', 'project_config_invalid', { path = info.path })
    return info
  end

  info.loaded = true
  local version = data.config_version
  if version == nil then
    version = 1
    record('Project config config_version omitted; defaulting to 1', info.errors)
    log_project('Project config config_version omitted; defaulting to 1', 'project_config_version_defaulted', { path = info.path })
  elseif version ~= config.CONFIG_VERSION then
    local message = 'Unsupported project config_version ' .. tostring(version) .. '; expected 1; project config ignored'
    record(message, info.errors)
    log_project(message, 'project_config_version_mismatch', { path = info.path, version = tostring(version) })
    info.loaded = false
    info.opts = { config_version = 1 }
    return info
  end

  info.opts = translate(data, info.errors, info.rejected)
  info.opts.config_version = version
  return info
end

local function reset_project_paths()
  project_snippet_dirs = {}
  project_sample_roots = {}
end

local function record_project_paths()
  reset_project_paths()
  local opts = project_info.opts
  if opts.snippets and opts.snippets.dirs then
    for _, path in ipairs(opts.snippets.dirs) do
      local normalized = normalize(path, project_info.root)
      local resolved = realpath(normalized)
      if resolved then
        project_snippet_dirs[resolved] = true
      end
    end
  end
  if opts.workspace and opts.workspace.sample_root then
    local normalized = normalize(opts.workspace.sample_root, project_info.root)
    local resolved = realpath(normalized)
    if resolved then
      project_sample_roots[resolved] = true
    end
  end
end

local function explicit_roots(opts, root)
  local roots = {}
  local function add(path)
    local normalized = normalize(path, root)
    if normalized then
      roots[#roots + 1] = normalized
    end
  end
  if opts.snippets and opts.snippets.dirs then
    if type(opts.snippets.dirs) == 'string' then
      add(opts.snippets.dirs)
    elseif type(opts.snippets.dirs) == 'table' then
      for _, path in ipairs(opts.snippets.dirs) do
        add(path)
      end
    end
  end
  if opts.workspace and opts.workspace.sample_root then
    add(opts.workspace.sample_root)
  end
  return roots
end

local function state_key()
  local raw = project_info.root or vim.fn.getcwd()
  return (raw:gsub('[^%w_.-]', '_')):sub(1, 120)
end

local function state_path()
  if cfg().workspace.store_state ~= true then
    return nil
  end
  return vim.fs.joinpath(vim.fn.stdpath('data'), 'strdl', 'workspace', state_key() .. '.json')
end

local function reset_state()
  state = { recents = {}, favorites = {} }
end

local function load_state()
  reset_state()
  local path = state_path()
  if not path or vim.fn.filereadable(path) ~= 1 then
    return
  end
  local file = io.open(path, 'r')
  if not file then
    return
  end
  local content = file:read('*a')
  file:close()
  if not content then
    return
  end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' or data.version ~= STATE_VERSION then
    log_project('Workspace state was ignored because its version is unsupported', 'workspace_state_invalid', { path = path })
    return
  end
  for _, key in ipairs({ 'recents', 'favorites' }) do
    if type(data[key]) == 'table' then
      for _, item in ipairs(data[key]) do
        if type(item) == 'table' and type(item.path) == 'string' then
          state[key][#state[key] + 1] = vim.deepcopy(item)
        end
      end
    end
  end
end

local function write_state()
  local path = state_path()
  if not path then
    return false
  end
  vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
  local payload = {
    version = STATE_VERSION,
    recents = vim.deepcopy(state.recents),
    favorites = vim.deepcopy(state.favorites),
  }
  local ok, encoded = pcall(vim.json.encode, payload)
  if not ok then
    log_project('Workspace state could not be encoded', 'workspace_state_write_failed', { path = path })
    return false
  end
  local file = io.open(path, 'w')
  if not file then
    log_project('Workspace state could not be written', 'workspace_state_write_failed', { path = path })
    return false
  end
  file:write(encoded)
  file:close()
  return true
end

local function normalize_entry(entry)
  if type(entry) ~= 'table' or type(entry.path) ~= 'string' or entry.path == '' then
    return nil
  end
  local path = normalize(entry.path) or entry.path
  return {
    id = type(entry.id) == 'string' and entry.id or ('path:' .. path),
    path = path,
    name = type(entry.name) == 'string' and entry.name or vim.fs.basename(path),
    description = type(entry.description) == 'string' and entry.description or '',
    tags = type(entry.tags) == 'table' and vim.deepcopy(entry.tags) or {},
  }
end

local function add_entry(list, item, limit)
  local out = {}
  for _, existing in ipairs(list) do
    if existing.id ~= item.id and existing.path ~= item.path then
      out[#out + 1] = existing
    end
  end
  table.insert(out, 1, item)
  while #out > limit do
    table.remove(out)
  end
  return out
end

function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  explicit_opts = vim.deepcopy(opts)
  project_info = load_project(opts)
  record_project_paths()
  accepted_paths = {}
  trusted_roots = {}
  for _, root in ipairs(explicit_roots(opts, project_info.root)) do
    trusted_roots[#trusted_roots + 1] = realpath(root) or root
  end
  if project_info.root then
    trusted_roots[#trusted_roots + 1] = realpath(project_info.root) or project_info.root
  end

  local ok, cfg = config.setup_sources(opts, project_info.opts)
  if not ok then
    return false, config.errors()
  end
  load_state()
  return true, cfg, M.project()
end

function M.reload()
  local keep = vim.deepcopy(accepted_paths)
  local ok, cfg, info = M.setup(explicit_opts)
  accepted_paths = keep
  return ok, cfg, info
end

function M.project()
  return vim.deepcopy(project_info)
end

function M.root()
  return project_info.root
end

function M.errors()
  return vim.deepcopy(project_info.errors)
end

function M.accept_external(path, options)
  local normalized = normalize(path)
  if not normalized then
    return false, { code = 'invalid_path', message = 'external path must be a non-empty string' }
  end
  if cfg().snippets.trust_external == 'deny' and not M.is_trusted(normalized) then
    local message = 'strdl.nvim denied an external path: ' .. normalized
    log.emit('error', message, {
      reason = 'external_path_denied',
      path = normalized,
      context = options and options.context or nil,
    })
    return false, { code = 'external_path_denied', message = message, path = normalized }
  end

  local accepted_root = realpath(normalized) or normalized
  accepted_paths[accepted_root] = true
  log.emit('info', 'strdl workspace accepted an external path', {
    reason = 'external_path_accepted',
    path = normalized,
    accepted_root = accepted_root,
    context = options and options.context or nil,
  })
  return true, nil
end

M.trust = M.accept_external

function M.is_trusted(path)
  local normalized = normalize(path)
  if not normalized then
    return false
  end
  local resolved = realpath(normalized) or normalized
  for root in pairs(accepted_paths) do
    if under(root, resolved) then
      return true
    end
  end
  for _, root in ipairs(trusted_roots) do
    if under(root, resolved) then
      return true
    end
  end

  local current_cfg = cfg()
  for _, path in ipairs(current_cfg.snippets.dirs or {}) do
    local root = realpath(normalize(path, project_info.root))
    if root and not project_snippet_dirs[root] and under(root, resolved) then
      return true
    end
  end
  local sample_root = realpath(normalize(current_cfg.workspace.sample_root, project_info.root))
  if sample_root and not project_sample_roots[sample_root] and under(sample_root, resolved) then
    return true
  end
  return current_cfg.snippets.trust_external == 'allow'
end

function M.ensure_readable(path, context)
  local normalized = normalize(path)
  if not normalized then
    return false, { code = 'invalid_path', message = 'path must be a non-empty string' }
  end
  if M.is_trusted(normalized) then
    return true, nil
  end

  local mode = cfg().snippets.trust_external
  if mode == 'allow' then
    accepted_paths[realpath(normalized) or normalized] = true
    log.emit('info', 'strdl workspace allowed an external path by configuration', {
      reason = 'external_path_allowed',
      path = normalized,
      context = context or nil,
    })
    return true, nil
  end

  local denied = mode == 'deny'
  local reason = denied and 'external_path_denied' or 'external_path_untrusted'
  local message = denied
      and 'strdl.nvim denied an external path: ' .. normalized
      or 'strdl.nvim requires explicit acceptance before reading ' .. normalized
  log.emit(denied and 'error' or 'warn', message, {
    reason = reason,
    path = normalized,
    context = context or nil,
  })
  if not denied then
    vim.notify(message .. ' (use require("strdl").workspace.accept_external(path))', vim.log.levels.WARN, {
      title = 'strdl.nvim',
    })
  end
  return false, {
    code = reason,
    message = message,
    path = normalized,
  }
end

function M.state()
  return {
    enabled = cfg().workspace.store_state == true,
    path = state_path(),
    root = project_info.root,
    recents = vim.deepcopy(state.recents),
    favorites = vim.deepcopy(state.favorites),
  }
end

function M.recents()
  return vim.deepcopy(state.recents)
end

function M.favorites()
  return vim.deepcopy(state.favorites)
end

function M.record_recent(entry)
  if cfg().workspace.store_state ~= true then
    return false
  end
  local item = normalize_entry(entry)
  if not item then
    return false
  end
  state.recents = add_entry(state.recents, item, MAX_RECENT)
  return write_state()
end

function M.set_favorite(entry, enabled)
  local item = normalize_entry(entry)
  if not item then
    return false
  end
  local favorites = {}
  for _, existing in ipairs(state.favorites) do
    if existing.id ~= item.id and existing.path ~= item.path then
      favorites[#favorites + 1] = existing
    end
  end
  if enabled == nil then
    enabled = #favorites == #state.favorites
  end
  if enabled then
    table.insert(favorites, 1, item)
    while #favorites > MAX_FAVORITES do
      table.remove(favorites)
    end
  end
  state.favorites = favorites
  if cfg().workspace.store_state ~= true then
    return enabled
  end
  write_state()
  return enabled
end

function M.toggle_favorite(entry)
  return M.set_favorite(entry, nil)
end

function M._reset()
  explicit_opts = {}
  project_info = {
    root = nil,
    path = nil,
    opts = { config_version = 1 },
    errors = {},
    rejected = {},
    loaded = false,
  }
  trusted_roots = {}
  accepted_paths = {}
  reset_project_paths()
  reset_state()
end

return M
