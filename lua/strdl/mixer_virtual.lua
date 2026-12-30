--- Editor-side effect labels for global mixer send stems (ADR-0094).
--
-- Reads the active marker-delimited mixer block, maps each numeric bus id to
-- its vetted effect chain name, and places one EOL virtual-text label on each
-- instrument's send stem naming the effect that stem controls. Buffer text is
-- never modified; extmarks refresh on edits and clear with the block.
---@module 'strdl.mixer_virtual'

local M = {}

local NS = vim.api.nvim_create_namespace('strdl_mixer_virtual')
local AUGROUP = 'strdl_mixer_virtual'

local state = {
  augroup = nil,
}

--- Map numeric bus ids to the effect chain controlling each bus.
---
--- Only bus chains inside the active mixer block are inspected. Chains resolve
--- through `strdl.effects` so static and slider variants share one name.
---@param lines string[] Buffer lines.
---@return table<number,string> Effect name per numeric bus id.
---@private
local function bus_effects(lines)
  local mixer = require('strdl.mixer')
  local effects = require('strdl.effects')
  local buses = {}
  local in_block = false
  for _, line in ipairs(lines) do
    if line:sub(1, #mixer.BEGIN_PREFIX) == mixer.BEGIN_PREFIX then
      in_block = true
    elseif in_block and line == mixer.END_MARK then
      in_block = false
    elseif in_block then
      local id, suffix = line:match('^s%("bus"%)%.n%((%d+)%)(.+)$')
      if id then
        local name = effects.effect_of(suffix)
          or suffix:match('^%.([%w_]+)%s*%(')
        if name then
          buses[tonumber(id)] = name
        end
      end
    end
  end
  return buses
end

--- Clear mixer effect labels for one buffer.
---@param bufnr bufnr Target buffer.
---@return nil Nothing; removes extmarks in this module's namespace.
---@private
local function clear_buffer(bufnr)
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_clear_namespace(bufnr, NS, 0, -1)
  end
end

--- Refresh mixer send effect labels for one buffer.
---
--- Replaces the namespace's extmarks in one pass so removed or swapped mixer
--- blocks never leave stale labels.
---@param bufnr bufnr Target buffer.
---@return number Count of labelled send stems.
---@note Side effect: creates extmarks; never edits buffer text.
function M.refresh(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then return 0 end
  clear_buffer(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local buses = bus_effects(lines)
  if next(buses) == nil then return 0 end
  local count = 0
  local in_block = false
  local mixer = require('strdl.mixer')
  for row, line in ipairs(lines) do
    if line:sub(1, #mixer.BEGIN_PREFIX) == mixer.BEGIN_PREFIX then
      in_block = true
    elseif in_block and line == mixer.END_MARK then
      in_block = false
    elseif in_block then
      local bus_id = line:match('^%s*%w+%.bus%((%d+)%)%.busgain%(')
      local name = bus_id and buses[tonumber(bus_id)] or nil
      if name then
        local ok = pcall(vim.api.nvim_buf_set_extmark, bufnr, NS, row - 1, 0, {
          virt_text = { { name, 'StrdlMixerEffect' } },
          virt_text_pos = 'eol',
          hl_mode = 'combine',
        })
        if ok then
          count = count + 1
        end
      end
    end
  end
  return count
end

--- Install mixer label autocmds and highlight group.
---
---@param opts table|nil Options: `enabled` (defaults true).
---@return boolean True when labels are enabled.
---@note Side effect: creates the `strdl_mixer_virtual` augroup and highlight.
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  if opts.enabled == false then
    M.shutdown()
    return false
  end
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  vim.api.nvim_set_hl(0, 'StrdlMixerEffect', { link = 'Comment' })
  state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = state.augroup,
    pattern = 'StrdlEvalPost',
    callback = function(args)
      local bufnr = (args.data or {}).bufnr or vim.api.nvim_get_current_buf()
      M.refresh(bufnr)
    end,
  })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI', 'FileType' }, {
    group = state.augroup,
    callback = function(args)
      if vim.bo[args.buf].filetype == 'strudel' then M.refresh(args.buf) end
    end,
  })
  vim.api.nvim_create_autocmd({ 'BufWipeout', 'BufDelete' }, {
    group = state.augroup,
    callback = function(args) clear_buffer(args.buf) end,
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = state.augroup,
    callback = function()
      for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
        clear_buffer(bufnr)
      end
    end,
  })
  return true
end

--- Tear down mixer label state and autocmds.
---
---@return nil Nothing; clears extmarks and removes the augroup.
---@note Side effect: removes extmarks in all buffers.
function M.shutdown()
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    clear_buffer(bufnr)
  end
end

return M
