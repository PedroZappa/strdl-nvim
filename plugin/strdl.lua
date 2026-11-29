if vim.g.loaded_strdl then
  return
end
vim.g.loaded_strdl = 1

require('strdl').setup()
