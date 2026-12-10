local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local reference = require('strdl.reference')
local picker = require('strdl.reference_picker')
local telescope = require('strdl.telescope')

reference.setup({ path = root .. '/tests/fixtures/reference.json' })

test.run('reference picker lists entries and formats rows', function()
  local entries = picker.available({})
  test.ok(#entries > 0, 'reference entries are available')
  test.eq(type(entries[1].path), 'string', 'picker rows have a stable path')
  test.ok(#picker.format_item(entries[1]) > 0, 'rows are formatted')
  local filtered = picker.available({ filter = 'note' })
  test.ok(#filtered > 0 and #filtered < #entries, 'filter narrows the catalogue')
end)

test.run('reference picker preview omits the strdl reference prefix', function()
  local entry = picker.available({ filter = 'note' })[1]
  local lines = picker.preview_lines(entry)
  test.ok(type(lines) == 'table' and #lines > 0, 'preview lines exist')
  test.eq(lines[1]:find('strdl reference', 1, true), nil, 'title is plain')
  test.eq(lines[1], entry.longname, 'title uses the long name')
end)

test.run('reference picker actions are validated', function()
  test.eq(picker.normalize_action('show'), 'show', 'default show action')
  test.eq(picker.normalize_action('insert_example'), 'insert_example', 'insert action')
  test.eq(picker.normalize_action('bogus'), nil, 'unknown action is rejected')
  test.ok(picker.format_action({ action = 'insert_example' }):find('<C-i>', 1, true) ~= nil,
    'insert action advertises its binding')
end)

test.run('reference picker inserts an example without evaluating', function()
  local bufnr = vim.api.nvim_create_buf(true, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'line one' })
  local entry = { name = 'note', examples = { 'note("c4 e4")' } }
  test.eq(picker.load(entry, { action = 'insert_example', bufnr = bufnr }), true,
    'example inserted')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[2], 'note("c4 e4")', 'example text is inserted at the cursor row')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('reference picker is exported through the telescope extension', function()
  local extension = telescope.extension()
  test.eq(type(extension.exports.reference), 'function', 'reference picker export exists')
end)

test.finish()
