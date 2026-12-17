--- Workspace discovery, project config, trust policy and local state.
--
-- Locates a project root from LSP root markers and reads a restricted JSON
-- project config (`config_version = 1`) that is merged through
-- `strdl.config`. Only whitelisted keys are accepted; unknown or
-- executable-style keys are rejected and logged rather than executed.
-- External paths need explicit acceptance unless the configured trust mode
-- allows them. Recents and favorites are persisted as versioned JSON under
-- the user data prefix when state storage is enabled.
---@module 'strdl.workspace'

local M = {}

local config = require('strdl.config')
local log = require('strdl.log')

--- Version of the persisted workspace state format.
local STATE_VERSION = 1

--- Maximum number of recent entries retained in memory and on disk.
local MAX_RECENT = 20

--- Maximum number of favorite entries retained in memory and on disk.
local MAX_FAVORITES = 100

--- Project config keys accepted by translation.
--
-- Only `snippet_dirs`, `sample_root` and `audio` may appear in a project
-- config; every other key is rejected.
local ALLOWED_KEYS = {
  snippet_dirs = true,
  sample_root = true,
  audio = true,
}

--- Key substrings that mark a rejected key as executable-style.
--
-- Used only to make rejection messages more specific; such keys are rejected
-- regardless of this classification.
local EXECUTABLE_TOKENS = {
  'cmd', 'command', 'eval', 'code', 'exec', 'execute', 'require', 'load',
  'hook', 'callback', 'script', 'on_',
}

--- Module-local workspace state.
--
-- `explicit_opts` remembers setup options for reload, `project_info` holds
-- discovered project config data, `trusted_roots` and `accepted_paths` hold
-- realpaths trusted for external reads, `project_snippet_dirs` and
-- `project_sample_roots` record project-declared paths so they are not
-- implicitly trusted from config, and `state` holds recents and favorites.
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

--- Resolve the effective configuration table.
---@return table The active configuration or plugin defaults.
---@private
local function cfg()
  return config.get() or config.defaults()
end

--- Normalise a path, resolving relative paths against a base directory.
--
--- URI-style identifiers such as `strdl://sample-map/...` are returned
--- unchanged: they are not filesystem paths and must never inherit the
--- trust of the cwd they happen to be read from.
---@param path string|nil Path to normalise.
---@param base string|nil Base directory used when `path` is relative.
---@return string|nil Normalised absolute path, or nil for an empty/non-string path.
---@private
local function normalize(path, base)
  if type(path) ~= 'string' or path == '' then
    return nil
  end
  -- Neovim 0.11's vim.fs.abspath joins cwd for any non-absolute path, including
  -- URLs. Without this guard a virtual `strdl://` path can resolve under the
  -- trusted project root and be reported as trusted.
  if path:match('^%a[%w+%.%-]*://') then
    return path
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

--- Resolve a path through the filesystem, falling back to normalisation.
---@param path string|nil Path to resolve.
---@return string|nil Canonical path, or nil when the input is nil.
---@private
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

