local M = {}

-- Small portable subset of upstream color names. Unknown names return nil so
-- callers choose their own fallback instead of guessing.
local NAMES = {
  black = 0x000000, white = 0xffffff, red = 0xff0000, green = 0x008000,
  lime = 0x00ff00, blue = 0x0000ff, cyan = 0x00ffff, aqua = 0x00ffff,
  magenta = 0xff00ff, fuchsia = 0xff00ff, yellow = 0xffff00,
  orange = 0xffa500, purple = 0x800080, gray = 0x808080, grey = 0x808080,
  silver = 0xc0c0c0, maroon = 0x800000, olive = 0x808000,
  navy = 0x000080, teal = 0x008080,
  darkseagreen = 0x8fbc8f,
}

local function component(value)
  return value / 255
end

function M.parse(value)
  if type(value) ~= 'string' then
    return nil
  end
  local text = value:match('^%s*(.-)%s*$')
  if text:sub(1, 1) == '#' then
    local hex = text:sub(2)
    if #hex == 3 then
      hex = hex:gsub('.', function(c) return c .. c end)
    end
    if #hex == 6 or #hex == 8 then
      local rgb = tonumber(hex:sub(1, 6), 16)
      if rgb then
        local alpha = #hex == 8 and tonumber(hex:sub(7, 8), 16) / 255 or 1
        return {
          r = component(math.floor(rgb / 0x10000) % 256),
          g = component(math.floor(rgb / 0x100) % 256),
          b = component(rgb % 256),
          a = alpha,
        }
      end
    end
    return nil
  end
  local named = NAMES[text:lower()]
  if named then
    return {
      r = component(math.floor(named / 0x10000) % 256),
      g = component(math.floor(named / 0x100) % 256),
      b = component(named % 256),
      a = 1,
    }
  end
  return nil
end

function M.blend(foreground, background, alpha)
  if type(foreground) ~= 'table' or type(background) ~= 'table' then
    return nil
  end
  local a = type(alpha) == 'number' and math.max(0, math.min(1, alpha)) or 1
  return {
    r = foreground.r * a + background.r * (1 - a),
    g = foreground.g * a + background.g * (1 - a),
    b = foreground.b * a + background.b * (1 - a),
    a = 1,
  }
end

function M.to_hex(color)
  if type(color) ~= 'table' then
    return nil
  end
  local function byte(value)
    return string.format('%02x', math.max(0, math.min(255, math.floor((value or 0) * 256))))
  end
  return '#' .. byte(color.r) .. byte(color.g) .. byte(color.b)
end

M.NAMES = NAMES

return M
