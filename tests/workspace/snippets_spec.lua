--- Deterministic spec for workspace snippet trust and picking.
--
-- Installs temporary workspace fixtures to assert stable ids and metadata,
-- explicit trust for external and symlinked snippet roots, deny/allow policy,
-- and data-path persistence of recents and favorites. Snippet roots use
-- temporary paths and picks never evaluate; no network, LSP or browser is used.
---@module 'tests.workspace.snippets_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local env_harness = require('tests.harness.workspace_env')
local ui_harness = require('tests.harness.ui_select')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local workspace = require('strdl.workspace')
local snippets = require('strdl.snippets')
local samples = require('strdl.samples')

local fixtures = vim.fs.joinpath(root, 'tests/fixtures/workspaces')
local project_root = vim.fs.joinpath(fixtures, 'project_a')
local escaping_root = vim.fs.joinpath(fixtures, 'escaping')
local external_path = vim.fs.joinpath(fixtures, 'project_b/external_snippets/outside.strudel')

--- Write content to a file, creating the fixture on disk.
---@param path string Destination file path.
---@param content string Text to write.
---@throws Asserts when the file cannot be opened.
---@private
---@return nil Nothing; the function acts through side effects.
local function write_file(path, content)
  local file = assert(io.open(path, 'w'))
  file:write(content)
  file:close()
end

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

--- Workspace snippets have stable ids and metadata.
test.run('workspace snippets have stable ids and metadata', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1, snippets = { builtin = false } }), true, 'workspace setup succeeds')

  local entries = snippets.available({})
  test.eq(#entries, 1, 'project snippet root is discovered')
  test.eq(entries[1].id, 'snippet:.strdl/snippets/kick.strudel', 'id is stable and workspace-relative')
  test.eq(entries[1].name, 'Fixture kick', 'title metadata is applied')
  test.ok(vim.tbl_contains(entries[1].tags, 'drums'), 'tag metadata is applied')

  local filtered = snippets.available({ filter = 'fixture' })
  test.eq(#filtered, 1, 'metadata filtering works on workspace snippets')
  env.restore()
  reset()
end)

--- External snippets require explicit acceptance before loading.
test.run('external snippets require explicit acceptance', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1, snippets = { builtin = false } }), true, 'workspace setup succeeds')

  local bufnr, err = snippets.load(external_path, { action = 'preview_only' })
  test.eq(bufnr, false, 'untrusted external snippet is refused')
  err = assert(err, 'err is available')
  test.eq(err.code, 'external_path_untrusted', 'refusal has a stable reason')

  test.eq(workspace.accept_external(external_path), true, 'explicit acceptance succeeds')
  local result, load_err = snippets.load(external_path, { action = 'preview_only' })
  test.ok(result ~= false, 'accepted external snippet loads')
  test.eq(load_err, nil, 'accepted load has no error')

  env.restore()
  reset()
end)

--- Project config cannot implicitly trust an escaping snippet root.
test.run('project config cannot implicitly trust an escaping snippet root', function()
  reset()
  local env = env_harness.install(escaping_root)
  test.eq(workspace.setup({ config_version = 1, snippets = { builtin = false } }), true, 'workspace setup succeeds')

  local entries = snippets.available({})
  test.eq(#entries, 0, 'an escaping project snippet root is not listed')
  local found = false
  for _, err in ipairs(snippets.errors()) do
    if err.message:find('explicit acceptance', 1, true) then
      found = true
    end
  end
  test.ok(found, 'the escape produces an explicit trust warning')

  local external_dir = vim.fs.dirname(external_path)
  test.eq(workspace.accept_external(external_dir, { context = 'snippet_dir' }), true,
    'the external root can be accepted explicitly')
  entries = snippets.available({})
  test.eq(#entries, 1, 'accepted root is discovered')
  test.ok(vim.startswith(entries[1].id, 'snippet:'), 'accepted external snippet id is stable')
  test.eq(entries[1].name, 'Outside snippet', 'accepted external snippet metadata is read')
  local result, load_err = snippets.load(entries[1], { action = 'preview_only' })
  test.ok(result ~= false, 'accepted directory authorizes loading its snippet files')
  test.eq(load_err, nil, 'accepted directory load has no trust error')

  env.restore()
  reset()
end)

--- Deny and allow modes honor the configured trust policy.
test.run('deny and allow modes honor the configured trust policy', function()
  reset()
  local env = env_harness.install(project_root)

  test.eq(workspace.setup({ config_version = 1, snippets = { trust_external = 'deny', builtin = false } }), true, 'deny setup succeeds')
  local _, denied = snippets.load(external_path, { action = 'preview_only' })
  denied = assert(denied, 'denied is available')
  test.eq(denied.code, 'external_path_denied', 'deny mode refuses before reading')

  test.eq(workspace.setup({ config_version = 1, snippets = { trust_external = 'allow', builtin = false } }), true, 'allow setup succeeds')
  local result, allowed_err = snippets.load(external_path, { action = 'preview_only' })
  test.ok(result ~= false, 'allow mode loads the external snippet')
  test.eq(allowed_err, nil, 'allow mode has no error')

  env.restore()
  reset()
end)

--- Deny mode refuses explicit external acceptance.
test.run('deny mode refuses explicit external acceptance', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1, snippets = { trust_external = 'deny', builtin = false } }), true,
    'deny setup succeeds')

  local accepted, accept_err = workspace.accept_external(external_path)
  test.eq(accepted, false, 'deny mode refuses explicit acceptance')
  test.eq(accept_err and accept_err.code, 'external_path_denied', 'refusal has a stable reason')

  local _, denied = snippets.load(external_path, { action = 'preview_only' })
  denied = assert(denied, 'denied is available')
  test.eq(denied.code, 'external_path_denied', 'explicit acceptance cannot bypass deny mode')

  env.restore()
  reset()
