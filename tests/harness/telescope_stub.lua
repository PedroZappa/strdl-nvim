--- In-memory Telescope stub for deterministic picker tests.
--
-- Replaces the `telescope*` modules listed in `MODULES` inside `package.loaded`,
-- faking the picker/finder/previewer/actions contracts used by
-- `lua/strdl/telescope.lua` and the `strdl` Telescope extension from
-- `docs/PLUGIN_SKELETON.md`. `install` returns a state table recording the
-- finder, picker and previewer specs, mapped actions, selection and extension
-- registration; `restore` reinstates the prior `package.loaded` entries so the
-- gating suite never needs real Telescope.
---@module 'tests.harness.telescope_stub'

local M = {}

--- Telescope module names replaced and restored by `install` / `restore`.
local MODULES = {
  'telescope',
  'telescope.pickers',
  'telescope.finders',
  'telescope.config',
  'telescope.previewers',
  'telescope.actions',
  'telescope.actions.state',
}

--- Install the Telescope fakes and return an observation state table.
--
-- Saves each existing `package.loaded` entry for later restoration, then
-- supplies fakes for the extension registry, picker, finder, config sorter,
-- previewer, actions and selection state. The fake picker's `find` invokes
-- `attach_mappings`, records each mapping and returns the state table.
---@param entries any[]|nil Candidate entries used by `get_selected_entry`;
--   defaults to an empty list.
---@return table State with `entries`, `selected`, `maps`, `extension`,
--   `loaded`, `finder`, `picker`, `previewer`, `found`, `default`, `closed`
--   and `previous` fields.
---@note Mutates `package.loaded`; pair with `M.restore`.
function M.install(entries)
  local state = {
    entries = entries or {},
    selected = nil,
    maps = {},
    closed = nil,
    extension = nil,
    loaded = nil,
    finder = nil,
    previewer = nil,
    picker = nil,
    found = false,
    previous = {},
  }

  for _, name in ipairs(MODULES) do
    state.previous[name] = package.loaded[name]
  end

  package.loaded.telescope = {
    register_extension = function(extension)
      state.extension = extension
    end,
    load_extension = function(name)
      state.loaded = name
    end,
  }

  package.loaded['telescope.pickers'] = {
    new = function(_, spec)
      state.picker = spec
      return {
        find = function()
          state.found = true
          if type(spec.attach_mappings) == 'function' then
            spec.attach_mappings(101, function(mode, lhs, callback)
              state.maps[#state.maps + 1] = { mode = mode, lhs = lhs, callback = callback }
            end)
          end
          return state
        end,
      }
    end,
  }

  package.loaded['telescope.finders'] = {
    new_table = function(spec)
      state.finder = spec
      return spec
    end,
  }

  package.loaded['telescope.config'] = {
    values = {
      generic_sorter = function()
        return 'sorter'
      end,
    },
  }

  package.loaded['telescope.previewers'] = {
    new_buffer_previewer = function(spec)
      state.previewer = spec
      return spec
    end,
  }

  package.loaded['telescope.actions'] = {
    select_default = {
      replace = function(_, callback)
        state.default = callback
      end,
    },
    close = function(prompt_bufnr)
      state.closed = prompt_bufnr
    end,
  }

  package.loaded['telescope.actions.state'] = {
    get_selected_entry = function()
      if state.selected then
        return state.selected
      end
      local entry = state.entries[1]
      return entry and { value = entry } or nil
    end,
  }

  return state
end

--- Reinstate the `package.loaded` entries captured by `install`.
---@param state table|nil State returned by `install`; nil is a no-op.
---@note Mutates `package.loaded` for every module in `MODULES`.
---@return nil Nothing; the function acts through side effects.
function M.restore(state)
  if not state then
    return
  end
  for _, name in ipairs(MODULES) do
    package.loaded[name] = state.previous[name]
  end
end

return M
