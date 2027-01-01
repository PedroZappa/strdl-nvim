#!/usr/bin/env node
/**
 * Opt-in real hidden-engine probe for the upstream Strudel bus model.
 *
 * Evaluates representative mixer code shapes in headless Chromium with
 * autostart disabled and no audio consent, asserting pattern events and zero
 * eval_error messages. Establishes the pinned-runtime evidence behind
 * ADR-0094 before implementing the mixer generator.
 *
 * @module tests.integration.real_mixer
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { createBrowser } from '../../runtime-helper/browser.mjs';
import { createEngine } from '../../runtime-helper/engine.mjs';
import { attachPageEvents } from '../../runtime-helper/events.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '../..');
const chromium = process.env.CHROMIUM_PATH || '/usr/bin/chromium';

/**
 * Helper protocol envelope used by this check.
 *
 * @typedef {object} Envelope
 * @property {boolean} [ok] - Whether the request succeeded.
 * @property {object} [error] - Error detail on failure.
 * @property {object} [result] - Result payload on success.
 * @property {string} [event] - Event name for pushed envelopes.
 * @property {object} [params] - Event parameters.
 */

/** @type {Array<{events?: Array<object>}>} */
const batches = [];
/** @type {Array<object>} */
const errors = [];

/**
 * Collect pattern batches and evaluation errors from helper events.
 *
 * @param {Envelope} event - Helper event envelope.
 * @returns {void} Nothing; collectors are mutated in place.
 */
const emit = (event) => {
  if (event?.event === 'pattern_events') batches.push(event.params || {});
  if (event?.event === 'eval_error') errors.push(event.params || {});
};

/**
 * Build a hidden engine whose close also detaches page event listeners.
 *
 * @param {object} resolved - Resolved helper options for createBrowser.
 * @param {{session?: string}} options - Session object.
 * @returns {Promise<object>} Engine wrapper with guarded teardown.
 */
const engineFactory = async (resolved, options) => {
  const { session } = options;
  const hidden = await createBrowser({
    ...resolved, chromium,
    onPage: async (page) => attachPageEvents(page, emit, session),
  });
  const real = createEngine(hidden.page, { session });
  return { ...real, async close() { await real.close(); await hidden.close(); } };
};

const dispatcher = createDispatcher(/** @type {object} */ ({ emit, chromium, engineFactory }));
let id = 0;

/**
 * Send one protocol request with a monotonically increasing id.
 *
 * @param {string} method - Helper method name.
 * @param {object} [params={}] - Method parameters.
 * @returns {Promise<Envelope>} Response envelope.
 */
const call = (method, params = {}) => dispatcher.dispatch({
  version: 'strdl/1', id: ++id, method, params,
});

const hello = await call('hello');
if (!hello.ok) throw new Error(`hello failed: ${JSON.stringify(hello.error)}`);
const connected = await call('connect', { provider: 'headless' });
if (!connected.ok) throw new Error(`connect failed: ${JSON.stringify(connected.error)}`);
const started = await call('start_visual', {
  source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
});
if (!started.ok) throw new Error(`start_visual failed: ${JSON.stringify(started.error)}`);

/**
 * Read generated buffer code for every built-in preset from headless Neovim.
 *
 * @returns {Array<{name: string, code: string}>} Generated buffers.
 */
function loadGeneratedPresets() {
  const script = [
    `vim.opt.runtimepath:prepend(${JSON.stringify(ROOT)})`,
    "package.path = '" + ROOT + "/?.lua;' .. '" + ROOT + "/lua/?.lua;' .. package.path",
    "local mixer = require('strdl.mixer')",
    "local scaffold = require('strdl.scaffold')",
    'local out = {}',
    'for _, name in ipairs(mixer.names()) do',
    '  local bufnr = vim.api.nvim_create_buf(false, true)',
    '  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, (scaffold.generate({ mixer = "off" })))',
    '  local ok, err = mixer.apply(bufnr, name)',
    '  assert(ok, name .. ": " .. tostring(err))',
    "  out[#out + 1] = { name = name, code = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\\n') }",
    '  vim.api.nvim_buf_delete(bufnr, { force = true })',
    'end',
    'print(vim.json.encode(out))',
  ].join('\n');
  const file = path.join(process.env.TMPDIR || '/tmp', 'opencode-real-mixer.lua');
  fs.writeFileSync(file, script + '\n');
  const result = spawnSync('nvim', ['--headless', '--noplugin', '-u', 'NONE', '-l', file], {
    cwd: ROOT, encoding: 'utf8',
  });
  fs.unlinkSync(file);
  if (result.status !== 0) {
    throw new Error(`failed to generate mixer presets: ${result.stderr}`);
  }
  const last = result.stdout.trim().split('\n').at(-1);
  if (!last) throw new Error('empty generated presets output');
  return JSON.parse(last);
}

/**
 * Generate tuned static and slider mixer code through headless Neovim.
 *
 * Tunes one dry stem and one bus chain slider, switches to static and back,
 * and verifies that the tuned values survive both generated variants before
 * the hidden Chromium engine evaluates them (R-148).
 *
 * @returns {{static_code: string, sliders_code: string}} Generated code pair.
 */
