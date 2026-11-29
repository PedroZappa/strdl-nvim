local M = {}

local MODULES = {
  'telescope',
  'telescope.pickers',
  'telescope.finders',
  'telescope.config',
  'telescope.previewers',
  'telescope.actions',
  'telescope.actions.state',
}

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

function M.restore(state)
  if not state then
    return
  end
  for _, name in ipairs(MODULES) do
    package.loaded[name] = state.previous[name]
  end
end

return M