--- Test whether a path is a root or lies beneath it.
--
-- Uses a `/` boundary so sibling paths sharing a prefix do not match.
---@param root string|nil Root path.
---@param path string|nil Path to test.
---@return boolean True when `path == root` or is under `root`.
---@private
local function under(root, path)
  if not root or not path then
    return false
  end
  if root == path then
    return true
  end
  return path:sub(1, #root + 1) == root .. '/'
end

--- Return the keys of a table in sorted order.
---@param value table Table whose keys are collected.
---@return any[] Sorted key list.
---@private
local function sorted_keys(value)
  local keys = {}
  for key in pairs(value) do
    keys[#keys + 1] = key
  end
  table.sort(keys)
  return keys
end

--- Find the project root by walking up from the current directory.
--
-- Uses `lsp.root_markers` from `opts` or the config defaults. Returns the
-- first ancestor containing a marker file or directory, falling back to the
-- normalised current working directory.
---@param opts table Configuration options possibly containing `lsp.root_markers`.
---@return string Project root path.
---@private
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

--- Resolve the project config file path for a root.
---@param root string Project root used as the base for relative paths.
---@param opts table Options possibly containing `workspace.config_file`.
---@return string|nil Config file path, or nil when not configured.
---@private
local function project_path(root, opts)
  local defaults = config.defaults()
  local file = (opts.workspace and opts.workspace.config_file) or defaults.workspace.config_file
  if type(file) ~= 'string' or file == '' then
    return nil
  end
  return normalize(file, root)
end

--- Test whether a rejected key name looks executable-style.
---@param key string Key name to inspect.
---@return boolean True when the lowercased key contains a known token.
---@private
local function is_executable_key(key)
  local lower = key:lower()
  for _, token in ipairs(EXECUTABLE_TOKENS) do
    if lower:find(token, 1, true) then
      return true
    end
  end
  return false
end

--- Append a validation message to an error list.
---@param message string Message to append.
---@param errors string[] Destination list.
---@return nil No value is returned.
---@note Mutates `errors`.
---@private
local function record(message, errors)
  errors[#errors + 1] = message
end

--- Emit a warning log entry for a project config problem.
---@param message string Human-readable message.
---@param reason string Machine-readable reason code.
---@param data table|nil Extra fields merged under `reason`.
---@return nil No value is returned.
---@private
local function log_project(message, reason, data)
  log.emit('warn', message, vim.tbl_extend('force', { reason = reason }, data or {}))
end

--- Validate a non-empty list of non-empty strings.
---@param value any Candidate value.
---@return boolean True when `value` is a non-empty string array.
---@private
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

--- Translate whitelisted project config keys into config-shaped options.
--
-- Maps `snippet_dirs` to `snippets.dirs`, `sample_root` to
-- `workspace.sample_root` and numeric `audio.gain` / `audio.output_latency_ms`
-- to `runtime.audio`. Unknown or executable-style keys and invalid values are
-- recorded in `errors`/`rejected` and logged; no value is executed.
---@param data table Decoded project config object.
---@param errors string[] Destination for validation messages.
---@param rejected string[] Destination for rejected key names.
---@return table Translated options with `config_version = 1`.
---@note Emits warning logs for rejected keys and values.
---@private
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

--- Discover and load the project config file.
--
-- Reads JSON from the configured path, defaults an omitted `config_version`
-- to 1 with a warning and ignores any unsupported version entirely. Valid
-- files are translated through `translate`; missing or unreadable files yield
-- an unloaded info object rather than an error.
---@param opts table Configuration options used for root and path discovery.
---@return table Info with `root`, `path`, `opts`, `errors`, `rejected` and
--   `loaded` fields.
---@note Emits warning logs for invalid JSON, versions and values.
---@private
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

--- Clear the sets of project-declared snippet and sample paths.
---@note Mutates module state.
---@private
---@return nil Nothing; the function acts through side effects.
local function reset_project_paths()
  project_snippet_dirs = {}
  project_sample_roots = {}
end

--- Recompute project-declared paths from the loaded project config.
--
-- Resets the sets first, then normalises and resolves configured snippet
-- directories and the sample root relative to the project root.
---@note Mutates module state.
---@private
---@return nil Nothing; the function acts through side effects.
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

--- Collect trusted roots explicitly configured by the user.
--
-- Accepts `snippets.dirs` as a string or a list and `workspace.sample_root`,
-- normalised relative to the project root. Project-declared paths are not
-- included here.
---@param opts table Explicit setup options.
---@param root string|nil Project root used as base for relative paths.
---@return string[] Normalised trusted root paths.
---@private
local function explicit_roots(opts, root)
  local roots = {}
  --- Normalise and append one explicit trusted root.
  ---@param path string|nil Path to add; invalid paths are ignored.
  ---@return nil No value is returned.
  ---@note Mutates the enclosing `roots` list.
  ---@private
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

--- Build a filesystem-safe key for the workspace state file.
---@return string Sanitised key derived from the project root or cwd, capped at 120 characters.
---@private
local function state_key()
  local raw = project_info.root or vim.fn.getcwd()
  return (raw:gsub('[^%w_.-]', '_')):sub(1, 120)
end

--- Return the workspace state file path when state storage is enabled.
---@return string|nil State file path, or nil when `workspace.store_state` is not true.
---@private
local function state_path()
  if cfg().workspace.store_state ~= true then
    return nil
  end
  return vim.fs.joinpath(vim.fn.stdpath('data'), 'strdl', 'workspace', state_key() .. '.json')
end

--- Clear the in-memory recents and favorites lists.
---@note Mutates module state.
---@private
---@return nil Nothing; the function acts through side effects.
local function reset_state()
  state = { recents = {}, favorites = {} }
end

--- Load persisted workspace state from disk.
--
-- Resets state first, then reads versioned JSON. State with an unsupported
-- version is ignored with a warning log, and only entries that are tables
-- with a string `path` are retained.
---@note Emits a warning log for invalid or unsupported state.
---@note Mutates module state.
---@private
---@return nil Nothing; the function acts through side effects.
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

--- Persist workspace recents and favorites as versioned JSON.
--
-- Creates parent directories and writes `STATE_VERSION` plus both lists.
-- Returns false when storage is disabled, encoding fails or the file cannot
-- be opened, logging a warning in the latter two cases.
---@return boolean True when the state file was written.
---@note Writes to the user data prefix and emits warning logs on failure.
---@private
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

--- Validate and canonicalise a recent or favorite entry.
--
-- A `path:`-prefixed `id`, the path basename as `name`, an empty
-- `description` and an empty `tags` list are supplied for missing fields.
---@param entry any Candidate entry requiring a non-empty string `path`.
---@return table|nil Canonical entry, or nil when the candidate is invalid.
---@private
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

--- Prepend an entry to a bounded list, dropping duplicates.
--
-- Removes existing entries with the same `id` or `path`, prepends `item` and
-- truncates the result to `limit`.
---@param list table[] Existing entries.
---@param item table Canonical entry to insert.
---@param limit number Maximum list length.
---@return table[] A new bounded list.
---@private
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

--- Initialise workspace discovery, trust roots and configuration sources.
--
-- Saves explicit options for reload, loads the project config, records
-- project-declared paths, resets accepted paths and rebuilds trusted roots
-- from explicit options and the project root. Explicit and project options
-- are passed to `strdl.config.setup_sources`; persisted state is loaded on
-- success. Configuration failure returns the configuration errors without
-- loading state.
---@param opts table|nil Explicit setup options.
---@return boolean True when configuration was accepted.
---@return table Effective configuration on success, or error strings on failure.
---@return table|nil Project info on success.
---@note Mutates module state, configuration sources and in-memory workspace state.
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

--- Re-run setup with the saved explicit options, preserving accepted paths.
---@return boolean True when configuration was accepted.
---@return table Effective configuration or error strings.
---@return table|nil Project info on success.
---@see strdl.workspace.setup
function M.reload()
  local keep = vim.deepcopy(accepted_paths)
  local ok, cfg, info = M.setup(explicit_opts)
  accepted_paths = keep
  return ok, cfg, info
end

--- Return a deep copy of the discovered project info.
---@return table Project info with `root`, `path`, `opts`, `errors`,
--   `rejected` and `loaded` fields.
function M.project()
  return vim.deepcopy(project_info)
end

--- Return the discovered project root.
---@return string|nil Root path, or nil when no root was discovered.
function M.root()
  return project_info.root
end

--- Return a deep copy of project config validation errors.
---@return string[] Error messages.
function M.errors()
  return vim.deepcopy(project_info.errors)
end

--- Explicitly accept an external path for later reads.
--
-- Rejects empty paths with `invalid_path`. Under `trust_external = 'deny'`,
-- untrusted paths are refused with an `external_path_denied` error and an
-- error log; otherwise the path's realpath is added to `accepted_paths` and
-- an info log is emitted. `options.context`, when present, is included in
-- the log fields.
---@param path string External path to accept.
---@param options table|nil Optional context metadata.
---@return boolean True when the path was accepted.
---@return table|nil Error with `code`, `message` and `path` on failure.
---@note Mutates accepted paths and emits logs.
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

-- Alias for `M.accept_external` retained for callers using `trust`.
M.trust = M.accept_external

--- Report whether a path is trusted for reading.
--
-- Trust is granted for paths under accepted roots, configured trusted roots,
-- or configured snippet/sample roots that were not declared by the project
-- config. Falls back to `trust_external == 'allow'`.
---@param path string|nil Path to test.
---@return boolean True when the path may be read.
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

--- Check that a path may be read, applying the configured trust policy.
--
-- Returns true for trusted paths. In `'allow'` mode an untrusted path is
-- auto-accepted and logged. Otherwise a structured denial with a reason code
-- is returned and logged, with a non-modal notification in `'prompt'` mode
-- but not in `'deny'` mode.
---@param path string|nil Path to check.
---@param context string|nil Optional context included in logs and notices.
---@return boolean True when reading is allowed.
---@return table|nil Error with `code`, `message` and `path` on denial.
---@note Mutates accepted paths in `'allow'` mode and emits logs/notifications.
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

--- Return a snapshot of workspace state and storage settings.
---@return table Fields `enabled`, `path`, `root`, `recents` and `favorites`.
function M.state()
  return {
    enabled = cfg().workspace.store_state == true,
    path = state_path(),
    root = project_info.root,
    recents = vim.deepcopy(state.recents),
    favorites = vim.deepcopy(state.favorites),
  }
end

--- Return a deep copy of the recent entries.
---@return table[] Recent entries.
function M.recents()
  return vim.deepcopy(state.recents)
end

--- Return a deep copy of the favorite entries.
---@return table[] Favorite entries.
function M.favorites()
  return vim.deepcopy(state.favorites)
end

--- Record an entry as the most recent workspace item.
--
-- Does nothing when state storage is disabled or the entry is invalid.
-- Updates the bounded recents list and persists it.
---@param entry any Candidate entry with a non-empty string `path`.
---@return boolean True when persistence succeeded, false when skipped or failed.
---@note Mutates in-memory state and may write the state file.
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

--- Add or remove a favorite entry.
--
-- A nil `enabled` toggles the entry's favorite status. The list is bounded
-- by `MAX_FAVORITES` and persisted when state storage is enabled; the
-- returned boolean reflects the enabled flag even if persistence fails.
---@param entry any Candidate entry with a non-empty string `path`.
---@param enabled boolean|nil Explicit favorite state, or nil to toggle.
---@return boolean The resulting favorite state, or false for an invalid entry.
---@note Mutates in-memory state and may write the state file.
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

--- Toggle an entry's favorite status.
---@param entry any Candidate entry with a non-empty string `path`.
---@return boolean The resulting favorite state.
---@see strdl.workspace.set_favorite
function M.toggle_favorite(entry)
  return M.set_favorite(entry, nil)
end

--- Reset all module-local workspace state.
--
-- Support hook that clears saved options, project info, trust sets,
-- project-declared paths and in-memory favorites and recents.
---@note Mutates module state extensively.
---@private
---@return nil Nothing; the function acts through side effects.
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
