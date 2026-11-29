local ok, strdl = pcall(require, 'strdl')
if ok then
  strdl.on_filetype(0)
else
  vim.bo.commentstring = '//%s'
  vim.b.strdl_incremental_selection = true
end
