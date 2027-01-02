--- Offline, name-only catalogue of `s("...")` voice handles.
--
-- Loads the generated `sound-voices.json` dataset derived from the pinned
-- `strudel-lsp-server@1.9.4` snapshot. Map-derived categories are advertised
-- only when `runtime.network.sample_maps` enables the corresponding maps;
-- offline groups always remain. Never fetches maps or audio.
---@module 'strdl.sound_voices'

local M = {}

local DEFAULT_PATH = 'lua/strdl/data/sound-voices.json'
local NOTES_PATH = 'lua/strdl/data/drum-machine-notes.json'
local CATEGORY_NOTES_PATH = 'lua/strdl/data/voice-category-notes.json'
local SUPPORTED_VERSIONS = { ['strdl/sound-voices/1'] = true }

local state = { data = nil, index = {}, error = nil, notified = false }
local notes_state = { data = nil, tried = false }
local category_notes_state = { data = nil, tried = false }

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

--- Return the upstream source descriptor for one category id.
---
--- Soundfont entries come from a package rather than a map source and have no
--- `sources` descriptor; nil is returned for those categories.
---@param category string Source-derived category id.
---@return table|nil Matching `{ id, repo, commit, path, url, digest, origin,
---   licenseNote, count }` descriptor, or nil.
function M.source_for(category)
  local source = M.source()
  if type(source) ~= 'table' or type(source.sources) ~= 'table' then
    return nil
  end
  for _, entry in ipairs(source.sources) do
    if entry.id == category then
      return entry
    end
  end
  return nil
end

--- Category size above which derived name-prefix subfolders are offered.
---@type integer
M.SUBFOLDER_THRESHOLD = 60

--- Return the cited GM-family handle map for a category, when available.
---
---@param category string Source-derived category id.
---@return table<string,string[]>|nil Map from family id to ordered handles.
function M.family_map(category)
  local data = M._load_category_notes()
  local map = data and type(data.family_map) == 'table'
    and data.family_map[tostring(category)]
  return type(map) == 'table' and map or nil
end

