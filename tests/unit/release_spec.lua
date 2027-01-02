--- Deterministic unit spec for release metadata and CI/workflow contracts.
--
-- Reads repository files to assert compatibility pins, release notes,
-- roadmap links, CI job matrices, opt-in integration gates, developer targets
-- and ABI-check coverage. Every case is a static source/documentation drift
-- guard, not behavioral verification: a green check here proves the text says
-- the right thing, not that the real server, browser, CI or integration script
-- ran successfully. Runtime behavior belongs to the runtime, LSP, helper and
-- opt-in integration specs. Purely local file inspection; no network or real
-- tooling is invoked.
---@module 'tests.unit.release_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')

--- Read a local repository file into a string, failing loudly when missing.
---@param path string Absolute path of the file to read.
---@return string Full file contents.
---@throws Raises an assertion error when the file cannot be opened.
---@private
local function read(path)
  local file = assert(io.open(path, 'r'), 'missing release artifact: ' .. path)
  local content = file:read('*a')
  file:close()
  return content
end

test.run('first-release compatibility pins are stable', function()
  local config = require('strdl.config')
  local defaults = config.defaults()

  test.eq(config.CONFIG_VERSION, 1, 'config schema version')
  test.eq(config.PROTOCOL_VERSION, 'strdl/1', 'helper protocol version')
  test.eq(defaults.parser.abi, 15, 'Tree-sitter ABI pin')
  test.eq(defaults.parser.pin, '3.0.2', 'parser version pin')
  test.eq(defaults.lsp.pin, '1.9.4', 'language server pin')
  test.eq(defaults.runtime.provider, 'headless', 'default runtime provider')
  test.eq(defaults.runtime.engine.autoplay_gesture, false, 'autoplay consent default')
  test.eq(defaults.runtime.eval.auto_eval_mode, 'refresh_only', 'auto-eval default')
  test.eq(defaults.runtime.eval.in_flight, 'latest', 'in-flight policy pin')
end)

test.run('Strudel pin study and ADR-0066 record the 1.4.0 refresh', function()
  local manifest = read(root .. '/runtime-helper/package.json')
  for _, token in ipairs({
    '"@strudel/web": "1.4.0"', '"@strudel/repl": "1.4.0"',
    '"@strudel/draw": "1.3.0"', '"@strudel/hydra": "1.3.0"',
    '"hydra-synth": "1.4.0"',
  }) do
    test.ok(manifest:find(token, 1, true) ~= nil, 'helper pin set: ' .. token)
  end
  local study = read(root .. '/docs/archive/plans/STRUDEL_1_4_0_PIN_STUDY.md')
  test.ok(study:find('Do **not** refresh', 1, true) ~= nil,
    'study retains its historical defer decision')
  test.ok(study:find('unverified', 1, true) ~= nil,
    'study marks unverified behavior explicitly')
  local adr = read(root .. '/docs/adr/0063-defer-strudel-1-4-0-pin-refresh.md')
  test.ok(adr:find('Status:** Accepted', 1, true) ~= nil,
    'historical defer decision is recorded')
  local reopen = read(root .. '/docs/adr/0066-refresh-strudel-runtime-pins.md')
  test.ok(reopen:find('Reopens', 1, true) ~= nil
      and reopen:find('[ADR-0063]', 1, true) ~= nil,
    'ADR-0066 reopens the defer decision')
end)

test.run('release notes record the same pins', function()
  local text = read(root .. '/docs/RELEASE.md')
  for _, token in ipairs({
    'Neovim 0.11+', 'ABI 15', 'tree-sitter-strudel@3.0.2',
    'strudel-lsp-server@1.9.4', 'Node 24', 'config_version = 1',
    'strdl/1', 'No telemetry',
  }) do
    test.ok(text:find(token, 1, true) ~= nil, 'RELEASE.md records ' .. token)
  end

  local changelog = read(root .. '/CHANGELOG.md')
  test.ok(changelog:find('Unreleased', 1, true) ~= nil, 'changelog has an unreleased section')
end)

test.run('send-surface docs distinguish helper OSC from Strudel .osc()', function()
  local manual = read(root .. '/docs/USER_MANUAL.md')
  local help = read(root .. '/doc/strdl.txt')
  local reference = read(root .. '/lua/strdl/data/reference.json')
  test.ok(manual:find('Strudel send surface', 1, true) ~= nil,
    'user manual owns the send-surface section')
  test.ok(manual:find('not export `.osc()`', 1, true) ~= nil,
    'user manual states that .osc() is unavailable at the pin')
  test.ok(help:find('osc is not a function', 1, true) ~= nil,
    'help records the observed evaluation error')
  test.ok(reference:find('"name": "midi"', 1, true) ~= nil,
    'offline reference has the reachable midi entry')
  test.ok(reference:find('"name": "osc"', 1, true) ~= nil,
    'offline reference has the unavailable osc entry')
end)

