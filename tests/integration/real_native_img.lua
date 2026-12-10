-- Opt-in Neovim 0.13 vim.ui.img contract check. Never part of tests/run.sh.
local version = vim.version()
if version.major == 0 and (version.minor or 0) < 13 then
  print(string.format('SKIP: Neovim %d.%d does not provide vim.ui.img', version.major, version.minor or 0))
  return
end

if type(vim.ui) ~= 'table' or type(vim.ui.img) ~= 'table'
  or type(vim.ui.img.set) ~= 'function' or type(vim.ui.img.get) ~= 'function'
  or type(vim.ui.img.del) ~= 'function' then
  print('FAIL: vim.ui.img set/get/del are unavailable')
  vim.cmd('cq!')
end

local ok, supported, message = pcall(vim.ui.img._supported, { timeout = 1000 })
if not ok or supported ~= true then
  print('SKIP: terminal does not support the Kitty image protocol'
    .. (message and (': ' .. tostring(message)) or ''))
  return
end

-- 1x1 PNG; the contract only needs PNG bytes, not a specific image.
local png = vim.base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='
)
local id = vim.ui.img.set(png, { row = 1, col = 1, width = 1, height = 1, zindex = 10 })
if type(id) ~= 'number' then
  print('FAIL: vim.ui.img.set did not return a numeric id')
  vim.cmd('cq!')
end
local opts = vim.ui.img.get(id)
if type(opts) ~= 'table' or opts.row ~= 1 or opts.col ~= 1 then
  print('FAIL: vim.ui.img.get did not return the placed options')
  vim.cmd('cq!')
end
vim.ui.img.set(id, { row = 2, col = 1 })
local updated = vim.ui.img.get(id)
if type(updated) ~= 'table' or updated.row ~= 2 then
  print('FAIL: vim.ui.img.set(id, opts) did not update placement')
  vim.cmd('cq!')
end
vim.ui.img.del(id)
if vim.ui.img.get(id) ~= nil then
  print('FAIL: vim.ui.img.del did not remove the image')
  vim.cmd('cq!')
end
print(string.format('PASS: vim.ui.img set/get/update/del on Neovim %d.%d', version.major, version.minor or 0))
