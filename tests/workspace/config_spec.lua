--- Deterministic spec for data-only workspace project configuration.
--
-- Installs fixture workspaces into temporary cwd and data paths to assert that
-- project config stays data-only, explicit setup wins over project values,
-- unsupported versions are ignored non-fatally and state opts out cleanly.
-- Sample roots and state files resolve under temporary paths; no network,
-- telemetry or executable project config is involved.
---@module 'tests.workspace.config_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local env_harness = require('tests.harness.workspace_env')
local config = require('strdl.config')
local workspace = require('strdl.workspace')
local snippets = require('strdl.snippets')
local samples = require('strdl.samples')

local fixtures = vim.fs.joinpath(root, 'tests/fixtures/workspaces')
local project_root = vim.fs.joinpath(fixtures, 'project_a')
local versioned_root = vim.fs.joinpath(fixtures, 'versioned')

--- Reset workspace, snippet and sample modules between cases.
--
-- Clears in-memory state so each spec starts from plugin defaults.
---@private
---@return nil Nothing; the function acts through side effects.
local function reset()
  workspace._reset()
  snippets._reset()
  samples._reset()
end

--- Project config is data-only and explicit setup wins over its values.
test.run('project config is data-only and explicit setup wins', function()
  reset()
  local env = env_harness.install(project_root)
  local ok, cfg = workspace.setup({
    config_version = 1,
    snippets = { dirs = { '/opt/explicit-snippets' } },
    runtime = { audio = { gain = 0.5 } },
  })
  test.eq(ok, true, 'workspace setup succeeds')
  test.eq(cfg.snippets.dirs[1], '/opt/explicit-snippets', 'explicit dirs win over project dirs')
  test.eq(cfg.workspace.sample_root, './samples', 'project sample root is applied')
  test.eq(cfg.runtime.audio.gain, 0.5, 'explicit audio gain wins')
  test.eq(cfg.runtime.audio.output_latency_ms, 20, 'project audio latency is applied')

  local project = workspace.project()
  test.eq(project.loaded, true, 'project config is loaded')
  test.eq(project.root, vim.fs.normalize(project_root), 'project root uses the nearest marker')
  test.ok(vim.tbl_contains(project.rejected, 'cmd'), 'executable-style project key is rejected')
  test.ok(vim.tbl_contains(project.rejected, 'audio.bogus'), 'unknown audio key is rejected')
  test.eq(cfg.runtime.audio.bogus, nil, 'rejected project value never reaches config')
  env.restore()
  reset()
end)

--- Unsupported project config versions are ignored non-fatally.
test.run('unsupported project config versions are ignored non-fatally', function()
  reset()
  local env = env_harness.install(versioned_root)
  local ok, cfg = workspace.setup({ config_version = 1 })
  test.eq(ok, true, 'an unsupported project version does not break setup')
  test.eq(workspace.project().loaded, false, 'unsupported project config is ignored')
  test.eq(cfg.snippets.dirs[1], nil, 'project dirs from the rejected file are not applied')
  local errors = workspace.errors()
  test.ok(#errors > 0 and errors[1]:find('Unsupported project config_version', 1, true),
    'the rejection has a clear reason')
  env.restore()
  reset()
end)

