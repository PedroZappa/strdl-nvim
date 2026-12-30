#!/usr/bin/env node
/**
 * Opt-in p50/p95/p99 baseline for the ADR-0083 muted evaluation endpoint.
 *
 * Never part of `tests/run.sh`, `make check`, `make verify` or CI. Launches the
 * dedicated muted Chromium listener on an ephemeral loopback port with a
 * temporary `0600` grant, sends bounded `evaluate_muted` NDJSON requests, and
 * prints latency percentiles plus hardware/workload context. Use
 * `make perf-latency` for the full baseline including Lua-side evaluation and
 * auto-evaluation. Advisory warn-only thresholds (p50 > 250 ms, p95/p99 >
 * 1000 ms on warm samples at n=30) print a warning and never fail the run;
 * this harness is never part of check, verify or CI.
 *
 * @module scripts.latency-baseline
 */

import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import net from 'node:net';
import { fileURLToPath } from 'node:url';
import { startListener } from '../runtime-helper/mcp_runtime.mjs';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SOURCE = 'note("bd hh [~ sd]").slow(2)';
const ITERATIONS = Math.max(1, Number(process.env.STRDL_LATENCY_ITERATIONS || 30));
const MAX_EVENTS = 20;
const MAX_MS = 200;
const FIXED_ENDPOINT = process.env.STRDL_LATENCY_ENDPOINT || '';

/** Advisory warn-only p50/p95/p99 ceilings in milliseconds (never a gate). */
export const ADVISORY_BUDGET_MS = Object.freeze({ p50: 250, p95: 1000, p99: 1000 });

/**
 * Allocate an unused loopback port for this baseline run.
 *
 * @returns {Promise<string>} Literal `127.0.0.1:<port>` endpoint.
 */
async function freeEndpoint() {
  if (FIXED_ENDPOINT) return FIXED_ENDPOINT;
  const probe = net.createServer();
  await new Promise((/** @type {(value?: unknown) => void} */ resolve) => {
    probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve());
  });
  const address = /** @type {import('node:net').AddressInfo} */ (probe.address());
  await new Promise((/** @type {(value?: unknown) => void} */ resolve) => {
    probe.close(() => resolve());
  });
  return `127.0.0.1:${address.port}`;
}

/**
 * Compute an inclusive percentile from a sorted numeric sample.
 *
 * @param {number[]} sorted Non-empty ascending sample.
 * @param {number} p Percentile in [0, 1].
 * @returns {number} Nearest-rank percentile value.
 */
function percentile(sorted, p) {
  const index = Math.min(sorted.length - 1, Math.ceil(p * sorted.length) - 1);
  return sorted[Math.max(0, index)];
}

/**
 * Print a percentile summary for one named workload.
 *
 * @param {string} label Workload name.
 * @param {number[]} samples Durations in milliseconds.
 * @returns {void}
 */
function report(label, samples) {
  const sorted = [...samples].sort((a, b) => a - b);
  console.log(
    `${label}: n=${sorted.length} p50=${percentile(sorted, 0.5).toFixed(2)}ms `
    + `p95=${percentile(sorted, 0.95).toFixed(2)}ms `
    + `p99=${percentile(sorted, 0.99).toFixed(2)}ms`,
  );
}

/**
 * Build advisory warning lines for percentile budget overruns.
 *
 * @param {string} label Workload name.
 * @param {number[]} samples Durations in milliseconds.
 * @param {Record<string, number>} [budget=ADVISORY_BUDGET_MS]
 *   Advisory percentile ceilings; never a gate.
 * @returns {string[]} Warning lines; empty when all percentiles are within budget.
 */
export function advisory_warnings(label, samples, budget = ADVISORY_BUDGET_MS) {
  if (samples.length === 0) return [];
  const sorted = [...samples].sort((a, b) => a - b);
  /** @type {string[]} */
  const warnings = [];
  for (const [name, limit] of Object.entries(budget)) {
    const value = percentile(sorted, Number(name.slice(1)) / 100);
    if (value > limit) {
      warnings.push(`[ADVISORY WARN] ${label} ${name}=${value.toFixed(2)}ms > ${limit}ms`);
    }
  }
  return warnings;
}

/**
 * Send one NDJSON line and await the matching response line.
 *
 * @param {import('node:net').Socket} socket Connected loopback socket.
 * @param {object} request NDJSON request object.
 * @returns {Promise<Record<string, any>>} Parsed response object.
 */
