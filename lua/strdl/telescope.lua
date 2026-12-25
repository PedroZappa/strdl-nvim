--- Optional Telescope integration for strdl.nvim pickers.
--
-- Provides snippet, sample and reference pickers and registers them as a
-- Telescope extension. Telescope is optional: when it is missing or its
-- modules cannot be loaded, pickers fall back to
-- `strdl.snippets.fallback_pick`. Selecting an entry never evaluates Strudel
-- code automatically.
---@module 'strdl.telescope'

local M = {}

local config = require('strdl.config')
local snippets = require('strdl.snippets')
local workspace = require('strdl.workspace')

--- Load the optional Telescope module without raising an error.
--
-- Uses `pcall` so a missing or broken Telescope install is reported as
-- unavailable rather than failing plugin setup.
---@return table|nil The Telescope module table when available, otherwise nil.
---@private
local function get_telescope()
  local ok, telescope = pcall(require, 'telescope')
  if ok and type(telescope) == 'table' then
    return telescope
  end
  return nil
end

--- Report whether Telescope can be loaded.
---@return boolean True when the Telescope module is available.
function M.available()
  return get_telescope() ~= nil
end

--- Build the `strdl` Telescope extension definition.
--
-- The returned table exposes `setup`, which registers configured snippet
-- directories, and `exports` with the `snippets`, `samples` and `reference`
-- pickers. Telescope invokes the exports lazily and none of them evaluates
-- the selected entry.
---@return table Telescope extension table with `setup` and `exports` fields.
---@see strdl.telescope.pick
function M.extension()
  return {
    --- Register snippet directories supplied by Telescope extension setup.
    --
    -- Called by Telescope with the user's extension configuration. Only the
    -- `dirs` field is consumed and forwarded to
    -- `strdl.snippets.register_dirs`.
    ---@param opts table|nil Extension options possibly containing `dirs`.
    ---@return nil No value is returned.
    setup = function(opts)
      if type(opts) == 'table' and opts.dirs then
        snippets.register_dirs(opts.dirs)
      end
    end,
    exports = {
      --- Open the snippet picker through the main `pick` implementation.
      ---@param opts table|nil Picker options forwarded to `M.pick`.
      ---@return any The `M.pick` result.
      snippets = function(opts)
        return M.pick(opts)
      end,
      --- Open the local sample picker.
      --
      -- Delegates to `strdl.samples.pick` with the `'local:'` prefix and the
      -- supplied options. Selection never evaluates code automatically.
      ---@param opts table|nil Picker options forwarded to `strdl.samples.pick`.
      ---@return any The sample picker result.
      samples = function(opts)
        return require('strdl.samples').pick('local:', opts)
      end,
      --- Open the LSP reference picker wrapped as a Telescope picker.
      ---@param opts table|nil Picker options forwarded to `M.reference_pick`.
      ---@return any The `M.reference_pick` result.
      reference = function(opts)
        return M.reference_pick(opts)
      end,
    },
  }
end

--- Register the `strdl` Telescope extension.
--
-- Returns false without side effects when Telescope is unavailable or does
-- not expose `register_extension`. Otherwise registers configured snippet
-- directories and then the extension built by `M.extension`.
---@param ext_opts table|nil Extension options; `dirs` registers snippet dirs.
---@return boolean True when the extension was registered, false otherwise.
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

--- Load the previously registered `strdl` Telescope extension.
--
-- Returns false when Telescope is unavailable or has no `load_extension`.
-- The load call is wrapped in `pcall` and its success boolean is returned.
---@return boolean True when Telescope reported a successful load.
function M.load()
  local telescope = get_telescope()
  if not telescope or type(telescope.load_extension) ~= 'function' then
    return false
  end
  local ok = pcall(telescope.load_extension, 'strdl')
  return ok
end

--- Extract the value of the currently selected Telescope entry.
--
-- Returns nil when there is no selection or the entry has no `value` field.
---@param action_state table Telescope action state exposing
--   `get_selected_entry`.
---@return any The selected entry's `value`, or nil.
---@private
local function selected_entry(action_state)
  local entry = action_state.get_selected_entry()
  return entry and entry.value or nil
end

