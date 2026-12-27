#!/usr/bin/env node
/**
 * Send the pinned `revoke` control message to a muted runtime listener.
 *
 * Connects to the literal loopback endpoint, writes one NDJSON `revoke`
 * request and waits for the structured acknowledgement before exiting.
 * Opt-in only; never invoked by tests/run.sh, make check, make verify or CI.
 *
 * Usage: node runtime-helper/mcp_runtime_revoke.mjs <127.0.0.1:port> <generation>
 *
 * @module strdl-helper.mcp-runtime-revoke
 * @see docs/adr/0083-opt-in-muted-runtime-evaluation-endpoint.md
 */

import net from 'node:net';

/**
 * Send the revoke control message and await its ack.
 *
 * @param {string} endpoint Literal `127.0.0.1:<port>` address.
 * @param {number} generation Grant generation epoch.
 * @returns {Promise<void>} Resolves when the listener acknowledged revocation.
 * @throws {Error} On timeout, malformed ack or connection error.
 */
async function sendRevoke(endpoint, generation) {
  if (!/^127\.0\.0\.1:[1-9]\d{0,4}$/.test(endpoint)) {
    throw new Error('endpoint must be literal 127.0.0.1:<port>');
  }
  const [host, port] = endpoint.split(':');
  await new Promise((/** @type {(value?: unknown) => void} */ resolve, reject) => {
    const socket = net.connect(Number(port), host);
    let buffer = '';
    const timer = setTimeout(() => {
      socket.destroy();
      reject(new Error('revoke ack timed out'));
    }, 2000);
    socket.on('connect', () => {
      socket.write(`${JSON.stringify({
        version: 'strdl/1', method: 'revoke', generation,
      })}\n`);
    });
    socket.on('data', (chunk) => {
      buffer += chunk.toString();
      const index = buffer.indexOf('\n');
      if (index === -1) return;
      clearTimeout(timer);
      try {
        const response = JSON.parse(buffer.slice(0, index));
        if (response.result?.revoked !== true) {
          reject(new Error(`revoke rejected: ${JSON.stringify(response.error ?? response)}`));
        } else {
          resolve(undefined);
        }
      } catch (error) {
        reject(error);
      } finally {
        socket.destroy();
      }
    });
    socket.on('error', (error) => {
      clearTimeout(timer);
      reject(error);
    });
  });
}

const [endpoint, rawGeneration] = process.argv.slice(2);
const generation = Number(rawGeneration);
try {
  await sendRevoke(endpoint, generation);
  process.stdout.write('{"revoked":true}\n');
} catch (error) {
  process.stderr.write(`${error instanceof Error ? error.message : String(error)}\n`);
  process.exitCode = 1;
}
