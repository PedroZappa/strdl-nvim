--- Offline GM voice catalogue and network-requirement lookup.
--
-- Loads the generated `gm-voices.json` dataset derived from the helper's
-- `GM_FONTS` export. Every entry resolves to an on-demand WebAudioFont fetch,
-- so `network_required` is true for all catalogue voices. The dataset is
-- read-only, loaded once per session and never triggers a network request.
---@module 'strdl.gm_voices'

local M = {}

local DEFAULT_PATH = 'lua/strdl/data/gm-voices.json'
local SUPPORTED_VERSIONS = { ['strdl/gm-voices/1'] = true }

local state = { data = nil, index = {}, error = nil, notified = false }

--- Resolve the bundled dataset path through Neovim's runtime path.
---
--- Uses `nvim_get_runtime_file` so plugin managers and custom runtime paths
--- resolve identically. No file is opened here.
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

--- Lazily load and validate the generated GM voice dataset.
---
--- Missing, unopenable or invalid data sets a sticky error and emits one WARN.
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
    state.error = 'GM voice data file not found'
    notify_once(state.error)
    return false
  end
  local ok, file = pcall(io.open, path, 'r')
  if not ok or not file then
    state.error = 'cannot open GM voice data file'
    notify_once(state.error)
    return false
  end
  local content = file:read('*a')
  file:close()
  local decoded_ok, decoded = pcall(vim.json.decode, content)
  if not decoded_ok or type(decoded) ~= 'table'
    or not SUPPORTED_VERSIONS[decoded.version]
    or type(decoded.voices) ~= 'table' then
    state.error = 'invalid GM voice data file'
    notify_once(state.error)
    return false
  end
  local index = {}
  for _, entry in ipairs(decoded.voices) do
    if type(entry) ~= 'table' or type(entry.name) ~= 'string'
      or type(entry.presets) ~= 'table' then
      state.error = 'invalid GM voice data entry'
      notify_once(state.error)
      return false
    end
    index[entry.name] = entry
  end
  state.data = decoded
  state.index = index
  return true
end

--- Return all registered GM voice names in deterministic order.
---
--- Loading is implicit; an unavailable dataset yields an empty list.
---@return string[] Registered GM voice names.
function M.names()
  if not M.load() then
    return {}
  end
  local names = {}
  for _, entry in ipairs(state.data.voices) do
    names[#names + 1] = entry.name
  end
  return names
end

--- Check whether a voice name is a registered GM soundfont.
---
---@param name string Voice name to check.
---@return boolean True when the name appears in the generated catalogue.
function M.is_known(name)
  if type(name) ~= 'string' or not M.load() then
    return false
  end
  return state.index[name] ~= nil
end

--- Report whether a voice requires on-demand soundfont fetching.
---
--- Offline synths and unknown names return false; all registered GM voices
--- return true. Does not check runtime configuration or sample-map state.
---@param name string Voice name to check.
---@return boolean True for registered GM voices, false otherwise.
function M.network_required(name)
  return M.is_known(name)
end

--- Return the candidate WebAudioFont bank names for one GM voice.
---
---@param name string Registered GM voice name.
---@return string[]|nil Candidate bank names, or nil when unknown.
function M.presets(name)
  if type(name) ~= 'string' or not M.load() then
    return nil
  end
  local entry = state.index[name]
  return entry and entry.presets or nil
end

--- Return the provenance metadata recorded in the generated dataset.
---
---@return table|nil Source and license metadata, or nil when unavailable.
function M.source()
  if not M.load() then
    return nil
  end
  return state.data.source
end

return M
