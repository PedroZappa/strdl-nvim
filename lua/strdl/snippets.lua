--- Snippet discovery, metadata parsing and picker actions.
--
-- Scans the plugin-shipped snippet directory and trusted snippet directories
-- for `.strudel` and `.strdl` files, then appends virtual entries built from
-- the bundled offline Strudel reference examples. Parses optional `@strdl`
-- metadata and exposes picker actions that open a new buffer, insert at the
-- cursor or show a read-only preview. Shipped and virtual snippets are plugin
-- data and need no trust grant; directories outside trusted roots follow the
-- configured `trust_external` policy. Pick actions never evaluate code.
---@module 'strdl.snippets'

local M = {}

local config = require('strdl.config')
local examples = require('strdl.snippets_examples')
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

--- Resolve the effective configuration table.
--
-- Falls back to canonical defaults before setup has run.
---@return table The active configuration or plugin defaults.
---@private
local function cfg()
  return config.get() or config.defaults()
end

--- Normalize a snippet path to an absolute form.
--
-- Uses `vim.fs.abspath` when available and `fnamemodify(':p')` otherwise.
-- Empty or non-string input yields nil.
---@param path string|nil Path to normalize.
---@return string|nil Absolute normalized path, or nil for empty input.
---@private
local function normalize_path(path)
  if type(path) ~= 'string' or path == '' then
    return nil
  end
  if vim.fs.abspath then
    return vim.fs.normalize(vim.fs.abspath(path))
  end
  return vim.fs.normalize(vim.fn.fnamemodify(path, ':p'))
end

--- Resolve the plugin-shipped snippet directory.
--
-- Derives the plugin root from this module's source path so relocation and
-- plugin managers with custom directories work without extra configuration.
-- Returns nil when the source path is not a real file path.
---@return string|nil Absolute path to the shipped `snippets` directory.
---@private
local function builtin_dir()
  local source = debug.getinfo(1, 'S').source
  if type(source) ~= 'string' or source:sub(1, 1) ~= '@' then
    return nil
  end
  local module_path = source:sub(2)
  local lua_dir = vim.fs.dirname(vim.fs.dirname(module_path))
  if not lua_dir or lua_dir == '' or lua_dir == module_path then
    return nil
  end
  return normalize_path(vim.fs.joinpath(vim.fs.dirname(lua_dir), 'snippets'))
end

local BUILTIN_DIR = builtin_dir()

