--- Global mixer presets over upstream Strudel audio buses (ADR-0094).
--
-- Preset bus names map to numeric bus ids used by `Pattern#bus`, `busgain`
-- and `dry`, while each bus chain renders once via `s("bus").n(id)<chain>`.
-- The default `studio` uses one shared bus so each instrument is evaluated
-- twice (dry + send), not once per additional bus; multi-bus presets give
-- each extra bus its own orbit so their delay and reverb controls stay
-- independent. Chains resolve only through the vetted `strdl.effects`
-- library; preset JSON never supplies arbitrary code. Mixer blocks are
-- marker-delimited and replaced in one undo step without evaluating or
-- mutating source bindings.
---@module 'strdl.mixer'

local M = {}

local effects = require('strdl.effects')

M.BEGIN_PREFIX = '// @strdl mixer: begin '
M.END_MARK = '// @strdl mixer: end'
M.MAX_BUSES = 16
M.MAX_INSTRUMENTS = 8
M.MAX_SENDS = 128
M.MAX_PRESETS = 16
--- Default rendering variant when no explicit variant is requested.
M.DEFAULT_VARIANT = 'sliders'
--- Default send level for effect buses added via `M.add_bus`.
M.DEFAULT_EXTRA_SEND = 0.25
M.MAX_FILE_BYTES = 65536
M.MAX_BLOCK_LINES = 192

local BUILTIN = {
  studio = {
    buses = {
      { name = 'fx', chain = 'studio' },
    },
    sends = {
      intro = { fx = 0.35 },
      verse = { fx = 0.4 },
      chorus = { fx = 0.55 },
      outro = { fx = 0.35 },
    },
  },
  warm = {
    buses = {
      { name = 'warm', chain = 'warm' },
    },
    sends = {
      verse = { warm = 0.3 },
      chorus = { warm = 0.25 },
    },
  },
  dry = {
    buses = {},
    sends = {},
  },
}

--- Format a bounded numeric value for generated Strudel code.
---@param value number Finite number.
---@return string Compact decimal literal without exponent notation.
---@private
local function fmt(value)
  local text = string.format('%.6f', value):gsub('0+$', ''):gsub('%.$', '')
  return text == '-0' and '0' or text
end

--- Validate one mixer preset against the vetted catalogue and caps.
---@param preset table Candidate preset with `buses` and `sends`.
---@return boolean True when the preset is valid.
---@return string|nil Error message when invalid.
function M.validate_preset(preset)
  if type(preset) ~= 'table' then
    return false, 'mixer preset must be a table'
  end
  local buses = preset.buses
  local sends = preset.sends
  if type(buses) ~= 'table' or #buses > M.MAX_BUSES then
    return false, 'mixer buses must have 0 to ' .. M.MAX_BUSES .. ' entries'
  end
  if type(sends) ~= 'table' then
    return false, 'mixer sends must be a table'
  end
  local names = {}
  for index, bus in ipairs(buses) do
    if type(bus) ~= 'table' or type(bus.name) ~= 'string'
      or not bus.name:match('^[%a_][%w_]*$') or names[bus.name] then
      return false, 'mixer bus ' .. index .. ' has an invalid or duplicate name'
    end
    if type(bus.chain) ~= 'string' or not effects.get(bus.chain) then
      return false, 'mixer bus ' .. bus.name .. ' must name a vetted effect chain'
    end
    if bus.variant ~= nil and bus.variant ~= 'static' and bus.variant ~= 'sliders' then
      return false, 'mixer bus ' .. bus.name .. ' variant must be static or sliders'
    end
    names[bus.name] = true
  end
  local instrument_count, send_count = 0, 0
  for instrument, map in pairs(sends) do
    if type(instrument) ~= 'string' or not instrument:match('^[%a_][%w_]*$') then
      return false, 'mixer send instrument name is invalid'
    end
    instrument_count = instrument_count + 1
    if type(map) ~= 'table' then
      return false, 'mixer sends for ' .. instrument .. ' must be a table'
    end
    for bus_name, level in pairs(map) do
      send_count = send_count + 1
      if not names[bus_name] then
        return false, 'mixer send references unknown bus ' .. tostring(bus_name)
      end
      local number = tonumber(level)
      if type(number) ~= 'number' or number ~= number
        or number < 0 or number > 1 then
        return false, 'mixer send level for ' .. instrument .. ' must be 0..1'
      end
    end
  end
  if instrument_count > M.MAX_INSTRUMENTS or send_count > M.MAX_SENDS then
    return false, 'mixer send caps exceeded'
  end
  return true, nil
end

--- Copy a validated built-in or loaded preset into a fresh table.
---@param source table Validated preset.
---@return table Deep copy of the preset.
---@private
local function copy_preset(source)
  local buses = {}
  for index, bus in ipairs(source.buses) do
    buses[index] = { name = bus.name, chain = bus.chain, variant = bus.variant }
  end
  local sends = {}
  for instrument, map in pairs(source.sends) do
    sends[instrument] = {}
    for bus_name, level in pairs(map) do
      sends[instrument][bus_name] = level
    end
  end
  return { buses = buses, sends = sends }
end

--- Read and validate the bounded project mixer preset file.
---@param path string Absolute path to the JSON preset file.
---@return table|nil Map of valid presets by name, or nil on failure.
---@return string|nil Error message when the file is unreadable or invalid.
---@private
local function load_file(path)
  local file, open_err = io.open(path, 'rb')
  if not file then
    return nil, 'cannot read mixer preset file: ' .. tostring(open_err)
  end
  local content = file:read(M.MAX_FILE_BYTES + 1)
  file:close()
  if not content or #content > M.MAX_FILE_BYTES then
    return nil, 'mixer preset file exceeds ' .. M.MAX_FILE_BYTES .. ' bytes'
  end
  local ok, decoded = pcall(vim.json.decode, content)
  if not ok or type(decoded) ~= 'table' or type(decoded.presets) ~= 'table' then
    return nil, 'mixer preset file must be JSON with a presets object'
  end
  local out = {}
  local count = 0
  for name, preset in pairs(decoded.presets) do
    count = count + 1
    if count > M.MAX_PRESETS then
      return nil, 'mixer preset file exceeds ' .. M.MAX_PRESETS .. ' presets'
    end
    if type(name) ~= 'string' or not name:match('^[%a_][%w_]*$') then
      return nil, 'mixer preset name is invalid'
    end
    local valid, err = M.validate_preset(preset)
    if not valid then
      return nil, name .. ': ' .. tostring(err)
    end
    out[name] = copy_preset(preset)
  end
  return out, nil
