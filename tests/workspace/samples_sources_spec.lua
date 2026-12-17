--- Deterministic specs for the combined sample picker sources.
--
-- Uses the project sample fixture to check that local files, network sample
-- maps, curated snippets and sample-tagged reference examples are merged in a
-- stable order, that virtual rows load without a trust grant, and that the
-- 'all:' picker spec reaches the shared fallback. No network or evaluation.
---@module 'tests.workspace.samples_sources_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local env_harness = require('tests.harness.workspace_env')
local ui_harness = require('tests.harness.ui_select')
local samples = require('strdl.samples')
local sample_maps = require('strdl.sample_maps')
local workspace = require('strdl.workspace')

local project_root = vim.fs.joinpath(root, 'tests/fixtures/workspaces/project_a')

--- Reset workspace and sample module state between cases.
---@private
---@return nil Nothing; the function acts through side effects.
local function reset()
  workspace._reset()
  samples._reset()
end

--- Find one entry by id in a list of picker rows.
---@param entries table[] Picker rows to scan.
---@param id string Id to find.
---@return table|nil Matching row or nil.
---@private
local function by_id(entries, id)
  for _, entry in ipairs(entries) do
    if entry.id == id then
      return entry
    end
  end
  return nil
end

--- Emulate Neovim 0.11's `vim.fs.abspath`, which joins the cwd for URLs.
---
--- The helper makes the version difference deterministic so this spec guards
--- virtual URIs on every supported Neovim version, not just 0.11.
---@param path string Path to resolve.
---@return string Absolute path joined with cwd when the input is relative.
---@private
local function legacy_abspath(path)
  if path:sub(1, 1) == '/' then
    return path
  end
  return vim.fn.getcwd() .. '/' .. path
end

--- All available sources merge in a stable order with usable rows.
test.run('all sample sources merge into one deterministic picker list', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1 }), true, 'workspace setup succeeds')

  local entries = samples.available_all({})
  local counts = {}
  for _, entry in ipairs(entries) do
    counts[entry.source] = (counts[entry.source] or 0) + 1
    if entry.virtual then
      test.ok(type(entry.lines) == 'table' and #entry.lines > 0, 'virtual row carries source lines')
    end
  end
  test.eq(counts.sample, 2, 'trusted local sample files are listed')
  test.eq(counts['sample-map'], #sample_maps.NETWORK, 'every runtime sample map is listed')
  test.ok((counts.snippet or 0) >= 5, 'sample-focused curated snippets are listed')
  test.ok((counts.reference or 0) >= 100, 'sample-tagged reference examples are listed')
  test.eq(entries[1].source, 'sample', 'local files come first')

  local again = samples.available_all({})
  test.eq(#again, #entries, 'repeated discovery is deterministic')
  env.restore()
  reset()
end)

--- A network map row inserts its samples() call without fetching.
test.run('network sample map rows load without trust or network access', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1 }), true, 'workspace setup succeeds')

  local entry = by_id(samples.available_all({}), 'sample:network/uzu-drumkit')
  test.ok(entry ~= nil, 'the uzu-drumkit map is available')
  test.eq(entry.virtual, true, 'map row is virtual')
  test.eq(workspace.is_trusted(entry.path), false, 'map path needs no trust grant')
  test.eq(entry.lines[1], "samples('https://raw.githubusercontent.com/tidalcycles/uzu-drumkit/main/strudel.json')",
    'map row inserts the official samples() call')

  local lines = samples.preview_lines(entry)
  test.eq(table.concat(lines, '\n'), entry.lines[1], 'preview uses prepared lines')
  local result, err = samples.load(entry, { action = 'preview_only' })
  test.ok(result ~= false, 'map row loads without an external path')
  test.eq(err, nil, 'map load has no error')

  env.restore()
  reset()
end)

--- Virtual URIs need no trust grant even where abspath treats them as relative.
test.run('virtual sample URIs stay untrusted with legacy abspath', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1 }), true, 'workspace setup succeeds')
  local original_abspath = vim.fs.abspath
  local ok, err = pcall(function()
    vim.fs.abspath = legacy_abspath
    test.eq(workspace.is_trusted('strdl://sample-map/uzu-drumkit'), false,
      'a network map URI needs no trust grant')
    test.eq(workspace.is_trusted('strdl://sample-snippet/kick'), false,
      'a virtual snippet URI needs no trust grant')
  end)
  vim.fs.abspath = original_abspath
  if not ok then
    error(err)
  end
  env.restore()
  reset()
end)

--- Filtering searches map names, descriptions and sample code.
test.run('combined sample filtering matches names and source lines', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1 }), true, 'workspace setup succeeds')

  local by_name = samples.available_all({ filter = 'uzu-drumkit' })
  test.ok(by_id(by_name, 'sample:network/uzu-drumkit') ~= nil, 'filter matches a map name')
  local by_url = samples.available_all({ filter = 'tidalcycles/uzu-drumkit' })
  test.ok(by_id(by_url, 'sample:network/uzu-drumkit') ~= nil, 'filter matches the map URL in code')
  test.eq(#samples.available_all({ filter = 'no-such-sample-source-xyz' }), 0,
    'a missing filter matches nothing')

  env.restore()
  reset()
end)

--- The all: spec drives the shared fallback picker over combined rows.
test.run('the all sample spec opens the fallback picker over combined rows', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1 }), true, 'workspace setup succeeds')

  local calls = {}
  local ui = ui_harness.install(function(items, opts, call)
    calls[#calls + 1] = { count = #items, prompt = opts.prompt, call = call }
    if opts.prompt:find('action', 1, true) then
      for _, action in ipairs(items) do
        if action.action == 'preview_only' then
          return action
        end
      end
    end
    return items[1]
  end)
  local result = samples.pick('all:', {})
  ui_harness.restore(ui)

  test.eq(result, true, 'the combined picker opens')
  test.eq(#calls, 2, 'fallback asks for an action before a sample')
  test.ok(calls[2].count >= 100, 'the sample prompt shows the combined library')
  test.eq(calls[2].prompt, 'Strdl samples', 'combined picker has its own prompt')

  local ok, err = samples.pick('remote:', {})
  test.eq(ok, false, 'unsupported sample sources are refused')
  test.eq(err.code, 'unsupported_sample_source', 'refusal has a stable code')

  env.restore()
  reset()
end)

test.finish()
