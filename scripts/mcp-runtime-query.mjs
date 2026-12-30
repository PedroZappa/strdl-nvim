#!/usr/bin/env node
/**
 * Opt-in stdio probe for `strudel_pattern_events` from `strudel-mcp`.
 *
 * Launches a locally supplied `strudel-mcp` binary with the opt-in muted
 * runtime endpoint and grant file, performs the MCP initialize handshake and
 * calls `strudel_pattern_events` with bounded source text. Prints the
 * structured result or error as JSON. Never prints or logs the grant token,
 * installs anything, or runs in tests/run.sh, make check or make verify.
 *
 * Usage: node scripts/mcp-runtime-query.mjs <source> [endpoint] [grant-file]
 *
 * `STRDL_MCP_CONTEXT_SERVER` overrides the portable default of a sibling
 * `strudel-mcp/target/debug/strudel-mcp` build; no machine-specific path is
 * assumed. The endpoint defaults to the wizard's `127.0.0.1:43995` when
 * neither a positional argument nor `STRUDEL_MCP_RUNTIME_ENDPOINT` is supplied.
 * When no grant file is supplied, the query resolves Neovim's `stdpath('run')`
 * so it matches the grant written by `strdl.mcp_runtime` across Neovim versions.
 *
 * @module scripts.mcp-runtime-query
 * @see docs/MCP_RUNTIME_MANUAL.md
 */

import { spawn, spawnSync } from 'node:child_process';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const DEFAULT_SERVER = resolve(REPO_ROOT, '..', 'strudel-mcp', 'target', 'debug', 'strudel-mcp');
const DEFAULT_ENDPOINT = '127.0.0.1:43995';

/**
 * Spawned stdio server handle with stderr discarded.
 *
 * @typedef {import('node:child_process').ChildProcessByStdio<
 *   import('node:stream').Writable, import('node:stream').Readable, null
 * >} RuntimeQueryChild
 */

/**
 * MCP `tools/call` result envelope.
 *
 * @typedef {object} RuntimeToolResult
 * @property {Record<string, unknown>} [structuredContent] Structured tool payload.
 * @property {Array<{type?: string, text?: string}>} [content] Text result blocks.
 * @property {boolean} [isError] Whether the tool reported an error.
 */

/**
 * One parsed JSON-RPC response.
 *
 * @typedef {{id?: number, result?: RuntimeToolResult, error?: object}} RuntimeQueryResponse
 */

/**
 * Resolve the locally built MCP server binary from the environment or the
 * portable sibling-checkout default.
 *
 * @param {Record<string, string|undefined>} [base=process.env] - Environment to read.
 * @returns {string} Path to the locally built binary.
 */
export function server_command(base = process.env) {
  return base.STRDL_MCP_CONTEXT_SERVER || DEFAULT_SERVER;
}

/**
 * Send one newline-delimited JSON-RPC message to a child process.
 *
 * @param {RuntimeQueryChild} child Spawned server.
 * @param {object} message JSON-RPC message.
 * @returns {void}
 */
function send(child, message) {
  child.stdin.write(`${JSON.stringify(message)}\n`);
}

/**
 * Read the next JSON-RPC message carrying the requested id.
 *
 * @param {RuntimeQueryChild} child Spawned server.
 * @param {number} id Expected response id.
 * @returns {Promise<RuntimeQueryResponse>} Parsed response message.
 */
function response_for(child, id) {
  return new Promise((resolve, reject) => {
    let buffer = '';
    const timer = setTimeout(() => {
      child.kill();
      reject(new Error(`timeout waiting for response id ${id}`));
    }, 15000);
    child.stdout.on('data', (chunk) => {
      buffer += chunk.toString();
      let index;
      while ((index = buffer.indexOf('\n')) !== -1) {
        const line = buffer.slice(0, index);
        buffer = buffer.slice(index + 1);
        if (!line.trim()) continue;
        const message = JSON.parse(line);
        if (message.id === id) {
          clearTimeout(timer);
          resolve(message);
        }
      }
    });
    child.on('error', (error) => {
      clearTimeout(timer);
      reject(error);
    });
    child.on('exit', (code) => {
      clearTimeout(timer);
      reject(new Error(`server exited with status ${code}`));
    });
  });
}

/**
 * Unwrap a MCP `tools/call` result into its structured JSON payload.
 *
 * Prefers `structuredContent`, then parses the first JSON text block, and
 * finally returns the envelope unchanged so errors remain visible.
 *
 * @param {RuntimeToolResult} result - Raw `tools/call` result envelope.
 * @returns {Record<string, unknown>} Structured tool payload or error object.
 */
export function extract_payload(result) {
  if (result.structuredContent) return result.structuredContent;
  const text = result.content?.find((item) => item.type === 'text')?.text;
  if (text) {
    try {
      const parsed = JSON.parse(text);
      if (parsed && typeof parsed === 'object') return parsed;
    } catch {
      return { text };
    }
  }
  return result;
}