--- Test whether a path belongs to the plugin-shipped snippet directory.
--
-- Shipped files are plugin data, like queries and docs, so they bypass the
-- external-path trust policy used for user and project directories.
---@param path string|nil Absolute path to test.
---@return boolean True when the path is the shipped directory or under it.
---@private
local function is_builtin(path)
  if not BUILTIN_DIR or type(path) ~= 'string' then
    return false
  end
  return path == BUILTIN_DIR or path:sub(1, #BUILTIN_DIR + 1) == BUILTIN_DIR .. '/'
end

--- Record a snippet error and emit a WARN notice.
--
-- Appends `{ path, message }` to the module error list and notifies the user.
-- Mutates module state; called for untrusted, missing or malformed snippets.
---@param path string Snippet path implicated in the failure.
---@param message string Reason the snippet was skipped.
---@private
---@return nil Nothing; the function acts through side effects.
local function record_error(path, message)
  last_errors[#last_errors + 1] = { path = path, message = message }
  vim.notify('strdl.nvim snippet skipped (' .. path .. '): ' .. message, vim.log.levels.WARN, {
    title = 'strdl.nvim',
  })
end

--- Parse a comma-separated metadata tag string.
--
-- Trims whitespace and drops empty tags.
---@param value string|nil Raw comma-separated tags.
---@return string[] Trimmed tags with no empty entries.
---@private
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

--- Build a stable picker id for a snippet path.
--
-- Uses `snippet:builtin/<relative-path>` for shipped files, a workspace-
-- relative id under the workspace root, or the absolute path otherwise.
---@param path string Absolute snippet path.
---@return string Stable `snippet:`-prefixed identifier.
---@private
local function stable_id(path)
  if is_builtin(path) then
    return 'snippet:builtin/' .. path:sub(#BUILTIN_DIR + 2)
  end
  local root = workspace.root()
  local relative = root and path:sub(1, #root + 1) == root .. '/' and path:sub(#root + 2) or nil
  return 'snippet:' .. (relative or path)
end

--- Build a snippet entry from file lines and `@strdl` metadata.
--
-- Recognizes `// @strdl key: value` and `-- @strdl key: value` headers with
-- `title`, `tags` and `description` keys. A malformed header fails the whole
-- entry. The display name falls back to the filename without its extension.
---@param path string Snippet file path.
---@param lines string[] Lines read from the snippet file.
---@return table|nil Snippet entry, or nil on malformed metadata.
---@return string|nil Error message when parsing failed.
---@private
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

--- Read and parse a snippet file from disk.
--
-- Normalizes CRLF to LF and ensures a trailing newline so the line iterator
-- yields every source line. Returns an error string for unreadable or empty
-- content.
---@param path string Snippet file path.
---@return table|nil Parsed snippet entry, or nil on failure.
---@return string|nil Error message when reading or parsing failed.
---@private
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

--- Collect all snippet directories to scan.
--
-- Prepends the plugin-shipped directory unless `snippets.builtin` is false,
-- then adds runtime-registered directories and `snippets.dirs` from the active
-- configuration. Paths are normalized and duplicates removed.
---@return string[] Absolute snippet directories with duplicates removed.
---@private
local function configured_dirs()
  local current_cfg = cfg()
  local dirs = {}
  local seen = {}
  local builtin = {}
  if BUILTIN_DIR and current_cfg.snippets and current_cfg.snippets.builtin ~= false
    and vim.fn.isdirectory(BUILTIN_DIR) == 1 then
    builtin = { BUILTIN_DIR }
  end
  for _, source in ipairs({ builtin, registered_dirs, current_cfg.snippets and current_cfg.snippets.dirs or {} }) do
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

--- Test a snippet entry against a literal filter.
--
-- Matches case-insensitively against name, path, description and every tag.
-- An empty filter matches all entries.
---@param entry table Snippet entry to test.
---@param filter string|nil Filter text.
---@return boolean True when any field matches.
---@private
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

--- Return a copy of the errors recorded by the last scan.
--
-- Each error is `{ path = string, message = string }`; the copy protects
-- module state from caller mutation.
---@return table[] Recorded snippet errors, possibly empty.
function M.errors()
  return vim.deepcopy(last_errors)
end

--- Register extra snippet directories for the current session.
--
-- Accepts a single path or a list of paths, normalizes them and checks each
-- against workspace trust via `accept_external`, which enforces the
-- `trust_external` policy. Trusted paths are appended to the in-memory
-- registry; nothing is written to configuration. Invalid input fails atomically.
---@param dirs string|string[] Directory path or list of paths.
---@return boolean True when all directories were accepted.
---@return table|nil Error with `code` and `message` on failure.
---@note External directories follow `trust_external`: `warn`, `allow` or `deny`.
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

--- Discover available snippets from shipped, virtual and configured sources.
--
-- Resets recorded errors, includes the shipped directory and offline reference
-- examples unless disabled, validates external directories' trust and
-- readability, reads `.strudel` and `.strdl` files, parses metadata and applies
-- an optional literal filter. File rows come first, then reference rows sorted
-- by id. Untrusted, missing, unreadable or malformed files are recorded and
-- notified rather than raising.
---@param opts table|nil Options: `filter` string.
---@return table[] Snippet entries, sorted by path and possibly empty.
---@see strdl.snippets.errors
function M.available(opts)
  opts = type(opts) == 'table' and opts or {}
  last_errors = {}

  local by_path = {}
  for _, dir in ipairs(configured_dirs()) do
    local builtin = is_builtin(dir)
    local readable, trust_err = true, nil
    if not builtin then
      readable, trust_err = workspace.ensure_readable(dir, 'snippet_dir')
    end
    if not readable then
      record_error(dir, trust_err and trust_err.message or 'directory is not trusted')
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
          if not builtin and not workspace.is_trusted(normalized) then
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
  local current_cfg = cfg()
  if not current_cfg.snippets or current_cfg.snippets.builtin ~= false then
    for _, entry in ipairs(examples.available({ filter = opts.filter })) do
      out[#out + 1] = entry
    end
  end
  return out
end

--- Normalize a snippet pick action name.
--
-- Accepts aliases such as `insert` and `preview` and defaults to
-- `'new_buffer'`. Unknown values yield an `invalid_action` error table.
---@param action string|nil Action name, or nil for the default.
---@return string|nil Canonical action name, or nil when invalid.
---@return table|nil Error with `code` and `message` on invalid input.
function M.normalize_action(action)
  local name = ACTION_NAMES[action or 'new_buffer']
  if name then
    return name, nil
  end
  return nil, { code = 'invalid_action', message = 'Unknown snippet action: ' .. tostring(action) }
end

--- Format a snippet picker row as its display name.
--
---@param entry table|nil Snippet picker row.
---@return string Entry name, or an empty string for nil input.
function M.format_item(entry)
  return entry and entry.name or ''
end

--- Format a snippet pick action for display.
--
-- Accepts an action name or an action table and renders its key and label.
-- Unknown actions produce an empty string.
---@param action string|table|nil Action name or row.
---@return string Formatted picker label, or `''` when unknown.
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

--- Coerce a picker selection into a snippet entry.
--
-- Passes table entries with a string `path` through unchanged. A string is
-- normalized to an entry with its path, basename name and no prepared lines.
-- Other values yield nil.
---@param value string|table|nil Picker selection.
---@return table|nil Snippet entry, or nil when the value cannot be used.
---@private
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

--- Resolve the source lines for a snippet entry.
--
-- Revalidates workspace trust before reading external paths; shipped and
-- virtual snippets are plugin data and need no grant. Uses prepared lines when
-- the entry carries them, otherwise parses the file from disk. Returns an
-- error table for untrusted or unreadable paths.
---@param entry table Snippet entry carrying a `path`.
---@return string[]|nil Lines or nil on failure.
---@return table|nil Error with `code` and `message` on failure.
---@private
local function entry_lines(entry)
  if not entry.virtual and not is_builtin(entry.path) then
    local readable, trust_err = workspace.ensure_readable(entry.path, 'snippet_load')
    if not readable then
      return nil, trust_err
    end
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

--- Apply the configured Strudel filetype to a buffer.
--
-- Sets `vim.bo.filetype` to `filetype` from configuration, defaulting to
-- `'strudel'`.
---@param bufnr bufnr Target buffer.
---@private
---@return nil Nothing; the function acts through side effects.
local function set_filetype(bufnr)
  local current_cfg = cfg()
  vim.bo[bufnr].filetype = current_cfg.filetype or 'strudel'
end

--- Attach compatible LSP clients to a snippet buffer.
--
-- Uses `vim.lsp.get_clients`, filters clients by the configured Strudel
-- filetype and attaches each with `pcall`. Missing LSP APIs or client lookup
-- failures are no-ops so snippets work without an LSP.
---@param bufnr bufnr Target buffer.
---@private
---@return nil Nothing; the function acts through side effects.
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
    local lsp_config = client.config or {}
    ---@cast lsp_config table
    local client_filetypes = lsp_config.filetypes or {}
    if vim.tbl_contains(client_filetypes, filetype_name) then
      pcall(vim.lsp.buf_attach_client, bufnr, client.id)
    end
  end
end

--- Open snippet lines in a new listed buffer.
--
-- Creates a listed buffer named after the snippet path, fills it, applies the
-- Strudel filetype, runs filetype setup and attaches LSP clients. Does not
-- evaluate the snippet.
---@param entry table Snippet entry carrying a `path`.
---@param lines string[] Source lines to insert.
---@return bufnr The newly created buffer number.
---@note Snippet pick actions never evaluate automatically.
---@private
local function open_new_buffer(entry, lines)
  local bufnr = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(bufnr, entry.path)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  set_filetype(bufnr)
  filetype.on_attach(bufnr)
  attach_lsp(bufnr)
  return bufnr
end

--- Insert snippet lines at a buffer's cursor.
--
-- Requires a valid target buffer; otherwise returns an `invalid_bufnr` error.
-- Places the lines at the cursor and moves it to the end of the inserted text.
-- Only text is inserted; nothing is evaluated.
---@param entry table Snippet entry (used for path metadata only).
---@param lines string[] Source lines to insert.
---@param bufnr bufnr Target buffer.
---@return boolean True when text was inserted.
---@return table|nil `invalid_bufnr` error on an invalid buffer.
---@private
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

--- Show snippet lines in a read-only preview float.
--
-- Reuses a scratch buffer named after the snippet, marks it `nofile` and
-- non-modifiable, and opens a non-focusing rounded float. A previous preview
-- float is closed first. Nothing is evaluated.
---@param entry table Snippet entry carrying a `path`.
---@param lines string[] Source lines to display.
---@return table|boolean Result with `bufnr` and `win` fields, or `false` on failure.
---@return table|nil Error with `code` and `message` when the float cannot open.
---@note Snippet pick actions never evaluate automatically.
---@private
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
  local ok, win = pcall(vim.api.nvim_open_win, bufnr, false, {
    relative = 'editor',
    width = math.min(80, math.max(20, vim.o.columns - 4)),
    height = math.min(20, math.max(5, vim.o.lines - 4)),
    row = 1,
    col = 1,
    border = 'rounded',
  })
  if not ok or not win then
    return false, { code = 'preview_unavailable', message = tostring(win or 'could not open preview float') }
  end
  preview_win = win
  return { bufnr = bufnr, win = preview_win }
end

--- Return the source lines for a snippet picker row.
--
-- Coerces the selection into an entry, then resolves lines through
-- `entry_lines`, rechecking trust and readability.
---@param entry string|table|nil Picker selection or path.
---@return string[]|nil Source lines, or nil on failure.
---@return table|nil Error with `code` and `message` on failure.
function M.preview_lines(entry)
  local candidate = entry_from(entry)
  if not candidate then
    return nil, { code = 'invalid_entry', message = 'snippet entry is missing a path' }
  end
  return entry_lines(candidate)
end

--- Apply snippet lines according to a pick action.
--
-- Validates the entry, action name and line list, then dispatches to the
-- new-buffer, insert-at-cursor or preview-only implementation. No action
-- evaluates the snippet.
---@param entry string|table|nil Picker selection or path.
---@param lines string[] Source lines to apply.
---@param opts table|nil Options: `action` string, `bufnr` target buffer.
---@return any Action result or false on validation failure.
---@return table|nil Error when the result is false.
---@note Snippet pick actions never evaluate automatically.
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

--- Read and apply a selected snippet.
--
-- Resolves lines through `preview_lines`, then delegates to `apply_lines`.
-- Failures return `false` with an error table rather than raising.
---@param entry string|table|nil Picker selection or path.
---@param opts table|nil Options: `action` string, `bufnr` target buffer.
---@return any Action result or false when reading fails.
---@return table|nil Error when the result is false.
---@note Snippet pick actions never evaluate automatically.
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

--- Open the built-in `vim.ui.select` snippet picker.
--
-- Uses the supplied source module (or this module) for availability, action
-- normalization, formatting and loading. With no entries it emits an INFO
-- notice and returns false. When `opts.action` is absent the user chooses an
-- action first. Successful loads record a recent workspace item unless
-- `record_recent` is false.
---@param opts table|nil Options: `source`, `prompt`, `filter`, `bufnr`,
--   `action`, `empty_message`, `record_recent`.
---@return boolean True when the picker was opened.
---@see strdl.snippets.pick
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
  --- Load a chosen entry and record it as recent workspace state.
  --
  -- Delegates to the source module's `load` and records the entry only when
  -- loading did not return false and recording was not disabled.
  ---@param entry table Selected picker row.
  ---@param action string Action name to apply.
  ---@private
  local function load_entry(entry, action)
    local result, err = source.load(entry, { action = action, bufnr = source_bufnr })
    if result == false then
      vim.notify(err and err.message or 'Snippet action failed',
        vim.log.levels.WARN, { title = 'strdl.nvim' })
    elseif opts.record_recent ~= false then
      workspace.record_recent(entry)
    end
  end

  --- Prompt for a snippet and load it with the given action.
  --
  -- Uses `vim.ui.select` with the source's `format_item`; a cancelled prompt
  -- does nothing.
  ---@param action string Action name to apply to the chosen entry.
  ---@private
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

--- Open the snippet picker, preferring Telescope.
--
-- Delegates to the Telescope integration when available, otherwise to the
-- built-in `vim.ui.select` fallback. Options pass through unchanged.
---@param opts table|nil Options forwarded to the chosen picker.
---@return any The chosen picker's result.
---@see strdl.snippets.fallback_pick
function M.pick(opts)
  opts = type(opts) == 'table' and opts or {}
  local telescope = require('strdl.telescope')
  if telescope.available() then
    return telescope.pick(opts)
  end
  return M.fallback_pick(opts)
end

--- Initialize the snippet module.
--
-- Only loads the optional Telescope integration so it can register its picker.
-- No directories are read and nothing is installed.
---@param _ any Unused; kept for setup signature compatibility.
---@return nil Nothing; the function acts through side effects.
function M.setup(_)
  local telescope = require('strdl.telescope')
  telescope.load()
end

--- Clear snippet module state for tests and reloads.
--
-- Drops registered directories and recorded errors and closes any open
-- preview float. No configuration file is written.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
function M._reset()
  registered_dirs = {}
  last_errors = {}
  if preview_win and vim.api.nvim_win_is_valid(preview_win) then
    pcall(vim.api.nvim_win_close, preview_win, false)
  end
  preview_win = nil
end

return M
