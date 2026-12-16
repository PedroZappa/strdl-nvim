--- Local filesystem sink and WAV byte fixture for export tests.
--
-- Mirrors the export path of the `strdl.export` contract from
-- `docs/PLUGIN_SKELETON.md`: exports land only inside a dedicated temporary
-- root, paths are normalised and checked to prevent traversal, and every write
-- is recorded for assertions. Supplies a minimal valid WAV byte fixture so
-- export tests need no real audio device or external I/O.
---@module 'tests.harness.export_sink'

local M = {}

--- Create and normalise the sink's root directory.
---@param root string Directory path created recursively with `mkdir -p`.
---@return string Normalised root path used for containment checks.
---@private
local function ensure_root(root)
  vim.fn.mkdir(root, 'p')
  return vim.fs.normalize(root)
end

--- Create an export sink rooted at a dedicated temporary directory.
---@param root string|nil Export root; defaults to a `vim.fn.tempname()` path
--   suffixed with `-export`.
---@return table Sink with `root`, `writes`, `path`, `contains`, `write`, `read`,
--   `reset` and `close` members.
function M.new(root)
  root = ensure_root(root or (vim.fn.tempname() .. '-export'))

  local sink = { root = root, writes = {} }

  --- Build an absolute path inside the sink root.
  ---@param name string File name joined onto the root with `vim.fs.joinpath`.
  ---@return string Joined path; not normalised or existence-checked.
  function sink:path(name)
    return vim.fs.joinpath(root, name)
  end

  --- Report whether a path resolves inside the sink root.
  ---@param path string Absolute or relative path to normalise and inspect.
  ---@return boolean True when the normalised path is prefixed by the root.
  function sink:contains(path)
    local normalized = vim.fs.normalize(vim.fs.abspath(path))
    -- vim.fs.normalize emits '/' on every platform, including Windows.
    local prefix = root .. '/'
    return normalized:find(prefix, 1, true) == 1
  end

  --- Write bytes to a path inside the sink and record the write.
  --
  -- Normalises and validates the destination so an export cannot escape the
  -- local root, writes it in binary mode and appends a record whose `bytes`
  -- field is the payload length.
  ---@param path string Destination; must resolve inside the sink root.
  ---@param bytes string Binary payload; must not be nil.
  ---@return string The normalised path written.
  ---@throws Error when `bytes` is nil, the path escapes the root or the file
  --   cannot be opened.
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

  --- Read the full contents of a path inside the sink.
  ---@param path string Source; must resolve inside the sink root.
  ---@return string File contents read in binary mode.
  ---@throws Error when the path escapes the root or the file cannot be opened.
  function sink:read(path)
    local normalized = vim.fs.normalize(vim.fs.abspath(path))
    assert(self:contains(normalized), 'read path escaped the local sink: ' .. normalized)
    local file = assert(io.open(normalized, 'rb'))
    local content = file:read('*a')
    file:close()
    return content
  end

  --- Clear the recorded write log without touching files on disk.
  function sink:reset()
    self.writes = {}
  end

  --- Delete the sink root and everything under it recursively.
  ---@note Destructive: removes the root with `delete(root, 'rf')`.
  function sink:close()
    vim.fn.delete(root, 'rf')
  end

  return sink
end

--- Build a minimal valid mono 8-bit PCM WAV byte string.
---@param sample_count number|nil Number of alternating 16-bit samples;
--   defaults to 8.
---@return string RIFF/WAVE bytes suitable for export assertions.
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