/**
 * Build the child environment for the local MCP server binary.
 *
 * Prefers explicit positional overrides, then `STRUDEL_MCP_RUNTIME_ENDPOINT`,
 * then the wizard's literal loopback default.
 *
 * @param {string|undefined} endpoint - Optional positional endpoint override.
 * @param {string|undefined} grantFile - Optional positional grant file override.
 * @param {Record<string, string|undefined>} [base=process.env] - Base environment to extend.
 * @returns {Record<string, string|undefined>} Child environment with the endpoint set.
 */
export function query_env(endpoint, grantFile, base = process.env) {
  /** @type {Record<string, string|undefined>} */
  const env = { ...base };
  env.STRUDEL_MCP_RUNTIME_ENDPOINT = endpoint
    || base.STRUDEL_MCP_RUNTIME_ENDPOINT
    || DEFAULT_ENDPOINT;
  if (grantFile) env.STRUDEL_MCP_RUNTIME_GRANT_FILE = grantFile;
  return env;
}

/**
 * Derive the muted grant path from Neovim's `stdpath('run')` directory.
 *
 * @param {string} runDir - Neovim `stdpath('run')` directory.
 * @returns {string} Path to the grant file written by `strdl.mcp_runtime`.
 */
export function grant_file_from_run_dir(runDir) {
  return resolve(runDir, 'strdl-mcp-runtime', 'grant.json');
}

/**
 * Resolve the grant file passed to `strudel-mcp`.
 *
 * Prefers an explicit positional or `STRUDEL_MCP_RUNTIME_GRANT_FILE` override;
 * otherwise asks headless Neovim for `stdpath('run')`, which differs between
 * Neovim 0.11/0.12 (`$XDG_RUNTIME_DIR/nvim`) and 0.13 (`$XDG_RUNTIME_DIR`).
 * Returns null when Neovim is unavailable so the server default still applies.
 *
 * @param {Record<string, string|undefined>} [base=process.env] - Environment to read.
 * @returns {string|null} Grant file path, or null when undeterminable.
 */
export function resolve_grant_file(base = process.env) {
  if (base.STRUDEL_MCP_RUNTIME_GRANT_FILE) return base.STRUDEL_MCP_RUNTIME_GRANT_FILE;
  const result = spawnSync('nvim', [
    '--headless', '-u', 'NONE', '-i', 'NONE',
    '-c', 'lua io.write(vim.fn.stdpath("run") .. "\\n")', '-c', 'qa!',
  ], { encoding: 'utf8', timeout: 10000, env: base });
  if (result.error || result.status !== 0) return null;
  const runDir = result.stdout.trim().split('\n').pop()?.trim();
  return runDir ? grant_file_from_run_dir(runDir) : null;
}

/**
 * Query `strudel_pattern_events` and print the JSON result or error.
 *
 * @param {string[]} argv CLI arguments: `<source> [endpoint] [grant-file]`.
 * @returns {Promise<void>} Resolves after printing output.
 */
async function main(argv) {
  const [source, endpoint, grantFile] = argv;
  if (!source) {
    process.stderr.write('usage: node scripts/mcp-runtime-query.mjs <source> [endpoint] [grant-file]\n');
    process.exitCode = 2;
    return;
  }
  const command = server_command();
  const env = query_env(endpoint, grantFile || resolve_grant_file() || undefined);
  const child = spawn(command, [], { env, stdio: ['pipe', 'pipe', 'ignore'] });
  try {
    send(child, {
      jsonrpc: '2.0', id: 1, method: 'initialize',
      params: {
        protocolVersion: '2025-11-25', capabilities: {},
        clientInfo: { name: 'mcp-runtime-query', version: '1.0.0' },
      },
    });
    const init = await response_for(child, 1);
    if (init.error) {
      process.stdout.write(`${JSON.stringify({ error: init.error })}\n`);
      return;
    }
    send(child, { jsonrpc: '2.0', method: 'notifications/initialized' });
    send(child, {
      jsonrpc: '2.0', id: 2, method: 'tools/call',
      params: {
        name: 'strudel_pattern_events',
        arguments: { source },
      },
    });
    const called = await response_for(child, 2);
    const payload = extract_payload(called.result ?? {});
    process.stdout.write(`${JSON.stringify(
      called.error && !Object.keys(payload).length ? { error: called.error } : payload,
    )}\n`);
  } catch (error) {
    process.stdout.write(`${JSON.stringify({
      error: { message: String(error), command },
    })}\n`);
  } finally {
    child.kill();
  }
}

const invokedDirectly = process.argv[1]
  && resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (invokedDirectly) {
  await main(process.argv.slice(2));
}
