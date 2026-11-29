local ok, telescope = pcall(require, 'telescope')
if not ok then
  return {}
end

return telescope.register_extension(require('strdl.telescope').extension())
