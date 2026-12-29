--- Tree-sitter detection, status and opt-in parser provisioning.
--
-- Syntax support only: semantic behavior comes from the LSP. The parser is
-- pinned to `tree-sitter-strudel@3.0.2` with ABI 15, language `strudel` and
-- scope `source.strdl`. Only the official `highlights.scm` and `locals.scm`
-- queries are checked; no grammar, generated parser or bindings are vendored
-- here. Existing parsers are detected automatically, while building the
-- pinned parser is opt-in through `parser.auto_install` or `M.install`.
-- ABI/version mismatches and load errors are reported loudly.
---@module 'strdl.ts'

local M = {}

local config = require('strdl.config')

--- Module-local Tree-sitter state.
--
-- Tracks the active language, scope, ABI and pin, whether a parser is ready,
-- its path and detected version, mismatch/error information, whether the
-- plugin installed the parser, and the status of each checked query.
---@class strdl.ts.Status
---@field language string Grammar language name.
---@field scope string Query scope.
---@field abi number Expected parser ABI.
---@field pin string Pinned parser package version.
---@field ready boolean True when a compatible parser was loaded.
---@field parser_path string|nil Path of the loaded parser.
---@field parser_version string Detected parser version.
---@field parser_version_ok boolean True when the detected version equals the pin.
---@field abi_mismatch boolean True when a load error mentioned ABI or version.
---@field error string|nil Last detection error.
---@field installed_by_plugin boolean True when the loaded parser is plugin-built.
---@field queries table<string,table> Per-query `ok`/`path`/`error` status.
local state = {
  language = 'strudel',
  scope = 'source.strdl',
  abi = 15,
  pin = '3.0.2',
  ready = false,
  parser_path = nil,
  parser_version = 'unknown',
  parser_version_ok = false,
  abi_mismatch = false,
  error = nil,
  installed_by_plugin = false,
  queries = {},
}

