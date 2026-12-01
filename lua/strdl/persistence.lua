local M = {}

local config = require('strdl.config')

local function cfg()
  return config.get() or config.defaults()
end

local function data_dir()
  return vim.fn.stdpath('data') .. '/strdl/sessions'
end

function M.path(name)
  name = name or 'default'
  return data_dir() .. '/' .. tostring(name) .. '.json'
end

function M.enabled()
  local current_cfg = cfg()
  return (current_cfg.session or {}).persist == true
end

function M.save(name, state)
  if not M.enabled() then
    return false, 'persistence disabled'
  end
  name = name or 'default'
  state = type(state) == 'table' and state or {}
  state.config_version = (cfg()).config_version or 1
  state.session = name
  vim.fn.mkdir(data_dir(), 'p')
  local ok = pcall(function()
    local file = io.open(M.path(name), 'w')
    if not file then
      error('unable to open session file')
    end
    file:write(vim.json.encode(state))
    file:close()
  end)
  if not ok then
    return false, 'write failed'
  end
  return true
end

function M.load(name)
  name = name or 'default'
  local path = M.path(name)
  if vim.fn.filereadable(path) ~= 1 then
    return nil
  end
  local ok, decoded = pcall(function()
    local file = io.open(path, 'r')
    if not file then
      return nil
    end
    local content = file:read('*a')
    file:close()
    return vim.json.decode(content)
  end)
  if not ok or type(decoded) ~= 'table' then
    return nil
  end
  return decoded
end

function M.delete(name)
  name = name or 'default'
  local path = M.path(name)
  if vim.fn.filereadable(path) == 1 then
    os.remove(path)
  end
  return true
end

return M