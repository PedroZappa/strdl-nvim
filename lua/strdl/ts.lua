local M = {}

local config = require('strdl.config')

local state = {
  language = 'strudel',
  scope = 'source.strdl',
  abi = 15,
  pin = '2.0.2',
  ready = false,
  parser_path = nil,
  parser_version = 'unknown',
  parser_version_ok = false,
  abi_mismatch = false,
  error = nil,
  installed_by_plugin = false,
  queries = {},
}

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

local function trim(value)
  return (tostring(value or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

function M.plugin_root()
  local source = debug.getinfo(1, 'S').source
  local path = source:gsub('^@', '')
  local dir = vim.fs.dirname(path)
  return vim.fs.dirname(vim.fs.dirname(dir))
end

local function data_parser_dir()
  return vim.fs.joinpath(vim.fn.stdpath('data'), 'strdl', 'parser')
end

local function version_path(path)
  return vim.fs.joinpath(vim.fs.dirname(path), 'strudel.version')
end

local function read_file(path)
  local file = io.open(path, 'r')
  if not file then
    return nil
  end
  local content = file:read('*a')
  file:close()
  return content
end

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

local function classify_load_error(err)
  local message = tostring(err or '')
  if message:lower():find('abi') or message:lower():find('version') then
    state.abi_mismatch = true
  end
  return message
end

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
    state.error = 'No strudel parser found. Set parser.auto_install = true or call require("strdl.ts").install().'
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

function M.ensure()
  return ensure({ allow_install = true })
end

local function run(cmd, cwd)
  local result = vim.system(cmd, { text = true, cwd = cwd }):wait()
  return result.code, trim(result.stdout), trim(result.stderr)
end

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

function M.install()
  local cfg = config.get() or config.defaults()
  local pin = cfg.parser.pin
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, 'p')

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

function M.setup(cfg)
  cfg = cfg or config.get() or config.defaults()
  state.language = cfg.parser.language or 'strudel'
  state.scope = cfg.parser.scope or 'source.strdl'
  state.abi = cfg.parser.abi or 15
  state.pin = cfg.parser.pin or '2.0.2'

  if vim.treesitter.language.register then
    pcall(vim.treesitter.language.register, state.language, cfg.filetype or 'strudel')
  end

  return ensure({ allow_install = true })
end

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