end

--- Resolve one named preset from built-ins or the validated project file.
---@param name string|nil Preset name; nil uses `opts.default`.
---@param opts table|nil Options: `default`, `file`, `root`, `source` (injectable).
---@return string|nil Resolved preset name.
---@return table|nil Validated preset table.
---@return string|nil Error message when unknown or invalid.
function M.preset(name, opts)
  opts = type(opts) == 'table' and opts or {}
  local resolved = type(name) == 'string' and name ~= '' and name
    or opts.default or 'studio'
  if BUILTIN[resolved] then
    return resolved, copy_preset(BUILTIN[resolved]), nil
  end
  local source = type(opts.source) == 'table' and opts.source or nil
  if not source then
    local file = type(opts.file) == 'string' and opts.file
      or '.strdl/mixer.json'
    local root = type(opts.root) == 'string' and opts.root or vim.fn.getcwd()
    local path = file:sub(1, 1) == '/' and file or vim.fs.joinpath(root, file)
    source, _ = load_file(path)
  end
  if type(source) ~= 'table' or type(source[resolved]) ~= 'table' then
    return nil, nil, 'unknown mixer preset: ' .. resolved
  end
  local valid, err = M.validate_preset(source[resolved])
  if not valid then
    return nil, nil, err
  end
  return resolved, copy_preset(source[resolved]), nil
end

