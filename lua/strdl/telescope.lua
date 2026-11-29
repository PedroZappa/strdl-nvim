local M = {}

local config = require('strdl.config')
local snippets = require('strdl.snippets')

local function get_telescope()
  local ok, telescope = pcall(require, 'telescope')
  if ok and type(telescope) == 'table' then
    return telescope
  end
  return nil
end

function M.available()
  return get_telescope() ~= nil
end

function M.extension()
  return {
    setup = function(opts)
      if type(opts) == 'table' and opts.dirs then
        snippets.register_dirs(opts.dirs)
      end
    end,
    exports = {
      snippets = function(opts)
        return M.pick(opts)
      end,
    },
  }
end

function M.register(ext_opts)
  local telescope = get_telescope()
  if not telescope or type(telescope.register_extension) ~= 'function' then
    return false
  end
  ext_opts = type(ext_opts) == 'table' and ext_opts or {}
  if ext_opts.dirs then
    snippets.register_dirs(ext_opts.dirs)
  end

  telescope.register_extension(M.extension())
  return true
end

function M.load()
  local telescope = get_telescope()
  if not telescope or type(telescope.load_extension) ~= 'function' then
    return false
  end
  local ok = pcall(telescope.load_extension, 'strdl')
  return ok
end

local function selected_entry(action_state)
  local entry = action_state.get_selected_entry()
  return entry and entry.value or nil
end

function M.pick(opts)
  opts = type(opts) == 'table' and opts or {}
  local telescope = get_telescope()
  if not telescope then
    return snippets.fallback_pick(opts)
  end

  local ok, modules = pcall(function()
    return {
      pickers = require('telescope.pickers'),
      finders = require('telescope.finders'),
      conf = require('telescope.config'),
      previewers = require('telescope.previewers'),
      actions = require('telescope.actions'),
      action_state = require('telescope.actions.state'),
    }
  end)
  if not ok then
    return snippets.fallback_pick(opts)
  end

  local entries = snippets.available({ filter = opts.filter })
  local default_action, action_err = snippets.normalize_action(opts.action or 'new_buffer')
  if not default_action then
    vim.notify(action_err.message, vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end

  local source_bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  local values = modules.conf.values or {}
  local filetype_name = (config.get() or config.defaults()).filetype or 'strudel'

  local picker = modules.pickers.new(opts.telescope or {}, {
    prompt_title = 'Strdl snippets',
    finder = modules.finders.new_table({
      results = entries,
      entry_maker = function(entry)
        return {
          value = entry,
          display = snippets.format_item(entry),
          ordinal = entry.name .. ' ' .. entry.path,
          filename = entry.path,
        }
      end,
    }),
    sorter = values.generic_sorter and values.generic_sorter(opts.telescope or {}) or nil,
    previewer = modules.previewers.new_buffer_previewer({
      define_preview = function(self, entry)
        local lines = snippets.preview_lines(entry.value)
        if not lines then
          return
        end
        vim.api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, lines)
        vim.bo[self.state.bufnr].filetype = filetype_name
      end,
    }),
    attach_mappings = function(_, map)
      modules.actions.select_default:replace(function(prompt_bufnr)
        local entry = selected_entry(modules.action_state)
        modules.actions.close(prompt_bufnr)
        if entry then
          snippets.load(entry, { action = default_action, bufnr = source_bufnr })
        end
      end)

      map('i', '<C-i>', function(prompt_bufnr)
        local entry = selected_entry(modules.action_state)
        modules.actions.close(prompt_bufnr)
        if entry then
          snippets.load(entry, { action = 'insert_at_cursor', bufnr = source_bufnr })
        end
      end)

      map('i', '<C-p>', function(prompt_bufnr)
        local entry = selected_entry(modules.action_state)
        modules.actions.close(prompt_bufnr)
        if entry then
          snippets.load(entry, { action = 'preview_only', bufnr = source_bufnr })
        end
      end)
      return true
    end,
  })

  return picker:find()
end

return M
