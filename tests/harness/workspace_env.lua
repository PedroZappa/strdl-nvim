--- Isolated working-directory and data-path fixture for workspace tests.
--
-- Mirrors the data-only project-config contract from
-- `docs/PLUGIN_SKELETON.md`: tests for `.strdl/config.json`, snippet trust and
-- bounded versioned state need a private cwd and `stdpath('data')`. The harness
-- changes into `root`, overrides `vim.fn.stdpath('data')` with a temporary
-- directory and returns a `restore` closure that puts both back. No project or
-- data file is created by the harness itself.
---@module 'tests.harness.workspace_env'

local M = {}

--- Enter an isolated cwd and redirect the data stdpath.
--
-- Records the current directory and `vim.fn.stdpath` before switching to
-- `root` and overriding only the `'data'` kind; every other stdpath kind is
-- delegated to the original function. The returned fixture's `restore` must be
-- called to undo both global changes.
---@param root string Directory to `chdir` into; must already exist.
---@param data_dir string|nil Value returned for `stdpath('data')`; defaults to
--   a `vim.fn.tempname()` path suffixed with `-strdl-data`.
---@return table Fixture with `data_dir` and a `restore` function.
---@note Mutates the process cwd and the global `vim.fn.stdpath`.
function M.install(root, data_dir)
  local original_cwd = vim.fn.getcwd()
  local original_stdpath = vim.fn.stdpath
  local effective_data = data_dir or (vim.fn.tempname() .. '-strdl-data')

  vim.fn.chdir(root)
  rawset(vim.fn, 'stdpath', function(kind)
    if kind == 'data' then
      return effective_data
    end
    return original_stdpath(kind)
  end)

  return {
    data_dir = effective_data,
    --- Reinstate the original cwd and `vim.fn.stdpath` implementation.
    --
    -- Takes no parameters and returns nothing; call once per `install`.
    restore = function()
      vim.fn.stdpath = original_stdpath
      vim.fn.chdir(original_cwd)
    end,
  }
end

return M