test.run('DAW audio send workflow matches the shipped config keys', function()
  local manual = read(root .. '/docs/USER_MANUAL.md')
  local release = read(root .. '/docs/RELEASE.md')
  local audio = require('strdl.config').defaults().runtime.audio

  test.eq(audio.audio_device_name, false, 'output device override defaults off')
  test.eq(audio.multi_channel_orbits, false, 'multichannel orbits default off')
  test.ok(manual:find('### 10.2 Sending Strudel audio to a DAW', 1, true) ~= nil,
    'user manual owns the DAW send workflow section')
  test.ok(manual:find('nothing is routed implicitly', 1, true) ~= nil,
    'manual states that routing is never implicit')
  test.ok(manual:find('setSinkId', 1, true) ~= nil,
    'manual names the Web Audio device-selection call')
  for _, token in ipairs({
    'audio_device_name', 'multi_channel_orbits', 'BlackHole',
    'Loopback', 'JACK', 'PulseAudio',
  }) do
    test.ok(manual:find(token, 1, true) ~= nil,
      'user manual send workflow names ' .. token)
    test.ok(release:find(token, 1, true) ~= nil,
      'release send workflow names ' .. token)
  end
end)

test.run('external audio receive stays a documented limitation', function()
  local manual = read(root .. '/docs/USER_MANUAL.md')
  local reference = read(root .. '/lua/strdl/data/reference.json')
  local defaults = require('strdl.config').defaults()

  test.eq(defaults.runtime.audio.input, nil, 'no capture config key is shipped')
  test.ok(manual:find('### 10.3 Receiving external audio is not supported', 1, true) ~= nil,
    'user manual records the receive limitation')
  test.ok(manual:find('getUserMedia', 1, true) ~= nil,
    'manual names the implicit capture call')
  test.ok(manual:find('DAW-routable audio-in', 1, true) ~= nil,
    'manual states there is no general audio-in')
  test.ok(read(root .. '/doc/strdl.txt'):find(
    'Receiving external audio is unsupported at the pin', 1, true) ~= nil,
    'help states the receive limitation')
  test.ok(reference:find('"name": "K"', 1, true) ~= nil,
    'offline reference carries the K entry')
  test.ok(reference:find('audioin()', 1, true) ~= nil,
    'offline reference documents the Kabelsalat audioin effect example')
end)

test.run('other input sources stay scoped to the pinned build', function()
  local manual = read(root .. '/docs/USER_MANUAL.md')
  local reference = read(root .. '/lua/strdl/data/reference.json')

  test.ok(manual:find('### 10.4 Other live-coding input sources', 1, true) ~= nil,
    'user manual records the other-source evidence table')
  test.ok(manual:find('OSC receive and MQTT receive are not upstream Strudel features', 1, true) ~= nil,
    'manual states that receive bridges are new capabilities')
  test.ok(read(root .. '/doc/strdl.txt'):find(
    'receive are not upstream Strudel features', 1, true) ~= nil,
    'help states that receive bridges are new capabilities')
  test.ok(reference:find('"name": "osc"', 1, true) ~= nil,
    'offline reference carries the unavailable osc entry')
  test.ok(reference:find('"name": "mousex"', 1, true) ~= nil,
    'offline reference carries the mousex signal entry')
  test.ok(reference:find('"name": "midicmd"', 1, true) ~= nil,
    'offline reference carries the send-only midicmd entry')
end)

test.run('MIDI input stays a documented limitation', function()
  local manual = read(root .. '/docs/USER_MANUAL.md')
  local reference = read(root .. '/lua/strdl/data/reference.json')
  local defaults = require('strdl.config').defaults()

  test.eq(defaults.runtime.io.midi.input, nil, 'no MIDI input config key is shipped')
  test.ok(manual:find('### 10.5 MIDI input is not enabled by the helper gate', 1, true) ~= nil,
    'user manual records the MIDI input limitation')
  test.ok(manual:find('not a supported path', 1, true) ~= nil,
    'manual states that MIDI input is unsupported')
  test.eq(reference:find('"name": "midin"', 1, true), nil,
    'offline reference has no midin entry')
  test.eq(reference:find('"name": "midikeys"', 1, true), nil,
    'offline reference has no midikeys entry')
  test.ok(reference:find('"name": "midi"', 1, true) ~= nil,
    'offline reference carries the curated send-side midi entry')
end)

test.run('generated help tags are not a tracked release artifact', function()
  local gitignore = read(root .. '/.gitignore')
  test.ok(gitignore:find('\ndoc/tags\n', 1, true) ~= nil,
    'generated doc/tags is gitignored')
  local release = read(root .. '/docs/RELEASE.md')
  test.eq(release:find('`doc/tags` included in the release artifact', 1, true), nil,
    'release notes do not ship generated help tags')
  local roadmap = read(root .. '/docs/ROADMAP.md')
  test.eq(roadmap:find('`doc/tags` is present in the release', 1, true), nil,
    'roadmap does not require tracked help tags')
end)