function loadTunedVariantSwitch() {
  const script = [
    `vim.opt.runtimepath:prepend(${JSON.stringify(ROOT)})`,
    "package.path = '" + ROOT + "/?.lua;' .. '" + ROOT + "/lua/?.lua;' .. package.path",
    "package.loaded['strdl.api'] = { set_slider = function(_, _, cb) if cb then cb(nil) end return true end }",
    "local mixer = require('strdl.mixer')",
    "local sliders = require('strdl.slider')",
    "local scaffold = require('strdl.scaffold')",
    'sliders.setup({ enabled = true, mouse = false })',
    'local bufnr = vim.api.nvim_create_buf(false, true)',
    'vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, (scaffold.generate({ mixer = "off" })))',
    "assert(mixer.apply(bufnr, 'warm', { variant = 'sliders' }))",
    'local found = sliders.refresh(bufnr)',
    'local dry, lpf',
    'for _, descriptor in ipairs(found) do',
    '  if descriptor.effect == "gain" and not dry then dry = descriptor end',
    '  if descriptor.effect == "lpf" and not lpf then lpf = descriptor end',
    'end',
    'assert(dry and lpf, "warm sliders were not detected")',
    'assert(sliders.set_value(bufnr, dry.id, 0.45), "dry slider tune failed")',
    'assert(sliders.set_value(bufnr, lpf.id, 1600), "bus slider tune failed")',
    "assert(mixer.apply(bufnr, 'warm', { variant = 'static' }))",
    'local static_code = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\\n")',
    'assert(static_code:find("intro.gain(0.45)", 1, true), "static dry value lost")',
    'assert(static_code:find("s(\\"bus\\").n(1).lpf(1600)", 1, true), "static bus value lost")',
    "assert(mixer.apply(bufnr, 'warm', { variant = 'sliders' }))",
    'local sliders_code = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\\n")',
    'assert(sliders_code:find("slider(0.45, 0, 1, 0.05)", 1, true), "slider dry value lost")',
    'assert(sliders_code:find("slider(1600, 200, 4000, 50)", 1, true), "slider bus value lost")',
    'print(vim.json.encode({ static_code = static_code, sliders_code = sliders_code }))',
  ].join('\n');
  const file = path.join(process.env.TMPDIR || '/tmp', 'opencode-real-mixer-switch.lua');
  fs.writeFileSync(file, script + '\n');
  const result = spawnSync('nvim', ['--headless', '--noplugin', '-u', 'NONE', '-l', file], {
    cwd: ROOT, encoding: 'utf8',
  });
  fs.unlinkSync(file);
  if (result.status !== 0) {
    throw new Error(`failed to generate tuned variant switch: ${result.stderr}`);
  }
  const last = result.stdout.trim().split('\n').at(-1);
  if (!last) throw new Error('empty tuned variant switch output');
  return /** @type {{static_code: string, sliders_code: string}} */ (JSON.parse(last));
}

const TUNED = loadTunedVariantSwitch();

const CASES = [
  {
    name: 'one numeric bus with two independent send gains',
    code: [
      'const intro = n("<0 2 4 6>").scale("c:major").sound("sine")',
      'const verse = n("<0 2 4>").scale("c:major").sound("triangle")',
      'stack(',
      '  intro.bus(1).busgain(0.25).dry(0),',
      '  verse.bus(1).busgain(0.5).dry(0),',
      '  s("bus").n(1).room(0.8).roomsize(4).gain(0.6)',
      ')',
    ].join('\n'),
  },
  {
    name: 'two numeric buses with vetted chains',
    code: [
      'const intro = n("<0 2 4 6>").scale("c:major").sound("sine")',
      'const verse = n("<0 2 4>").scale("c:major").sound("triangle")',
      'stack(',
      '  intro.bus(1).busgain(0.3).dry(0),',
      '  verse.bus(2).busgain(0.4).dry(0),',
      '  s("bus").n(1).delay(0.5).delayfeedback(0.4).room(0.4),',
      '  s("bus").n(2).lpf(1200).gain(0.85)',
      ')',
    ].join('\n'),
  },
  {
    name: 'one instrument sending to multiple buses via separate stems',
    code: [
      'const intro = n("<0 2 4 6>").scale("c:major").sound("sine")',
      'stack(',
      '  intro.bus(1).busgain(0.2).dry(0),',
      '  intro.bus(2).busgain(0.3).dry(0),',
      '  s("bus").n(1).delay(0.5).delayfeedback(0.4),',
      '  s("bus").n(2).room(0.8)',
      ')',
    ].join('\n'),
  },
];

const GENERATED = loadGeneratedPresets().map((preset) => ({
  name: `generated preset ${preset.name}`,
  code: preset.code,
}));
const TUNED_CASES = [
  { name: 'tuned static variant after sliders switch', code: TUNED.static_code },
  { name: 'tuned sliders variant after static switch', code: TUNED.sliders_code },
];
const ALL_CASES = [...CASES, ...GENERATED, ...TUNED_CASES];

console.log(`INFO: real bus-model probe (${ALL_CASES.length} shapes)`);
console.log('INFO: local page only; no audio consent, visible window, network or telemetry');

for (const testCase of ALL_CASES) {
  batches.length = 0;
  errors.length = 0;
  const response = await call('evaluate', {
    code: testCase.code,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  });
  if (!response.ok) {
    throw new Error(`${testCase.name} evaluate failed: ${JSON.stringify(response.error)}`);
  }
  const deadline = Date.now() + 10000;
  while (Date.now() < deadline && !batches.some((batch) => (batch.events || []).length > 0)) {
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  const events = batches.flatMap((batch) => batch.events || []);
  if (errors.length > 0) {
    throw new Error(`${testCase.name} eval_error: ${JSON.stringify(errors)}`);
  }
  if (events.length === 0) {
    throw new Error(`${testCase.name} produced no pattern events`);
  }
  console.log(`PASS: ${testCase.name} (${events.length} pattern events)`);
}

const streamId = started.result && 'stream_id' in started.result
  ? /** @type {{stream_id: string}} */ (started.result).stream_id : null;
if (streamId) await call('stop_visual', { stream_id: streamId });
await call('quit');
