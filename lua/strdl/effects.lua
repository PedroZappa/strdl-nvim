--- Vetted Strudel effect chains with optional live slider controls.
--
-- Every entry stores literal suffix strings, never arbitrary user code. Slider
-- variants embed `slider(value, min, max, step)` calls that the existing
-- `strdl.slider` module renders as extmark bars and pushes to the hidden
-- runtime without re-evaluation. Kept in one place so the suffix validator,
-- picker, command completion and real-engine check share one source of truth.
---@module 'strdl.effects'

local M = {}

--- Curated chain catalogue.
---
--- Each entry holds a static `chain` and an optional `slider_chain` with
--- live parameters. Slider bounds are kept inside safe audio ranges (gain,
--- feedback and room at or below 1).
---@type table<string,table>
local LIBRARY = {
  warm = {
    title = 'warm low-pass and gentle level',
    chain = '.lpf(1200).gain(0.85)',
    slider_chain = '.lpf(slider(1200, 200, 4000, 50))'
      .. '.gain(slider(0.85, 0.2, 1, 0.05))',
  },
  dub = {
    title = 'dub delay, feedback and room',
    chain = '.delay(0.5).delayfeedback(0.4).room(0.4)',
    slider_chain = '.delay(slider(0.5, 0.1, 1, 0.05))'
      .. '.delayfeedback(slider(0.4, 0, 0.8, 0.05))'
      .. '.room(slider(0.4, 0, 1, 0.05))',
  },
  pluck = {
    title = 'short decaying pluck',
    chain = '.decay(0.15).sustain(0).lpf(2500)',
    slider_chain = '.decay(slider(0.15, 0.02, 0.5, 0.01))'
      .. '.sustain(0).lpf(slider(2500, 400, 6000, 100))',
  },
  acid = {
    title = 'resonant squelchy filter with drive',
    chain = '.lpf(600).lpq(8).drive(3)',
    slider_chain = '.lpf(slider(600, 100, 3000, 50))'
      .. '.lpq(slider(8, 1, 20, 1)).drive(slider(3, 0, 8, 0.5))',
  },
  lofi = {
    title = 'bit crush, coarse rate and dull top end',
    chain = '.crush(8).coarse(4).lpf(1800)',
    slider_chain = '.crush(slider(8, 2, 16, 1))'
      .. '.coarse(slider(4, 1, 32, 1)).lpf(slider(1800, 400, 4000, 100))',
  },
  space = {
    title = 'large hall with slap delay',
    chain = '.room(0.8).roomsize(4).delay(0.25)',
    -- roomsize stays fixed: each change regenerates the stereo reverb IR.
    slider_chain = '.room(slider(0.8, 0, 1, 0.05))'
      .. '.roomsize(4)'
      .. '.delay(slider(0.25, 0, 0.75, 0.05))',
  },
  studio = {
    title = 'shared dub delay and large hall',
    chain = '.delay(0.5).delayfeedback(0.4).room(0.5).roomsize(4)',
    slider_chain = '.delay(slider(0.5, 0.1, 1, 0.05))'
      .. '.delayfeedback(slider(0.4, 0, 0.8, 0.05))'
      .. '.room(slider(0.5, 0, 1, 0.05)).roomsize(4)',
  },
  tape = {
    title = 'tape rolloff, soft saturation and room',
    chain = '.lpf(4000).distort(0.4).room(0.15)',
    slider_chain = '.lpf(slider(4000, 1000, 8000, 250))'
      .. '.distort(slider(0.4, 0, 1, 0.05))'
      .. '.room(slider(0.15, 0, 0.6, 0.05))',
  },
  pulse = {
    title = 'tremolo pulse with depth control',
    chain = '.tremolo(4).tremolodepth(0.5)',
    slider_chain = '.tremolo(slider(4, 0.5, 12, 0.5))'
      .. '.tremolodepth(slider(0.5, 0, 1, 0.05))',
  },
  panned = {
    title = 'stereo placement and level',
    chain = '.pan(0.5).gain(0.9)',
    slider_chain = '.pan(slider(0.5, 0, 1, 0.05))'
      .. '.gain(slider(0.9, 0.2, 1, 0.05))',
  },
}

