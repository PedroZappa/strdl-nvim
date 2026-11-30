local M = {}

local function ensure_root(root)
  vim.fn.mkdir(root, 'p')
  return vim.fs.normalize(root)
end

function M.new(root)
  root = ensure_root(root or (vim.fn.tempname() .. '-export'))

  local sink = { root = root, writes = {} }

  function sink:path(name)
    return vim.fs.joinpath(root, name)
  end

  function sink:contains(path)
    local normalized = vim.fs.normalize(vim.fs.abspath(path))
    local prefix = root .. (package.config:sub(1, 1) == '\\' and '\\' or '/')
    return normalized:find(prefix, 1, true) == 1
  end

  function sink:write(path, bytes)
    assert(bytes ~= nil, 'export bytes are required')
    local normalized = vim.fs.normalize(vim.fs.abspath(path))
    assert(self:contains(normalized), 'export path escaped the local sink: ' .. normalized)
    local file = assert(io.open(normalized, 'wb'))
    file:write(bytes)
    file:close()
    self.writes[#self.writes + 1] = { path = normalized, bytes = #bytes }
    return normalized
  end

  function sink:read(path)
    local normalized = vim.fs.normalize(vim.fs.abspath(path))
    assert(self:contains(normalized), 'read path escaped the local sink: ' .. normalized)
    local file = assert(io.open(normalized, 'rb'))
    local content = file:read('*a')
    file:close()
    return content
  end

  function sink:reset()
    self.writes = {}
  end

  function sink:close()
    vim.fn.delete(root, 'rf')
  end

  return sink
end

function M.wav_bytes(sample_count)
  sample_count = sample_count or 8
  local pcm = {}
  for i = 1, sample_count do
    local value = (i % 2 == 0) and 0x0100 or 0xff00
    pcm[#pcm + 1] = string.char(value % 256, math.floor(value / 256))
  end
  local data = table.concat(pcm)
  return 'RIFF' .. string.char(36 + #data, 0, 0, 0)
    .. 'WAVEfmt ' .. string.char(16, 0, 0, 0, 1, 0, 1, 0)
    .. string.char(0x40, 0x1f, 0, 0, 0x80, 0x3e, 0, 0, 2, 0, 16, 0)
    .. 'data' .. string.char(#data % 256, math.floor(#data / 256) % 256, 0, 0)
    .. data
end

return M