test.run('all wizard response logs share one ignore rule', function()
  local gitignore = read(root .. '/.gitignore')
  test.ok(gitignore:find('\ntests/fixtures/**/results/\n', 1, true) ~= nil,
    'blanket wizard results rule is present')
  for line in gitignore:gmatch('[^\n]+') do
    if line:find('tests/fixtures/', 1, true) then
      test.ok(line == 'tests/fixtures/**/results/'
          or line == 'tests/fixtures/visual-matrix/ordered/',
        'fixture ignore rule stays general: ' .. line)
    end
  end
end)

test.run('docs point to the roadmap and avoid stale status wording', function()
  local spec = read(root .. '/SPEC.md')
  test.ok(spec:find('docs/ROADMAP.md', 1, true) ~= nil, 'SPEC points to the roadmap')
  local plan = read(root .. '/docs/IMPLEMENTATION_PLAN.md')
  test.ok(plan:find('ROADMAP.md', 1, true) ~= nil, 'plan points to the roadmap')
  local release = read(root .. '/docs/RELEASE.md')
  test.ok(release:find('Compatibility matrix', 1, true) ~= nil, 'release notes define a compatibility matrix')
  test.ok(release:find('Do not tag `v1.0.0`', 1, true) ~= nil, 'release notes link the v1.0.0 gate')
  test.ok(release:find('current pins are `1.9.4`', 1, true) ~= nil,
    'release notes state the current server pin without stale wording')
  for _, path in ipairs({ 'README.md', 'docs/RELEASE.md', 'docs/PLUGIN_SKELETON.md', 'doc/strdl.txt' }) do
    local text = read(root .. '/' .. path)
    test.eq(text:find('implemented stub', 1, true), nil, path .. ' has no implemented-stub wording')
  end
end)

test.run('install docs name the required runtime setup command', function()
  for _, path in ipairs({
    'README.md', 'docs/USER_MANUAL.md', 'doc/strdl.txt', 'docs/COMMANDS.md',
  }) do
    local text = read(root .. '/' .. path)
    test.ok(text:find(':StrdlInstallRuntime', 1, true) ~= nil,
      path .. ' names the runtime installer')
  end
end)

test.run('completed roadmap records are archived', function()
  local archive = read(root .. '/docs/archive/ROADMAP-2026-12-17.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-18.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-19.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-20.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-21.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r116.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r117.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r118.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r119.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r120.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r121.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r122.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r123.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r124.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r125.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-23-r127-r129.md')
    .. read(root .. '/docs/archive/ROADMAP-2026-12-22-r133.md')
  local roadmap = read(root .. '/docs/ROADMAP.md')
  for _, id in ipairs({
    'R-85', 'R-72', 'R-73', 'R-74', 'R-75', 'R-76', 'R-77', 'R-78', 'R-80',
    'R-84', 'R-86', 'R-87', 'R-88', 'R-81', 'R-82', 'R-83', 'R-89',
    'R-90', 'R-92', 'R-93', 'R-104', 'R-105', 'R-102', 'R-103', 'R-114',
    'R-79', 'R-94', 'R-97', 'R-99', 'R-100', 'R-101', 'R-106', 'R-111',
    'R-95', 'R-96', 'R-108', 'R-109', 'R-110', 'R-112', 'R-113', 'R-91',
    'R-116', 'R-117', 'R-118', 'R-119', 'R-120', 'R-121', 'R-122', 'R-123',
    'R-124', 'R-125', 'R-127', 'R-128', 'R-129', 'R-133',
  }) do
    test.ok(archive:find('#### ' .. id .. ' ', 1, true) ~= nil, id .. ' is archived')
    test.eq(roadmap:find('#### ' .. id .. ' ', 1, true), nil,
      id .. ' is not a live roadmap item')
  end
  test.ok(roadmap:find('archive/ROADMAP-2026-12-21.md', 1, true) ~= nil,
    'roadmap links the current archive')
end)

