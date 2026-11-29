local ok, filetype = pcall(require, 'strdl.filetype')
if ok then
  filetype.detect()
else
  vim.filetype.add({
    extension = {
      strudel = 'strudel',
      strdl = 'strudel',
    },
  })
end
