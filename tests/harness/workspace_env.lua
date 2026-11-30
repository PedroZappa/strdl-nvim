local M = {}

function M.install(root, data_dir)
  local original_cwd = vim.fn.getcwd()
  local original_stdpath = vim.fn.stdpath
  local effective_data = data_dir or (vim.fn.tempname() .. '-strdl-data')

  vim.fn.chdir(root)
  vim.fn.stdpath = function(kind)
    if kind == 'data' then
      return effective_data
    end
    return original_stdpath(kind)
  end

  return {
    data_dir = effective_data,
    restore = function()
      vim.fn.stdpath = original_stdpath
      vim.fn.chdir(original_cwd)
    end,
  }
end

return M