test.run('current-state docs agree on the image backend and release gate', function()
  local current_docs = {
    'README.md', 'SPEC.md', 'doc/strdl.txt', 'docs/USER_MANUAL.md',
    'docs/PLUGIN_SKELETON.md', 'docs/COMMANDS.md',
    'docs/LOCAL_DEVELOPMENT.md', 'docs/RELEASE.md',
  }
  local stale_tokens = {
    'rendered by `image.nvim`',
    '`image.nvim` is the only visual backend',
    '`image.nvim` renders',
    '`image.nvim` places',
    'Without `image.nvim`',
    "image_backend = 'image.nvim'",
    'Real-terminal measurement is ROADMAP R-21',
    'ANSI/ASCII guaranteed',
    '# Proposed Plugin Skeleton',
    '## 1. Exact proposed file tree',
    '## 3. Proposed config schema',
    '## 4. Proposed public Lua API stubs',
    'image.nvim-rendered inline visuals',
    'same <CR>/o, h and l keys toggle, collapse and expand them',
  }
  for _, path in ipairs(current_docs) do
    local text = read(root .. '/' .. path)
    for _, token in ipairs(stale_tokens) do
      test.eq(text:find(token, 1, true), nil, path .. ' has no stale token: ' .. token)
    end
  end

  for _, path in ipairs({
    'README.md', 'SPEC.md', 'docs/USER_MANUAL.md',
    'docs/PLUGIN_SKELETON.md', 'docs/COMMANDS.md',
    'docs/LOCAL_DEVELOPMENT.md', 'docs/RELEASE.md',
  }) do
    local text = read(root .. '/' .. path)
    test.ok(text:find('`vim.ui.img`', 1, true) ~= nil, path .. ' names vim.ui.img as the renderer')
  end

  local release = read(root .. '/docs/RELEASE.md')
  test.ok(release:find('R-21 is archived', 1, true) ~= nil, 'release notes mark R-21 archived')

  local adr_index = read(root .. '/docs/adr/README.md')
  test.ok(adr_index:find('Superseded by 0041/0044 (no detection chain)', 1, true) ~= nil,
    'ADR index retires 0010 backend detection')
  test.ok(adr_index:find('Renderer superseded by 0044', 1, true) ~= nil,
    'ADR index retires the 0036 and 0038 renderer choice')
  test.ok(adr_index:find('| [0044](', 1, true) ~= nil, 'ADR index records 0044')

  local sidebar_plan = read(root .. '/docs/archive/plans/STRDL_SIDEBAR_PLAN.md')
  test.ok(sidebar_plan:find('historical implementation plan', 1, true) ~= nil,
    'sidebar plan marks itself historical')
  test.eq(sidebar_plan:find('Proposed, not approved', 1, true), nil,
    'sidebar plan has no proposed header')

  local reference_plan = read(root .. '/docs/archive/plans/STRUDEL_REFERENCE_PLAN.md')
  test.eq(reference_plan:find('Proposed, not approved', 1, true), nil,
    'reference plan is no longer marked unapproved')
  local image_plan = read(root .. '/docs/archive/plans/IMAGE_ONLY_VISUAL_PLAN.md')
  test.ok(image_plan:find('Historical goal (R-64, pre-ADR-0044)', 1, true) ~= nil,
    'image-only plan marks its renderer historical')
  local tree_plan = read(root .. '/docs/archive/plans/SIDEBAR_TREE_PLAN.md')
  test.ok(tree_plan:find('Done (2026-12-15; manual checklist passed)', 1, true) ~= nil,
    'sidebar tree plan reports its actual status')
  local canvas_plan = read(root .. '/docs/archive/plans/REAL_CANVAS_INLINE_PLAN.md')
  test.ok(canvas_plan:find('Historical (pre-ADR-0044)', 1, true) ~= nil,
    'real-canvas plan marks its renderer historical')
  local native_plan = read(root .. '/docs/archive/plans/NATIVE_IMAGE_BACKEND_PLAN.md')
  test.ok(native_plan:find('All six phases (0–5) are complete', 1, true) ~= nil,
    'native backend plan counts every phase')

  local adr_0042 = read(root .. '/docs/adr/0042-layered-visualization-engine.md')
  test.eq(adr_0042:find('## Decision (proposed)', 1, true), nil,
    'accepted ADR 0042 has no proposed decision heading')
  test.ok(adr_index:find('LSP pin superseded by 0049', 1, true) ~= nil,
    'ADR index records the current LSP pin')
  test.ok(adr_index:find('| [0042](', 1, true) ~= nil
    and adr_index:find('Accepted (2026-12-09)', 1, true) ~= nil,
    'ADR index records 0042 as accepted')
end)

test.run('release notes record the v0.1.0 publication', function()
  local help = read(root .. '/doc/strdl.txt')
  test.ok(help:find('a real CI run remains a release blocker', 1, true) == nil,
    'help no longer calls required CI a blocker')
  test.ok(help:find('observability', 1, true) ~= nil,
    'help lists the implemented observability layer')

  local release = read(root .. '/docs/RELEASE.md')
  test.ok(release:find('v0.1.0 is published', 1, true) ~= nil,
    'release notes identify the published release')
  test.ok(release:find('46380252373', 1, true) ~= nil,
    'release notes record the green release-commit CI run')

  local changelog = read(root .. '/CHANGELOG.md')
  test.ok(changelog:find('## [0.1.0] - 2026-11-30', 1, true) ~= nil,
    'changelog has a dated v0.1.0 section')
end)

test.run('real LSP smoke source declares a response wait', function()
  local script = read(root .. '/tests/integration/real_lsp.lua')
  test.ok(script:find('while vim.loop.now() < attach_deadline', 1, true) ~= nil, 'LSP smoke polls until attach')
  test.ok(script:find('while not responded and vim.loop.now() < response_deadline', 1, true) ~= nil, 'LSP smoke polls for response')
  test.ok(script:find('vim.wait(50)', 1, true) ~= nil, 'LSP smoke yields to server events while polling')
  test.ok(script:find("require('strdl.lsp')", 1, true) ~= nil, 'LSP smoke uses the plugin client name')
  test.ok(script:find('candidate.name == lsp.NAME', 1, true) ~= nil, 'LSP smoke matches the registered client name')
  test.ok(script:find('vim.loop.new_timer', 1, true) == nil, 'LSP smoke does not depend on a timer after -l returns')
  test.ok(script:find("client:request('textDocument/documentSymbol'", 1, true) ~= nil, 'LSP smoke exercises documentSymbol')
  test.ok(script:find("request_sync(client, 'textDocument/formatting'", 1, true) ~= nil, 'LSP smoke exercises formatting')
  test.ok(script:find('whole-document edit instead of a narrow edit', 1, true) ~= nil, 'LSP smoke asserts a narrow TextEdit')
  test.ok(script:find("request_sync(client, 'textDocument/diagnostic'", 1, true) ~= nil, 'LSP smoke exercises pull diagnostics')
  test.ok(script:find("request_sync(client, 'textDocument/hover'", 1, true) ~= nil, 'LSP smoke exercises S hover')
  test.ok(script:find('S hover lacks Kabelsalat provenance', 1, true) ~= nil, 'LSP smoke asserts Kabelsalat provenance')
end)