--- Derive subfolders for one voice category.
---
--- `soundfont` uses the cited 16 General MIDI program families;
--- `todepond-bank-aliases` groups aliases by manufacturer prefix; other large
--- categories use the prefix before the first `_` when it forms balanced
--- groups. Flat and singleton entries are returned in `flat` so nothing is
--- hidden.
---
---@param category string Source-derived category id.
---@param opts table|nil Options: `filter` and `all` (see `M.entries`).
---@return table `{ grouped = boolean, groups = table[], flat = table[] }`,
---   where each group is `{ id, count, entries }`.
function M.family_view(category, opts)
  local filter = type(opts) == 'table' and opts.filter or nil
  local all = type(opts) == 'table' and opts.all or nil
  local entries = M.entries({
    category = category, filter = filter, all = all,
  })
  if category == 'soundfont' or category == 'todepond-bank-aliases' then
    local visible = {}
    for _, entry in ipairs(entries) do
      visible[entry.name] = entry
    end
    local order, buckets = {}, {}
    if category == 'soundfont' then
      local map = M.family_map('soundfont') or {}
      for family, names in pairs(map) do
        order[#order + 1] = family
        buckets[family] = names
      end
      table.sort(order, function(a, b)
        return (buckets[a][1] or '') < (buckets[b][1] or '')
      end)
    else
      for _, entry in ipairs(M.entries({ category = category, all = all })) do
        local name = tostring(entry.name)
        local key = name:match('^([A-Z][a-z]+)') or name:match('^([A-Z]+)') or name
        if not buckets[key] then
          buckets[key] = {}
          order[#order + 1] = key
        end
        buckets[key][#buckets[key] + 1] = name
      end
      table.sort(order)
    end
    local groups = {}
    for _, key in ipairs(order) do
      local members = {}
      for _, name in ipairs(buckets[key] or {}) do
        if visible[name] then
          members[#members + 1] = visible[name]
        end
      end
      if #members > 0 then
        groups[#groups + 1] = { id = key, count = #members, entries = members }
      end
    end
    return { grouped = true, groups = groups, flat = {} }
  end
  local grouped = {}
  local flat = {}
  for _, entry in ipairs(entries) do
    local prefix = tostring(entry.name):match('^([^_]+)_')
    if prefix then
      local bucket = grouped[prefix] or {}
      bucket[#bucket + 1] = entry
      grouped[prefix] = bucket
    else
      flat[#flat + 1] = entry
    end
  end
  local families = {}
  for id, members in pairs(grouped) do
    if #members >= 2 then
      families[#families + 1] = { id = id, count = #members, entries = members }
    else
      for _, entry in ipairs(members) do
        flat[#flat + 1] = entry
      end
    end
  end
  local all_entries = M.entries({
    category = category,
    all = type(opts) == 'table' and opts.all or nil,
  })
  local largest = 0
  for _, family in ipairs(families) do
    largest = math.max(largest, family.count)
  end
  local dominant = #families >= 2
    and #all_entries > M.SUBFOLDER_THRESHOLD
    and largest * 2 <= #all_entries
  if not dominant then
    for _, family in ipairs(families) do
      for _, entry in ipairs(family.entries) do
        flat[#flat + 1] = entry
      end
    end
    families = {}
  else
    table.sort(families, function(a, b) return a.id < b.id end)
  end
  return { grouped = dominant, groups = families, flat = flat }
end

--- Derive verifiable context for one name-prefix family in a category.
---
--- Uses only the offline name-only dataset: member handles, their voice role
--- suffixes, category, origin, source and the upstream source descriptor.
--- No acoustic description is invented; hardware/instrument character is not
--- present in the name-only snapshot.
---
---@param family string Prefix before `_` identifying the family.
---@param category string Source-derived category id.
---@return table|nil `{ id, category, count, origin, source, network, suffixes,
---   source_descriptor }`, or nil when no handles belong to the family.
function M.family_detail(family, category)
  if type(family) ~= 'string' or family == ''
    or type(category) ~= 'string' or category == '' then
    return nil
  end
  local members = {}
  local view = M.family_view(category)
  local group_id = nil
  for _, group in ipairs(view.groups) do
    if group.id == family then
      members = group.entries
      group_id = family
      break
    end
  end
  if not group_id then
    local prefix = family .. '_'
    for _, entry in ipairs(M.entries({ category = category, all = true })) do
      local name = tostring(entry.name)
      if name:sub(1, #prefix) == prefix then
        members[#members + 1] = entry
      end
    end
  end
  local roles = {}
  local origin, source, network
  for _, entry in ipairs(members) do
    local name = tostring(entry.name)
    local role = group_id == 'soundfont' and name:gsub('^gm_', '')
      or name:match('^' .. family .. '_(.+)$') or name:gsub('^' .. family, '')
    if role ~= '' and not roles[role] then
      roles[role] = true
    end
    origin = origin or entry.origin
    source = source or entry.source
    network = entry.network == true
  end
  if #members == 0 then
    return nil
  end
  local suffixes = {}
  for role in pairs(roles) do
    suffixes[#suffixes + 1] = role
  end
  table.sort(suffixes)
  return {
    id = family,
    category = category,
    count = #members,
    origin = origin,
    source = source,
    network = network,
    suffixes = suffixes,
    example = members[1] and members[1].name or nil,
    source_descriptor = M.source_for(category),
    note = M.family_note(family, category),
  }
end

--- Lazily load the offline, cited drum-machine history notes.
---
--- Returns nil without a warning when the optional dataset is absent or
--- invalid; the hover falls back to its derived description.
---@return table|nil `{ version, sources, notes }`, or nil when unavailable.
---@private
local function load_notes()
  if notes_state.tried then
    return notes_state.data
  end
  notes_state.tried = true
  local found = vim.api.nvim_get_runtime_file(NOTES_PATH, false)
  local path = found[1]
  if not path then
    return nil
  end
  local ok, file = pcall(io.open, path, 'r')
  if not ok or not file then
    return nil
  end
  local content = file:read('*a')
  file:close()
  local decoded_ok, decoded = pcall(vim.json.decode, content)
  if not decoded_ok or type(decoded) ~= 'table'
    or type(decoded.notes) ~= 'table' or type(decoded.sources) ~= 'table' then
    return nil
  end
  notes_state.data = decoded
  return decoded
end

--- Lazily load offline, cited notes for the remaining voice categories.
---
---@return table|nil Parsed `voice-category-notes.json`, or nil when absent.
---@private
function M._load_category_notes()
  if category_notes_state.tried then
    return category_notes_state.data
  end
  category_notes_state.tried = true
  local found = vim.api.nvim_get_runtime_file(CATEGORY_NOTES_PATH, false)
  local path = found[1]
  if not path then
    return nil
  end
  local ok, file = pcall(io.open, path, 'r')
  if not ok or not file then
    return nil
  end
  local content = file:read('*a')
  file:close()
  local decoded_ok, decoded = pcall(vim.json.decode, content)
  if not decoded_ok or type(decoded) ~= 'table'
    or type(decoded.sources) ~= 'table' then
    return nil
  end
  category_notes_state.data = decoded
  return decoded
end

--- Return a cited note from one entry in a notes table.
---
---@param table_data table|nil Parsed notes dataset.
---@param section string Top-level section such as `notes` or `family_notes`.
---@param key string Entry key.
---@return string|nil Note text, or nil when absent.
---@private
local function note_at(table_data, section, key)
  local bucket = table_data and type(table_data[section]) == 'table'
    and table_data[section] or nil
  local entry = bucket and bucket[key]
  return type(entry) == 'table' and type(entry.note) == 'string'
    and entry.note or nil
end

--- Return a cited historical description for one drum-machine family.
---
---@param family string Machine family prefix, e.g. `RolandTR808`.
---@param category string Source-derived category id.
---@return string|nil One-sentence sourced description, or nil when unverified.
function M.family_note(family, category)
  if category == 'dough-tidal-drum-machines' then
    return note_at(load_notes(), 'notes', family)
  end
  return note_at(M._load_category_notes(), 'family_notes',
    tostring(category) .. '/' .. tostring(family))
end

--- Return a cited category-level description for one voice category.
---
---@param category string Source-derived category id.
---@return string|nil One-sentence sourced description, or nil.
function M.category_note(category)
  return note_at(M._load_category_notes(), 'category_notes', tostring(category))
end

--- Return a cited description for one individual voice handle.
---
---@param name string Voice handle name, e.g. `gm_epiano1` or `piano`.
---@param category string Source-derived category id.
---@return string|nil One-sentence sourced description, or nil.
function M.instrument_note(name, category)
  return note_at(M._load_category_notes(), 'instrument_notes', tostring(name))
    or M.category_note(category)
end

return M