M.LIBRARY = LIBRARY

--- Theme-linked core group for distortion and modulation effect buses.
---
--- `Statement` is purple in Dracula; linking instead of hardcoding an RGB
--- value keeps every `Strdl*` UI group colorscheme-aware (ADR-0096/0097).
M.PURPLE_LINK = 'Statement'

--- Vetted chains in the distortion/modulation colour category.
---@type table<string,boolean>
M.PURPLE_EFFECTS = {
  acid = true,
  lofi = true,
  pulse = true,
  tape = true,
}

--- Core highlight groups linked by each vetted effect's dedicated slider bar.
---
--- Groups stay theme-linked so mixer bus sliders follow the active colorscheme.
--- Distortion and modulation chains share the purple `M.PURPLE_LINK`, while
--- warm/gain bars use `DiagnosticWarn` and other categories stay distinct
--- (ADR-0096/0097).
---@type table<string,string>
local SLIDER_LINKS = {
  acid = M.PURPLE_LINK,
  dub = 'DiagnosticInfo',
  lofi = M.PURPLE_LINK,
  panned = 'Type',
  pluck = 'DiagnosticOk',
  pulse = M.PURPLE_LINK,
  space = 'Special',
  studio = 'DiagnosticHint',
  tape = M.PURPLE_LINK,
  warm = 'DiagnosticWarn',
}

--- Return the dedicated slider highlight groups for every vetted effect.
---
--- Each key is `StrdlSlider<Effect>` and each value is a theme-linked highlight
--- spec suitable for `strdl.highlights.GROUPS`.
---@return table<string,table> Map of highlight group name to definition.
function M.slider_highlights()
  local out = {}
  for name, link in pairs(SLIDER_LINKS) do
    out['StrdlSlider' .. name:gsub('^%l', string.upper)] = { link = link }
  end
  return out
end

--- Return the slider highlight group for one vetted effect name.
---
--- Unknown or nil names fall back to `StrdlSlider` so non-mixer and edited
--- lines keep the default bar colour.
---@param name string|nil Vetted effect chain name.
---@return string Highlight group name.
function M.highlight(name)
  if type(name) ~= 'string' or not SLIDER_LINKS[name] then
    return 'StrdlSlider'
  end
  return 'StrdlSlider' .. name:gsub('^%l', string.upper)
end

