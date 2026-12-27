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
 * @module scripts.mcp-runtime-query
 * @see docs/MCP_RUNTIME_MANUAL.md
 */

import { spawn } from 'node:child_process';

const DEFAULT_SERVER = '/home/zedro/C0D3/STRUDEL/strudel-mcp/target/debug/strudel-mcp';

/**
 * Spawned stdio server handle with stderr discarded.
 *
 * @typedef {import('node:child_process').ChildProcessByStdio<
 *   import('node:stream').Writable, import('node:stream').Readable, null
 * >} RuntimeQueryChild
 */

/**
 * One parsed JSON-RPC response.
 *
 * @typedef {{id?: number, result?: object, error?: object}} RuntimeQueryResponse
 */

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
  const env = { ...process.env };
  if (endpoint) env.STRUDEL_MCP_RUNTIME_ENDPOINT = endpoint;
  if (grantFile) env.STRUDEL_MCP_RUNTIME_GRANT_FILE = grantFile;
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
    process.stdout.write(`${JSON.stringify(called.result ?? { error: called.error })}\n`);
  } catch (error) {
    process.stdout.write(`${JSON.stringify({
      error: { message: String(error), command },
    })}\n`);
  } finally {
    child.kill();
  }
}

await main(process.argv.slice(2));
