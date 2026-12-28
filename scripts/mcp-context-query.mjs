#!/usr/bin/env node
/**
 * Opt-in stdio probe for live editor context resources from `strudel-mcp`.
 *
 * Launches a locally supplied `strudel-mcp` binary with
 * `STRUDEL_MCP_CONTEXT_FILE` set to a Neovim-written snapshot, performs the
 * MCP initialize handshake and reads one `strudel://session/*` resource. Prints
 * the structured result or error as JSON. Never installs, downloads or launches
 * Neovim, and is never called by tests/run.sh, make check or make verify.
 *
 * Usage: node scripts/mcp-context-query.mjs <uri> [context-file]
 *
 * @module scripts.mcp-context-query
 * @see docs/MCP_CONTEXT_MANUAL.md
 */

import { spawn } from 'node:child_process';
import { existsSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const SIBLING_BINARIES = ['release', 'debug'].map((profile) =>
  resolve(REPO_ROOT, '..', 'strudel-mcp', 'target', profile, 'strudel-mcp'));
const DEFAULT_SERVER = SIBLING_BINARIES.find((candidate) => existsSync(candidate))
  || SIBLING_BINARIES[0];

/**
 * Spawned stdio server handle with stderr discarded.
 *
 * @typedef {import('node:child_process').ChildProcessByStdio<
 *   import('node:stream').Writable, import('node:stream').Readable, null
 * >} ContextQueryChild
 */

/**
 * MCP `resources/read` result envelope.
 *
 * @typedef {object} ContextReadResult
 * @property {Array<{type?: string, text?: string, uri?: string, mimeType?: string}>} [contents] Content blocks.
 */

/**
 * One parsed JSON-RPC response.
 *
 * @typedef {{id?: number, result?: ContextReadResult, error?: object}} ContextQueryResponse
 */

/**
 * Unwrap the structured JSON payload from a `resources/read` result.
 *
 * @param {ContextReadResult} result - Raw `resources/read` result envelope.
 * @returns {Record<string, unknown>} Structured resource JSON, or the envelope.
 */
export function extract_resource(result) {
  const text = result.contents?.find((item) => typeof item.text === 'string')?.text;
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
 * Resolve the MCP server binary from the environment or local build default.
 *
 * @returns {string} Path to the locally built strudel-mcp binary.
 */
function server_command() {
  return process.env.STRDL_MCP_CONTEXT_SERVER || DEFAULT_SERVER;
}

/**
 * Send one newline-delimited JSON-RPC message to a child process.
 *
 * @param {ContextQueryChild} child spawned server.
 * @param {object} message JSON-RPC message.
 * @returns {void}
 */
function send(child, message) {
  child.stdin.write(`${JSON.stringify(message)}\n`);
}

/**
 * Read the next JSON-RPC message carrying the requested id.
 *
 * @param {ContextQueryChild} child spawned server.
 * @param {number} id Expected response id.
 * @returns {Promise<ContextQueryResponse>} Parsed response message.
 */
function response_for(child, id) {
  return new Promise((resolve, reject) => {
    let buffer = '';
    const timer = setTimeout(() => {
      child.kill();
      reject(new Error(`timeout waiting for response id ${id}`));
    }, 10000);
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
 * Query one session resource and print the JSON result or error.
 *
 * @param {string[]} argv CLI arguments: `<uri> [context-file]`.
 * @returns {Promise<void>} Resolves after printing output.
 */
async function main(argv) {
  const [uri, contextFile] = argv;
  if (!uri || !uri.startsWith('strudel://session/')) {
    process.stderr.write('usage: node scripts/mcp-context-query.mjs <strudel://session/...> [context-file]\n');
    process.exitCode = 2;
    return;
  }
  const command = server_command();
  const env = { ...process.env };
  if (contextFile) env.STRUDEL_MCP_CONTEXT_FILE = contextFile;
  const child = spawn(command, [], { env, stdio: ['pipe', 'pipe', 'ignore'] });
  try {
    send(child, {
      jsonrpc: '2.0', id: 1, method: 'initialize',
      params: {
        protocolVersion: '2025-11-25', capabilities: {},
        clientInfo: { name: 'mcp-context-query', version: '1.0.0' },
      },
    });
    const init = await response_for(child, 1);
    if (init.error) {
      process.stdout.write(`${JSON.stringify({ error: init.error })}\n`);
      return;
    }
    send(child, { jsonrpc: '2.0', method: 'notifications/initialized' });
    send(child, {
      jsonrpc: '2.0', id: 2, method: 'resources/read', params: { uri },
    });
    const read = await response_for(child, 2);
    const payload = read.result ? extract_resource(read.result) : { error: read.error };
    process.stdout.write(`${JSON.stringify(payload)}\n`);
  } catch (error) {
    process.stdout.write(`${JSON.stringify({ error: { message: String(error), command } })}\n`);
  } finally {
    child.kill();
  }
}

const invokedDirectly = process.argv[1]
  && resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (invokedDirectly) {
  await main(process.argv.slice(2));
}
