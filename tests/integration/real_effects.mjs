#!/usr/bin/env node
/**
 * Opt-in real hidden-engine verification of every vetted effect chain.
 *
 * Evaluates both the static and slider variant of each `strdl.effects`
 * catalogue entry in headless Chromium with autostart disabled and no audio
 * consent, asserting pattern events and zero eval_error messages. The Lua
 * catalogue is the single source of truth; this check reads it via headless
 * Neovim rather than duplicating chain strings.
 *
 * @module tests.integration.real_effects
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

/**
 * Read every registered effect chain from the Lua catalogue.
 *
 * @returns {Array<{name: string, variant: string, suffix: string}>} Chains.
 */
function loadChains() {
  const script = [
    `vim.opt.runtimepath:prepend(${JSON.stringify(ROOT)})`,
    "package.path = '" + ROOT + "/?.lua;' .. '" + ROOT + "/lua/?.lua;' .. package.path",
    "local effects = require('strdl.effects')",
    'local out = {}',
    'for _, name in ipairs(effects.names()) do',
    '  local entry = effects.get(name)',
    "  out[#out + 1] = { name = name, variant = 'static', suffix = entry.chain }",
    '  if entry.slider_chain then',
    "    out[#out + 1] = { name = name, variant = 'sliders', suffix = entry.slider_chain }",
    '  end',
    'end',
    'print(vim.json.encode(out))',
  ].join('\n');
  const file = path.join(process.env.TMPDIR || '/tmp', 'opencode-real-effects.lua');
  fs.writeFileSync(file, script + '\n');
  const result = spawnSync('nvim', ['--headless', '--noplugin', '-u', 'NONE', '-l', file], {
    cwd: ROOT, encoding: 'utf8',
  });
  fs.unlinkSync(file);
  if (result.status !== 0) {
    throw new Error(`failed to read effect catalogue: ${result.stderr}`);
  }
  const last = result.stdout.trim().split('\n').at(-1);
  if (!last) throw new Error('empty effect catalogue output');
  return JSON.parse(last);
}

const chains = loadChains();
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

console.log(`INFO: real effect-chain verification (${chains.length} chains)`);
console.log('INFO: local page only; no audio consent, visible window, network or telemetry');

for (const chain of chains) {
  batches.length = 0;
  errors.length = 0;
  const code = 'n("<0 2 4 6>").scale("c:major").sound("sine")' + chain.suffix;
  const response = await call('evaluate', {
    code,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  });
  if (!response.ok) throw new Error(`${chain.name} evaluate failed: ${JSON.stringify(response.error)}`);
  const deadline = Date.now() + 10000;
  while (Date.now() < deadline && !batches.some((batch) => (batch.events || []).length > 0)) {
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  const events = batches.flatMap((batch) => batch.events || []);
  if (errors.length > 0) {
    throw new Error(`${chain.name} (${chain.variant}) eval_error: ${JSON.stringify(errors)}`);
  }
  if (events.length === 0) {
    throw new Error(`${chain.name} (${chain.variant}) produced no pattern events`);
  }
  console.log(`PASS: ${chain.name} (${chain.variant}) evaluated with ${events.length} pattern events`);
}

const streamId = started.result && 'stream_id' in started.result
  ? /** @type {{stream_id: string}} */ (started.result).stream_id : null;
if (streamId) await call('stop_visual', { stream_id: streamId });
await call('quit');