--- Return the sorted catalogue names.
---@return string[] Alphabetically sorted chain names.
function M.names()
  local out = {}
  for name in pairs(LIBRARY) do
    out[#out + 1] = name
  end
  table.sort(out)
  return out
end

--- Return one catalogue entry by name.
---@param name string Chain name.
---@return table|nil Entry with `title`, `chain` and optional `slider_chain`.
function M.get(name)
  return type(name) == 'string' and LIBRARY[name] or nil
end

--- Return the suffix for one chain and variant.
---
--- Falls back to the static chain when no slider variant is defined.
---@param name string Chain name.
---@param use_sliders boolean|nil Prefer the slider variant when available.
---@return string|nil Vetted suffix string, or nil for an unknown name.
function M.chain(name, use_sliders)
  local entry = M.get(name)
  if not entry then
    return nil
  end
  if use_sliders and entry.slider_chain then
    return entry.slider_chain
  end
  return entry.chain
end

--- Return every accepted effect suffix, for bounded validation.
---@return table<string,boolean> Set of literal suffixes in the catalogue.
function M.suffixes()
  local out = {}
  for _, entry in pairs(LIBRARY) do
    out[entry.chain] = true
    if entry.slider_chain then
      out[entry.slider_chain] = true
    end
  end
  return out
end

--- Check whether a suffix is a bounded tune of one vetted chain.
---
--- The method sequence and fixed arguments must match the catalogue exactly;
--- slider-controlled values may vary within their vetted bounds only, with
--- bounds and step unchanged. No arbitrary code or method is accepted.
---@param suffix string Candidate suffix starting with '.'.
---@param entry table Catalogue entry with `chain` and optional `slider_chain`.
---@return string|nil `'static'`, `'sliders'`, or nil when unvetted.
---@private
local function tuned_match(suffix, entry)
  if type(entry.slider_chain) ~= 'string' then return nil end
  local target = M.calls(suffix)
  local static = M.calls(entry.chain)
  local slider_base = M.calls(entry.slider_chain)
  if #target ~= #static or #target ~= #slider_base then return nil end
  local variant = nil
  for index, call in ipairs(target) do
    if call.method ~= static[index].method then return nil end
    local expected = slider_base[index].slider
    if expected then
      local slider = call.slider
      if slider then
        if variant == 'static' then return nil end
        if slider.min ~= expected.min or slider.max ~= expected.max
          or slider.step ~= expected.step or slider.value ~= slider.value
          or slider.value < expected.min - 1e-9
          or slider.value > expected.max + 1e-9 then
          return nil
        end
        variant = 'sliders'
      else
        if variant == 'sliders' then return nil end
        local number = tonumber((call.args:gsub('%s+', '')))
        if not number or number ~= number
          or number < expected.min - 1e-9
          or number > expected.max + 1e-9 then
          return nil
        end
        variant = 'static'
      end
    elseif call.args ~= static[index].args then
      return nil
    end
  end
  return variant
end

--- Report whether a suffix is a vetted chain or a bounded tune.
---@param suffix string|nil Candidate chain suffix.
---@return boolean True when the suffix may be used in a generated mixer block.
function M.valid_suffix(suffix)
  if type(suffix) ~= 'string' then return false end
  if M.suffixes()[suffix] == true then return true end
  for _, name in ipairs(M.names()) do
    if tuned_match(suffix, LIBRARY[name]) then return true end
  end
  return false
end

--- Explain why a suffix is not a bounded tune of any vetted chain.
---@param suffix string|nil Candidate chain suffix.
---@return string|nil Human-readable rejection reason, or nil when accepted.
function M.reject_reason(suffix)
  if M.valid_suffix(suffix) then return nil end
  if type(suffix) ~= 'string' or suffix == '' then
    return 'empty effect suffix'
  end
  local first_method = suffix:match('^%.([%w_]+)%s*%(')
  local target = M.calls(suffix)
  local count_reason = nil
  for _, name in ipairs(M.names()) do
    local entry = LIBRARY[name]
    local static = M.calls(entry.chain)
    if static[1] and static[1].method == first_method then
      local sliders = M.calls(entry.slider_chain or '')
      if #target ~= #static then
        count_reason = count_reason or ('effect chain ' .. name .. ' needs '
          .. #static .. ' calls, got ' .. #target)
      else
        for index, call in ipairs(target) do
          if call.method ~= static[index].method then
            return 'effect chain ' .. name .. ' expects .'
              .. static[index].method .. ', got .' .. call.method
          end
          local expected = sliders[index] and sliders[index].slider
          if expected then
            local number = call.slider and call.slider.value
              or tonumber((call.args:gsub('%s+', '')))
            if not number or number ~= number then
              return 'effect chain ' .. name .. ' .' .. call.method
                .. ' needs a numeric parameter'
            end
            if number < expected.min - 1e-9 or number > expected.max + 1e-9 then
              return 'effect chain ' .. name .. ' .' .. call.method
                .. ' is outside ' .. expected.min .. '..' .. expected.max
            end
            if call.slider and (call.slider.min ~= expected.min
              or call.slider.max ~= expected.max
              or call.slider.step ~= expected.step) then
              return 'effect chain ' .. name .. ' .' .. call.method
                .. ' has altered slider bounds or step'
            end
          elseif call.args ~= static[index].args then
            return 'effect chain ' .. name .. ' .' .. call.method
              .. ' has a modified fixed argument'
          end
        end
      end
    end
  end
  if count_reason then return count_reason end
  return 'unvetted effect chain'
end

--- Identify a registered effect suffix at the end of an expression.
---@param expression string Expression after the binding's `=`.
---@return string|nil name Matched chain name, or nil.
---@return string|nil variant `'sliders'` or `'static'`, or nil.
---@return string base Expression with the effect suffix removed.
function M.effect_of(expression)
  for _, name in ipairs(M.names()) do
    local entry = LIBRARY[name]
    for _, variant in ipairs({ 'sliders', 'static' }) do
      local suffix = variant == 'sliders' and entry.slider_chain or entry.chain
      if type(suffix) == 'string' and expression:sub(-#suffix) == suffix then
        return name, variant, expression:sub(1, #expression - #suffix)
      end
    end
  end
  if type(expression) == 'string' then
    for pos = 1, #expression do
      if expression:sub(pos, pos) == '.' then
        local candidate = expression:sub(pos)
        for _, name in ipairs(M.names()) do
          local variant = tuned_match(candidate, LIBRARY[name])
          if variant then
            return name, variant, expression:sub(1, pos - 1)
          end
        end
      end
    end
  end
  return nil, nil, expression
end

--- Report whether a suffix contains live slider calls.
---@param suffix string|nil Effect suffix.
---@return boolean True when the suffix embeds `slider(`.
function M.has_sliders(suffix)
  return type(suffix) == 'string' and suffix:find('slider(', 1, true) ~= nil
end

--- Split a vetted suffix into its chained calls and slider descriptors.
---
--- Scans at parenthesis depth zero so nested `slider(...)` arguments stay with
--- their owning method. Slider arguments are read in `value, min, max, step`
--- order, matching `M.LIBRARY`.
---@param suffix string|nil Vetted suffix such as `.lpf(slider(1200, 200, 4000, 50))`.
---@return table[] Ordered descriptors `{ method, args, slider }`.
function M.calls(suffix)
  local text = type(suffix) == 'string' and suffix or ''
  local out = {}
  local index = 1
  while index <= #text do
    if text:sub(index, index) ~= '.' then
      index = index + 1
    else
      local rest = text:sub(index)
      local method = rest:match('^%.([%w_]+)%s*%(')
      local relative_open = rest:find('(', 1, true)
      if not method or not relative_open then break end
      local open = index + relative_open - 1
      local depth, close = 0, nil
      for pos = open, #text do
        local ch = text:sub(pos, pos)
        if ch == '(' then
          depth = depth + 1
        elseif ch == ')' then
          depth = depth - 1
          if depth == 0 then
            close = pos
            break
          end
        end
      end
      if not close then break end
      local args = text:sub(open + 1, close - 1)
      local slider = nil
      local inner = args:match('^%s*slider%((.+)%)%s*$')
      if inner then
        local values, count = {}, 0
        for part in inner:gmatch('[^,]+') do
          local number = tonumber((part:gsub('%s+', '')))
          if number then
            count = count + 1
            values[count] = number
          end
        end
        if count == 4 then
          slider = { value = values[1], min = values[2],
            max = values[3], step = values[4] }
        end
      end
      out[#out + 1] = { method = method, args = args, slider = slider }
      index = close + 1
    end
  end
  return out
end

--- Format a vetted suffix as one indented chained call per line.
---
--- The resulting lines form a valid multi-line Strudel chain, so the preview
--- stays readable without changing the applied expression.
---@param suffix string|nil Vetted suffix.
---@return string[] Indented call lines for a read-only preview buffer.
function M.format_chain(suffix)
  local lines = {}
  for _, call in ipairs(M.calls(suffix)) do
    lines[#lines + 1] = '  .' .. call.method .. '(' .. call.args .. ')'
  end
  return lines
end

--- Format the short virtual-text tag for an active effect.
---@param name string|nil Chain name, or nil when no effect is active.
---@param variant string|nil `'sliders'` or `'static'`.
---@return string|nil Tag text such as `' ◀ dub*'`, or nil.
function M.tag(name, variant)
  if not name then
    return nil
  end
  return ' ◀ ' .. name .. (variant == 'sliders' and M.has_sliders(M.chain(name, true))
    and '*' or '')
end

return M