--- Return the sorted names of built-in presets.
---@return string[] Built-in preset names.
function M.names()
  local out = {}
  for name in pairs(BUILTIN) do
    out[#out + 1] = name
  end
  table.sort(out)
  return out
end

--- Locate an existing marker-delimited mixer block in buffer lines.
---@param lines string[] Buffer lines.
---@return number|nil Zero-based first row of the block.
---@return number|nil Exclusive zero-based last row of the block.
---@private
local function block_bounds(lines)
  local start_row
  for index, line in ipairs(lines) do
    if line:sub(1, #M.BEGIN_PREFIX) == M.BEGIN_PREFIX then
      start_row = index - 1
    elseif start_row and line == M.END_MARK then
      return start_row, index
    end
  end
  return nil, nil
end

--- Infer the rendered variant of an existing mixer block.
---@param lines string[] Buffer lines.
---@param start_row number Zero-based first row of the block.
---@param stop_row number Exclusive zero-based last row of the block.
---@return string `'sliders'` when any bus chain embeds a slider call.
---@private
local function block_variant(lines, start_row, stop_row)
  for row = start_row + 1, stop_row - 1 do
    if lines[row]:match('^s%("bus"%)%.n%(%d+%)')
      and lines[row]:find('slider(', 1, true) then
      return 'sliders'
    end
  end
  return 'static'
end

--- Map numeric bus ids in the active mixer block to vetted effect names.
---
--- Only bus chains inside the marker-delimited block are inspected. Names
--- resolve through `strdl.effects` so static and slider variants share one
--- identity; edited chains fall back to their first effect method.
---@param lines string[] Buffer lines.
---@return table<number,string> Effect name per numeric bus id.
function M.bus_effects(lines)
  local start_row, stop_row = block_bounds(lines)
  if not start_row then return {} end
  local buses = {}
  for row = start_row + 1, stop_row - 1 do
    local id, suffix = lines[row]:match('^s%("bus"%)%.n%((%d+)%)(.+)$')
    if id then
      local name = effects.effect_of(suffix)
        or suffix:match('^%.([%w_]+)%s*%(')
      if name then
        buses[tonumber(id)] = name
      end
    end
  end
  return buses
end

--- Map tracked slider ids inside a mixer block to stable positional keys.
---
--- Keys identify dry stems (`dry:<instrument>`), send stems
--- (`send:<instrument>:<bus_id>`) or bus chains (`bus:<bus_id>`) plus the
--- slider ordinal on that line, so they survive edits above the block and
--- UTF-16 id shifts.
---@param lines string[] Buffer lines.
---@param start_row number Zero-based first row of the block.
---@param stop_row number Exclusive zero-based last row of the block.
---@param descriptors table[] Slider descriptors from `strdl.slider.refresh`.
---@return table<string,string> Stable key per slider id.
---@private
local function slider_keys(lines, start_row, stop_row, descriptors)
  local keys = {}
  for row = start_row + 1, stop_row - 1 do
    local line = lines[row]
    local dry_var = line:match('^%s*(%w+)%.gain%(')
    local send_var, send_bus = line:match('^%s*(%w+)%.bus%((%d+)%)%.busgain%(')
    local bus_id = line:match('^s%("bus"%)%.n%((%d+)%)')
    local prefix
    if dry_var then
      prefix = 'dry:' .. dry_var
    elseif send_var then
      prefix = 'send:' .. send_var .. ':' .. send_bus
    elseif bus_id then
      prefix = 'bus:' .. bus_id
    end
    if prefix then
      local ordinal = 0
      for _, descriptor in ipairs(descriptors) do
        if descriptor.row == row - 1 then
          ordinal = ordinal + 1
          keys[descriptor.id] = prefix .. ':' .. ordinal
        end
      end
    end
  end
  return keys
end

--- Return the per-preset mixer memory table for one buffer, migrating legacy
--- single-preset memory in place when present.
---@param bufnr bufnr Target buffer.
---@return table Mutable `{ active, order, presets }` memory table.
---@private
local function memory_table(bufnr)
  local memory = vim.b[bufnr].strdl_mixer_memory
  if type(memory) ~= 'table' then
    memory = { active = nil, order = {}, presets = {} }
    vim.b[bufnr].strdl_mixer_memory = memory
  elseif type(memory.presets) ~= 'table' then
    local presets = {}
    local order = {}
    if type(memory.preset) == 'string' then
      presets[memory.preset] = {
        variant = memory.variant, values = memory.values or {},
      }
      order[#order + 1] = memory.preset
    end
    memory = { active = memory.preset, order = order, presets = presets }
    vim.b[bufnr].strdl_mixer_memory = memory
  end
  if type(memory.order) ~= 'table' then memory.order = {} end
  return memory
end

--- Return remembered settings for one preset in one buffer.
---@param bufnr bufnr Target buffer.
---@param name string Preset name.
---@return table|nil `{ variant, values }` when remembered.
---@private
local function preset_memory(bufnr, name)
  return memory_table(bufnr).presets[name]
end

--- Remember the active mixer setting for one preset in one buffer.
---@param bufnr bufnr Target buffer.
---@param name string Active preset name.
---@param variant string Rendered variant (`'static'` or `'sliders'`).
---@param values table<string,number>|nil Saved values keyed by stable slider id.
---@return nil Nothing; stores the setting in `vim.b[bufnr]`.
---@private
local function remember(bufnr, name, variant, values)
  if not vim.api.nvim_buf_is_valid(bufnr) then return end
  local memory = memory_table(bufnr)
  if memory.presets[name] == nil and #memory.order >= M.MAX_PRESETS then
    local oldest = table.remove(memory.order, 1)
    if oldest then memory.presets[oldest] = nil end
  end
  if memory.presets[name] == nil then
    memory.order[#memory.order + 1] = name
  end
  memory.active = name
  memory.presets[name] = { variant = variant, values = values or {} }
  vim.b[bufnr].strdl_mixer_memory = memory
end

--- Restore saved slider values onto the current mixer block by stable id.
---@param bufnr bufnr Target buffer.
---@param values table<string,number>|nil Saved values keyed by stable slider id.
---@return number Count of restored sliders.
---@private
local function restore_slider_values(bufnr, values)
  if type(values) ~= 'table' or next(values) == nil then return 0 end
  return require('strdl.slider').restore_stable_values(bufnr, values)
end

--- Locate the `arrange(` block as one-based inclusive line indices.
---@param lines string[] Buffer lines.
---@return number|nil First line index of `arrange(`.
---@return number|nil Last line index of the closing `)`.
---@private
local function arrange_bounds(lines)
  for index, line in ipairs(lines) do
    if line:match('^arrange%s*%(') then
      for row = index + 1, #lines do
        if lines[row]:match('^%s*%)%s*$') then
          return index, row
        end
      end
      return index, #lines
    end
  end
  return nil, nil
end

--- Rewrite arrange section entries to use the generated mix patterns.
---@param lines string[] Original arrange lines.
---@param mix_names table<string,string> Mix pattern name per instrument.
---@return string[] Arrange lines with sent instruments replaced.
---@private
local function rewrite_arrange(lines, mix_names)
  local out = {}
  for _, line in ipairs(lines) do
    if next(mix_names) ~= nil then
      out[#out + 1] = (line:gsub(
        '^(%s*%[%s*%d+%s*,%s*)(%w+)(%s*%]%s*,?%s*.*)$',
        function(prefix, name, suffix)
          return prefix .. (mix_names[name] or name) .. suffix
        end))
    else
      out[#out + 1] = line
    end
  end
  return out
end

--- Map generated `<name>Mix<N>?` arrange entries back to their base bindings.
---
--- Used when a buffer already carries a mixer block (for example a scaffold
--- generated with the built-in studio mixer) so `off` restores valid arrange
--- entries instead of dangling mix names.
---@param lines string[] Buffer lines.
---@param block_start number|nil Zero-based first row of the active block.
---@param block_stop number|nil Exclusive zero-based last row of the block.
---@return table<string,string> Base binding name per generated mix name.
---@private
local function bare_mix_names(lines, block_start, block_stop)
  local out = {}
  for index, line in ipairs(lines) do
    if not (block_start and index - 1 >= block_start and index < block_stop) then
      local var = line:match('^const ([%w_]+) = ')
        or line:match('^let ([%w_]+) = ')
      if var then
        out[var .. 'Mix'] = var
      end
    end
  end
  return out
end

--- Snapshot the original arrange block for later swaps and removal.
---@param bufnr bufnr Target buffer.
---@param lines string[] Current buffer lines.
---@return table|nil Snapshot `{ lines }` or nil when no arrange exists.
---@private
local function remember_arrange(bufnr, lines)
  local first, last = arrange_bounds(lines)
  if not first then
    vim.b[bufnr].strdl_mixer_arrange = nil
    return nil
  end
  local snapshot = vim.b[bufnr].strdl_mixer_arrange
  if not snapshot or #snapshot.lines ~= (last - first + 1) then
    local start_row, stop_row = block_bounds(lines)
    local section_lines = rewrite_arrange(vim.list_slice(lines, first, last),
      start_row and bare_mix_names(lines, start_row, stop_row) or {})
    snapshot = { lines = section_lines }
    vim.b[bufnr].strdl_mixer_arrange = snapshot
  end
  return snapshot
end

--- Replace the current arrange block with the rewritten snapshot in one undo.
---@param bufnr bufnr Target buffer.
---@param snapshot table|nil Original arrange snapshot.
---@param mix_names table<string,string> Mix pattern name per instrument.
---@return nil Nothing; joined to the preceding buffer change for undo.
---@private
local function apply_arrange(bufnr, snapshot, mix_names)
  if not snapshot or not next(mix_names) then return end
  local current = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local first, last = arrange_bounds(current)
  if not first or #snapshot.lines ~= (last - first + 1) then return end
  vim.cmd('silent! undojoin')
  vim.api.nvim_buf_set_lines(bufnr, first - 1, last, false,
    rewrite_arrange(snapshot.lines, mix_names))
end

--- Restore the original arrange block when a mixer is removed.
---@param bufnr bufnr Target buffer.
---@return nil Nothing; joined to the preceding buffer change for undo.
---@private
local function restore_arrange(bufnr)
  local current = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local first, last = arrange_bounds(current)
  local snapshot = vim.b[bufnr].strdl_mixer_arrange
  local replacement = snapshot and snapshot.lines or nil
  if not replacement and first then
    replacement = rewrite_arrange(vim.list_slice(current, first, last),
      bare_mix_names(current))
  end
  if first and replacement and #replacement == (last - first + 1) then
    vim.cmd('silent! undojoin')
    vim.api.nvim_buf_set_lines(bufnr, first - 1, last, false, replacement)
  end
  vim.b[bufnr].strdl_mixer_arrange = nil
end

--- Check whether a declared binding is referenced by the arrange block, either
--- directly or through a generated `<name>Mix` / `<name>Mix<N>` strip.
---@param name string Declared binding name.
---@param arranged table<string,boolean> Tokens found inside the arrange block.
---@return boolean True when the binding plays in an arrange section.
---@private
local function arranged_binding(name, arranged)
  if arranged[name] then return true end
  local prefix = vim.pesc(name) .. 'Mix'
  for token in pairs(arranged) do
    if token:match('^' .. prefix .. '%d*$') then return true end
  end
  return false
end

--- Collect audio instrument bindings in buffer declaration order.
---
--- Prefers names referenced by `arrange(...)` sections (the tracks that
--- actually play), including generated `<name>Mix` strips, plus declared names
--- with explicit sends in the preset. Non-arranged buffers fall back to
--- pattern-expression initializers rather than literal constants such as
--- `SCALE`.
---@param lines string[] Buffer lines.
---@param preset table Validated preset.
---@param declared string[] Declared binding names in order.
---@param initializers table<string,string> Initializer expression per binding.
---@return string[] Audio binding names in declaration order.
---@private
local function audio_bindings(lines, preset, declared, initializers)
  local first, last = arrange_bounds(lines)
  if first then
    local arranged = {}
    for row = first, last do
      for name in lines[row]:gmatch('[%w_]+') do
        arranged[name] = true
      end
    end
    local out = {}
    for _, name in ipairs(declared) do
      if arranged_binding(name, arranged) or preset.sends[name] then
        out[#out + 1] = name
      end
    end
    return out
  end
  local out = {}
  for _, name in ipairs(declared) do
    local expr = initializers[name] or ''
    local pattern = expr:find('%.sound%(') or expr:find('%.n%(')
      or expr:find('%.gain%(') or expr:find('%.bus%(')
      or expr:match('^%s*[%w_]+%s*%(') ~= nil
    if preset.sends[name] or pattern then
      out[#out + 1] = name
    end
  end
  return out
end

--- Find the matching closing parenthesis for an opening one.
---@param str string Source string.
---@param open_pos number 1-based byte position of '('.
---@return number|nil 1-based position of matching ')', or nil when unbalanced.
---@private
local function matching_paren(str, open_pos)
  if str:sub(open_pos, open_pos) ~= '(' then return nil end
  local depth = 0
  for index = open_pos, #str do
    local ch = str:sub(index, index)
    if ch == '(' then
      depth = depth + 1
    elseif ch == ')' then
      depth = depth - 1
      if depth == 0 then return index end
    end
  end
  return nil
end

--- Collect the first numeric argument of each method call in a vetted chain.
---
--- Slider calls expose their bounds so saved values can be clamped; fixed
--- numeric arguments such as `.sustain(0)` are marked non-slider.
---@param suffix string Chain suffix starting with '.'.
---@return table[] Ordered slots `{ method, from, to, value, min, max, has_slider }`.
---@private
local function chain_slots(suffix)
  local slots = {}
  local pos = 1
  while pos <= #suffix do
    local _, after_method, method = suffix:find('%.([%w_]+)%s*%(', pos)
    if not after_method then break end
    local open = suffix:find('(', after_method - 1, true)
    local close = matching_paren(suffix, open)
    if not close then break end
    local arg = suffix:sub(open + 1, close - 1)
    local first, low, high = arg:match(
      '^%s*slider%s*%(%s*([%+%-]?%d+%.?%d*)%s*,%s*([%+%-]?%d+%.?%d*)%s*,%s*([%+%-]?%d+%.?%d*)')
    local number = first or arg:match('[%+%-]?%d+%.?%d*')
    if number then
      local num_from = arg:find(number, 1, true)
      slots[#slots + 1] = {
        method = method,
        from = open + num_from,
        to = open + num_from + #number - 1,
        value = tonumber(number),
        min = low and tonumber(low) or nil,
        max = high and tonumber(high) or nil,
        has_slider = first ~= nil,
      }
    end
    pos = close + 1
  end
  return slots
end

--- Locate the first numeric literal inside one argument span.
---@param text string Source line.
---@param from number 1-based start of argument text.
---@param to number 1-based inclusive end of argument text.
---@return number|nil from 1-based start of the numeric literal.
---@return number|nil to 1-based inclusive end of the numeric literal.
---@private
local function numeric_span_at(text, from, to)
  local arg = text:sub(from, to)
  local number = arg:match('[%+%-]?%d+%.?%d*')
  if not number then return nil end
  local start = arg:find(number, 1, true)
  return from + start - 1, from + start - 1 + #number - 1
end

--- Map slider-controlled numeric parameter slots in mixer block lines.
---
--- Slots exist in both `static` and `sliders` variants and are keyed by the
--- same stable semantic names as `slider_keys`, so a persistent slider-id
--- extmark can follow one parameter across variant rewrites.
---@param lines string[] Buffer lines containing the block.
---@param first_row number Zero-based row of the first block line.
---@param prefix string|nil Preset name prefixed to each semantic key.
---@return table[] Ordered slots `{ row, col, to, key, min, max }` with 0-based
---   inclusive byte positions of the numeric literal.
---@private
local function block_slots(lines, first_row, prefix)
  local slots = {}
  local bus_names = M.bus_effects(lines)
  local function slot_key(key)
    return prefix and (prefix .. ':' .. key) or key
  end
  for index = first_row + 1, #lines do
    local line = lines[index]
    local row = index - 1
    local dry_var = line:match('^%s*(%w+)%.gain%(')
    local send_var, send_bus = line:match('^%s*(%w+)%.bus%((%d+)%)%.busgain%(')
    local bus_prefix = line:match('^s%("bus"%)%.n%(%d+%)')
    local bus_id = bus_prefix and bus_prefix:match('%((%d+)%)$') or nil
    if dry_var or send_var then
      local call = dry_var and '%.gain%(' or '%.busgain%('
      local _, after_call = line:find(call)
      local open = after_call and line:find('(', after_call - 1, true)
      local close = open and matching_paren(line, open)
      local from, to
      if close then
        from, to = numeric_span_at(line, open + 1, close - 1)
      end
      if from then
        slots[#slots + 1] = {
          row = row, col = from - 1, to = to - 1,
          key = slot_key(dry_var and ('dry:' .. dry_var .. ':1')
            or ('send:' .. send_var .. ':' .. send_bus .. ':1')),
          min = 0, max = 1,
        }
      end
    elseif bus_prefix then
      local suffix = line:sub(#bus_prefix + 1)
      local orbit_prefix = suffix:match('^%.orbit%(%d+%)')
      local offset = orbit_prefix and #orbit_prefix or 0
      if offset > 0 then suffix = suffix:sub(offset + 1) end
      local template = effects.chain(bus_names[tonumber(bus_id)], true)
      if template then
        local sources = chain_slots(template)
        local targets = chain_slots(suffix)
        local ordinal = 0
        for slot_index, source in ipairs(sources) do
          local target = targets[slot_index]
          if not target or target.method ~= source.method then break end
          if source.has_slider then
            ordinal = ordinal + 1
            slots[#slots + 1] = {
              row = row,
              col = #bus_prefix + offset + target.from - 1,
              to = #bus_prefix + offset + target.to - 1,
              key = slot_key('bus:' .. bus_id .. ':' .. ordinal),
              min = source.min, max = source.max,
            }
          end
        end
      end
    end
  end
  return slots
end

--- Substitute saved stable-id values into generated numeric parameter slots.
---@param lines string[] Generated block lines.
---@param slots table[] Slots relative to `lines` with `row`, `col`, `to` and `key`.
---@param values table<string,number>|nil Live values keyed by stable slider id.
---@param ids table<string,string>|nil Stable id per semantic slot key.
---@return nil Nothing; `lines` is mutated in place.
---@private
local function apply_values_to_slots(lines, slots, values, ids)
  local by_line = {}
  for _, slot in ipairs(slots) do
    local stable = ids and ids[slot.key]
    local saved = stable and values and values[stable]
    if type(saved) == 'number' and slot.min and slot.max then
      by_line[slot.row + 1] = by_line[slot.row + 1] or {}
      by_line[slot.row + 1][#by_line[slot.row + 1] + 1] = {
        from = slot.col + 1, to = slot.to + 1,
        text = fmt(math.max(slot.min, math.min(slot.max, saved))),
      }
    end
  end
  for row, replacements in pairs(by_line) do
    table.sort(replacements, function(a, b) return a.from > b.from end)
    local line = lines[row]
    for _, item in ipairs(replacements) do
      line = line:sub(1, item.from - 1) .. item.text .. line:sub(item.to + 1)
    end
    lines[row] = line
  end
end

--- Capture parameter values in a mixer block by persistent stable slider id.
---
--- Reads the numeric literal inside each parent method so static blocks carry
--- their last value (including hand edits), then overrides with live tuned
--- slider values when `slider(...)` calls are present.
---@param bufnr bufnr Target buffer.
---@param lines string[] Buffer lines.
---@param start_row number Zero-based first row of the block.
---@param stop_row number Exclusive zero-based last row of the block.
---@param stable_by_key table<string,string> Stable id per preset-prefixed slot key.
---@param prefix string Preset name used to prefix semantic slot keys.
---@param capture_literals boolean|nil Read static parent-method literals too.
---@return table<string,number> Saved values keyed by stable slider id.
---@private
local function capture_slider_values(bufnr, lines, start_row, stop_row,
  stable_by_key, prefix, capture_literals)
  local out = {}
  if capture_literals then
    for _, slot in ipairs(block_slots(lines, start_row, prefix)) do
      local stable = stable_by_key[slot.key]
      local text = lines[slot.row + 1] or ''
      local literal = tonumber(text:sub(slot.col + 1, slot.to + 1))
      if stable and literal then
        out[stable] = literal
      end
    end
  end
  local sliders = require('strdl.slider')
  local descriptors = sliders.refresh(bufnr)
  local live = sliders.live_values(bufnr)
  for id, key in pairs(slider_keys(lines, start_row, stop_row, descriptors)) do
    local stable = stable_by_key[prefix .. ':' .. key]
    if stable and live[id] then
      out[stable] = live[id]
    end
  end
  return out
end

--- Build the marker-delimited mixer lines for one validated preset.
---
--- Every audio instrument gets a `const <name>Mix = stack(...)` definition
--- in buffer declaration order: sent instruments receive a dry-compensated
--- stem and one `.bus(id)` stem per nonzero send, while unsent instruments
--- receive a dry-only `.gain(1)` stem. `arrange` entries reference those
--- definitions instead of playing top-level stems. One `s("bus").n(id)<chain>`
--- per bus renders once. The `sliders` variant replaces dry and send numeric
--- levels with bounded `slider(...)` calls while keeping `.dry(0)` fixed.
--- Saved values keyed by persistent stable slider id override default levels
--- in both variants so switching between them keeps tuned gains.
---@param lines string[] Existing buffer lines for binding discovery.
---@param name string Preset name for the begin marker.
---@param preset table Validated preset.
---@param variant string|nil `'static'` or `'sliders'`; nil uses each bus's
---   variant or `M.DEFAULT_VARIANT`.
---@param values table<string,number>|nil Saved levels keyed by stable slider id.
---@param ids table<string,string>|nil Stable id per semantic slot key.
---@return string[] Generated block lines.
---@return number Number of send stems emitted.
---@return table<string,string> Mix pattern name per instrument.
---@return table[] Parameter slots `{ row, col, to, key, min, max }` relative to block.
---@private
local function build_block(lines, name, preset, variant, values, ids)
  local declared = {}
  local initializers = {}
  local bound = {}
  local block_start, block_stop = block_bounds(lines)
  for index, line in ipairs(lines) do
    if not (block_start and index - 1 >= block_start and index < block_stop) then
      local var, expr = line:match('^const ([%w_]+) = (.+)$')
        or line:match('^let ([%w_]+) = (.+)$')
      if var and not bound[var] then
        bound[var] = true
        declared[#declared + 1] = var
        initializers[var] = expr
      end
    end
  end
  local instruments = audio_bindings(lines, preset, declared, initializers)
  local bus_ids = {}
  for index, bus in ipairs(preset.buses) do
    bus_ids[bus.name] = index
  end
  local out = { M.BEGIN_PREFIX .. name }
  local send_count = 0
  local mix_names = {}
  --- Render live slider calls for dry and send levels under the sliders variant.
  ---@param value number Bounded 0..1 level.
  ---@return string Numeric literal or bounded `slider(...)` expression.
  local stem_variant = variant or M.DEFAULT_VARIANT
  local function level_expr(value)
    if stem_variant == 'sliders' then
      return 'slider(' .. fmt(value) .. ', 0, 1, 0.05)'
    end
    return fmt(value)
  end
  local strips = 0
  for _, instrument in ipairs(instruments) do
    if strips >= M.MAX_INSTRUMENTS then break end
    local total, active = 0, {}
    local send_map = type(preset.sends[instrument]) == 'table'
      and preset.sends[instrument] or nil
    if send_map then
      for _, bus in ipairs(preset.buses) do
        local level = tonumber(send_map[bus.name])
        if level and level > 0 then
          total = total + level
          active[#active + 1] = { id = bus_ids[bus.name], level = level }
          send_count = send_count + 1
        end
      end
    end
    local stems = {}
    if #active > 0 then
      local dry = math.max(0, 1 - total)
      if dry > 0 then
        stems[#stems + 1] = '  ' .. instrument .. '.gain('
          .. level_expr(dry) .. ')'
      end
      for _, send in ipairs(active) do
        stems[#stems + 1] = string.format('  %s.bus(%d).busgain(%s).dry(0)',
          instrument, send.id, level_expr(send.level))
      end
    else
      stems[#stems + 1] = '  ' .. instrument .. '.gain('
        .. level_expr(1) .. ')'
    end
    local mix_var = instrument .. 'Mix'
    local suffix = 2
    while bound[mix_var] do
      mix_var = instrument .. 'Mix' .. tostring(suffix)
      suffix = suffix + 1
    end
    bound[mix_var] = true
    mix_names[instrument] = mix_var
    strips = strips + 1
    out[#out + 1] = 'const ' .. mix_var .. ' = stack('
    for index, stem in ipairs(stems) do
      out[#out + 1] = stem .. (index < #stems and ',' or '')
    end
    out[#out + 1] = ')'
  end
  for index, bus in ipairs(preset.buses) do
    local use_sliders = (variant or bus.variant or M.DEFAULT_VARIANT) == 'sliders'
    local chain = effects.chain(bus.chain, use_sliders)
    if chain then
      local orbit = #preset.buses > 1 and '.orbit(' .. tostring(index) .. ')' or ''
      out[#out + 1] = 's("bus").n(' .. tostring(index) .. ')' .. orbit .. chain
    end
  end
  out[#out + 1] = M.END_MARK
  local slots = block_slots(out, 0, name)
  apply_values_to_slots(out, slots, values, ids)
  return out, send_count, mix_names, slots
end

--- Merge buffer-added effect buses into a resolved preset.
---
--- Every audio binding in `lines` receives `M.DEFAULT_EXTRA_SEND` into each
--- added bus; dry compensation in `build_block` keeps total gain bounded.
---@param preset table Resolved preset table.
---@param extra string[]|nil Vetted effect chain names to append.
---@param lines string[] Buffer lines for audio binding discovery.
---@return table Preset with extra buses and sends.
---@private
local function merge_extra_buses(preset, extra, lines)
  if type(extra) ~= 'table' or #extra == 0 then return preset end
  local merged = copy_preset(preset)
  local used = {}
  for _, bus in ipairs(merged.buses) do
    used[bus.name] = true
  end
  local declared, initializers, bound = {}, {}, {}
  local block_start, block_stop = block_bounds(lines)
  for index, line in ipairs(lines) do
    if not (block_start and index - 1 >= block_start and index < block_stop) then
      local var, expr = line:match('^const ([%w_]+) = (.+)$')
        or line:match('^let ([%w_]+) = (.+)$')
      if var and not bound[var] then
        bound[var] = true
        declared[#declared + 1] = var
        initializers[var] = expr
      end
    end
  end
  local instruments = audio_bindings(lines, merged, declared, initializers)
  for _, effect in ipairs(extra) do
    if #merged.buses >= M.MAX_BUSES or not effects.get(effect) then break end
    local bus_name = effect .. 'Bus'
    local suffix = 2
    while used[bus_name] do
      bus_name = effect .. 'Bus' .. tostring(suffix)
      suffix = suffix + 1
    end
    used[bus_name] = true
    merged.buses[#merged.buses + 1] = { name = bus_name, chain = effect }
    for _, instrument in ipairs(instruments) do
      merged.sends[instrument] = merged.sends[instrument] or {}
      merged.sends[instrument][bus_name] = M.DEFAULT_EXTRA_SEND
    end
  end
  return merged
end

--- Generate the marker-delimited mixer block for one named preset over `lines`.
---
--- Resolves built-in or bounded JSON presets, merges any `extra_buses`,
--- validates the preset and builds static or slider stems. Optional `values`
--- in `opts` supply saved live slider levels keyed by stable position.
--- Never mutates a buffer. Shared by `M.apply` and `strdl.scaffold.generate`.
---@param lines string[] Buffer lines for audio binding discovery.
---@param name string|nil Preset name; nil uses `opts.default` or `'studio'`.
---@param opts table|nil Options for `M.preset`, `variant`, `extra_buses`,
---   `values` (keyed by stable slider id) and `ids` (stable id per slot key).
---@return table|nil Result `{ lines, sends, mix_names, slots, name, buses }`, or nil.
---@return string|nil Error message when the preset or variant is invalid.
function M.generate(lines, name, opts)
  local variant = type(opts) == 'table' and opts.variant or nil
  if variant ~= nil and variant ~= 'static' and variant ~= 'sliders' then
    return nil, 'mixer variant must be static or sliders'
  end
  local resolved, preset, err = M.preset(name, opts)
  if not preset then
    return nil, err
  end
  local extra = type(opts) == 'table' and opts.extra_buses or nil
  preset = merge_extra_buses(preset, extra, lines)
  local valid, valid_err = M.validate_preset(preset)
  if not valid then
    return nil, valid_err
  end
  local values = type(opts) == 'table' and opts.values or nil
  local ids = type(opts) == 'table' and opts.ids or nil
  local block, send_count, mix_names, slots =
    build_block(lines, resolved, preset, variant, values, ids)
  return { lines = block, sends = send_count, mix_names = mix_names,
    slots = slots, name = resolved, buses = #preset.buses }, nil
end

--- Apply, refresh, restore or remove one mixer preset in a Strudel buffer.
---
--- Replaces the marker-delimited block and rewrites `arrange` section entries
--- to reference the generated mix patterns in one undo step; never evaluates,
--- writes files or mutates instrument bindings. A nil `name` refreshes the
--- active block's preset and variant, restores the remembered setting when one
--- exists, or falls back to `opts.default`. Removing a block restores the
--- original arrange lines and remembers the preset, variant and live bus
--- slider values.
---@param bufnr bufnr Target buffer.
---@param name string|nil Preset name, `'off'` to remove, or nil to refresh/restore.
---@param opts table|nil Options passed to `M.preset` plus `variant` (`'static'`
---   or `'sliders'`) and `capture_literals` (read static parent-method values).
---@return table|nil Result `{ applied, name, variant, buses, sends }`, or nil on error.
---@return string|nil Error message.
function M.apply(bufnr, name, opts)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil, 'invalid mixer buffer'
  end
  local variant = type(opts) == 'table' and opts.variant or nil
  if variant ~= nil and variant ~= 'static' and variant ~= 'sliders' then
    return nil, 'mixer variant must be static or sliders'
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local start_row, stop_row = block_bounds(lines)
  local memory = memory_table(bufnr)
  local active_name = start_row
    and lines[start_row + 1]:sub(#M.BEGIN_PREFIX + 1) or nil
  local sliders = require('strdl.slider')
  local stable_by_key = sliders.bind_slots(bufnr,
    start_row and block_slots(lines, start_row, active_name) or {})
  local captured = start_row
    and capture_slider_values(bufnr, lines, start_row, stop_row,
      stable_by_key, active_name,
      type(opts) == 'table' and opts.capture_literals == true)
    or {}
  if name == nil and start_row then
    name = active_name
    if variant == nil then
      variant = block_variant(lines, start_row, stop_row)
    end
  elseif name == nil and memory.active then
    local entry = memory.presets[memory.active]
    name = memory.active
    if variant == nil and entry then
      variant = entry.variant
    end
  end
  if type(name) == 'string' and name:lower() == 'off' then
    if start_row then
      local entry = preset_memory(bufnr, active_name)
      remember(bufnr, active_name, block_variant(lines, start_row, stop_row),
        next(captured) ~= nil and captured or (entry and entry.values))
      local from, to = start_row, stop_row
      if from > 0 and lines[from] == '' then
        from = from - 1
      elseif lines[to + 1] == '' then
        to = to + 1
      end
      vim.api.nvim_buf_set_lines(bufnr, from, to, false, {})
      restore_arrange(bufnr)
    end
    return { applied = false, name = nil, buses = 0, sends = 0,
      remembered = start_row ~= nil }, nil
  end
  local apply_opts = type(opts) == 'table'
    and vim.tbl_extend('force', {}, opts) or {}
  apply_opts.variant = variant
  if apply_opts.extra_buses == nil then
    apply_opts.extra_buses = vim.b[bufnr].strdl_mixer_extra_buses
  end
  local target_name = name or apply_opts.default or 'studio'
  if start_row and active_name and active_name ~= target_name
    and next(captured) ~= nil then
    remember(bufnr, active_name, block_variant(lines, start_row, stop_row),
      captured)
  end
  local entry = preset_memory(bufnr, target_name)
  apply_opts.values = (active_name == target_name and next(captured) ~= nil)
    and captured or (entry and entry.values or {})
  apply_opts.ids = sliders.stable_ids_by_key(bufnr)
  local generated, gen_err = M.generate(lines, name, apply_opts)
  if not generated then
    return nil, gen_err
  end
  local block = generated.lines
  local rel_slots = generated.slots
  local send_count = generated.sends
  local mix_names = generated.mix_names
  local resolved = generated.name
  local arrange_snapshot = remember_arrange(bufnr, lines)
  local unchanged = false
  if start_row then
    local original = vim.list_slice(lines, start_row + 1, stop_row)
    if table.concat(original, '\n') == table.concat(block, '\n') then
      unchanged = true
    else
      vim.api.nvim_buf_set_lines(bufnr, start_row, stop_row, false, block)
    end
  else
    local arrange_row
    for index, line in ipairs(lines) do
      if line == 'arrange(' then
        arrange_row = index - 1
        break
      end
    end
    local replacement = { '' }
    for _, line in ipairs(block) do
      replacement[#replacement + 1] = line
    end
    if arrange_row then
      if arrange_row > 0 and lines[arrange_row] == '' then
        replacement[#replacement + 1] = ''
        vim.api.nvim_buf_set_lines(bufnr, arrange_row - 1, arrange_row, false, replacement)
      else
        vim.api.nvim_buf_set_lines(bufnr, arrange_row, arrange_row, false, replacement)
      end
    else
      replacement[#replacement + 1] = ''
      vim.api.nvim_buf_set_lines(bufnr, #lines, #lines, false, replacement)
    end
  end
  apply_arrange(bufnr, arrange_snapshot, mix_names)
  local current = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local current_start, current_stop = block_bounds(current)
  if current_start then
    local absolute_slots = {}
    for _, slot in ipairs(rel_slots) do
      absolute_slots[#absolute_slots + 1] = {
        row = current_start + slot.row, col = slot.col, key = slot.key,
      }
    end
    sliders.bind_slots(bufnr, absolute_slots)
    sliders.refresh(bufnr)
    if next(apply_opts.values) ~= nil then
      restore_slider_values(bufnr, apply_opts.values)
    end
    local live = sliders.stable_values(bufnr)
    local rendered = variant or block_variant(current, current_start, current_stop)
    remember(bufnr, resolved, rendered,
      next(live) ~= nil and live or apply_opts.values)
    return { applied = true, name = resolved, variant = rendered,
      buses = generated.buses, sends = send_count, unchanged = unchanged }, nil
  end
  return { applied = true, name = resolved, variant = variant or M.DEFAULT_VARIANT,
    buses = generated.buses, sends = send_count, unchanged = unchanged }, nil
end

--- Toggle the global mixer preset for one buffer, remembering its setting.
---
--- Removes the active block while keeping its preset, variant and live bus
--- slider values on the buffer; the next toggle restores that setting.
---@param bufnr bufnr Target buffer.
---@param opts table|nil Options passed to `M.apply`.
---@return table|nil Result `{ applied, name, buses, sends, unchanged }`, or nil.
---@return string|nil Error message.
function M.toggle(bufnr, opts)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil, 'invalid mixer buffer'
  end
  local start_row = block_bounds(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
  if start_row then
    return M.apply(bufnr, 'off', opts)
  end
  return M.apply(bufnr, nil, opts)
end

--- Toggle the static/sliders variant of one mixer preset in a buffer.
---
--- Switches the active or named preset's bus chains between `slider(...)` calls
--- and fixed numeric literals inside the same parent methods. Live tuned
--- slider values (or the last static literal) are carried through stable slot
--- ids so the parent method keeps the last value on either side of the toggle.
---@param bufnr bufnr Target buffer.
---@param name string|nil Preset name; nil uses the active block's preset.
---@param opts table|nil Options passed to `M.apply` (`default`, `file`, ...).
---@return table|nil Result from `M.apply` plus the rendered `variant`, or nil.
---@return string|nil Error message.
function M.toggle_variant(bufnr, name, opts)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil, 'invalid mixer buffer'
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local start_row, stop_row = block_bounds(lines)
  local active_name = start_row
    and lines[start_row + 1]:sub(#M.BEGIN_PREFIX + 1) or nil
  local target = type(name) == 'string' and name ~= '' and name
    or active_name or (type(opts) == 'table' and opts.default) or 'studio'
  local remembered = preset_memory(bufnr, target)
  local current = active_name == target and start_row
    and block_variant(lines, start_row, stop_row)
    or (remembered and remembered.variant) or M.DEFAULT_VARIANT
  local next_variant = current == 'sliders' and 'static' or 'sliders'
  local apply_opts = type(opts) == 'table'
    and vim.tbl_extend('force', {}, opts) or {}
  apply_opts.variant = next_variant
  apply_opts.capture_literals = true
  return M.apply(bufnr, target, apply_opts)
end

--- Add one vetted effect bus to the active mixer, wired to every audio track.
---
--- Applies the default studio mixer first when no block is active, then
--- regenerates the block with the extra bus appended and a 0.25 send from
--- every audio binding. Extra buses are kept in buffer memory across refresh,
--- swap and toggle.
---@param bufnr bufnr Target buffer.
---@param effect string Vetted effect chain name from `strdl.effects`.
---@param opts table|nil Options passed to `M.apply`.
---@return table|nil Result with `applied`, `name`, `buses`, `sends`, `effect`, `bus_id`.
---@return string|nil Error message.
function M.add_bus(bufnr, effect, opts)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil, 'invalid mixer buffer'
  end
  if type(effect) ~= 'string' or not effects.get(effect) then
    return nil, 'unknown mixer effect: ' .. tostring(effect)
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local start_row, stop_row = block_bounds(lines)
  local bus_count = 0
  if start_row then
    for row = start_row + 1, stop_row - 1 do
      if lines[row]:match('^s%("bus"%)%.n%(%d+%)') then
        bus_count = bus_count + 1
      end
    end
  end
  if bus_count >= M.MAX_BUSES then
    return nil, 'mixer bus cap reached (' .. M.MAX_BUSES .. ')'
  end
  local active_name = start_row
    and lines[start_row + 1]:sub(#M.BEGIN_PREFIX + 1) or nil
  local apply_opts = type(opts) == 'table'
    and vim.tbl_extend('force', {}, opts) or {}
  if not start_row then
    local _, apply_err = M.apply(bufnr, active_name or apply_opts.default,
      apply_opts)
    if apply_err then return nil, apply_err end
  else
    apply_opts.variant = apply_opts.variant
      or block_variant(lines, start_row, stop_row)
  end
  local next_extra = {}
  for _, item in ipairs(vim.b[bufnr].strdl_mixer_extra_buses or {}) do
    next_extra[#next_extra + 1] = item
  end
  next_extra[#next_extra + 1] = effect
  apply_opts.extra_buses = next_extra
  local result, apply_err = M.apply(bufnr, active_name, apply_opts)
  if not result then return nil, apply_err end
  vim.b[bufnr].strdl_mixer_extra_buses = next_extra
  result.effect = effect
  result.bus_id = result.buses
  return result, nil
end

--- Report the active mixer block for one buffer.
---@param bufnr bufnr Target buffer.
---@return table Status with `active`, `preset`, `buses` and `sends`.
function M.status(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return { active = false, preset = nil, buses = 0, sends = 0 }
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local start_row, stop_row = block_bounds(lines)
  if not start_row then
    return { active = false, preset = nil, buses = 0, sends = 0 }
  end
  local preset = lines[start_row + 1]:sub(#M.BEGIN_PREFIX + 1)
  local sends, buses = 0, 0
  for row = start_row + 1, stop_row - 1 do
    if lines[row]:match('^s%("bus"%)%.n%(%d+%)') then
      buses = buses + 1
    elseif lines[row]:match('%.bus%(%d+%)%.busgain%(') then
      sends = sends + 1
    end
  end
  return { active = true, preset = preset, buses = buses, sends = sends }
end

return M
