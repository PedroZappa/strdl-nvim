--- Deterministic spec for workspace sample discovery and picking.
--
-- Uses temporary workspace fixtures, a fake `vim.ui.select` and a Telescope
-- stub to assert stable relative sample ids, external-root trust, picker
-- delegation and previews. Sample roots are temporary paths, picks never
-- evaluate and local browsing makes no process or network calls.
---@module 'tests.workspace.samples_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local env_harness = require('tests.harness.workspace_env')
local ui_harness = require('tests.harness.ui_select')
local telescope_stub = require('tests.harness.telescope_stub')
local api = require('strdl.api')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local workspace = require('strdl.workspace')
local snippets = require('strdl.snippets')
local samples = require('strdl.samples')
local telescope = require('strdl.telescope')

local fixtures = vim.fs.joinpath(root, 'tests/fixtures/workspaces')
local project_root = vim.fs.joinpath(fixtures, 'project_a')
local external_root = vim.fs.joinpath(fixtures, 'project_b/external_samples')

--- Reset workspace, snippet and sample modules between cases.
---@private
---@return nil Nothing; the function acts through side effects.
local function reset()
  workspace._reset()
  snippets._reset()
  samples._reset()
end

--- Replace a table field and register a closure that restores it.
---@param tbl table Table whose field is replaced.
---@param key string Field name to stub.
---@param value any Replacement value.
---@param restores table[] Accumulator for restore closures.
---@private
---@return nil Nothing; the function acts through side effects.
local function stub(tbl, key, value, restores)
  local original = tbl[key]
  restores[#restores + 1] = function()
    tbl[key] = original
  end
  tbl[key] = value
end

--- Local samples resolve from the temporary workspace sample root.
test.run('local samples resolve from the workspace sample root', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1 }), true, 'workspace setup succeeds')

  local entries = samples.available({})
  test.eq(#entries, 2, 'both fixture samples are discovered')
  test.eq(entries[1].id, 'sample:samples/bd.wav', 'sample ids are stable and relative')
  test.eq(entries[1].lines[1], 'samples/bd.wav', 'sample entry carries a relative reference')
  test.eq(entries[2].id, 'sample:samples/subdir/hat.mp3', 'nested samples use relative ids')
  env.restore()
  reset()
end)

--- An accepted external sample root authorizes file previews.
test.run('accepted external sample root authorizes file previews', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1 }), true, 'workspace setup succeeds')
  test.eq(workspace.accept_external(external_root), true, 'external sample root is accepted')

  local entries = samples.available({ root = external_root })
  test.eq(#entries, 1, 'accepted external sample root is discovered')
  local lines, err = samples.preview_lines(entries[1])
  test.ok(lines ~= nil, 'accepted directory authorizes loading its sample files')
  test.eq(err, nil, 'accepted sample preview has no trust error')

  env.restore()
  reset()
end)

--- An absolute Windows root must not be joined onto the workspace root.
test.run('an absolute drive path is never joined onto the workspace root', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1 }), true, 'workspace setup succeeds')
  local original_joinpath = vim.fs.joinpath
  local original_abspath = vim.fs.abspath
  local original_normalize = vim.fs.normalize
  local joined = {}
  rawset(vim.fs, 'joinpath', function(base, path, ...)
    joined[#joined + 1] = { base = base, path = path }
    return original_joinpath(base, path, ...)
  end)
  -- Keep the stub focused on samples' own joins: abspath and normalize on a
  -- non-Windows host would otherwise join the drive path with the cwd.
  rawset(vim.fs, 'abspath', function(path)
    return path
  end)
  rawset(vim.fs, 'normalize', function(path)
    return path
  end)
  local ok, err = pcall(function()
    samples.available({ root = 'C:/external-samples' })
  end)
  vim.fs.joinpath = original_joinpath
  vim.fs.abspath = original_abspath
  vim.fs.normalize = original_normalize
  assert(ok, err)
  for _, call in ipairs(joined) do
    test.ok(not (call.base == project_root and call.path == 'C:/external-samples'),
      'the drive path is not treated as a relative sample root')
  end
  env.restore()
  reset()
end)

--- `samples(local:)` browses locally with no process calls or evaluation.
test.run('samples(local:) uses the shared fallback without network or evaluation', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1 }), true, 'workspace setup succeeds')

  local restores = {}
  local eval_calls = 0
  local network_calls = 0
  stub(runtime, 'instance', function()
    return { evaluate = function()
      eval_calls = eval_calls + 1
    end }
  end, restores)
  stub(vim.fn, 'jobstart', function()
    network_calls = network_calls + 1
    return -1
  end, restores)
  stub(vim.fn, 'system', function()
    network_calls = network_calls + 1
    return ''
  end, restores)

  local ui = ui_harness.install(function(items, opts)
    if opts.prompt == 'Strdl local samples' then
      return items[1]
    end
    return items[1]
  end)
  local result = api.samples('local:', { action = 'preview_only' })
  ui_harness.restore(ui)

  test.eq(result, true, 'the sample picker opens')
  test.eq(network_calls, 0, 'browsing local samples makes no external process calls')
  test.eq(eval_calls, 0, 'sample picks never evaluate')
  local recents = workspace.recents()
  test.eq(#recents, 1, 'sample pick is recorded as a recent entry')
  test.ok(vim.startswith(recents[1].id, 'sample:'), 'sample recent uses the sample id')

  for i = #restores, 1, -1 do
    restores[i]()
  end
  env.restore()
  reset()
end)

--- Telescope sample export follows the shared picker contract.
test.run('Telescope sample export uses the shared picker contract', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1 }), true, 'workspace setup succeeds')

  local stub_state = telescope_stub.install({})
  local extension = telescope.extension()
  test.eq(type(extension.exports.samples), 'function', 'the strdl extension exports a sample picker')
  extension.exports.samples({})
  test.ok(stub_state.found, 'the shared Telescope picker opens for samples')
  test.eq(stub_state.picker.prompt_title, 'Strdl local samples', 'sample picker has its own prompt title')
  local displays = {}
  for _, entry in ipairs(stub_state.finder.results) do
    displays[#displays + 1] = entry.name
  end
  test.eq(table.concat(displays, ','), 'bd.wav,hat.mp3', 'sample entries use the shared result shape')

  local preview_buf = vim.api.nvim_create_buf(false, true)
  stub_state.previewer.define_preview({ state = { bufnr = preview_buf } }, { value = stub_state.finder.results[1] })
  test.eq(vim.api.nvim_buf_get_lines(preview_buf, 0, -1, true)[1], 'samples/bd.wav', 'preview uses the sample reference')
  test.eq(vim.bo[preview_buf].filetype, 'strudel', 'preview uses canonical syntax highlighting')

  telescope_stub.restore(stub_state)
  env.restore()
  reset()
end)

--- `:StrdlSamples` delegates to the canonical sample API.
test.run('sample command delegates to the canonical API', function()
  reset()
  local env = env_harness.install(project_root)
  require('strdl').setup({ config_version = 1 })
  test.eq(vim.api.nvim_get_commands({}).StrdlSamples ~= nil, true, 'StrdlSamples is registered')

  local restores = {}
  local called = {}
  local strdl = require('strdl')
  stub(strdl, 'samples', function(spec, opts)
    called.spec = spec
    called.opts = opts
  end, restores)
  vim.cmd('StrdlSamples kick')
  test.eq(called.spec, 'all:', 'command uses the combined sample source')
  test.eq(called.opts.filter, 'kick', 'command forwards the filter')
  for i = #restores, 1, -1 do
    restores[i]()
  end
  env.restore()
  reset()
end)

test.finish()