end)

--- A symlink escape is not trusted implicitly.
test.run('symlink escape is not trusted implicitly', function()
  reset()
  local temp_root = vim.fn.tempname()
  local snippet_dir = vim.fs.joinpath(temp_root, '.strdl', 'snippets')
  vim.fn.mkdir(snippet_dir, 'p')
  write_file(vim.fs.joinpath(temp_root, 'package.json'), '{}\n')
  write_file(vim.fs.joinpath(temp_root, '.strdl', 'config.json'),
    '{"config_version":1,"snippet_dirs":[".strdl/snippets"]}\n')
  local link = vim.fs.joinpath(snippet_dir, 'escape.strudel')
  local uv = vim.uv or vim.loop
  test.eq(uv.fs_symlink(external_path, link), true, 'escaping symlink fixture is created')

  local env = env_harness.install(temp_root)
  test.eq(workspace.setup({ config_version = 1, snippets = { builtin = false } }), true, 'workspace setup succeeds')

  local entries = snippets.available({})
  local escaped = false
  for _, entry in ipairs(entries) do
    if entry.path:match('escape%.strudel$') then
      escaped = true
    end
  end
  test.eq(escaped, false, 'symlink target outside the project is not discovered implicitly')

  test.eq(workspace.accept_external(external_path), true, 'the symlink target can be accepted explicitly')
  entries = snippets.available({})
  local accepted_entry = false
  for _, entry in ipairs(entries) do
    if entry.path:match('escape%.strudel$') then
      accepted_entry = true
    end
  end
  test.ok(accepted_entry, 'explicit acceptance authorizes the resolved symlink target')

  env.restore()
  vim.fn.delete(temp_root, 'rf')
  reset()
end)

--- The picker records recents and favorites under data without evaluating.
test.run('picker records recents and favorites persist under data', function()
  reset()
  local env = env_harness.install(project_root)
  test.eq(workspace.setup({ config_version = 1, snippets = { builtin = false } }), true, 'workspace setup succeeds')

  local restores = {}
  local eval_calls = 0
  stub(runtime, 'instance', function()
    return { evaluate = function()
      eval_calls = eval_calls + 1
    end }
  end, restores)

  local ui = ui_harness.install(function(items)
    return items[1]
  end)
  test.eq(snippets.fallback_pick({ action = 'preview_only' }), true, 'fallback picker opens')
  ui_harness.restore(ui)

  local recents = workspace.recents()
  test.eq(#recents, 1, 'picker records one recent entry')
  test.ok(vim.startswith(recents[1].id, 'snippet:'), 'recent entry uses the stable id')
  test.eq(eval_calls, 0, 'picking never evaluates')

  local entry = snippets.available({})[1]
  test.eq(workspace.toggle_favorite(entry), true, 'favorite is enabled')
  local state_path = vim.fs.joinpath(env.data_dir, 'strdl', 'workspace',
    (vim.fs.normalize(project_root):gsub('[^%w_.-]', '_')):sub(1, 120) .. '.json')
  test.eq(vim.fn.filereadable(state_path), 1, 'state file is written under stdpath data')
  test.eq(workspace.toggle_favorite(entry), false, 'favorite is toggled off')

  for i = #restores, 1, -1 do
    restores[i]()
  end
  env.restore()
  reset()
end)

test.finish()