--- Remove duplicate and falsy values from a list, preserving order.
---@param list any[] Input list.
---@return any[] A new list with unique truthy values.
---@private
local function dedupe(list)
  local seen = {}
  local out = {}
  for _, value in ipairs(list) do
    if value and not seen[value] then
      seen[value] = true
      out[#out + 1] = value
    end
  end
  return out
end

--- Coerce a value to a whitespace-trimmed string.
---@param value any Value to stringify; nil becomes an empty string.
---@return string The value with leading and trailing whitespace removed.
---@private
local function trim(value)
  return (tostring(value or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

--- Resolve the plugin root directory from this module's source path.
---@return string Absolute path to the plugin root.
function M.plugin_root()
  local source = debug.getinfo(1, 'S').source
  local path = source:gsub('^@', '')
  local dir = vim.fs.dirname(path)
  return vim.fs.dirname(vim.fs.dirname(dir))
end

--- Return the data directory where the plugin builds its parser.
---@return string Path under `stdpath('data')/strdl/parser`.
---@private
local function data_parser_dir()
  return vim.fs.joinpath(vim.fn.stdpath('data'), 'strdl', 'parser')
end

--- Return the version-file path adjacent to a parser binary.
---@param path string Parser library path.
---@return string Path to the sibling `strudel.version` file.
---@private
local function version_path(path)
  return vim.fs.joinpath(vim.fs.dirname(path), 'strudel.version')
end

--- Read a whole file as text.
---@param path string File path.
---@return string|nil File contents, or nil when the file cannot be opened.
---@private
local function read_file(path)
  local file = io.open(path, 'r')
  if not file then
    return nil
  end
  local content = file:read('*a')
  file:close()
  return content
end

--- Write text to a file, creating parent directories.
---@param path string Target file path.
---@param content string Content to write.
---@return boolean True when writing succeeded.
---@return string|nil Error text when the file could not be opened.
---@private
local function write_file(path, content)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local file = io.open(path, 'w')
  if not file then
    return false, 'Could not write ' .. path
  end
  file:write(content)
  file:close()
  return true
end

--- List candidate parser library paths in detection priority order.
--
-- Includes `.so`, `.dylib` and `.dll` parsers found on the runtime path, the
-- plugin's data-directory parser and the currently loaded parser first.
-- Duplicate paths are removed.
---@return string[] Candidate parser paths.
function M.parser_paths()
  local paths = {}
  local data_path = vim.fs.joinpath(data_parser_dir(), state.language .. '.so')

  for _, path in ipairs(vim.api.nvim_get_runtime_file('parser/' .. state.language .. '.so', true)) do
    paths[#paths + 1] = path
  end
  for _, ext in ipairs({ '.dylib', '.dll' }) do
    for _, path in ipairs(vim.api.nvim_get_runtime_file('parser/' .. state.language .. ext, true)) do
      paths[#paths + 1] = path
    end
  end
  paths[#paths + 1] = data_path

  if state.parser_path then
    table.insert(paths, 1, state.parser_path)
  end

  return dedupe(paths)
end

--- Detect the version recorded for a parser binary.
--
-- Looks for `strudel.version` beside the parser, in parser-info directories
-- one or two levels up, and in the plugin's data parser directory.
---@param path string Parser library path.
---@return string Trimmed version text, or `'unknown'`.
---@private
local function detect_parser_version(path)
  local candidates = {
    version_path(path),
    vim.fs.joinpath(vim.fs.dirname(path), 'parser-info', 'strudel.version'),
    vim.fs.joinpath(vim.fs.dirname(vim.fs.dirname(path)), 'parser-info', 'strudel.version'),
    vim.fs.joinpath(data_parser_dir(), 'strudel.version'),
  }

  for _, candidate in ipairs(candidates) do
    local content = read_file(candidate)
    if content then
      return trim(content)
    end
  end

  return 'unknown'
end

--- Classify a parser load error and flag ABI/version mismatches.
--
-- Sets `state.abi_mismatch` when the message mentions ABI or version so
-- callers can report a loud, specific failure instead of silently falling
-- back to an incompatible parser.
---@param err any Error value from `vim.treesitter.language.add`.
---@return string String form of the error.
---@note Mutates `state.abi_mismatch`.
---@private
local function classify_load_error(err)
  local message = tostring(err or '')
  if message:lower():find('abi') or message:lower():find('version') then
    state.abi_mismatch = true
  end
  return message
end

--- Check availability and parseability of the official queries.
--
-- Only `highlights.scm` and `locals.scm` under the plugin's
-- `queries/strudel` directory are considered. Each result records `ok`,
-- `path` and `error`; missing files and an unavailable parser are reported
-- explicitly instead of being fabricated.
---@note Replaces `state.queries`.
---@private
---@return nil Nothing; the function acts through side effects.
local function check_queries()
  state.queries = {}
  local root = M.plugin_root()
  local query_dir = vim.fs.joinpath(root, 'queries', state.language)
  local names = { 'highlights', 'locals' }

  for _, name in ipairs(names) do
    local path = vim.fs.joinpath(query_dir, name .. '.scm')
    local content = read_file(path)
    if not content then
      state.queries[name] = { ok = false, path = path, error = 'Query file missing' }
    elseif not state.ready then
      state.queries[name] = { ok = false, path = path, error = 'Parser unavailable' }
    else
      local ok, err = pcall(vim.treesitter.query.parse, state.language, content)
      if ok then
        state.queries[name] = { ok = true, path = path, error = nil }
      else
        state.queries[name] = { ok = false, path = path, error = tostring(err) }
      end
    end
  end
end

--- Return a snapshot of the current Tree-sitter state.
--
-- The `queries` field is deep-copied so callers cannot mutate module state.
---@return table<string,any> Fields including `language`, `scope`, `abi`,
--   `pin`, `ready`, `parser_path`, `parser_version`, `parser_version_ok`,
--   `abi_mismatch`, `installed_by_plugin`, `error` and `queries`.
function M.status()
  return {
    language = state.language,
    scope = state.scope,
    abi = state.abi,
    pin = state.pin,
    ready = state.ready,
    parser_path = state.parser_path,
    parser_version = state.parser_version,
    parser_version_ok = state.parser_version_ok,
    abi_mismatch = state.abi_mismatch,
    installed_by_plugin = state.installed_by_plugin,
    error = state.error,
    queries = vim.deepcopy(state.queries),
  }
end

--- Detect and load a usable parser, optionally installing the pinned one.
--
-- Resets readiness and error state, then tries every readable candidate from
-- `M.parser_paths` through `vim.treesitter.language.add`. On success records
-- the path, detected version, pin match and query status. On failure
-- accumulates per-path errors and a guidance message. Installation is
-- attempted only when `opts.allow_install` is set and
-- `config.parser.auto_install` is enabled; after a successful install,
-- detection is retried once without further installation.
---@param opts table|nil Options: `allow_install` boolean.
---@return boolean True when a parser was loaded.
---@return string|nil Error text when detection failed.
---@note Mutates module state and may build a parser when explicitly allowed.
---@private
local function ensure(opts)
  opts = opts or {}
  state.ready = false
  state.parser_path = nil
  state.error = nil
  state.abi_mismatch = false

  local errors = {}
  for _, path in ipairs(M.parser_paths()) do
    if vim.fn.filereadable(path) == 1 then
      local ok, err = vim.treesitter.language.add(state.language, { path = path })
      if ok then
        state.ready = true
        state.parser_path = path
        state.parser_version = detect_parser_version(path)
        state.parser_version_ok = state.parser_version == state.pin
        state.installed_by_plugin = path == vim.fs.joinpath(data_parser_dir(), state.language .. '.so')
        check_queries()
        return true, nil
      end
      errors[#errors + 1] = path .. ': ' .. classify_load_error(err)
    end
  end

  state.error = table.concat(errors, '; ')
  if state.error == '' then
    state.error = 'No strudel parser found. Run :StrdlBootstrap or make parser-install.'
  end
  check_queries()

  if opts.allow_install and (config.get() or {}).parser and config.get().parser.auto_install then
    local installed, install_err = M.install()
    if installed then
      return ensure({ allow_install = false })
    end
    state.error = state.error .. ' Install failed: ' .. tostring(install_err)
  end

  return false, state.error
end

--- Detect or load a parser, allowing opt-in auto-install.
--
-- Equivalent to `ensure({ allow_install = true })`; installation still
-- requires `config.parser.auto_install` to be enabled.
---@return boolean True when a parser is ready.
---@return string|nil Error text when no parser is available.
function M.ensure()
  return ensure({ allow_install = true })
end

--- Run a command synchronously and capture trimmed output.
---@param cmd string[] Command and arguments.
---@param cwd string|nil Working directory, or nil for the current one.
---@return number Process exit code.
---@return string Trimmed stdout.
---@return string Trimmed stderr.
---@private
local function run(cmd, cwd)
  local result = vim.system(cmd, { text = true, cwd = cwd }):wait()
  return result.code, trim(result.stdout), trim(result.stderr)
end

--- Read the installed `tree-sitter` CLI major and minor version.
---@return number|nil Major version, or nil on failure.
---@return number|nil Minor version, or nil on failure.
---@return string|nil Error text, or nil on success.
---@private
local function tree_sitter_version()
  local code, stdout, stderr = run({ 'tree-sitter', '--version' })
  if code ~= 0 then
    return nil, nil, stderr ~= '' and stderr or 'Could not read tree-sitter version'
  end
  local major, minor = stdout:match('(%d+)%.(%d+)')
  if not major then
    return nil, nil, 'Could not parse tree-sitter version from ' .. stdout
  end
  return tonumber(major), tonumber(minor), nil
end

--- Download and build the pinned Tree-sitter parser into the data directory.
--
-- Requires `npm`, `tar` and `tree-sitter >= 0.25` for ABI 15. Packs
-- `tree-sitter-strudel@<pin>`, extracts it, builds `strudel.so` under
-- `stdpath('data')/strdl/parser` and records the pin in a sibling
-- `strudel.version` file. Temporary files are removed on every exit path,
-- then detection is retried without allowing another install. This is the
-- explicit opt-in provisioning path.
---@return boolean True when the built parser was subsequently detected.
---@return string|nil Error text on validation, download, extraction, build
--   or version-write failure.
---@note Writes to the user data prefix; no grammar or parser is vendored here.
---@see strdl.ts.ensure
function M.install()
  local cfg = config.get() or config.defaults()
  local pin = cfg.parser.pin
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, 'p')

  --- Clean up the temporary directory and return a failure result.
  ---@param message string Error description.
  ---@return boolean Always false.
  ---@return string The supplied error description.
  ---@note Deletes the build temp directory recursively.
  ---@private
  local function fail(message)
    vim.fn.delete(tmp, 'rf')
    return false, message
  end

  for _, executable in ipairs({ 'npm', 'tar', 'tree-sitter' }) do
    if vim.fn.executable(executable) ~= 1 then
      return fail(executable .. ' is required to build the parser')
    end
  end

  local major, minor, version_err = tree_sitter_version()
  if not major or major < 0 or (major == 0 and (not minor or minor < 25)) then
    return fail('tree-sitter >= 0.25 is required for ABI 15: ' .. tostring(version_err or (major and major .. '.' .. tostring(minor) or 'unknown')))
  end

  local code, stdout, stderr = run({ 'npm', 'pack', 'tree-sitter-strudel@' .. pin, '--silent', '--pack-destination', tmp })
  if code ~= 0 then
    return fail('npm pack failed: ' .. (stderr ~= '' and stderr or stdout))
  end

  local tarball = nil
  for line in stdout:gmatch('[^\r\n]+') do
    local candidate = trim(line)
    if candidate:match('%.tgz$') then
      tarball = candidate
    end
  end
  if not tarball then
    return fail('npm pack did not report a tarball')
  end

  code, _, stderr = run({ 'tar', '-xzf', vim.fs.joinpath(tmp, tarball), '-C', tmp })
  if code ~= 0 then
    return fail('tar extraction failed: ' .. stderr)
  end

  local package_dir = nil
  for _, entry in ipairs(vim.fn.glob(vim.fs.joinpath(tmp, '*'), true, true)) do
    if vim.fn.isdirectory(entry) == 1 and vim.fn.filereadable(vim.fs.joinpath(entry, 'package.json')) == 1 then
      package_dir = entry
      break
    end
  end
  if not package_dir then
    return fail('Could not find the unpacked tree-sitter-strudel package')
  end

  local dest_dir = data_parser_dir()
  vim.fn.mkdir(dest_dir, 'p')
  local dest = vim.fs.joinpath(dest_dir, state.language .. '.so')
  code, _, stderr = run({ 'tree-sitter', 'build', '-o', dest, package_dir })
  if code ~= 0 then
    return fail('tree-sitter build failed: ' .. stderr)
  end

  local written, write_err = write_file(version_path(dest), pin .. '\n')
  if not written then
    return fail(write_err)
  end

  vim.fn.delete(tmp, 'rf')
  return ensure({ allow_install = false })
end

--- Configure Tree-sitter state from plugin configuration and detect a parser.
--
-- Sets language, scope, ABI and pin from `cfg.parser` with the documented
-- defaults (`strudel`, `source.strdl`, 15 and `3.0.2`). Registers the language
-- against the configured filetype when the registration API exists, then
-- runs detection with opt-in installation allowed.
---@param cfg table|nil Plugin configuration; defaults to the active config.
---@return boolean True when a parser is ready.
---@return string|nil Error text when no parser could be loaded.
---@note Mutates module state and Neovim's Tree-sitter language registration.
function M.setup(cfg)
  cfg = cfg or config.get() or config.defaults()
  state.language = cfg.parser.language or 'strudel'
  state.scope = cfg.parser.scope or 'source.strdl'
  state.abi = cfg.parser.abi or 15
  state.pin = cfg.parser.pin or '3.0.2'

  if vim.treesitter.language.register then
    pcall(vim.treesitter.language.register, state.language, cfg.filetype or 'strudel')
  end

  return ensure({ allow_install = true })
end

--- Start Tree-sitter highlighting on a buffer.
--
-- Ensures a parser is available first, then delegates to
-- `vim.treesitter.start` for the session's language.
---@param bufnr bufnr|nil Buffer number; 0 or nil means the current buffer.
---@return boolean True when highlighting started.
---@return string|nil Error text when detection or start failed.
function M.start(bufnr)
  bufnr = bufnr or 0
  if not state.ready then
    local ok = M.ensure()
    if not ok then
      return false, state.error
    end
  end
  local ok, err = pcall(vim.treesitter.start, bufnr, state.language)
  if not ok then
    return false, tostring(err)
  end
  return true, nil
end

--- Return the root syntax node of a buffer's parsed tree.
---
--- Returns nil when the parser is not ready or no tree exists. This is syntax
--- information only: mini-node selection and editor ranges use it without a
--- new query file. No buffer content is changed.
---@param bufnr bufnr|nil Buffer number; 0 or nil means the current buffer.
---@return userdata|nil Root node of the first parsed tree.
function M.root(bufnr)
  bufnr = bufnr or 0
  if bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  if not state.ready then
    return nil
  end
  local parser_ok, parser = pcall(vim.treesitter.get_parser, bufnr, state.language)
  if not parser_ok or not parser then
    return nil
  end
  local parse_ok, trees = pcall(function() return parser:parse() end)
  if not parse_ok or type(trees) ~= 'table' then
    return nil
  end
  local tree = trees[1]
  return tree and tree:root() or nil
end

--- Return the named syntax node under the cursor.
--
-- Returns nil when the parser is not ready, no parser or tree exists for the
-- buffer, or no window displays it. Buffer 0 resolves to the current buffer
-- and the cursor is read from the first window showing that buffer. This is
-- syntax information only; semantic behavior belongs to the LSP.
---@param bufnr bufnr|nil Buffer number; 0 or nil means the current buffer.
---@return userdata|nil Named Tree-sitter node covering the cursor position.
function M.node_at_cursor(bufnr)
  bufnr = bufnr or 0
  if bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  if not state.ready then
    return nil
  end
  local parser = vim.treesitter.get_parser(bufnr, state.language)
  if not parser then
    return nil
  end
  local tree = parser:parse()[1]
  if not tree then
    return nil
  end
  local win = vim.fn.win_findbuf(bufnr)[1]
  if not win then
    return nil
  end
  local cursor = vim.api.nvim_win_get_cursor(win)
  local row = cursor[1] - 1
  local col = cursor[2]
  return tree:root():named_descendant_for_range(row, col, row, col)
end

return M