function roundtrip(socket, request) {
  return new Promise((resolve, reject) => {
    socket.setTimeout(10000, () => reject(new Error('muted_endpoint_request_timeout')));
    let buffer = '';
    /**
     * Consume stream chunks until one NDJSON response line is complete.
     *
     * @param {Buffer} chunk - Incoming TCP chunk.
     * @returns {void}
     */
    const onData = (chunk) => {
      buffer += chunk.toString('utf8');
      const newline = buffer.indexOf('\n');
      if (newline < 0) return;
      socket.off('data', onData);
      try {
        resolve(JSON.parse(buffer.slice(0, newline)));
      } catch (error) {
        reject(error);
      }
    };
    socket.on('data', onData);
    socket.once('error', reject);
    socket.write(`${JSON.stringify(request)}\n`);
  });
}

/**
 * Run the opt-in muted endpoint latency baseline and close the listener.
 *
 * @returns {Promise<void>} Resolves after the baseline or cleanup completes.
 */
async function main() {
  console.log(`hardware: ${os.platform()} ${os.arch()} cpu=${os.cpus()[0]?.model || 'unknown'} node=${process.version}`);
  console.log(`muted workload: source=${JSON.stringify(SOURCE)} iterations=${ITERATIONS} max_events=${MAX_EVENTS} max_ms=${MAX_MS}`);
  const grantDir = fs.mkdtempSync(path.join(os.tmpdir(), 'strdl-latency-'));
  /** @type {Awaited<ReturnType<typeof startListener>>|null} */
  let listener = null;
  try {
    const grantFile = path.join(grantDir, 'grant.json');
    const generation = 1;
    const token = crypto.randomBytes(32).toString('hex');
    const now = Date.now();
    const endpoint = await freeEndpoint();
    fs.writeFileSync(grantFile, JSON.stringify({
      token,
      generation,
      expires_at_ms: now + 120000,
      endpoint,
    }), { mode: 0o600 });
    /** @type {ReturnType<typeof setTimeout>|undefined} */
    let startTimer;
    let timedOut = false;
    const starting = startListener({ endpoint, grantFile, generation });
    void starting.then((late) => {
      if (timedOut) void late.close();
    }, () => {});
    listener = await Promise.race([
      starting,
      new Promise((_, reject) => {
        startTimer = setTimeout(() => {
          timedOut = true;
          reject(new Error('muted_endpoint_start_timeout'));
        }, 30000);
      }),
    ]).finally(() => clearTimeout(startTimer));
    const bound = listener;
    if (!bound) throw new Error('muted endpoint listener unavailable');
    const address = /** @type {import('node:net').AddressInfo} */ (bound.server.address());
    const samples = [];
    for (let index = 0; index < ITERATIONS; index += 1) {
      // CAPS.maxRequestsPerConnection is 2; open a fresh connection per sample
      // as MCP clients do, and include connect time in the end-to-end latency.
      const started = performance.now();
      const socket = net.createConnection({ host: '127.0.0.1', port: address.port });
      await Promise.race([
        new Promise((resolve, reject) => {
          socket.once('connect', resolve);
          socket.once('error', reject);
        }),
        new Promise((_, reject) => setTimeout(
          () => reject(new Error('muted_endpoint_connect_timeout')), 10000,
        )),
      ]);
      const response = await roundtrip(socket, {
        version: 'strdl/1',
        method: 'evaluate_muted',
        token,
        generation,
        params: { source: SOURCE, max_events: MAX_EVENTS, max_ms: MAX_MS },
      });
      samples.push(performance.now() - started);
      socket.destroy();
      if (response.error || response.result?.audible === true) {
        throw new Error(`muted evaluation failed: ${JSON.stringify(response.error || response)}`);
      }
    }
    report('muted endpoint evaluate_muted', samples);
    const cold = samples.slice(0, 1);
    const warm = cold.length < samples.length ? samples.slice(1) : samples;
    if (cold.length < samples.length) {
      report('cold first request', cold);
      report('warm requests', warm);
    }
    for (const warning of advisory_warnings('warm requests', warm)) {
      console.log(warning);
    }
  } finally {
    if (listener) {
      await Promise.race([
        listener.close(),
        new Promise((_, reject) => setTimeout(
          () => reject(new Error('muted_endpoint_close_timeout')), 10000,
        )),
      ]).catch((error) => {
        console.error(`teardown warning: ${error instanceof Error ? error.message : String(error)}`);
      });
    }
    fs.rmSync(grantDir, { recursive: true, force: true });
  }
}

const invokedDirectly = process.argv[1]
  && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (invokedDirectly) {
  main().catch((error) => {
    console.error(`latency baseline failed: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 1;
  });
}