test.run('cross-platform make wrapper sets NO_COLOR without a POSIX shell', function()
  local script = read(root .. '/scripts/ci-make.mjs')
  test.ok(script:find("import { spawnSync } from 'node:child_process';", 1, true) ~= nil,
    'wrapper spawns make from Node instead of a shell env assignment')
  test.ok(script:find("NO_COLOR: '1'", 1, true) ~= nil, 'wrapper sets NO_COLOR in the child environment')
  test.ok(script:find("spawnSync('make', args", 1, true) ~= nil,
    'wrapper delegates to make with forwarded arguments')
  test.ok(script:find('process.exit(result.status ?? 1)', 1, true) ~= nil,
    'wrapper propagates make failure status')
end)

test.run('CI workflow source pins the required matrix and stays deterministic', function()
  local workflow = read(root .. '/.github/workflows/test.yml')

  --- Extract one named job block from the CI workflow text.
  --
  -- Finds the job's `  <name>:\n` heading and returns the slice up to the next
  -- job heading, or to end of file for the last job.
  ---@param name string Job heading to start from.
  ---@param next_name string|nil Following job heading that ends the block.
  ---@return string The workflow text for that job.
  ---@throws Raises an assertion error when either heading is missing.
  ---@private
  local function job_block(name, next_name)
    local start = assert(workflow:find('  ' .. name .. ':\n', 1, true), 'missing job ' .. name)
    local finish = next_name
      and assert(workflow:find('  ' .. next_name .. ':\n', start, true), 'missing job ' .. next_name)
      or (#workflow + 1)
    return workflow:sub(start, finish - 1)
  end

  local required = job_block('required', 'advisory-nightly')
  local nightly = job_block('advisory-nightly', 'advisory-node26')
  local node26 = job_block('advisory-node26', 'advisory-windows')
  local windows = job_block('advisory-windows', nil)

  for _, entry in ipairs({
    { required, 'required' }, { nightly, 'nightly' }, { node26, 'node26' },
    { windows, 'windows' },
  }) do
    test.ok(entry[1]:find('neovim: true', 1, true) ~= nil, entry[2] .. ' installs Neovim')
  end

  test.ok(required:find('os: [ubuntu-latest, macos-latest]', 1, true) ~= nil, 'required OS matrix')
  test.ok(required:find("nvim: ['v0.11.0', stable]", 1, true) ~= nil, 'required Neovim matrix')
  test.ok(required:find("node-version: '24'", 1, true) ~= nil, 'required Node 24 pin')
  test.ok(node26:find("node-version: '26'", 1, true) ~= nil, 'Node 26 is advisory')
  test.ok(required:find('run: node scripts/ci-make.mjs verify', 1, true) ~= nil,
    'required gate runs make verify via the cross-platform wrapper')
  test.ok(node26:find('run: node scripts/ci-make.mjs test-layer LAYER=runtime', 1, true) ~= nil,
    'advisory Node 26 runs the runtime layer via the wrapper')
  test.eq(workflow:find('NO_COLOR=1 make', 1, true), nil,
    'CI has no inline env assignment that PowerShell cannot parse')
  test.ok(windows:find('shell: bash', 1, true) ~= nil,
    'advisory Windows job uses the POSIX toolchain for make recipes')
  test.ok(workflow:find('lua io.write(vim.env.VIMRUNTIME', 1, true) ~= nil,
    'LuaLS job writes the Neovim runtime to stdout')
  test.eq(workflow:find('echo $VIMRUNTIME', 1, true), nil,
    'LuaLS job does not treat headless echo messages as stdout')

  test.ok(required:find('continue-on-error: true', 1, true) == nil, 'required jobs cannot be advisory')
  test.ok(required:find("github.event.inputs.advisory == 'true'", 1, true) == nil, 'required jobs are always on')
  for _, entry in ipairs({ { nightly, 'nightly' }, { node26, 'node26' }, { windows, 'windows' } }) do
    test.ok(entry[1]:find('continue-on-error: true', 1, true) ~= nil, entry[2] .. ' cannot gate')
    test.ok(entry[1]:find("github.event.inputs.advisory == 'true'", 1, true) ~= nil, entry[2] .. ' is opt-in')
  end
  test.ok(windows:find('runs-on: windows-latest', 1, true) ~= nil, 'advisory Windows job exists')
  test.ok(required:find('windows-latest', 1, true) == nil, 'required matrix excludes Windows')

  test.ok(workflow:find('for script in tests/run.sh tests/integration/*.sh', 1, true) ~= nil, 'CI checks every shell script')
  test.ok(workflow:find('sh -n tests/run.sh tests/integration/*.sh', 1, true) == nil, 'CI does not pass multiple scripts to sh -n')
  test.ok(required:find('run: make install-dev-deps', 1, true) ~= nil, 'CI installs pinned dev tools')
  test.ok(required:find('run: make shell-check', 1, true) ~= nil, 'CI lints shell scripts via the pinned target')
  test.ok(workflow:find("if: runner.os == 'Linux'", 1, true) == nil, 'shell lint is not confined to Linux')
  test.eq(workflow:find('runtime-helper/node_modules/shellcheck/package.json', 1, true), nil,
    'CI does not require the removed npm shellcheck package')
  test.ok(required:find('runtime-helper/.tools/shellcheck --version', 1, true) ~= nil,
    'CI reports the cached ShellCheck binary version')

  for _, token in ipairs({
    'STRDL_REAL_ENGINE', 'STRDL_REAL_LSP', 'STRDL_REAL_TELESCOPE',
    'STRDL_ABI_CHECK', 'parser-install',
    'perf-advisory', 'real-engine-controls', 'visual-engine-baseline',
    'hydra-visual-manual', 'hydra_visual_manual',
    'real_engine_controls', 'real_engine_perf', 'visual_engine_baseline',
  }) do
    test.ok(workflow:find(token, 1, true) == nil, 'workflow excludes ' .. token)
  end
end)

test.run('Makefile exposes helper refresh without gating CI', function()
  local makefile = read(root .. '/Makefile')
  test.ok(makefile:find('helper-refresh:', 1, true) ~= nil, 'helper refresh target exists')
  test.ok(makefile:find('npm ci --prefix runtime-helper', 1, true) ~= nil, 'refresh uses the helper lockfile')
  test.ok(makefile:find('vendor-strudel', 1, true) ~= nil, 'refresh re-vendors Strudel assets')
  local workflow = read(root .. '/.github/workflows/test.yml')
  test.eq(workflow:find('helper-refresh', 1, true), nil, 'helper refresh is not a CI gate')
end)

test.run('TypeScript resolves Node built-ins through @types/node', function()
  local jsconfig = read(root .. '/jsconfig.json')
  test.ok(jsconfig:find('"checkJs": true', 1, true) ~= nil,
    'JavaScript checking stays enabled')
  test.ok(jsconfig:find('"strict": true', 1, true) ~= nil,
    'strict checking stays enabled')
  test.ok(jsconfig:find('"events": [', 1, true) ~= nil
      and jsconfig:find('@types/node/events.d.ts', 1, true) ~= nil,
    'events resolves to the Node declaration')
  test.ok(jsconfig:find('"string_decoder": [', 1, true) ~= nil
      and jsconfig:find('@types/node/string_decoder.d.ts', 1, true) ~= nil,
    'string_decoder resolves to the Node declaration')
end)

test.run('Makefile exposes opt-in shell lint outside the required gate', function()
  local makefile = read(root .. '/Makefile')
  test.ok(makefile:find('shell-check:', 1, true) ~= nil, 'shell-check target exists')
  test.ok(makefile:find('SHELLCHECK := runtime-helper/.tools/shellcheck', 1, true) ~= nil,
    'shell-check uses the pinned binary')
  test.ok(makefile:find('$(SHELLCHECK) -S warning', 1, true) ~= nil,
    'shell-check runs the cached binary at warning severity')
  test.ok(makefile:find('install-dev-deps:', 1, true) ~= nil, 'dev tools install target exists')
  local check = makefile:match('check:[^\n]*\n(.-)\n\n') or ''
  test.eq(check:find('shell-check', 1, true), nil, 'shell-check is outside check')
  local verify = makefile:match('verify:[^\n]*\n(.-)\n\n') or ''
  test.eq(verify:find('shell-check', 1, true), nil, 'shell-check is outside verify')
end)

test.run('Markdown prose width is a required standard', function()
  local script = read(root .. '/scripts/md-width.mjs')
  test.ok(script:find('const WIDTH = 80;', 1, true) ~= nil,
    'formatter pins the 80-column width')
  test.ok(script:find("mode !== '--check' && mode !== '--fix'", 1, true) ~= nil,
    'formatter offers check and fix modes')
  test.ok(script:find("?? ''", 1, true) ~= nil,
    'prefix match has a null-safe fallback')
  test.ok(script:find('@type {string[]}', 1, true) ~= nil,
    'array locals are typed for strict checking')
  local makefile = read(root .. '/Makefile')
  test.ok(makefile:find('md-width-check:', 1, true) ~= nil, 'width target exists')
  test.ok(makefile:find('node scripts/md-width.mjs --check', 1, true) ~= nil,
    'width target runs the checker')
  local check_line = makefile:match('\n(check:[^\n]*)\n') or ''
  test.ok(check_line:find('md-width-check', 1, true) ~= nil,
    'width check gates check')
  local development = read(root .. '/docs/DEVELOPMENT.md')
  test.ok(development:find('make md-width-check', 1, true) ~= nil,
    'developer workflow documents the width target')
end)

test.run('ShellCheck is pinned as a dev tool', function()
  local installer = read(root .. '/runtime-helper/install-shellcheck.mjs')
  test.ok(installer:find("const RELEASE = 'v0.12.0'", 1, true) ~= nil, 'installer pins the release')
  test.ok(installer:find('28827970d4166f58329182a0593f506ea54b40e34f18414ff43392baff9dc754', 1, true) ~= nil,
    'installer pins the Linux asset digest')
  local makefile = read(root .. '/Makefile')
  test.ok(makefile:find('node runtime-helper/install-shellcheck.mjs', 1, true) ~= nil,
    'dev-deps install provisions ShellCheck')
end)

test.run('developer workflow exposes isolated session and runtime install', function()
  local makefile = read(root .. '/Makefile')
  test.ok(makefile:find('install-runtime:', 1, true) ~= nil, 'runtime install target exists')
  test.ok(makefile:find('dev-session:', 1, true) ~= nil, 'dev session target exists')
  test.ok(makefile:find('scripts/dev-session.sh', 1, true) ~= nil, 'dev session delegates to its script')
  local verify = makefile:match('verify:[^\n]*\n(.-)\n\n') or ''
  test.eq(verify:find('dev-session', 1, true), nil, 'dev session is outside verify')
  test.eq(verify:find('install-runtime', 1, true), nil, 'runtime install is outside verify')
end)

test.run('dev session enables filetypes and opens the demo at startup', function()
  local script = read(root .. '/scripts/dev-session.sh')
  test.ok(script:find("vim.cmd.filetype('plugin indent on')", 1, true) ~= nil,
    'generated init enables filetype detection and ftplugins')
  test.ok(script:find('"${STRDL_SESSION_FILE:-$demo}"', 1, true) ~= nil,
    'session target can be overridden for controlled test buffers')
  test.ok(script:find('"$target" "$@"', 1, true) ~= nil,
    'selected pattern is passed as a startup file argument')
  test.ok(script:find('LspAttach', 1, true) ~= nil, 'session reports LSP attachment')
  test.ok(script:find("require('strdl.bootstrap').lsp_bin()", 1, true) ~= nil,
    'session warns when the LSP server is missing')
  test.ok(script:find('<C-space>', 1, true) ~= nil, 'session offers explicit completion triggering')
  local demo = read(root .. '/examples/visual-demo.strudel')
  test.ok(demo:find('const notes', 1, true) ~= nil, 'demo has a local symbol for gd to resolve')
end)

test.run('test runner rejects invalid layers and empty paths', function()
  local missing = vim.fn.system({ 'sh', root .. '/tests/run.sh', 'definitely_not_a_layer' })
  test.ok(vim.v.shell_error ~= 0, 'unknown layer exits nonzero')
  test.ok(missing:find('ERROR: test path not found', 1, true) ~= nil, 'unknown layer reports a missing path')

  local empty = vim.fn.system({ 'sh', root .. '/tests/run.sh', root .. '/tests/harness' })
  test.ok(vim.v.shell_error ~= 0, 'directory with no specs exits nonzero')
  test.ok(empty:find('ERROR: no *_spec.lua files found', 1, true) ~= nil, 'empty layer reports the cause')
end)

test.run('advisory performance tool stays outside required gates', function()
  local makefile = read(root .. '/Makefile')
  test.ok(makefile:find('perf-advisory:', 1, true) ~= nil, 'Makefile exposes the advisory tool')

  local advisory = makefile:match('perf%-advisory:[^\n]*\n(.-)\n\n') or ''
  test.ok(advisory:find('tests/advisory/perf.lua', 1, true) ~= nil, 'advisory target runs the local script')

  local perf_script = read(root .. '/tests/advisory/perf.lua')
  test.ok(perf_script:find('frame throughput fps', 1, true) ~= nil, 'advisory tool records frame throughput fps')

  local check = makefile:match('check:[^\n]*\n(.-)\n\n') or ''
  local verify = makefile:match('verify:[^\n]*\n(.-)\n\n') or ''
  test.ok(check:find('perf-advisory', 1, true) == nil, 'check does not gate on advisory timing')
  test.ok(verify:find('perf-advisory', 1, true) == nil, 'verify does not gate on advisory timing')
  test.ok(makefile:find('perf-latency:', 1, true) ~= nil, 'Makefile exposes perf-latency')
  test.ok(check:find('perf-latency', 1, true) == nil, 'check does not gate on latency percentiles')
  test.ok(verify:find('perf-latency', 1, true) == nil, 'verify does not gate on latency percentiles')

  local runner = read(root .. '/tests/run.sh')
  test.ok(runner:find('tests/advisory', 1, true) == nil, 'test runner excludes the advisory tool')
  test.ok(runner:find('latency-baseline', 1, true) == nil, 'test runner excludes latency baseline')

  test.ok(makefile:find('visual-engine-baseline:', 1, true) ~= nil,
    'Makefile exposes the visual engine baseline')
  test.ok(check:find('visual%-engine%-baseline', 1, true) == nil,
    'check does not gate on the visual baseline')
  test.ok(verify:find('visual%-engine%-baseline', 1, true) == nil,
    'verify does not gate on the visual baseline')
  test.ok(runner:find('visual_engine_baseline', 1, true) == nil,
    'test runner excludes the visual baseline')
  test.ok(makefile:find('hydra-visual-manual:', 1, true) ~= nil,
    'Makefile exposes the Hydra visual walk')
  test.ok(check:find('hydra%-visual%-manual', 1, true) == nil,
    'check does not gate on the Hydra visual walk')
  test.ok(verify:find('hydra%-visual%-manual', 1, true) == nil,
    'verify does not gate on the Hydra visual walk')
  test.ok(runner:find('hydra_visual_manual', 1, true) == nil,
    'test runner excludes the Hydra visual walk')
end)

test.run('required gate excludes opt-in integrations', function()
  local runner = read(root .. '/tests/run.sh')
  test.ok(runner:find('tests/unit', 1, true) ~= nil, 'runner includes unit specs')
  test.ok(runner:find('tests/visual', 1, true) ~= nil, 'runner includes visual specs')
  test.ok(runner:find('tests/picker', 1, true) ~= nil, 'runner includes picker specs')
  test.ok(runner:find('STRDL_REAL_ENGINE', 1, true) == nil, 'runner does not enable the real engine')
  test.ok(runner:find('real_headless_engine', 1, true) == nil, 'runner does not call the real-engine script')

  local makefile = read(root .. '/Makefile')
  local verify = makefile:match('verify:[^\n]*\n(.-)\n\n') or ''
  test.ok(makefile:find('real-engine-controls:', 1, true) ~= nil, 'Makefile exposes real control verification')
  test.ok(verify:find('parser%-install', 1, true) == nil, 'verify does not install a parser')
  test.ok(verify:find('real%-engine%-smoke', 1, true) == nil, 'verify does not run the real engine smoke')
  test.ok(verify:find('real%-engine%-perf', 1, true) == nil, 'verify does not run real engine performance checks')
  test.ok(verify:find('real-engine-controls', 1, true) == nil, 'verify does not run real engine control checks')
  test.ok(runner:find('real_engine_perf', 1, true) == nil, 'runner does not call the real performance script')
  test.ok(runner:find('real_engine_controls', 1, true) == nil, 'runner does not call the real control script')
end)

test.run('real control script source waits for post-start cancellation', function()
  local script = read(root .. '/tests/integration/real_engine_controls.mjs')
  test.ok(script:find('evaluatingBefore', 1, true) ~= nil, 'script records the prior evaluating count')
  test.ok(script:find('delayedEvalCalls > delayedBefore', 1, true) ~= nil, 'script waits for delayed engine entry')
  test.ok(script:find("countStatus('evaluating') > evaluatingBefore", 1, true) ~= nil,
    'script waits for a new evaluating status')
end)

test.run('ABI check source covers current APIs and active highlighting', function()
  local script = read(root .. '/tests/integration/abi_check.lua')

  test.ok(script:find('type(language.version)', 1, true) ~= nil, 'script supports the older ABI API')
  test.ok(script:find('vim.treesitter.language_version', 1, true) ~= nil, 'script supports the newer ABI API')
  test.ok(script:find('parser_version_ok', 1, true) ~= nil, 'script checks the pinned parser version')
  test.ok(script:find('highlighter.active[bufnr]', 1, true) ~= nil, 'script checks the active highlighter')
  test.ok(script:find('iter_captures', 1, true) ~= nil, 'script checks real highlight captures')
end)

test.run('R-96 DAW send wizard stays opt-in', function()
  local makefile = read(root .. '/Makefile')
  local verify = makefile:match('verify:[^\n]*\n(.-)\n\n') or ''
  local check = makefile:match('check:[^\n]*\n(.-)\n\n') or ''
  local runner = read(root .. '/tests/run.sh')
  local wizard = read(root .. '/scripts/external-io-manual.mjs')

  test.ok(makefile:find('external-io-manual:', 1, true) ~= nil,
    'external I/O wizard target exists')
  test.eq(check:find('external-io-manual', 1, true), nil,
    'check does not run the wizard')
  test.eq(verify:find('external-io-manual', 1, true), nil,
    'verify does not run the wizard')
  test.eq(runner:find('external-io-manual', 1, true), nil,
    'test runner excludes the wizard')
  test.ok(wizard:find("id: 'T4', title: 'DAW send'", 1, true) ~= nil,
    'wizard carries the DAW send tier')
  test.ok(wizard:find("id: 'I008-daw-audible'", 1, true) ~= nil,
    'wizard carries the audible send case')
end)

test.finish()