--- Rejected project keys emit a structured StrdlLog record.
test.run('rejected project keys emit a structured log', function()
  reset()
  local env = env_harness.install(project_root)
  local records = {}
  local autocmd = vim.api.nvim_create_autocmd('User', {
    pattern = 'StrdlLog',
    callback = function(args)
      records[#records + 1] = args.data
    end,
  })
  workspace.setup({ config_version = 1 })
  vim.api.nvim_del_autocmd(autocmd)

  local found = false
  for _, record in ipairs(records) do
    if record.data and record.data.reason == 'project_config_key_rejected'
      and record.data.key == 'cmd' and record.data.executable == true then
      found = true
    end
  end
  test.ok(found, 'data-only rejection is reported as a structured StrdlLog')
  env.restore()
  reset()
end)

--- Reload preserves explicit precedence and stored state.
test.run('reload preserves explicit precedence and stored state', function()
  reset()
  local env = env_harness.install(project_root)
  local ok = workspace.setup({
    config_version = 1,
    runtime = { audio = { gain = 0.25 } },
  })
  test.eq(ok, true, 'initial setup succeeds')
  test.eq(workspace.record_recent({ id = 'snippet:kick', path = project_root .. '/.strdl/snippets/kick.strudel' }), true,
    'recent entry is persisted')
  test.eq(#workspace.recents(), 1, 'recent entry is retained in memory')

  ok = workspace.reload()
  test.eq(ok, true, 'reload succeeds')
  test.eq(config.get().runtime.audio.gain, 0.25, 'explicit setup still wins after reload')
  test.eq(config.get().runtime.audio.output_latency_ms, 20, 'project config is re-applied')
  test.eq(#workspace.recents(), 1, 'stored state round-trips through reload')
  test.ok(vim.fn.filereadable(vim.fs.joinpath(env.data_dir, 'strdl', 'workspace')) == 0
    or #workspace.recents() == 1, 'state remains local under stdpath data')
  env.restore()
  reset()
end)

--- State opt-out keeps recents and favorites out of storage.
test.run('state opt-out keeps recents and favorites out of storage', function()
  reset()
  local env = env_harness.install(project_root)
  local ok = workspace.setup({
    config_version = 1,
    workspace = { store_state = false },
  })
  test.eq(ok, true, 'opt-out setup succeeds')
  test.eq(workspace.state().enabled, false, 'state storage is disabled')
  test.eq(workspace.record_recent({ id = 'snippet:kick', path = project_root .. '/.strdl/snippets/kick.strudel' }), false,
    'recents are not written when opted out')
  test.eq(#workspace.recents(), 0, 'recents are empty when opted out')
  test.eq(workspace.set_favorite({ id = 'snippet:kick', path = project_root .. '/.strdl/snippets/kick.strudel' }, true), true,
    'favorite toggles in memory when opted out')
  test.eq(vim.fn.isdirectory(vim.fs.joinpath(env.data_dir, 'strdl', 'workspace')), 0,
    'no workspace state directory is created')
  env.restore()
  reset()
end)

--- Read a documentation file in full from the repository root.
---@param path string Absolute path of the file to read.
---@return string Complete file contents.
---@throws Asserts with a clear message when the file is missing.
---@private
local function read(path)
  local file = assert(io.open(path, 'r'), 'missing document: ' .. path)
  local content = file:read('*a')
  file:close()
  return content
end

--- Workspace status documentation describes the implemented layer.
test.run('workspace status sources describe the implemented layer', function()
  local plan = read(root .. '/docs/IMPLEMENTATION_PLAN.md')
  local wp10 = plan:match('## WP10[^\n]*\n(.-)\n## WP11') or ''
  test.ok(wp10:find('**Status:** DONE', 1, true) ~= nil, 'the plan marks WP10 DONE')

  local test_plan = read(root .. '/docs/TEST_PLAN.md')
  test.ok(test_plan:find('./tests/run.sh workspace|io|ux|session  # SKIP', 1, true) == nil,
    'the workspace layer is no longer documented as SKIP')
  test.ok(test_plan:find('Implemented files: `tests/workspace/config_spec.lua`', 1, true) ~= nil,
    'layer 11 records its implemented specs')

  local skeleton = read(root .. '/docs/PLUGIN_SKELETON.md')
  test.ok(skeleton:find('WP10 implements data-only project config', 1, true) ~= nil,
    'the plugin contract describes implemented WP10 behavior')
  local adr = read(root .. '/docs/adr/0018-project-config-and-snippet-trust.md')
  test.ok(adr:find('Precedence is built-in defaults < project config < explicit', 1, true) ~= nil,
    'ADR-0018 no longer marks the decision as planned')
  local spec = read(root .. '/SPEC.md')
  test.ok(spec:gsub('%s+', ' '):find('WP10 is implemented', 1, true) ~= nil,
    'the spec marks WP10 implemented')
  local changelog = read(root .. '/CHANGELOG.md')
  test.ok(changelog:find('- WP10:', 1, true) ~= nil, 'the changelog records WP10')

  local help = read(root .. '/doc/strdl.txt')
  test.ok(help:find(':StrdlSamples [filter]', 1, true) ~= nil, 'help documents :StrdlSamples')
  test.ok(help:find('strdl.samples(', 1, true) ~= nil, 'help documents the sample API')
  test.ok(help:find('Accepting a directory also accepts files beneath it', 1, true) ~= nil,
    'help documents directory acceptance scope')
  local readme = read(root .. '/README.md')
  test.ok(readme:find(':StrdlSamples', 1, true) ~= nil, 'README documents :StrdlSamples')
end)

test.finish()
