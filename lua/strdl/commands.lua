--- User-command layer for strdl.nvim.
--
-- Registers every `:Strdl*` command as a thin wrapper that parses arguments
-- and proxies to the corresponding `strdl.api` function. Commands never
-- duplicate API logic; failures and results are surfaced through
-- `strdl.notify` non-modal notifications.
---@module 'strdl.commands'

local M = {}

local notify = require('strdl.notify')

local SCOPES = { 'auto', 'buffer', 'node', 'line', 'selection', 'mini' }

--- Maximum number of lookup rows shown in a notification.
local MCP_MAX_ROWS = 10

--- String-valued MCP lookup filters accepted by `:StrdlMcpLookup`.
local MCP_LOOKUP_FILTERS = { entity_type = true, category = true, package = true, tag = true }

--- Bounds for the `:StrdlMcpDoc` float.
local MCP_DOC_MAX_LINES = 200
local MCP_DOC_LINE_WIDTH = 120
local MCP_DOC_MAX_URI_BYTES = 512

--- Define a user command only when it does not already exist.
--
-- Guards with `nvim_get_commands` so an existing user or plugin command is
-- never overwritten.
---@param name string Command name, e.g. `StrdlEval`.
---@param callback callback Command implementation.
---@param opts table nvim_create_user_command options (`nargs`, `desc`, `complete`).
---@return nil
---@note Existing commands are left untouched.
---@private
local function define(name, callback, opts)
  if vim.api.nvim_get_commands({})[name] == nil then
    vim.api.nvim_create_user_command(name, callback, opts)
  end
end

--- Report an error table's message as a warning, when present.
---@param err table|nil Error carrying an optional `message` field.
---@return nil
---@private
local function notify_error(err)
  if not err then
    return
  end
  local message = (type(err) == 'table' and (err.message or err.code)) or tostring(err)
  if message ~= '' then
    notify.safe(message, vim.log.levels.WARN, { title = 'strdl.nvim' })
  end
end

