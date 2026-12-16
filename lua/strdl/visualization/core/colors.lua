--- Portable colour parsing and blending for visual output.
--
-- Uses a small subset of upstream colour names and accepts `#rgb`, `#rrggbb`
-- and `#rrggbbaa` hex strings. Colours are normalized as tables with `r`, `g`,
-- `b` and `a` channels in the 0-1 range. Unknown names and malformed input
-- return nil so callers choose their own fallback rather than guessing.
---@module 'strdl.visualization.core.colors'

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

--- Convert an 8-bit channel value to the 0-1 range.
---@param value number Channel value in 0-255.
---@return number Normalized channel in 0-1.
---@private
local function component(value)
  return value / 255
end

--- Parse a colour name or hex string into a normalized colour table.
--
-- Accepts `#rgb`, `#rrggbb` and `#rrggbbaa` (alpha defaults to 1) and the
-- portable names in `NAMES`. Unknown names, malformed hex and non-string input
-- return nil.
---@param value any Colour name or hex string.
---@return table|nil Table with `r`, `g`, `b`, `a` in 0-1, or nil.
---@see strdl.visualization.core.colors.NAMES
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

--- Blend a foreground colour over a background using alpha.
--
-- Composites `foreground` over `background` with `alpha` clamped to 0-1 and
-- returns an opaque colour (`a = 1`). Returns nil when either argument is not a
-- table.
---@param foreground table|nil Foreground colour with numeric `r`, `g`, `b`.
---@param background table|nil Background colour with numeric `r`, `g`, `b`.
---@param alpha number|nil Blend factor clamped to 0-1; defaults to 1.
---@return table|nil Composited opaque colour, or nil on invalid input.
---@note Missing numeric channels raise an arithmetic error; both colours must
--   be complete normalized tables.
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

--- Encode a normalized colour table as a `#rrggbb` string.
--
-- Channel values are clamped to 0-1 and scaled to bytes; alpha is dropped.
-- Non-table input returns nil.
---@param color table|nil Normalized colour table with `r`, `g`, `b`.
---@return string|nil Six-digit lowercase hex string, or nil on invalid input.
---@see strdl.visualization.core.colors.parse
function M.to_hex(color)
  if type(color) ~= 'table' then
    return nil
  end
  --- Format one normalized channel as a two-digit hex byte.
  ---@param value number|nil Channel in 0-1; nil becomes zero.
  ---@return string Two-digit lowercase hex byte.
  ---@private
  local function byte(value)
    return string.format('%02x', math.max(0, math.min(255, math.floor((value or 0) * 256))))
  end
  return '#' .. byte(color.r) .. byte(color.g) .. byte(color.b)
end

M.NAMES = NAMES

return M
