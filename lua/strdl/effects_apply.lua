--- Cursor-targeted effect chain application for Strudel buffers.
--
-- Resolves the instrument under the cursor (scaffold `*Notes`/`*Voice` consts,
-- section and layer bindings, or an arbitrary Strudel pattern expression) and
-- places every chain on its own reassignment line:
--
--   let intro = n(introNotes).scale(SCALE).sound(introVoice)
--   intro = intro.lpf(slider(1200, 200, 4000, 50)).gain(0.85)
--
-- Commenting that single line turns the effect off without changing
-- `arrange(...)` or any other reference. All edits happen in one
-- `nvim_buf_set_lines` call (one undo step) and never evaluate or start audio.
---@module 'strdl.effects_apply'

local M = {}

local effects = require('strdl.effects')
local ts = require('strdl.ts')
local notify = require('strdl.notify')

--- Extmark namespace for active-effect tags.
---@type string
M.NS = 'strdl_effect'
--- Highlight group used for active-effect tags (user-overridable).
---@type string
M.HIGHLIGHT = 'StrdlVisualArrange'
--- Highlight group used for commented-out effect tags (user-overridable).
---@type string
M.COMMENT_HIGHLIGHT = 'StrdlEffectInactive'
--- Maximum length of a single code expression.
---@type integer
local MAX_EXPRESSION = 4096
local AUGROUP = 'strdl_effects_apply'
local COMMENT_BG = '#2f3540'
local COMMENT_FG = '#8d97a6'

local ns = vim.api.nvim_create_namespace(M.NS)
local augroup = nil
local SECTIONS = { intro = true, verse = true, chorus = true, outro = true }

local slots
local slot_key

--- Build an explicit refusal error table.
---@param code string Machine-readable reason.
---@param message string Human-readable explanation.
---@return table Error with `code` and `message`.
---@private
local function fail(code, message)
  return { code = code, message = message }
end

--- Report a non-modal warning for a refusal.
---@param err table Error from `fail`.
---@return nil Nothing; emits a notice.
---@private
local function report(err)
  notify.safe('strdl.nvim effect: ' .. err.message, vim.log.levels.WARN,
    { title = 'strdl.nvim' })
end

--- Split a trailing `, // lead` or ` // bass` comment from a stack line.
---@param text string Full line text.
---@return string expression Code part of the line.
---@return string trailing Comment plus any separating comma.
---@private
local function split_trailing_comment(text)
  local code, comment = text:match('^(.-)(,%s*//%s*[%w_]+%s*)$')
  if code then
    return code, comment
  end
  code, comment = text:match('^(.-)(%s*//%s*[%w_]+%s*)$')
  if code then
    return code, comment
  end
  return text, ''
end

--- Locate a variable declaration or `stack(` header by name.
---@param lines string[] Full buffer lines.
---@param name string Variable or section name.
---@return number|nil One-based row of the matching line.
---@private
local function declaration_row(lines, name)
  for index, line in ipairs(lines) do
    if line:match('^const ' .. name .. ' = ')
      or line:match('^let ' .. name .. ' = ')
      or line == 'const ' .. name .. ' = stack(' then
      return index
    end
  end
  return nil
end

--- Build a target descriptor from a declaration or `stack(` header row.
---@param lines string[] Full buffer lines.
---@param index number One-based row of the declaration.
---@param cursor number Zero-based cursor row.
---@return table|nil Target descriptor.
---@private
local function target_from_row(lines, index, cursor) end