--- Format MCP lookup hits into bounded notification lines.
---@param result table Structured lookup result from `strdl.mcp.lookup`.
---@return string[] Lines suitable for `table.concat`.
---@private
local function mcp_lookup_lines(result)
  local hits = type(result.results) == 'table' and result.results or {}
  local shown = math.min(#hits, MCP_MAX_ROWS)
  local lines = {
    'MCP lookup: ' .. tostring(result.query or '') .. ' ('
      .. tostring(result.returned or #hits) .. ' hits, '
      .. tostring(result.source or 'unknown') .. ')',
  }
  for index = 1, shown do
    local hit = hits[index]
    lines[#lines + 1] = '  ' .. tostring(hit.id) .. ' | ' .. tostring(hit.name)
      .. ' | ' .. tostring(hit.entity_type) .. ' | score ' .. tostring(hit.score)
      .. ' | ' .. tostring(hit.verification)
      .. (hit.summary and (' | ' .. tostring(hit.summary)) or '')
  end
  if #hits > shown then
    lines[#lines + 1] = '  ... ' .. tostring(#hits - shown) .. ' more (use the Lua API)'
  end
  return lines
end

--- Format an MCP inspect outcome into bounded notification lines.
---@param result table Structured parse outcome from `strdl.mcp.inspect`.
---@return string[] Lines suitable for `table.concat`.
---@private
local function mcp_inspect_lines(result)
  local root = type(result.root) == 'table' and result.root or {}
  local diagnostics = type(result.diagnostics) == 'table' and result.diagnostics or {}
  local coverage = type(result.coverage) == 'table' and result.coverage or {}
  local mini = type(result.mini_notation) == 'table' and result.mini_notation or {}
  local children = type(root.children) == 'table' and root.children or {}
  local errors = 0
  for _, diagnostic in ipairs(diagnostics) do
    if diagnostic.severity == 'error' then
      errors = errors + 1
    end
  end
  return {
    'MCP inspect: root ' .. tostring(root.kind) .. ', truncated '
      .. tostring(result.truncated == true),
    '  children: ' .. tostring(#children) .. ', mini notation: ' .. tostring(#mini),
    '  diagnostics: ' .. tostring(#diagnostics) .. ' (errors ' .. tostring(errors) .. ')',
    '  coverage: ' .. tostring(coverage.grammar or 'unknown') .. ' '
      .. tostring(coverage.grammar_version or '') .. ' / parser '
      .. tostring(coverage.parser_version or ''),
  }
end

--- Append prose wrapped to a fixed display width.
---@param lines string[] Output accumulator.
---@param text string Prose to wrap.
---@param width number Maximum display width per added line.
---@return nil Nothing; `lines` is mutated in place.
---@private
local function append_wrapped(lines, text, width)
  local current = ''
  for word in tostring(text):gmatch('%S+') do
    if current == '' then
      current = word
    elseif vim.fn.strdisplaywidth(current) + 1 + vim.fn.strdisplaywidth(word) <= width then
      current = current .. ' ' .. word
    else
      lines[#lines + 1] = current
      current = word
    end
  end
  if current ~= '' then
    lines[#lines + 1] = current
  end
end

--- Return trimmed prose only for string values, ignoring JSON null (`vim.NIL`).
---@param value any Candidate value from a decoded MCP document.
---@return string Trimmed text, or '' when the value is not a string.
---@private
local function safe_text(value)
  return type(value) == 'string' and vim.trim(value) or ''
end

--- Format one MCP document into bounded, readable lines with attribution.
---@param result table Parsed result from `strdl.mcp.doc`.
---@return string[] Lines suitable for a documentation float.
---@private
local function mcp_doc_lines(result)
  local entry = type(result.entry) == 'table' and result.entry or {}
  local details = type(entry.details) == 'table' and entry.details or {}
  local title = safe_text(entry.name)
  if title == '' then title = safe_text(entry.id) end
  if title == '' then title = 'MCP document' end
  local entity_id = safe_text(entry.id)
  if entity_id == '' then entity_id = '-' end
  local entity_type = safe_text(entry.entity_type)
  if entity_type == '' then entity_type = '-' end
  local lines = {
    '# ' .. title,
    '',
    'Source: ' .. safe_text(result.uri),
    'Entity: ' .. entity_id .. ' (' .. entity_type .. ')',
  }
  local description = safe_text(entry.description)
  if description == '' then description = safe_text(details.description) end
  if description ~= '' then
    lines[#lines + 1] = ''
    append_wrapped(lines, description, MCP_DOC_LINE_WIDTH)
  end
  local detail = safe_text(details.detail)
  if detail ~= '' and detail ~= description then
    lines[#lines + 1] = ''
    append_wrapped(lines, detail, MCP_DOC_LINE_WIDTH)
  end
  local examples = type(details.examples) == 'table' and details.examples or {}
  for index = 1, math.min(#examples, 5) do
    local example = examples[index]
    local code = safe_text(type(example) == 'table'
      and (example.code or example.source) or example)
    if code ~= '' then
      lines[#lines + 1] = ''
      lines[#lines + 1] = '## Example ' .. tostring(index)
      for _, line in ipairs(vim.split(code, '\n', { trim = false })) do
        lines[#lines + 1] = line
      end
    end
  end
  local sources = type(details.sources) == 'table' and details.sources
    or (type(entry.sources) == 'table' and entry.sources or {})
  local names = {}
  for index = 1, math.min(#sources, 10) do
    local source = sources[index]
    local name = type(source) == 'table'
      and safe_text(source.source_id) ~= '' and safe_text(source.source_id)
      or (type(source) == 'table' and safe_text(source.name) or safe_text(source))
    if name ~= '' then
      names[#names + 1] = name
    end
  end
  if #names > 0 then
    lines[#lines + 1] = ''
    lines[#lines + 1] = 'Sources: ' .. table.concat(names, ', ')
  end
  local attribution = safe_text(details.attribution)
  if attribution ~= '' then
    lines[#lines + 1] = 'Attribution: ' .. attribution
  end
  if #lines > MCP_DOC_MAX_LINES then
    local trimmed = vim.list_slice(lines, 1, MCP_DOC_MAX_LINES)
    trimmed[#trimmed + 1] = '... truncated (use the Lua API for the full document)'
    return trimmed
  end
  return lines
end

--- Open a read-only, number-free float for a full MCP document.
---@param lines string[] Bounded document lines.
---@return number Window id of the created float.
---@private
local function open_mcp_doc_float(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].modifiable = false
  vim.bo[bufnr].filetype = 'markdown'
  local width = math.min(MCP_DOC_LINE_WIDTH + 2, math.max(40, vim.o.columns - 8))
  local height = math.min(#lines, math.max(8, vim.o.lines - 6))
  local winid = vim.api.nvim_open_win(bufnr, true, {
    relative = 'editor',
    row = 2,
    col = math.max(0, math.floor((vim.o.columns - width) / 2)),
    width = width,
    height = height,
    border = 'rounded',
    style = 'minimal',
    focusable = true,
    title = ' StrdlMcpDoc ',
  })
  vim.wo[winid].number = false
  vim.wo[winid].relativenumber = false
  vim.wo[winid].statuscolumn = ''
  vim.wo[winid].signcolumn = 'no'
  vim.wo[winid].wrap = true
  vim.wo[winid].linebreak = true
  for _, key in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', key, function()
      if vim.api.nvim_win_is_valid(winid) then
        vim.api.nvim_win_close(winid, true)
      end
    end, { buffer = bufnr, silent = true, nowait = true, desc = 'Close StrdlMcpDoc' })
  end
  return winid
end

--- Parse `:StrdlMcpDoc` arguments into an entity id or resource URI.
---@param args table Command arguments from `fargs`.
---@return string|nil Entity id or URI, or nil on bad input.
---@return table|nil Error table for malformed arguments.
---@private
local function parse_mcp_doc(args)
  local value = vim.trim(args.args)
  if value == '' or #value > MCP_DOC_MAX_URI_BYTES then
    return nil, {
      code = 'invalid_params',
      message = 'expected one guide id or strudel:// URI (max '
        .. MCP_DOC_MAX_URI_BYTES .. ' bytes)',
      retryable = false,
    }
  end
  return value, nil
end

--- Parse `:StrdlMcpLookup` arguments into MCP lookup options.
---@param args table Command arguments from `fargs`.
---@return table|nil Lookup options with a `query` field, or nil on bad input.
---@return table|nil Error table for malformed arguments.
---@private
local function parse_mcp_lookup(args)
  local parts = vim.split(args.args, '%s+', { trim = true })
  local opts = { query = parts[1] or '' }
  for index = 2, #parts do
    local key, value = parts[index]:match('^([%w_]+)=(.*)$')
    local invalid = not key or (key ~= 'limit' and not MCP_LOOKUP_FILTERS[key]) or value == ''
    if invalid then
      return nil, {
        code = 'invalid_params',
        message = 'invalid MCP lookup argument: ' .. parts[index],
        retryable = false,
      }
    end
    if key == 'limit' then
      opts.limit = tonumber(value) or value
    else
      opts[key] = value
    end
  end
  return opts, nil
end

--- Format a performance snapshot into human-readable lines.
--
-- Renders budgets, counters, samples and observed state for `:StrdlPerf`.
-- Missing counters fall back to zero.
---@param perf table Snapshot from `strdl.api.perf()`.
---@return string[] Lines suitable for `table.concat`.
---@private
local function perf_lines(perf)
  local budgets = perf.budgets or {}
  local counters = perf.counters or {}
  --- Read a numeric counter or return a fallback.
  ---@param key string Counter name.
  ---@param fallback any Value returned when the counter is not a number.
  ---@return number|any The counter value or `fallback`.
  ---@private
  local function value(key, fallback)
    return type(counters[key]) == 'number' and counters[key] or fallback
  end
  --- Read a numeric field from a grouped counter table.
  ---@param group string Counter group name.
  ---@param key string Field name inside the group.
  ---@return number The field value, or 0 when missing or non-numeric.
  ---@private
  local function nested(group, key)
    local entry = counters[group]
    return type(entry) == 'table' and type(entry[key]) == 'number' and entry[key] or 0
  end

  return {
    'strdl.nvim performance',
    '  eval budget: ' .. tostring(budgets.eval_ms) .. 'ms',
    '  frame budget: ' .. tostring(budgets.frame_ms) .. 'ms',
    '  metrics tracking: ' .. tostring(budgets.track_metrics),
    '  history: ' .. tostring(value('history', 0)) .. ' logs: ' .. tostring(value('logs', 0)),
    '  eval: triggered=' .. tostring(nested('eval', 'triggered'))
      .. ' completed=' .. tostring(nested('eval', 'completed'))
      .. ' cancelled=' .. tostring(nested('eval', 'cancelled'))
      .. ' avg_ms=' .. string.format('%.2f', nested('eval', 'avg_ms'))
      .. ' max_ms=' .. string.format('%.2f', nested('eval', 'max_ms'))
      .. ' budget_exceeded=' .. tostring(nested('eval', 'budget_exceeded')),
    '  frames: queued=' .. tostring(nested('frame', 'queued'))
      .. ' dropped=' .. tostring(nested('frame', 'dropped'))
      .. ' invalid=' .. tostring(nested('frame', 'invalid'))
      .. ' avg_ms=' .. string.format('%.2f', nested('frame', 'avg_ms'))
      .. ' max_ms=' .. string.format('%.2f', nested('frame', 'max_ms'))
      .. ' budget_exceeded=' .. tostring(nested('frame', 'budget_exceeded')),
    '  events: received=' .. tostring(nested('events', 'received'))
      .. ' dispatched=' .. tostring(nested('events', 'dispatched'))
      .. ' dropped=' .. tostring(nested('events', 'dropped')),
    '  controls: queued=' .. tostring(nested('controls', 'queued'))
      .. ' executed=' .. tostring(nested('controls', 'executed')),
    '  samples: eval=' .. tostring((perf.samples or {}).eval or 0)
      .. ' frame=' .. tostring((perf.samples or {}).frame or 0)
      .. ' events=' .. tostring((perf.samples or {}).events or 0),
    '  observed: event_depth=' .. tostring((perf.observed or {}).event_queue_depth or 0)
      .. ' control_depth=' .. tostring((perf.observed or {}).control_queue_depth or 0)
      .. ' auto_eval=' .. tostring((perf.observed or {}).auto_eval == true),
  }
end

--- Register all Strdl user commands.
--
-- Each command is a thin proxy over the supplied `strdl.api` module: argument
-- parsing happens here while behaviour stays in the API. Some commands add
-- completion for scopes, diagnostics actions, visual actions and export
-- targets, and surface errors or results through `strdl.notify`.
---@param api table The `strdl.api` module used for proxied calls.
---@return nil
---@note Re-running setup never overwrites existing commands.
function M.setup(api)
  --- Show the command and API overview.
  ---@note Proxies `api.overview()` with no arguments.
  define('Strdl', function()
    api.overview()
  end, { nargs = 0, desc = 'Show strdl.nvim command and API overview' })

  --- Show buffer, parser, LSP, runtime and visual state.
  ---@note Proxies `api.show_info()` with no arguments.
  define('StrdlInfo', function()
    api.show_info()
  end, { nargs = 0, desc = 'Show strdl.nvim buffer, parser, LSP, runtime, and visual state' })

  --- Open a fresh unnamed Strudel buffer aimed at the Strudel Vault.
  ---@note Proxies `api.new_buffer()` with no arguments.
  define('StrdlNew', function()
    api.new_buffer()
  end, { nargs = 0, desc = 'Open a new unnamed Strudel buffer in the Strudel Vault' })

  --- Insert or update the `@strdl` metadata header in the current buffer.
  ---@note Proxies `api.metadata()` with no arguments.
  define('StrdlMetadata', function()
    api.metadata()
  end, { nargs = 0, desc = 'Add or update the @strdl metadata header in this Strudel buffer' })

  --- Insert a key/tempo-aware song-structure scaffold in the current buffer.
  ---@note Proxies `api.scaffold()` with no arguments.
  define('StrdlScaffold', function()
    api.scaffold()
  end, { nargs = 0, desc = 'Insert an intro/verse/chorus/outro scaffold in this Strudel buffer' })

  --- Prompt for key, tempo, meter, instruments and layers before inserting.
  ---@note Proxies `api.scaffold_wizard()`.
  define('StrdlScaffoldWizard', function()
    api.scaffold_wizard()
  end, { nargs = 0, desc = 'Configure and insert a Strudel song scaffold with Neovim prompts' })

  --- Retune an existing Strudel scaffold without editing its motifs.
  ---@note Proxies `api.scaffold_wizard({ mode = 'retune' })`.
  define('StrdlScaffoldRetune', function()
    api.scaffold_wizard({ mode = 'retune' })
  end, { nargs = 0, desc = 'Retune key and tempo of the current Strudel scaffold' })

  --- Set only the scaffold tempo constant without prompts.
  ---@note Proxies `api.scaffold_tempo(args)`.
  define('StrdlScaffoldTempo', function(args)
    api.scaffold_tempo(args)
  end, { nargs = 1, desc = 'Set only the scaffold BPM constant without prompts' })

  --- Mute, unmute or toggle one optional scaffold layer without prompts.
  ---@note Proxies `api.scaffold_layer(...)`.
  define('StrdlScaffoldLayer', function(args)
    local parts = vim.split(args.args, '%s+')
    api.scaffold_layer(parts[1], parts[2])
  end, { nargs = '+', desc = 'Toggle a scaffold layer: drums, bass, synth, counter, chords or all' })

  --- Cycle the scaffold harmony progression formula in place.
  ---@note Proxies `api.scaffold_harmony()`.
  define('StrdlScaffoldHarmony', function()
    api.scaffold_harmony()
  end, { nargs = 0, desc = 'Cycle the scaffold chord progression formula without prompts' })

  --- Apply or toggle a vetted effect chain on the instrument under the cursor.
  ---@note With no arguments opens the fuzzy effect picker; `<Tab>` toggles
  --   between static and slider variants with a live line preview.
  define('StrdlEffect', function(args)
    local effects = require('strdl.effects')
    local parts = vim.split(args.args, '%s+', { trimempty = true })
    local name = parts[1]
    local variant = parts[2]
    if variant ~= nil and variant ~= 'static' and variant ~= 'sliders' then
      notify_error({ message = 'effect variant must be static or sliders' })
      return
    end
    local use_sliders = variant ~= 'static'
    if not name then
      local effects_apply = require('strdl.effects_apply')
      local picker = require('strdl.scaffold_picker')
      local choices = {}
      for _, effect_name in ipairs(effects.names()) do
        choices[#choices + 1] = { label = effect_name, value = effect_name }
      end
      choices[#choices + 1] = { label = 'clear', value = 'clear' }
      local bufnr = vim.api.nvim_get_current_buf()
      picker.open({
        title = ' Strdl effect chain (Tab: sliders/static) ',
        choices = choices,
        preview = function(choice)
          return effects_apply.preview(bufnr, choice, use_sliders)
        end,
        on_toggle = function()
          use_sliders = not use_sliders
        end,
        on_choice = function(choice)
          local result, err = api.apply_effect(choice, use_sliders)
          if err then
            return
          end
          if result.applied then
            local tag = effects.tag(result.name, result.variant)
            notify.safe('strdl.nvim effect: ' .. (tag or result.name),
              vim.log.levels.INFO, { title = 'strdl.nvim' })
          else
            notify.safe('strdl.nvim effect: removed ' .. (result.name or 'effect'),
              vim.log.levels.INFO, { title = 'strdl.nvim' })
          end
        end,
        on_cancel = function() end,
      })
      return
    end
    local result, err = api.apply_effect(name, use_sliders)
    if err then
      return
    end
    if result.applied then
      notify.safe('strdl.nvim effect: ' .. (effects.tag(result.name, result.variant)
        or result.name), vim.log.levels.INFO, { title = 'strdl.nvim' })
    else
      notify.safe('strdl.nvim effect: removed ' .. (result.name or 'effect'),
        vim.log.levels.INFO, { title = 'strdl.nvim' })
    end
  end, {
    nargs = '*',
    desc = 'Apply or toggle a vetted effect chain on the instrument under the cursor',
    complete = function(arg_lead, cmd_line, _cursor_pos)
      local parts = vim.split(cmd_line, '%s+', { trimempty = true })
      local options = {}
      if #parts <= 2 then
        for _, name in ipairs(require('strdl.effects').names()) do
          options[#options + 1] = name
        end
        options[#options + 1] = 'clear'
      else
        options = { 'static', 'sliders' }
      end
      return vim.tbl_filter(function(item)
        return item:sub(1, #arg_lead) == arg_lead
      end, options)
    end,
  })

  --- Apply, refresh, toggle, swap or remove a global mixer preset (ADR-0094).
  ---
  --- `<preset> toggle` switches that preset's sliders/static variant while
  --- keeping the last value in the parent method; bare `toggle` removes or
  --- restores the block. Every successful edit evaluates the buffer.
  ---@note Proxies `api.mixer`, `api.mixer_toggle`, `api.mixer_toggle_variant`.
  define('StrdlMixer', function(args)
    local parts = vim.split(args.args, '%s+', { trimempty = true })
    local name = parts[1]
    local variant = parts[2]
    if variant ~= nil and variant ~= 'static' and variant ~= 'sliders'
      and variant ~= 'toggle' then
      notify_error({ message = 'mixer variant must be static, sliders or toggle' })
      return
    end
    if name == 'toggle' and variant == 'toggle' then
      notify_error({ message = 'mixer toggle takes no toggle variant' })
      return
    end
    local result, err
    if name == 'toggle' then
      result, err = api.mixer_toggle(variant)
    elseif variant == 'toggle' then
      result, err = api.mixer_toggle_variant(name)
    else
      result, err = api.mixer(name, variant)
    end
    if err then
      notify_error(err)
      return
    end
    local message = result.applied
      and ('strdl.nvim mixer: ' .. tostring(result.name) .. ' ('
        .. result.buses .. ' buses, ' .. result.sends .. ' sends'
        .. (result.variant ~= 'static' and ', sliders' or ', static') .. ')')
      or 'strdl.nvim mixer: removed (setting remembered)'
    require('strdl.notify').safe(message, vim.log.levels.INFO,
      { title = 'strdl.nvim' })
    api.eval({ scope = 'buffer', bufnr = vim.api.nvim_get_current_buf() },
      notify_error)
  end, {
    nargs = '*',
    desc = 'Apply, refresh, toggle, swap or remove a global mixer preset',
    complete = function(arg_lead, cmd_line, _cursor_pos)
      local parts = vim.split(cmd_line, '%s+', { trimempty = true })
      local options = {}
      local at_second = #parts >= 3
        or (#parts == 2 and cmd_line:match('%s$') ~= nil)
      if at_second then
        options = { 'static', 'sliders', 'toggle' }
      else
        options = require('strdl.mixer').names()
        options[#options + 1] = 'off'
        options[#options + 1] = 'toggle'
      end
      return vim.tbl_filter(function(item)
        return item:sub(1, #arg_lead) == arg_lead
      end, options)
    end,
  })

  --- Add one vetted effect bus to the active global mixer (ADR-0095).
  ---@note With no argument opens the fuzzy effect picker.
  define('StrdlMixerBus', function(args)
    local effect = args.args ~= '' and args.args or nil
    local effects = require('strdl.effects')
    --- Report one added bus through a non-modal notification.
    ---@param result table Result from `api.mixer_bus`.
    ---@private
    local function report(result)
      notify.safe('strdl.nvim mixer bus: ' .. tostring(result.bus_id) .. ' ('
        .. tostring(result.effect) .. ', ' .. result.sends .. ' sends)',
        vim.log.levels.INFO, { title = 'strdl.nvim' })
    end
    if effect then
      local result, err = api.mixer_bus(effect)
      if err then
        notify_error(err)
        return
      end
      report(result)
      return
    end
    local choices = {}
    for _, name in ipairs(effects.names()) do
      choices[#choices + 1] = { label = name, value = name }
    end
    require('strdl.scaffold_picker').open({
      title = ' Strdl mixer bus (vetted effect chain) ',
      choices = choices,
      preview = function(choice)
        return {
          'Add bus: ' .. choice,
          'Chain: ' .. (effects.chain(choice, false) or ''),
          'Sliders: ' .. (effects.chain(choice, true) or ''),
          'Sends: 0.25 from every track (dry compensated)',
        }
      end,
      on_choice = function(choice)
        local result, err = api.mixer_bus(choice)
        if err then
          notify_error(err)
          return
        end
        report(result)
      end,
      on_cancel = function() end,
    })
  end, {
    nargs = '?',
    desc = 'Add a vetted effect bus wired to every track in the mixer',
    complete = function(arg_lead)
      return vim.tbl_filter(function(item)
        return item:sub(1, #arg_lead) == arg_lead
      end, require('strdl.effects').names())
    end,
  })

  --- Show which arrange section owns a given global cycle.
  ---@note Proxies `api.scaffold_section(args)`.
  define('StrdlScaffoldSection', function(args)
    local explicit = args.args ~= '' and args.args or nil
    local result = api.scaffold_section(explicit)
    if result then
      require('strdl.notify').safe('strdl.nvim scaffold: cycle '
        .. tostring(result.cycle or tonumber(explicit) or 0) .. ' = '
        .. result.section .. ' (' .. result.position + 1 .. '/'
        .. result.cycles .. ' cycles)',
        vim.log.levels.INFO, { title = 'strdl.nvim' })
    else
      require('strdl.notify').safe(
        'strdl.nvim scaffold: no arrange section; pass a cycle or start the runtime',
        vim.log.levels.WARN, { title = 'strdl.nvim' })
    end
  end, { nargs = '?', desc = 'Report the live arrange section or the section for a cycle' })

  --- Toggle the sidebar, switch a section tab, or show a reference word.
  --
  -- A recognized section opens and focuses that tab; other arguments are shown
  -- as a reference word; no argument toggles and focuses the sidebar.
  ---@note Proxies `api.sidebar.open/set_section/focus/show_word/toggle`.
  define('StrdlSidebar', function(args)
    local sections = { patterns = true, sounds = true, reference = true, settings = true, export = true }
    if sections[args.args] then
      api.sidebar.open()
      api.sidebar.set_section(args.args)
      api.sidebar.focus()
    elseif args.args ~= '' then
      api.sidebar.show_word(args.args)
    elseif api.sidebar.toggle() then
      api.sidebar.focus()
    end
  end, { nargs = '?', desc = 'Toggle the sidebar, switch a section tab, or show a reference word popup' })

  --- Search Strudel reference entries.
  ---@note Proxies `api.reference_pick({ filter = args or nil })`.
  define('StrdlReference', function(args)
    api.reference_pick({ filter = args.args ~= '' and args.args or nil })
  end, { nargs = '?', desc = 'Search Strudel reference entries with Telescope or the fallback picker' })

  --- Look up Strudel documentation through the opt-in MCP client.
  --
  -- First token is the query; remaining `key=value` tokens set `limit` and
  -- the `entity_type`, `category`, `package` and `tag` filters.
  ---@note Proxies `api.mcp_lookup(opts, callback)`; errors are notified.
  define('StrdlMcpLookup', function(args)
    local opts, invalid = parse_mcp_lookup(args)
    if invalid then
      notify_error(invalid)
      return
    end
    api.mcp_lookup(opts, function(err, result)
      if err then
        notify_error(err)
        return
      end
      notify.safe(table.concat(mcp_lookup_lines(result), '\n'), vim.log.levels.INFO, {
        title = 'strdl.nvim',
      })
    end)
  end, { nargs = '+', desc = 'Look up Strudel docs via the opt-in MCP client (read-only)' })

  --- Inspect Strudel source through the opt-in MCP client.
  --
  -- The raw argument is the source text; no buffer is read or written.
  ---@note Proxies `api.mcp_inspect({ source }, callback)`; errors are notified.
  define('StrdlMcpInspect', function(args)
    api.mcp_inspect({ source = args.args }, function(err, result)
      if err then
        notify_error(err)
        return
      end
      notify.safe(table.concat(mcp_inspect_lines(result), '\n'), vim.log.levels.INFO, {
        title = 'strdl.nvim',
      })
    end)
  end, { nargs = '+', desc = 'Inspect Strudel source via the opt-in MCP client (read-only)' })

  --- Read a full Strudel guide or entity document via the opt-in MCP client.
  --
  -- Accepts a bare entity id or a `strudel://` resource URI and renders
  -- bounded prose with source and attribution in a read-only float.
  ---@note Proxies `api.mcp_doc(id_or_uri, callback)`; errors are notified.
  define('StrdlMcpDoc', function(args)
    local target, invalid = parse_mcp_doc(args)
    if invalid then
      notify_error(invalid)
      return
    end
    api.mcp_doc(target, function(err, result)
      if err then
        notify_error(err)
        return
      end
      local lines = mcp_doc_lines(result)
      local ok, float_err = pcall(open_mcp_doc_float, lines)
      if not ok then
        notify.safe(table.concat(lines, '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
        notify.safe('strdl.nvim: MCP doc float unavailable: ' .. tostring(float_err),
          vim.log.levels.WARN, { title = 'strdl.nvim' })
      end
    end)
  end, { nargs = 1, desc = 'Read a full Strudel guide/entity doc via the opt-in MCP client' })

  --- Grant an opt-in muted runtime evaluation token for strudel-mcp.
  --
  -- Starts the dedicated muted helper on the configured loopback endpoint;
  -- the token is written to a private grant file and never printed.
  ---@note Proxies `api.mcp_grant_eval()`; failures are notified.
  define('StrdlGrantMcpEval', function()
    local ok, result = api.mcp_grant_eval()
    if not ok then
      notify_error(tostring(result))
      return
    end
    notify.safe('strdl.nvim: muted runtime eval granted until ' ..
      tostring(result.expires_at_ms), vim.log.levels.INFO, { title = 'strdl.nvim' })
  end, { nargs = 0, desc = 'Grant short-lived muted runtime evaluation to strudel-mcp' })

  --- Revoke the active muted runtime evaluation grant.
  ---@note Proxies `api.mcp_revoke_eval()`; failures are notified.
  define('StrdlRevokeMcpEval', function()
    local ok, reason = api.mcp_revoke_eval()
    if not ok then
      notify_error(tostring(reason))
      return
    end
    notify.safe('strdl.nvim: muted runtime eval revoked', vim.log.levels.INFO,
      { title = 'strdl.nvim' })
  end, { nargs = 0, desc = 'Revoke muted runtime evaluation and stop its helper' })

  --- Evaluate a scope in an explicit buffer.
  --
  -- First argument is the scope (defaults to `buffer`); second is an explicit
  -- buffer number (defaults to the current buffer). Scope completion is offered.
  ---@note Proxies `api.eval({ scope, bufnr }, callback)`; errors are notified.
  define('StrdlEval', function(args)
    local parts = vim.split(args.args, '%s+', { trim = true })
    local scope = parts[1] and parts[1] ~= '' and parts[1] or 'buffer'
    local bufnr = tonumber(parts[2]) or vim.api.nvim_get_current_buf()
    api.eval({ scope = scope, bufnr = bufnr }, function(err)
      notify_error(err)
    end)
  end, {
    nargs = '*',
    complete = function()
      return SCOPES
    end,
    desc = 'Evaluate auto/node/line/selection/buffer in an explicit buffer',
  })

  --- Stop the scheduler.
  ---@note Proxies `api.stop()` with no arguments.
  define('StrdlStop', function()
    api.stop(notify_error)
  end, { nargs = 0, desc = 'Stop the scheduler' })

  --- Pause while preserving phase where possible.
  ---@note Proxies `api.pause()` and notifies control failures.
  define('StrdlPause', function()
    api.pause(notify_error)
  end, { nargs = 0, desc = 'Pause while preserving phase where possible' })

  --- Clear named patterns and transforms.
  ---@note Proxies `api.hush()` and notifies control failures.
  define('StrdlHush', function()
    api.hush(notify_error)
  end, { nargs = 0, desc = 'Clear named patterns and transforms' })

  --- Stop, hush and mute immediately.
  ---@note Proxies `api.panic()` and notifies control failures.
  define('StrdlPanic', function()
    api.panic(notify_error)
  end, { nargs = 0, desc = 'Stop, hush, and mute immediately' })

  --- Set the tempo in beats per minute.
  ---@note Proxies `api.tempo(args.args)` and notifies control failures.
  define('StrdlTempo', function(args)
    api.tempo(args.args, notify_error)
  end, { nargs = 1, desc = 'Set tempo in BPM' })

  --- Toggle the editor-side mute flag.
  ---@note Proxies `api.mute(nil)` and notifies control failures; nil toggles.
  define('StrdlMute', function()
    api.mute(nil, notify_error)
  end, { nargs = 0, desc = 'Toggle mute' })

  --- Restart the Strudel language server.
  ---@note Proxies `api.restart_lsp()` with no arguments.
  define('StrdlRestartLsp', function()
    api.restart_lsp()
  end, { nargs = 0, desc = 'Restart the strudel language server' })

  --- Mute, unmute or toggle Strudel diagnostic display.
  ---@note Proxies `api.diagnostics(args.args)`; `mute`/`unmute`/`toggle` are completed.
  define('StrdlDiagnostics', function(args)
    api.diagnostics(args.args)
  end, {
    nargs = 1,
    complete = function()
      return { 'mute', 'unmute', 'toggle' }
    end,
    desc = 'Mute, unmute, or toggle strudel diagnostic display',
  })

  --- Start the hidden runtime without audio.
  ---@note Proxies `api.start()` with no arguments.
  define('StrdlStart', function()
    api.start(notify_error)
  end, { nargs = 0, desc = 'Start the hidden strdl runtime without audio' })

  --- Stop and clean up the runtime.
  ---@note Proxies `api.quit()` with no arguments.
  define('StrdlQuit', function()
    api.quit(notify_error)
  end, { nargs = 0, desc = 'Stop and clean up the strdl runtime' })

  --- Attach the runtime transport.
  ---@note Proxies `api.connect()` with no arguments.
  define('StrdlConnect', function()
    api.connect(notify_error)
  end, { nargs = 0, desc = 'Attach the strdl runtime transport' })

  --- Detach the runtime transport without killing the helper.
  ---@note Proxies `api.disconnect()` with no arguments.
  define('StrdlDisconnect', function()
    api.disconnect(notify_error)
  end, { nargs = 0, desc = 'Detach the strdl runtime transport' })

  --- Grant hidden-page microphone-capture consent for device enumeration.
  ---@note Proxies `api.grant_audio_capture(callback)`.
  define('StrdlEnableAudioCapture', function()
    api.grant_audio_capture(function(err, result)
      if err then
        notify_error(err)
        return
      end
      if result and result.granted then
        notify.safe('strdl.nvim: audio capture consent granted for this session',
          vim.log.levels.INFO, { title = 'strdl.nvim' })
      end
    end)
  end, { nargs = 0, desc = 'Grant per-session hidden audio capture consent' })

  --- Grant autoplay consent for this session.
  --
  -- Notifies success only when the API reports `granted`; errors are notified
  -- as warnings.
  ---@note Proxies `api.grant_autoplay(callback)`.
  define('StrdlEnableAudio', function()
    api.grant_autoplay(function(err, result)
      if err then
        notify_error(err)
        return
      end
      if result and result.granted then
        notify.safe('strdl.nvim: audio enabled for this session', vim.log.levels.INFO, {
          title = 'strdl.nvim',
        })
      end
    end)
  end, { nargs = 0, desc = 'Grant autoplay consent for this session' })

  --- Start the runtime, grant audio, enable visuals and evaluate the buffer.
  --
  -- Success is notified only after the full chain completes; failures are
  -- notified as warnings by the callback.
  ---@note Proxies `api.go(callback)`; the command is the explicit audio gesture.
  define('StrdlGo', function()
    api.go(function(err)
      if err then
        notify_error(err)
        return
      end
      notify.safe('strdl.nvim: runtime ready, audio enabled, buffer evaluated', vim.log.levels.INFO, {
        title = 'strdl.nvim',
      })
    end)
  end, { nargs = 0, desc = 'Start runtime, grant audio, enable visuals, and evaluate the buffer' })

  --- Toggle debounced auto-evaluation.
  ---@note Proxies `api.toggle_auto_eval()`; the resulting state is notified.
  define('StrdlToggleAutoEval', function()
    local enabled = api.toggle_auto_eval()
    notify.safe('strdl.nvim auto-eval ' .. (enabled and 'enabled' or 'disabled'), vim.log.levels.INFO, {
      title = 'strdl.nvim',
    })
  end, { nargs = 0, desc = 'Toggle debounced auto-eval' })

  --- Toggle evaluation on buffer save.
  ---@note Proxies `api.toggle_save_eval()`; the resulting state is notified.
  define('StrdlToggleSaveEval', function()
    local enabled = api.toggle_save_eval()
    notify.safe('strdl.nvim save eval ' .. (enabled and 'enabled' or 'disabled'), vim.log.levels.INFO, {
      title = 'strdl.nvim',
    })
  end, { nargs = 0, desc = 'Toggle evaluation after saving a Strudel buffer' })

  --- Show bounded evaluation history.
  ---@note Proxies `api.history({})` then `api.ui.show_history(entries)`.
  define('StrdlHistory', function()
    local entries = api.history({})
    api.ui.show_history(entries)
  end, { nargs = 0, desc = 'Show bounded evaluation history' })

  --- Open captured runtime logs and errors.
  ---@note Proxies `api.logs({})` with no arguments.
  define('StrdlLogs', function()
    api.logs({})
  end, { nargs = 0, desc = 'Open captured runtime logs and errors' })

  --- Toggle the anchored bottom-right live console float.
  ---@note Proxies `api.console()` with no arguments.
  define('StrdlConsole', function()
    api.console()
  end, { nargs = 0, desc = 'Toggle the bottom-right live console float' })

  --- Show evaluation, frame, event and control budgets.
  ---@note Proxies `api.perf()` and formats the snapshot with `perf_lines`.
  define('StrdlPerf', function()
    notify.safe(table.concat(perf_lines(api.perf()), '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
  end, { nargs = 0, desc = 'Show evaluation and frame budgets' })

  --- Open the command and shortcut cheatsheet buffer.
  ---@note Proxies `api.tutorial()` with no arguments.
  define('StrdlTutorial', function()
    api.tutorial()
  end, { nargs = 0, desc = 'Open the strdl.nvim command and shortcut cheatsheet' })

  --- Run the Strudel health checks.
  ---@note Proxies `api.health()` with no arguments.
  define('StrdlHealth', function()
    api.health()
  end, { nargs = 0, desc = 'Run :checkhealth strdl' })

  --- Provision missing pinned LSP, parser and helper dependencies in one step.
  --
  -- Installation is opt-in and requires confirmation inside the API.
  ---@note Proxies `api.bootstrap()` with no arguments.
  define('StrdlBootstrap', function()
    api.bootstrap()
  end, { nargs = 0, desc = 'Install missing pinned Strudel LSP, parser and helper dependencies' })

  --- Install hidden-runtime helper npm dependencies after confirmation.
  ---
  ---@note Proxies `api.install_runtime()` with no arguments.
  define('StrdlInstallRuntime', function()
    api.install_runtime()
  end, { nargs = 0, desc = 'Install hidden-runtime helper dependencies (opt-in, network)' })

  --- Browse snippets with Telescope or the fallback picker.
  ---@note Proxies `api.snippets.pick({ filter = args or nil })`.
  define('StrdlSnippets', function(args)
    local filter = args.args ~= '' and args.args or nil
    api.snippets.pick({ filter = filter })
  end, { nargs = '?', desc = 'Browse snippets with Telescope or the vim.ui.select fallback' })

  --- Browse all sample sources with Telescope or the fallback picker.
  ---@note Proxies `api.samples('all:', { filter = args or nil })`.
  define('StrdlSamples', function(args)
    local filter = args.args ~= '' and args.args or nil
    api.samples('all:', { filter = filter })
  end, { nargs = '?', desc = 'Browse all sample sources with Telescope or the vim.ui.select fallback' })

  --- Browse offline name-only voice handles in the built-in fuzzy float.
  ---
  --- Optional leading `insert`, `swap` or `preview` action keyword overrides
  --- the cursor-derived default; remaining words are the filter.
  ---@note Proxies `api.voices({ args = args.args })`; never evaluates.
  define('StrdlVoices', function(args)
    api.voices({ args = args.args })
  end, { nargs = '?', desc = 'Browse offline voice handles in a fuzzy float; [insert|swap|preview] [filter]' })

  --- Enable, disable, toggle, or select the opt-in Hydra visual source.
  --
  -- `on`/`off` set an explicit state; `hydra` selects the inline Hydra source
  -- and `hydra background` selects the opt-in full-window background mode.
  -- Any other argument toggles.
  ---@note Proxies `api.set_visual*`.
  define('StrdlVisual', function(args)
    local parts = vim.split(args.args, '%s+', { trim = true })
    local action = parts[1] or 'toggle'
    if action == 'on' then
      api.set_visual(true)
    elseif action == 'off' then
      api.set_visual(false)
    elseif action == 'hydra' then
      api.set_visual_source({
        source = 'hydra',
        presentation = parts[2] == 'background' and 'background' or 'inline',
      }, notify_error)
    else
      api.toggle_visual()
    end
  end, {
    nargs = '?',
    complete = function()
      return { 'on', 'off', 'toggle', 'hydra', 'hydra background' }
    end,
    desc = 'Toggle visuals or select the opt-in Hydra inline/background source',
  })

  --- Toggle editor-side live slider controls.
  ---@note Proxies `api.toggle_slider()`.
  define('StrdlSlider', function()
    api.toggle_slider()
  end, { nargs = 0, desc = 'Toggle live slider controls in Strudel buffers' })

  --- Retired visual-stream stop shim (prints image-only guidance).
  --
  -- Kept for compatibility with older configs and mappings; use `:StrdlVisual
  -- off` to disable inline frames and `:StrdlStop` to stop playback.
  ---@note Proxies `api.visual.stop({ source = args or 'all' })`.
  define('StrdlVisualStop', function(args)
    api.visual.stop({ source = args.args == '' and 'all' or args.args })
  end, {
    nargs = '?',
    complete = function()
      return { 'draw', 'hydra', 'native', 'all' }
    end,
    desc = 'Retired visual stop shim (prints image-only guidance)',
  })

  --- Print the textual Strudel visual summary.
  ---@note Proxies `api.visual.summary({})`; errors are notified, text lines are printed.
  define('StrdlVisualSummary', function()
    local summary, err = api.visual.summary({})
    if err then
      notify_error(err)
      return
    end
    if summary and summary.text then
      notify.safe(table.concat(summary.text, '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
    end
  end, { nargs = 0, desc = 'Print the textual Strudel visual summary' })

  --- Save a PNG snapshot of the active Strudel visual.
  ---@note Proxies `api.visual.snapshot({ path = args or nil })`; the saved path is notified.
  define('StrdlVisualSnapshot', function(args)
    local opts = {}
    if args.args ~= '' then
      opts.path = args.args
    end
    local result, err = api.visual.snapshot(opts)
    if err then
      notify_error(err)
      return
    end
    if result then
      notify.safe('saved snapshot: ' .. result.path, vim.log.levels.INFO, { title = 'strdl.nvim' })
    end
  end, { nargs = '?', desc = 'Save a PNG snapshot of the active Strudel visual' })

  --- Build a callback for an export user command.
  --
  -- The returned callback forwards an optional output path to the named API
  -- method and notifies the saved path on success or the error on failure.
  ---@param method string Name of the `api` export method to proxy.
  ---@param label string Human-readable label used in success notifications.
  ---@return callback Callback accepting the command `args` table.
  ---@private
  local function export_command(method, label)
    return function(args)
      local opts = { path = args.args ~= '' and args.args or nil }
      api[method](opts, function(err, result)
        if err then
          notify_error(err)
          return
        end
        if result and result.path then
          notify.safe('saved ' .. label .. ': ' .. result.path, vim.log.levels.INFO, { title = 'strdl.nvim' })
        end
      end)
    end
  end

  --- Export WAV with optional bounded render knobs.
  ---
  -- Accepts an optional path followed by `key=value` tokens for `cps`,
  -- `begin`, `end` and `sample_rate`. Parsing errors are reported non-modally;
  -- range validation happens in `strdl.export.wav`.
  ---@param args table Command arguments from `fargs`.
  ---@return nil Nothing; the result is delivered through notifications.
  ---@private
  local function wav_export_command(args)
    local allowed = { cps = true, begin = true, ['end'] = true, sample_rate = true }
    local opts = {}
    for _, token in ipairs(args.fargs or {}) do
      local key, value = token:match('^([%w_]+)=(.*)$')
      if key then
        local number = tonumber(value)
        if not allowed[key] or not number then
          notify_error({
            code = 'invalid_params',
            message = 'invalid WAV option: ' .. token .. ' (expected cps, begin, end or sample_rate with a number)',
            retryable = false,
          })
          return
        end
        opts[key] = number
      elseif opts.path == nil then
        opts.path = token
      else
        notify_error({
          code = 'invalid_params',
          message = 'unexpected WAV export argument: ' .. token,
          retryable = false,
        })
        return
      end
    end
    api.export_wav(opts, function(err, result)
      if err then
        notify_error(err)
        return
      end
      if result and result.path then
        notify.safe('saved WAV: ' .. result.path, vim.log.levels.INFO, { title = 'strdl.nvim' })
      end
    end)
  end

  --- Export the active pattern to a local WAV file.
  ---@note Proxies `api.export_wav(opts, callback)` with parsed render knobs.
  define('StrdlExportWav', wav_export_command, {
    nargs = '*', desc = 'Export the active pattern to a local WAV file (optional path and render knobs)',
  })
  --- Export an active visual source to a local PNG file.
  ---@note Proxies `api.export_png({ path = args or nil }, callback)`.
  define('StrdlExportPng', export_command('export_png', 'PNG'), {
    nargs = '?', desc = 'Export an active visual source to a local PNG file',
  })
  --- Export redacted runtime events to a local JSONL file.
  ---@note Proxies `api.export_events({ path = args or nil }, callback)`.
  define('StrdlExportEvents', export_command('export_events', 'event log'), {
    nargs = '?', desc = 'Export redacted runtime events to a local JSONL file',
  })
  --- Preview a confined exported PNG or WAV file locally.
  ---@note Proxies `api.preview(path, callback)`.
  define('StrdlPreview', function(args)
    local path = vim.trim(args.args or '')
    if path == '' then
      notify.safe('Usage: :StrdlPreview <export-dir>/<file>.png|.wav',
        vim.log.levels.INFO, { title = 'strdl.nvim' })
      return
    end
    api.preview(path, function(err, result)
      if err then
        notify_error(err)
        return
      end
      if result and result.kind == 'wav' and result.duration_ms then
        notify.safe('previewed WAV: ' .. result.duration_ms .. ' ms',
          vim.log.levels.INFO, { title = 'strdl.nvim' })
      end
    end)
  end, {
    nargs = '?', desc = 'Preview an exported PNG (vim.ui.img) or WAV (consent-gated) locally',
  })

  --- Opt in or out of local OSC output (off by default).
  --
  -- Parses `<on|off> <host> <port>` into options; `on`/`off` are completed.
  ---@note Proxies `api.configure_osc({ enable, host, port }, callback)`.
  define('StrdlConfigureOsc', function(args)
    local parts = vim.split(args.args, '%s+', { trim = true })
    local opts = {}
    if parts[1] and parts[1] ~= '' then
      opts.enable = parts[1] == 'on'
    end
    if parts[2] and parts[2] ~= '' then
      opts.host = parts[2]
    end
    if parts[3] and parts[3] ~= '' then
      opts.port = tonumber(parts[3])
    end
    api.configure_osc(opts, function(err)
      notify_error(err)
    end)
  end, {
    nargs = '*',
    complete = function()
      return { 'on', 'off' }
    end,
    desc = 'Opt in or out of local OSC output (off by default)',
  })

  --- Opt in or out of WebMIDI output (off by default).
  --
  -- Parses `on`/`off` into an `enable` flag; both values are completed.
  ---@note Proxies `api.configure_midi({ enable }, callback)`.
  define('StrdlConfigureMidi', function(args)
    local opts = {}
    if args.args ~= '' then
      opts.enable = args.args == 'on'
    end
    api.configure_midi(opts, function(err)
      notify_error(err)
    end)
  end, {
    nargs = '?',
    complete = function()
      return { 'on', 'off' }
    end,
    desc = 'Opt in or out of WebMIDI output (off by default)',
  })
end

return M
