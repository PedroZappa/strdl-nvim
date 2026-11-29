local M = {}

M.PNG_SIGNATURE = '\137PNG\r\n\26\n'

local CRC_TABLE = {}
for n = 0, 255 do
  local crc = n
  for _ = 1, 8 do
    if bit.band(crc, 1) == 1 then
      crc = bit.bxor(0xedb88320, bit.rshift(crc, 1))
    else
      crc = bit.rshift(crc, 1)
    end
  end
  CRC_TABLE[n] = crc
end

local function invalid(message)
  return nil, { code = 'frame_invalid', message = message }
end

local function u32(value, offset)
  return value:byte(offset) * 0x1000000
    + value:byte(offset + 1) * 0x10000
    + value:byte(offset + 2) * 0x100
    + value:byte(offset + 3)
end

local function crc32(value)
  local crc = 0xffffffff
  for index = 1, #value do
    local byte = value:byte(index)
    crc = bit.bxor(bit.rshift(crc, 8), CRC_TABLE[bit.band(bit.bxor(crc, byte), 0xff)])
  end
  return bit.tohex(bit.bxor(crc, 0xffffffff), 8):lower()
end

local function crc_hex(value, offset)
  return string.format('%02x%02x%02x%02x',
    value:byte(offset), value:byte(offset + 1), value:byte(offset + 2), value:byte(offset + 3))
end

local VALID_BIT_DEPTHS = {
  [0] = { [1] = true, [2] = true, [4] = true, [8] = true, [16] = true },
  [2] = { [8] = true, [16] = true },
  [3] = { [1] = true, [2] = true, [4] = true, [8] = true },
  [4] = { [8] = true, [16] = true },
  [6] = { [8] = true, [16] = true },
}

function M.valid_png(png, expected_width, expected_height)
  if type(png) ~= 'string' or #png < #M.PNG_SIGNATURE then
    return false
  end
  if png:sub(1, #M.PNG_SIGNATURE) ~= M.PNG_SIGNATURE then
    return false
  end

  local offset = #M.PNG_SIGNATURE + 1
  local have_ihdr, have_idat = false, false
  while offset <= #png do
    if offset + 8 > #png then
      return false
    end
    local length = u32(png, offset)
    local chunk_type = png:sub(offset + 4, offset + 7)
    local data_start = offset + 8
    local next_offset = data_start + length + 4
    if length > 0x7fffffff or next_offset > #png + 1
      or not chunk_type:match('^[A-Za-z][A-Za-z][A-Za-z][A-Za-z]$') then
      return false
    end
    local data_end = data_start + length - 1
    local stored_crc = crc_hex(png, data_end + 1)
    if crc32(chunk_type .. (length > 0 and png:sub(data_start, data_end) or '')) ~= stored_crc then
      return false
    end

    if not have_ihdr then
      if chunk_type ~= 'IHDR' or length ~= 13 then
        return false
      end
      local width, height = u32(png, data_start), u32(png, data_start + 4)
      local bit_depth, color_type = png:byte(data_start + 8), png:byte(data_start + 9)
      if width <= 0 or height <= 0 or width > 0x7fffffff or height > 0x7fffffff
        or not VALID_BIT_DEPTHS[color_type] or not VALID_BIT_DEPTHS[color_type][bit_depth]
        or png:byte(data_start + 10) ~= 0 or png:byte(data_start + 11) ~= 0
        or png:byte(data_start + 12) ~= 0 then
        return false
      end
      if expected_width and width ~= expected_width then
        return false
      end
      if expected_height and height ~= expected_height then
        return false
      end
      have_ihdr = true
    elseif chunk_type == 'IDAT' then
      have_idat = true
    elseif chunk_type == 'IEND' then
      return length == 0 and have_idat and next_offset == #png + 1
    elseif chunk_type == 'PLTE' then
      if length == 0 or length % 3 ~= 0 or length > 768 then
        return false
      end
    end
    offset = next_offset
  end
  return false
end

function M.decode(frame)
  if type(frame) == 'string' then
    local ok, png = pcall(vim.base64.decode, frame)
    if not ok or not M.valid_png(png) then
      return invalid('frame data is not a valid base64 PNG')
    end
    return png
  end
  if type(frame) ~= 'table' then
    return invalid('frame must be a table or base64 string')
  end
  if type(frame.png) == 'string' then
    if not M.valid_png(frame.png) then
      return invalid('frame png is not a valid PNG')
    end
    return frame.png
  end
  if frame.encoding and frame.encoding ~= 'base64-png' then
    return invalid('unsupported frame encoding: ' .. tostring(frame.encoding))
  end
  if frame.mime and frame.mime ~= 'image/png' then
    return invalid('unsupported frame mime: ' .. tostring(frame.mime))
  end
  if type(frame.data) ~= 'string' or frame.data == '' then
    return invalid('frame data must be a non-empty base64 PNG string')
  end

  local ok, png = pcall(vim.base64.decode, frame.data)
  if not ok or not M.valid_png(png, frame.width, frame.height) then
    return invalid('frame data is not a valid base64 PNG')
  end
  return png
end

function M.snapshot(frame, path, options)
  if type(path) ~= 'string' or path == '' then
    return nil, { code = 'invalid_path', message = 'snapshot requires a non-empty path' }
  end
  local png, decode_err = M.decode(frame)
  if not png then
    return nil, decode_err
  end

  local file, open_err = io.open(path, 'wb')
  if not file then
    return nil, {
      code = 'snapshot_write_failed',
      message = 'could not open snapshot path: ' .. tostring(open_err),
    }
  end
  local ok, write_err = file:write(png)
  file:close()
  if not ok then
    return nil, {
      code = 'snapshot_write_failed',
      message = 'could not write snapshot: ' .. tostring(write_err),
    }
  end

  return {
    path = path,
    bytes = #png,
    source = options and options.source or nil,
    window = options and options.window or frame.window,
  }
end

function M.render(selector, frame, context, on_diagnostic)
  if type(selector) ~= 'table' or type(selector.render) ~= 'function' then
    return false, { code = 'backend_unavailable', message = 'no image backend selected' }, {}
  end

  local png, decode_err = M.decode(frame)
  if not png then
    return false, decode_err, {}
  end

  local render_frame = vim.deepcopy(frame)
  render_frame.png = png
  render_frame.bytes = #png
  return selector:render(render_frame, context, on_diagnostic)
end

return M