--- Resolve the instrument target at one cursor row.
---
---@param bufnr bufnr Target buffer.
---@param row number|nil Zero-based cursor row override.
---@return table|nil Target descriptor, or nil when no instrument is found.
---@private
local function resolve_target(bufnr, row)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  local win = vim.fn.win_findbuf(bufnr)[1]
  local cursor = row
  if type(cursor) ~= 'number' then
    cursor = win and vim.api.nvim_win_get_cursor(win)[1] - 1 or 0
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local line = lines[cursor + 1]
  if type(line) ~= 'string' then
    return nil
  end

  local binding = line:match('^const ([%w_]+)Notes = "')
    or line:match('^const ([%w_]+)Voice = "')
  if binding then
    local target_row = declaration_row(lines, binding)
    if not target_row then
      return nil
    end
    return target_from_row(lines, target_row, cursor)
  end

  local var, expression = line:match('^const ([%w_]+) = (.+)$')
  local is_let = false
  if not var then
    var, expression = line:match('^let ([%w_]+) = (.+)$')
    is_let = true
  end
  if var and expression then
    if expression:match('^"[^"]*"$') or expression:match('^%d+$') then
      return nil
    end
    local meta = slots(bufnr)[(expression:gsub('%s+', ''))]
    local original = is_let and meta and meta.original
      or ('const ' .. var .. ' = ' .. expression)
    return { kind = 'let', row = cursor, var = var, base = expression,
      original = original, generic = is_let and var:match('^fx_') ~= nil }
  end

  -- Cursor on an effect reassignment line (active or commented out): resolve
  -- the underlying instrument so re-applying toggles or swaps instead of
  -- stacking an effect onto the chain itself.
  local commented_effect = line:match('^%s*//%s*(.+)$')
    or line:match('^%s*%-%-%s*(.+)$')
    or line:match('^%s*/%*%s*(.-)%s*%*/%s*$')
  local effect_body = vim.trim(commented_effect or line)
  local effect_var, effect_assigned = effect_body:match('^([%w_]+) = ([%w_]+)')
  if effect_var and effect_var == effect_assigned then
    local prefix = effect_var .. ' = ' .. effect_var
    local suffix = effect_body:sub(#prefix + 1)
    local effect_name = effects.effect_of(suffix)
    if not effect_name then
      local normalized = slot_key(suffix)
      for key, value in pairs(slots(bufnr)) do
        if key ~= '' and normalized:sub(1, #key) == key then
          effect_name = value.name
          break
        end
      end
    end
    if effect_name then
      local target_row = declaration_row(lines, effect_var)
      if target_row then
        return target_from_row(lines, target_row, cursor)
      end
    end
  end
  if line:match('^%s*%-%-') or line:match('^%s*//') then
    return nil
  end

  -- A lead or layer line inside a multi-line stack(...) section.
  local stack_code, trailing = split_trailing_comment(line)
  if line:match('^  ') and trailing ~= '' then
    local stack_row
    for index = cursor, 1, -1 do
      if lines[index]:match('^const ([%w_]+) = stack%($') then
        stack_row = index - 1
        break
      end
    end
    if stack_row then
      if trailing:match('//%s*lead') then
        return { kind = 'stack', row = stack_row,
          lead_row = cursor, var = lines[stack_row + 1]:match('^const ([%w_]+) = stack%($') .. 'Lead',
          base = vim.trim(stack_code), original = '  ' .. vim.trim(stack_code),
          trailing = ', // lead', section = lines[stack_row + 1]:match('^const ([%w_]+) = stack%($') }
      end
      local layer = trailing:match('//%s*([%w_]+)')
      local layer_row = layer and declaration_row(lines, layer)
      if layer_row then
        return target_from_row(lines, layer_row, cursor)
      end
    end
  end

  -- Arbitrary Strudel pattern line outside a scaffold.
  local generic_prefix = line:match('^%s*%$:%s*') or ''
  local code = vim.trim(stack_code:sub(#generic_prefix + 1))
  if code == '' or #code > MAX_EXPRESSION or not code:match('%w+%(') then
    local node = ts.node_at_cursor(bufnr)
    while node do
      local start_row, _, end_row, _ = node:range()
      local text = vim.treesitter.get_node_text(node, bufnr) or ''
      if start_row == end_row and start_row == cursor
        and #text <= MAX_EXPRESSION and text:match('%w+%(')
        and text:sub(1, 1) ~= '"' then
        code = text
        break
      end
      node = node:parent()
    end
  end
  if code == '' or #code > MAX_EXPRESSION or not code:match('%w+%(') then
    return nil
  end
  return { kind = 'generic', row = cursor, var = 'fx_' .. cursor,
    base = code, original = generic_prefix .. code, prefix = generic_prefix }
end

--- Fill the forward-declared target descriptor from a declaration row.
---@param lines string[] Full buffer lines.
---@param index number One-based row of the declaration.
---@param _cursor number Zero-based cursor row (unused).
---@return table|nil Target descriptor.
---@private
function target_from_row(lines, index, _cursor)
  local line = lines[index]
  local section = line:match('^const ([%w_]+) = stack%($')
  if section then
    for body = index + 1, math.min(#lines, index + #SECTIONS + 2) do
      local code = lines[body]:match('^  (.+),%s*//%s*lead%s*$')
      if code then
        return { kind = 'stack', row = index - 1, lead_row = body - 1,
          var = section .. 'Lead', base = vim.trim(code),
          original = '  ' .. vim.trim(code), trailing = ', // lead',
          section = section }
      end
    end
    return nil
  end
  local var, expression = line:match('^const ([%w_]+) = (.+)$')
  if not var then
    var, expression = line:match('^let ([%w_]+) = (.+)$')
  end
  if not var or not expression then
    return nil
  end
  return { kind = 'const', row = index - 1, var = var, base = expression,
    original = 'const ' }
end

--- Return the buffer-local effect slot map keyed by base expression.
---@param bufnr bufnr Target buffer.
---@return table<string,table> Map of base expression -> `{ name, variant }`.
---@private
function slots(bufnr)
  local ok, value = pcall(vim.api.nvim_buf_get_var, bufnr, 'strdl_effect_slots')
  return ok and type(value) == 'table' and value or {}
end

--- Store the effect slot map on a buffer.
---@param bufnr bufnr Target buffer.
---@param map table<string,table> Slot map to store.
---@return nil Nothing; writes a buffer-local variable.
---@private
local function save_slots(bufnr, map)
  pcall(vim.api.nvim_buf_set_var, bufnr, 'strdl_effect_slots', map)
end

--- Normalise a base expression into a stable slot key.
---@param expression string Base expression before any effect suffix.
---@return string Whitespace-stripped key.
---@private
function slot_key(expression)
  return (tostring(expression or ''):gsub('%s+', ''))
end

--- Find the active effect reassignment line for a resolved target.
---@param bufnr bufnr Target buffer.
---@param target table Target from `resolve_target`.
---@return table|nil `{ name, variant, row, suffix }` when an effect is active.
---@private
local function active_effect(bufnr, target)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local prefix = target.var .. ' = ' .. target.var
  local map = slots(bufnr)
  for index, line in ipairs(lines) do
    local commented = line:match('^%s*//%s*(.+)$')
      or line:match('^%s*%-%-%s*(.+)$')
      or line:match('^%s*/%*%s*(.-)%s*%*/%s*$')
    local body = commented and vim.trim(commented) or line
    if body:sub(1, #prefix) == prefix then
      local suffix = body:sub(#prefix + 1)
      local name, variant = effects.effect_of(suffix)
      if name then
        return { name = name, variant = variant, row = index - 1,
          suffix = suffix, commented = commented ~= nil }
      end
      local normalized = slot_key(suffix)
      for key, value in pairs(map) do
        if key ~= '' and normalized:sub(1, #key) == key then
          return { name = value.name, variant = value.variant,
            row = index - 1, suffix = suffix, commented = commented ~= nil }
        end
      end
      local by_var = map[slot_key(target.var)]
      if by_var then
        return { name = by_var.name, variant = by_var.variant,
          row = index - 1, suffix = suffix, commented = commented ~= nil }
      end
      return { row = index - 1, suffix = suffix, commented = commented ~= nil }
    end
  end
  return nil
end

--- Clear active-effect extmark tags from a buffer.
---@param bufnr bufnr Target buffer.
---@return boolean Always true.
function M.clear_tags(bufnr)
  if type(bufnr) == 'number' and vim.api.nvim_buf_is_valid(bufnr) then
    pcall(vim.api.nvim_buf_clear_namespace, bufnr, ns, 0, -1)
  end
  return true
end

--- Define the dimmed highlight group for commented-out effect tags.
---
--- Uses `default = true` so a user's own `StrdlEffectInactive` wins.
---@return nil Nothing; sets the global highlight group when absent.
---@private
local function ensure_highlights()
  pcall(vim.api.nvim_set_hl, 0, M.COMMENT_HIGHLIGHT, {
    bg = COMMENT_BG, fg = COMMENT_FG, default = true,
  })
end

--- Place the effect tag on one row.
---@param bufnr bufnr Target buffer.
---@param row number Zero-based row.
---@param name string|nil Active chain name.
---@param variant string|nil Active variant.
---@param commented boolean|nil True when the line starts with `//`.
---@return nil Nothing; updates extmarks only.
---@private
local function set_tag(bufnr, row, name, variant, commented)
  local tag = effects.tag(name, variant)
  if tag then
    ensure_highlights()
    local group = commented and M.COMMENT_HIGHLIGHT or M.HIGHLIGHT
    pcall(vim.api.nvim_buf_set_extmark, bufnr, ns, row, 0, {
      virt_text = { { tag, group } },
      virt_text_pos = 'eol',
      priority = 200,
    })
  end
end

--- Refresh effect tags from the current buffer text.
---
--- Replaces namespace extmarks so a commented-out effect line switches to the
--- dimmed `M.COMMENT_HIGHLIGHT` background while active lines keep
--- `M.HIGHLIGHT`. Never mutates buffer text.
---@param bufnr bufnr Target buffer.
---@return number Number of tagged effect rows.
function M.refresh_tags(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return 0
  end
  M.clear_tags(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local map = slots(bufnr)
  local count = 0
  for index, line in ipairs(lines) do
    local commented = line:match('^%s*//%s*(.+)$')
      or line:match('^%s*%-%-%s*(.+)$')
      or line:match('^%s*/%*%s*(.-)%s*%*/%s*$')
    local body = commented and vim.trim(commented) or line
    local var, assigned = body:match('^([%w_]+) = ([%w_]+)')
    if var and var == assigned then
      local prefix = var .. ' = ' .. var
      local suffix = body:sub(#prefix + 1)
      local name, variant = effects.effect_of(suffix)
      if not name then
        local normalized = slot_key(suffix)
        for key, value in pairs(map) do
          if key ~= '' and normalized:sub(1, #key) == key then
            name, variant = value.name, value.variant
            break
          end
        end
      end
      if name then
        set_tag(bufnr, index - 1, name, variant, commented ~= nil)
        count = count + 1
      end
    end
  end
  return count
end

--- Apply, toggle or clear an effect chain at the cursor's instrument.
---
---@param bufnr bufnr Target buffer.
---@param name string|nil Chain name, or `'clear'` to remove the active chain.
---@param use_sliders boolean|nil Prefer sliders by default; false selects static.
---@param row number|nil Zero-based row override for deterministic tests.
---@return table|nil Result `{ bufnr, row, name, variant, applied, line }`.
---@return table|nil Error with `code` and `message`.
function M.apply(bufnr, name, use_sliders, row)
  local sliders = use_sliders ~= false
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local target = resolve_target(bufnr, row)
  if not target then
    local win = vim.fn.win_findbuf(bufnr)[1]
    local err_row = type(row) == 'number' and row
      or (win and vim.api.nvim_win_get_cursor(win)[1] - 1 or 0)
    local line = vim.api.nvim_buf_get_lines(bufnr, err_row, err_row + 1, false)[1] or ''
    local err = fail('no_instrument', 'no instrument expression under the cursor'
      .. ': ' .. (line:gsub('%s+', ' '):sub(1, 80)))
    report(err)
    return nil, err
  end
  local suffix = nil
  if name ~= nil and name ~= 'clear' then
    suffix = effects.chain(name, sliders)
    if not suffix then
      local err = fail('invalid_effect', 'unknown effect chain: ' .. tostring(name))
      report(err)
      return nil, err
    end
  end
  local active = active_effect(bufnr, target)
  local requested_variant = name and effects.get(name)
    and (sliders and effects.get(name).slider_chain) and 'sliders' or 'static'
  local toggling = suffix ~= nil and active
    and active.name == name and active.variant == requested_variant
  local applying = suffix ~= nil and not toggling
  local next_name = applying and name or nil
  local next_variant = applying and requested_variant or nil
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

  --- Compute the single contiguous replacement block.
  ---@return integer start_row Zero-based first replaced row.
  ---@return integer end_row Exclusive zero-based last replaced row.
  ---@return string[] Replacement lines.
  local function replacement()
    local assignment = applying
      and (target.var .. ' = ' .. target.var .. suffix) or nil
    if target.kind == 'let' or target.kind == 'const' then
      local start_row = target.row
      local stop_row = target.row + 1
      if active and active.row == target.row + 1 then
        stop_row = target.generic and target.row + 3 or target.row + 2
      end
      if applying then
        local out = { 'let ' .. target.var .. ' = ' .. target.base, assignment }
        if target.generic then
          out[#out + 1] = target.var
        end
        return start_row, stop_row, out
      end
      return start_row, stop_row, { target.generic and target.original
        or ('const ' .. target.var .. ' = ' .. target.base) }
    end
    if target.kind == 'stack' then
      local start_row = target.row
      if active and active.row and active.row < target.row
        and active.row >= target.row - 2 then
        start_row = active.row
      end
      local stop_row = target.lead_row + 1
      local base = target.base
      if active and active.row and active.row < target.row then
        local let_line = lines[active.row] -- 1-based row of let declaration
        local expr = let_line and let_line:match('^let ' .. target.var .. ' = (.+)$')
        if expr then
          base = expr
        end
      end
      if applying then
        return start_row, stop_row, {
          'let ' .. target.var .. ' = ' .. base,
          assignment,
          'const ' .. target.section .. ' = stack(',
          '  ' .. target.var .. ', // lead',
        }
      end
      return start_row, stop_row, {
        'const ' .. target.section .. ' = stack(',
        '  ' .. base .. ', // lead',
      }
    end
    -- Generic pattern line: replace with let, assignment, and bare reference.
    local start_row = target.row
    local stop_row = active and math.min(#lines, target.row + 3) or target.row + 1
    if applying then
      return start_row, stop_row, {
        'let ' .. target.var .. ' = ' .. target.base,
        assignment,
        target.var,
      }
    end
    return start_row, stop_row, { target.original }
  end

  local start_row, stop_row, block = replacement()
  local map = slots(bufnr)
  local meta = next_name
    and { name = next_name, variant = next_variant, original = target.original }
    or nil
  map[slot_key(target.base)] = meta
  map[slot_key(target.var)] = meta
  save_slots(bufnr, map)
  M.clear_tags(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, start_row, stop_row, false, block)
  local tag_row = start_row
  for index, text in ipairs(block) do
    if text:match('^' .. target.var .. ' = ' .. target.var .. '%.') then
      tag_row = start_row + index - 1
      break
    end
  end
  M.refresh_tags(bufnr)
  return {
    bufnr = bufnr, row = tag_row, name = next_name, variant = next_variant,
    applied = applying, line = applying and block[tag_row - start_row + 1]
      or target.original,
  }, nil
end

--- Preview the added effect chain without mutating the buffer.
---
--- Formats the picker preview as a labelled header, the resulting assignment,
--- one indented chained call per line, and a compact slider parameter table
--- for slider variants so bounds and steps are easy to read (ADR-0089).
---@param bufnr bufnr Target buffer.
---@param name string|nil Chain name or `'clear'`.
---@param use_sliders boolean|nil Prefer sliders by default; false selects static.
---@param row number|nil Zero-based row override.
---@return string[] Preview lines for a float pane.
function M.preview(bufnr, name, use_sliders, row)
  local sliders = use_sliders ~= false
  local target = resolve_target(bufnr, row)
  if not target then
    return { 'No instrument expression under the cursor.' }
  end
  local suffix = name and name ~= 'clear' and effects.chain(name, sliders) or nil
  if name and name ~= 'clear' and not suffix then
    return { 'Unknown effect: ' .. tostring(name) }
  end
  local active = active_effect(bufnr, target)
  local entry = name and effects.get(name) or nil
  local variant = (sliders and entry and entry.slider_chain)
    and 'sliders' or 'static'
  if suffix then
    if active and active.name == name and active.variant == variant then
      return {
        ' ' .. name .. ' (active)  toggle off',
        ' target: ' .. target.var .. '    variant: ' .. variant,
        ' ' .. target.var .. ' = ' .. target.var,
        ' remove the effect line below this binding',
      }
    end
    local lines = {
      ' ' .. name .. (variant == 'sliders' and '*' or '')
        .. '  ' .. tostring(entry.title),
      ' target: ' .. target.var .. '    variant: ' .. variant,
      ' result:',
      ' ' .. target.var .. ' = ' .. target.var,
    }
    for _, line in ipairs(effects.format_chain(suffix)) do
      lines[#lines + 1] = line
    end
    if variant == 'sliders' then
      lines[#lines + 1] = ' sliders (value   min..max   step):'
      for _, call in ipairs(effects.calls(suffix)) do
        if call.slider then
          local slider = call.slider
          lines[#lines + 1] = string.format('   %-14s %-6s %s..%s   %s',
            call.method, tostring(slider.value), tostring(slider.min),
            tostring(slider.max), tostring(slider.step))
        end
      end
    end
    return lines
  end
  return {
    ' clear  remove the active effect line',
    ' target: ' .. target.var,
    ' ' .. target.var .. ' = ' .. target.var,
  }
end

--- Install effect-tag autocmds and the default inactive highlight group.
---
--- Refreshes tags on buffer edits so commenting or uncommenting an effect line
--- immediately changes the virtual-text background. Idempotent.
---@return nil Nothing; defines highlights and registers autocmds.
---@note Side effect: creates the `strdl_effects_apply` augroup.
function M.setup()
  ensure_highlights()
  if augroup then
    pcall(vim.api.nvim_del_augroup_by_id, augroup)
  end
  augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI', 'BufEnter' }, {
    group = augroup,
    callback = function(args)
      if vim.bo[args.buf].filetype == 'strudel' then
        M.refresh_tags(args.buf)
      end
    end,
  })
  vim.api.nvim_create_autocmd({ 'BufWipeout', 'BufDelete' }, {
    group = augroup,
    callback = function(args)
      M.clear_tags(args.buf)
    end,
  })
end

--- Tear down effect-tag autocmds and clear tags from loaded buffers.
---@return nil Nothing; removes autocmds and extmarks.
---@note Side effect: deletes the augroup and clears namespace extmarks.
function M.shutdown()
  if augroup then
    pcall(vim.api.nvim_del_augroup_by_id, augroup)
    augroup = nil
  end
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    M.clear_tags(bufnr)
  end
end

return M