--- Open a Telescope picker for a snippet-like entry source.
--
-- Falls back to `strdl.snippets.fallback_pick` when Telescope is absent or
-- its picker modules cannot be required. `opts.source` may replace the source
-- with any table providing `available`, `normalize_action`, `format_item`,
-- `preview_lines` and `load`; the samples and reference pickers use this.
-- An invalid action emits a warning notification and returns false.
-- Selecting an entry loads it with the chosen action and records it in
-- workspace recents unless `opts.record_recent == false`; no code is
-- evaluated automatically. The default action is `'new_buffer'`; `<C-i>`
-- selects `'insert_at_cursor'` and `<C-p>` selects `'preview_only'`. Preview
-- lines are rendered into the preview buffer with the configured filetype.
---@param opts table|nil Picker options: `source`, `filter`, `action`, `bufnr`,
--   `prompt`, `preview_filetype`, `record_recent` and `telescope`.
---@return any The `picker:find()` result, the fallback picker result, or
--   false when the requested action is invalid.
---@see strdl.snippets.fallback_pick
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

  local source = opts.source or snippets
  local available = source.available or snippets.available
  local normalize_action = source.normalize_action or snippets.normalize_action
  local format_item = source.format_item or snippets.format_item
  local preview_lines = source.preview_lines or snippets.preview_lines
  local load = source.load or snippets.load
  local prompt = opts.prompt or 'Strdl snippets'

  local entries = available({ filter = opts.filter })
  local default_action, action_err = normalize_action(opts.action or 'new_buffer')
  if not default_action then
    vim.notify(action_err and action_err.message or 'Unknown action', vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end

  local source_bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  --- Load a selected entry and optionally record it as recent.
  --
  -- Delegates to the source's `load` with the chosen action and the
  -- originating buffer number. Workspace recents are recorded only when the
  -- load did not return false and `opts.record_recent` is not false.
  ---@param entry table Selected entry.
  ---@param action string Action name passed to the source's `load`.
  ---@return nil No value is returned.
  ---@private
  local function pick_action(entry, action)
    local result, err = load(entry, { action = action, bufnr = source_bufnr })
    if result == false then
      vim.notify(err and err.message or 'Picker action failed',
        vim.log.levels.WARN, { title = 'strdl.nvim' })
    elseif opts.record_recent ~= false then
      workspace.record_recent(entry)
    end
  end
  local values = modules.conf.values or {}
  local filetype_name = opts.preview_filetype or (config.get() or config.defaults()).filetype or 'strudel'

  local picker = modules.pickers.new(opts.telescope or {}, {
    prompt_title = prompt,
    finder = modules.finders.new_table({
      results = entries,
      entry_maker = function(entry)
        return {
          value = entry,
          display = format_item(entry),
          ordinal = entry.name .. ' ' .. entry.path,
          filename = entry.path,
        }
      end,
    }),
    sorter = values.generic_sorter and values.generic_sorter(opts.telescope or {}) or nil,
    previewer = modules.previewers.new_buffer_previewer({
      define_preview = function(self, entry)
        local lines = preview_lines(entry.value)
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
          pick_action(entry, default_action)
        end
      end)

      map('i', '<C-i>', function(prompt_bufnr)
        local entry = selected_entry(modules.action_state)
        modules.actions.close(prompt_bufnr)
        if entry then
          pick_action(entry, 'insert_at_cursor')
        end
      end)

      map('i', '<C-p>', function(prompt_bufnr)
        local entry = selected_entry(modules.action_state)
        modules.actions.close(prompt_bufnr)
        if entry then
          pick_action(entry, 'preview_only')
        end
      end)
      return true
    end,
  })

  return picker:find()
end

--- Open the reference picker with reference-specific defaults.
--
-- Uses `strdl.reference_picker` as the source, sets the `Strdl reference`
-- prompt, a Markdown preview filetype and `record_recent = false`, and
-- supplies an empty-message notice. Caller-supplied `opts` override these
-- defaults. Selection does not evaluate code automatically.
---@param opts table|nil Picker options forwarded to `M.pick`.
---@return any The `M.pick` result.
---@see strdl.reference_picker
function M.reference_pick(opts)
  opts = type(opts) == 'table' and opts or {}
  return M.pick(vim.tbl_extend('force', {
    source = require('strdl.reference_picker'),
    prompt = 'Strdl reference',
    preview_filetype = 'markdown',
    record_recent = false,
    empty_message = 'strdl.nvim: no reference entries found',
  }, opts))
end

return M
