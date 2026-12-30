--- Global mixer presets over upstream Strudel audio buses (ADR-0094).
--
-- Preset bus names map to numeric bus ids used by `Pattern#bus`, `busgain`
-- and `dry`, while each bus chain renders once via `s("bus").n(id)<chain>`.
-- Chains resolve only through the vetted `strdl.effects` library; preset
-- JSON never supplies arbitrary code. Mixer blocks are marker-delimited and
-- replaced in one undo step without evaluating or mutating source bindings.
---@module 'strdl.mixer'

local M = {}

local effects = require('strdl.effects')

M.BEGIN_PREFIX = '// @strdl mixer: begin '
M.END_MARK = '// @strdl mixer: end'
M.MAX_BUSES = 4
M.MAX_INSTRUMENTS = 8
M.MAX_SENDS = 32
M.MAX_PRESETS = 16
M.MAX_FILE_BYTES = 65536
M.MAX_BLOCK_LINES = 48

local BUILTIN = {
  studio = {
    buses = {
      { name = 'delay', chain = 'dub' },
      { name = 'hall', chain = 'space' },
    },
    sends = {
      intro = { delay = 0.2, hall = 0.15 },
      verse = { delay = 0.15, hall = 0.25 },
      chorus = { delay = 0.25, hall = 0.3 },
      outro = { hall = 0.2 },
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
---@return string Compact decimal literal.
---@private
local function fmt(value)
  return string.format('%.3g', value)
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

--- Map live slider values in a mixer block by stable positional keys.
---@param bufnr bufnr Target buffer.
---@param lines string[] Buffer lines.
---@param start_row number Zero-based first row of the block.
---@param stop_row number Exclusive zero-based last row of the block.
---@return table<string,number> Saved values keyed by stable slider position.
---@private
local function capture_slider_values(bufnr, lines, start_row, stop_row)
  local sliders = require('strdl.slider')
  local descriptors = sliders.refresh(bufnr)
  local live = sliders.live_values(bufnr)
  local out = {}
  for id, key in pairs(slider_keys(lines, start_row, stop_row, descriptors)) do
    if live[id] then
      out[key] = live[id]
    end
  end
  return out
end

--- Remember the active mixer setting for a buffer.
---@param bufnr bufnr Target buffer.
---@param name string Active preset name.
---@param variant string Rendered variant (`'static'` or `'sliders'`).
---@param values table<string,number>|nil Saved slider values.
---@return nil Nothing; stores the setting in `vim.b[bufnr]`.
---@private
local function remember(bufnr, name, variant, values)
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.b[bufnr].strdl_mixer_memory = {
      preset = name, variant = variant, values = values or {},
    }
  end
end

--- Restore saved slider values onto the current mixer block.
---@param bufnr bufnr Target buffer.
---@param values table<string,number>|nil Saved values keyed by slider position.
---@return number Count of restored sliders.
---@private
local function restore_slider_values(bufnr, values)
  if type(values) ~= 'table' or next(values) == nil then return 0 end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local start_row, stop_row = block_bounds(lines)
  if not start_row then return 0 end
  local sliders = require('strdl.slider')
  local descriptors = sliders.refresh(bufnr)
  local targets = {}
  for id, key in pairs(slider_keys(lines, start_row, stop_row, descriptors)) do
    if values[key] then
      targets[id] = values[key]
    end
  end
  return sliders.restore_values(bufnr, targets)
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
    local section_lines = {}
    for row = first, last do
      section_lines[#section_lines + 1] = lines[row]
    end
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
  local snapshot = vim.b[bufnr].strdl_mixer_arrange
  if not snapshot then return end
  local current = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local first, last = arrange_bounds(current)
  if first and #snapshot.lines == (last - first + 1) then
    vim.cmd('silent! undojoin')
    vim.api.nvim_buf_set_lines(bufnr, first - 1, last, false, snapshot.lines)
  end
  vim.b[bufnr].strdl_mixer_arrange = nil
end

--- Build the marker-delimited mixer lines for one validated preset.
---
--- Each sent instrument gets a `const <name>Mix = stack(...)` definition with
--- its dry-compensated stem and one `.bus(id)` stem per nonzero send in buffer
--- declaration order; `arrange` entries reference those definitions instead of
--- playing top-level stems. One `s("bus").n(id)<chain>` per bus renders once.
--- The `sliders` variant replaces dry and send numeric levels with bounded
--- `slider(...)` calls while keeping `.dry(0)` fixed.
---@param lines string[] Existing buffer lines for binding discovery.
---@param name string Preset name for the begin marker.
---@param preset table Validated preset.
---@param variant string|nil `'static'` or `'sliders'`; nil uses each bus's variant.
---@return string[] Generated block lines.
---@return number Number of send stems emitted.
---@return table<string,string> Mix pattern name per instrument.
---@private
local function build_block(lines, name, preset, variant)
  local declared = {}
  local bound = {}
  local block_start, block_stop = block_bounds(lines)
  for index, line in ipairs(lines) do
    if not (block_start and index - 1 >= block_start and index < block_stop) then
      local var = line:match('^const ([%w_]+) = ')
        or line:match('^let ([%w_]+) = ')
      if var and not bound[var] then
        bound[var] = true
        declared[#declared + 1] = var
      end
    end
  end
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
  local function level_expr(value)
    if variant == 'sliders' then
      return 'slider(' .. fmt(value) .. ', 0, 1, 0.05)'
    end
    return fmt(value)
  end
  for _, instrument in ipairs(declared) do
    if preset.sends[instrument] then
      local total, active = 0, {}
      for _, bus in ipairs(preset.buses) do
        local level = tonumber(preset.sends[instrument][bus.name])
        if level and level > 0 then
          total = total + level
          active[#active + 1] = { id = bus_ids[bus.name], level = level }
          send_count = send_count + 1
        end
      end
      if #active > 0 then
        local stems = {}
        local dry = math.max(0, 1 - total)
        if dry > 0 then
          stems[#stems + 1] = '  ' .. instrument .. '.gain(' .. level_expr(dry) .. ')'
        end
        for _, send in ipairs(active) do
          stems[#stems + 1] = string.format('  %s.bus(%d).busgain(%s).dry(0)',
            instrument, send.id, level_expr(send.level))
        end
        local mix_var = instrument .. 'Mix'
        local suffix = 2
        while bound[mix_var] do
          mix_var = instrument .. 'Mix' .. tostring(suffix)
          suffix = suffix + 1
        end
        bound[mix_var] = true
        mix_names[instrument] = mix_var
        out[#out + 1] = 'const ' .. mix_var .. ' = stack('
        for index, stem in ipairs(stems) do
          out[#out + 1] = stem .. (index < #stems and ',' or '')
        end
        out[#out + 1] = ')'
      end
    end
  end
  for index, bus in ipairs(preset.buses) do
    local use_sliders = variant == 'sliders'
      or (variant == nil and bus.variant == 'sliders')
    local chain = effects.chain(bus.chain, use_sliders)
    if chain then
      out[#out + 1] = 's("bus").n(' .. tostring(index) .. ')' .. chain
    end
  end
  out[#out + 1] = M.END_MARK
  return out, send_count, mix_names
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
---   or `'sliders'`).
---@return table|nil Result `{ applied, name, buses, sends }`, or nil on error.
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
  local memory = vim.b[bufnr].strdl_mixer_memory
  local restoring = false
  if name == nil and start_row then
    name = lines[start_row + 1]:sub(#M.BEGIN_PREFIX + 1)
    if variant == nil then
      variant = block_variant(lines, start_row, stop_row)
    end
  elseif name == nil and memory and memory.preset then
    name = memory.preset
    restoring = true
    if variant == nil then
      variant = memory.variant
    end
  end
  if type(name) == 'string' and name:lower() == 'off' then
    if start_row then
      remember(bufnr, lines[start_row + 1]:sub(#M.BEGIN_PREFIX + 1),
        block_variant(lines, start_row, stop_row),
        capture_slider_values(bufnr, lines, start_row, stop_row))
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
  local resolved, preset, err = M.preset(name, opts)
  if not preset then
    return nil, err
  end
  local block, send_count, mix_names = build_block(lines, resolved, preset, variant)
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
  if restoring and memory then
    restore_slider_values(bufnr, memory.values)
  end
  local current = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local current_start, current_stop = block_bounds(current)
  if current_start then
    remember(bufnr, resolved, variant or block_variant(current, current_start, current_stop),
      capture_slider_values(bufnr, current, current_start, current_stop))
  end
  return { applied = true, name = resolved, buses = #preset.buses,
    sends = send_count, unchanged = unchanged }, nil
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
