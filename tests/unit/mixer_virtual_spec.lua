--- Deterministic specs for mixer send effect virtual text (ADR-0094).
--
-- Checks that each instrument's send stem is labelled with the vetted effect
-- chain controlling its numeric bus, that slider variants resolve the same
-- names, and that swapping or removing the mixer clears stale labels.
---@module 'tests.unit.mixer_virtual_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local mixer = require('strdl.mixer')
local mixer_virtual = require('strdl.mixer_virtual')
local scaffold = require('strdl.scaffold')

local NS = vim.api.nvim_create_namespace('strdl_mixer_virtual')

--- Collect row -> label for every mixer effect extmark in one buffer.
---@param bufnr bufnr Target buffer.
---@return table<number,string> Labels indexed by zero-based row.
---@private
local function labels(bufnr)
  local out = {}
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  for _, mark in ipairs(marks) do
    out[mark[2]] = mark[4].virt_text[1][1]
  end
  return out
end

--- Create a scratch buffer from the canonical scaffold.
---@return bufnr New scratch buffer.
---@private
local function scratch()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, scaffold.lines())
  vim.cmd('let &undolevels = &undolevels')
  return bufnr
end

mixer_virtual.setup({ enabled = true })

--- Each instrument send stem names the effect chain on its target bus.
test.run('mixer send stems carry the bus effect label', function()
  local bufnr = scratch()
  local _, err = mixer.apply(bufnr, 'studio')
  test.eq(err, nil, 'studio applies')
  local after = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local count = mixer_virtual.refresh(bufnr)
  test.eq(count, 7, 'every studio send stem is labelled')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n'),
    table.concat(after, '\n'), 'virtual text never mutates buffer text')
  local labelled = labels(bufnr)
  local seen = { dub = 0, space = 0 }
  for row, line in ipairs(after) do
    local bus_id = line:match('^%s*%w+%.bus%((%d+)%)%.busgain%(')
    if bus_id then
      test.eq(labelled[row - 1], bus_id == '1' and 'dub' or 'space',
        'send stem names its bus effect')
      seen[labelled[row - 1]] = seen[labelled[row - 1]] + 1
    end
  end
  test.eq(seen.dub, 3, 'three stems label dub')
  test.eq(seen.space, 4, 'four stems label space')
  test.eq(mixer_virtual.refresh(bufnr), 7, 'refresh is idempotent')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Swapping and removing the mixer update or clear the labels cleanly.
test.run('mixer effect labels follow swaps, slider variants and removal', function()
  local bufnr = scratch()
  local _, err = mixer.apply(bufnr, 'studio', { variant = 'sliders' })
  test.eq(err, nil, 'studio sliders applies')
  test.eq(mixer_virtual.refresh(bufnr), 7, 'slider bus chains resolve effect names')
  local labelled = labels(bufnr)
  local values = {}
  for _, name in pairs(labelled) do values[name] = true end
  test.eq(values.dub, true, 'slider bus 1 resolves dub')
  test.eq(values.space, true, 'slider bus 2 resolves space')

  local _, swap_err = mixer.apply(bufnr, 'warm')
  test.eq(swap_err, nil, 'warm preset applies')
  test.eq(mixer_virtual.refresh(bufnr), 2, 'only warm send stems remain labelled')
  labelled = labels(bufnr)
  for _, name in pairs(labelled) do
    test.eq(name, 'warm', 'swapped mixer labels warm')
  end

  local _, off_err = mixer.apply(bufnr, 'off')
  test.eq(off_err, nil, 'mixer off succeeds')
  test.eq(mixer_virtual.refresh(bufnr), 0, 'off clears every label')
  test.eq(next(labels(bufnr)), nil, 'no stale mixer effect extmarks remain')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.finish()
