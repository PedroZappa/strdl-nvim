--- Offline, name-only catalogue of `s("...")` voice handles.
--
-- Loads the generated `sound-voices.json` dataset derived from the pinned
-- `strudel-lsp-server@1.9.4` snapshot. Map-derived categories are advertised
-- only when `runtime.network.sample_maps` enables the corresponding maps;
-- offline groups always remain. Never fetches maps or audio.
---@module 'strdl.sound_voices'

local M = {}

local DEFAULT_PATH = 'lua/strdl/data/sound-voices.json'
local SUPPORTED_VERSIONS = { ['strdl/sound-voices/1'] = true }

local state = { data = nil, index = {}, error = nil, notified = false }

--- Resolve the bundled dataset path through Neovim's runtime path.
---
---@return string|nil First matching path, or nil when absent.
---@private
local function default_path()
  local found = vim.api.nvim_get_runtime_file(DEFAULT_PATH, false)
  return found[1]
end

--- Emit one non-modal warning about an unavailable or invalid dataset.
---
---@param message string Reason the dataset could not be loaded.
---@return nil Nothing; emits a non-modal warning.
---@note Side effect: one `vim.notify` WARN and a module state mutation.
---@private
local function notify_once(message)
  if state.notified then
    return
  end
  state.notified = true
  vim.notify('strdl.nvim: ' .. message, vim.log.levels.WARN)
end

--- Lazily load and validate the generated name-only voice dataset.
---
---@return boolean True when the dataset is available, false otherwise.
function M.load()
  if state.data then
    return true
  end
  if state.error then
    return false
  end
  local path = default_path()
  if not path then
    state.error = 'sound voice data file not found'
    notify_once(state.error)
    return false
  end
  local ok, file = pcall(io.open, path, 'r')
  if not ok or not file then
    state.error = 'cannot open sound voice data file'
    notify_once(state.error)
    return false
  end
  local content = file:read('*a')
  file:close()
  local decoded_ok, decoded = pcall(vim.json.decode, content)
  if not decoded_ok or type(decoded) ~= 'table'
    or not SUPPORTED_VERSIONS[decoded.version]
    or type(decoded.entries) ~= 'table' then
    state.error = 'invalid sound voice data file'
    notify_once(state.error)
    return false
  end
  local index = {}
  for _, entry in ipairs(decoded.entries) do
    if type(entry) ~= 'table' or type(entry.name) ~= 'string'
      or type(entry.category) ~= 'string' then
      state.error = 'invalid sound voice data entry'
      notify_once(state.error)
      return false
    end
    index[entry.name] = entry
  end
  state.data = decoded
  state.index = index
  return true
end

--- Return the allowed network map source ids for the effective configuration.
---
---@return table<string,boolean> Set of enabled map source ids.
---@private
local function enabled_maps()
  local sample_maps = require('strdl.sample_maps')
  local set = {}
  for _, map in ipairs(sample_maps.network_entries() or {}) do
    set[map.name] = true
  end
  return set
end

--- Snapshot category ids mapped to the registered `sample_maps.lua` map names.
---@type table<string,string>
local MAP_ALIASES = {
  ['dough-tidal-drum-machines'] = 'tidal-drum-machines',
  ['dough-piano'] = 'piano',
  ['dough-dirt-samples'] = 'Dirt-Samples',
  ['dough-vcsl'] = 'vcsl',
  ['dough-mridangam'] = 'mridangam',
  ['uzu-drumkit'] = 'uzu-drumkit',
  ['todepond-bank-aliases'] = 'tidal-drum-machines-alias',
}

--- Check whether one catalogue entry is advertised under the current config.
---
---@param entry table Catalogue entry.
---@param maps table<string,boolean>|nil Enabled map sources.
---@param include_all boolean|nil Ignore sample_maps gating.
---@return boolean True when visible.
---@private
local function visible(entry, maps, include_all)
  if include_all or entry.network ~= true then
    return true
  end
  maps = maps or enabled_maps()
  return maps[MAP_ALIASES[entry.category] or entry.category] == true
end

--- Return all advertised voice entries, optionally filtered and grouped.
---
---@param opts table|nil Options: `filter` (case-insensitive substring over name,
---   category, origin and source), `category` (exact category id), `all`
---   (ignore sample_maps gating).
---@return table[] Ordered matching entries.
function M.entries(opts)
  opts = type(opts) == 'table' and opts or {}
  if not M.load() then
    return {}
  end
  local maps = opts.all and {} or enabled_maps()
  local filter = type(opts.filter) == 'string'
    and opts.filter:lower():gsub('^%s+', ''):gsub('%s+$', '') or ''
  local out = {}
  for _, entry in ipairs(state.data.entries) do
    if visible(entry, maps, opts.all == true)
      and (not opts.category or entry.category == opts.category)
      and (filter == ''
        or entry.name:lower():find(filter, 1, true) ~= nil
        or entry.category:lower():find(filter, 1, true) ~= nil
        or entry.origin:lower():find(filter, 1, true) ~= nil
        or entry.source:lower():find(filter, 1, true) ~= nil) then
      out[#out + 1] = entry
    end
  end
  return out
end

--- Return advertised category descriptors with counts, in stable order.
---
---@param opts table|nil Options: `filter` and `all` (see `M.entries`).
---@return table[] Ordered `{ id, count, network }` descriptors.
function M.categories(opts)
  local counts, networks = {}, {}
  for _, entry in ipairs(M.entries(opts)) do
    counts[entry.category] = (counts[entry.category] or 0) + 1
    networks[entry.category] = entry.network == true
  end
  local ids = {}
  for id in pairs(counts) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  local out = {}
  for _, id in ipairs(ids) do
    out[#out + 1] = {
      id = id, count = counts[id], network = networks[id] == true,
    }
  end
  return out
end

--- Check whether a handle name exists in the offline name-only catalogue.
---
---@param name string Handle name to look up.
---@return boolean True when present (regardless of map gating).
function M.is_voice(name)
  if type(name) ~= 'string' or not M.load() then
    return false
  end
  return state.index[name] ~= nil
end

--- Return one catalogue entry by exact handle name.
---
---@param name string Handle name.
---@return table|nil Entry, or nil when unknown.
function M.get(name)
  if type(name) ~= 'string' or not M.load() then
    return nil
  end
  return state.index[name]
end

--- Return provenance metadata recorded in the generated dataset.
---
---@return table|nil Source, license and transformation metadata.
function M.source()
  if not M.load() then
    return nil
  end
  return state.data.source
end

return M
