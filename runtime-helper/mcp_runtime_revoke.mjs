#!/usr/bin/env node
/**
 * Send the pinned `revoke` control message to a muted runtime listener.
 *
 * Reads the 256-bit token from the `0600` grant file with O_NOFOLLOW and
 * `fstat` checks (never from argv or env), connects to the literal loopback
 * endpoint, writes one NDJSON `revoke` request and waits for the structured
 * acknowledgement. Opt-in only; never invoked by tests/run.sh, make check,
 * make verify or CI.
 *
 * Usage: node runtime-helper/mcp_runtime_revoke.mjs <127.0.0.1:port>
 *        <grant-file> <generation>
 *
 * @module strdl-helper.mcp-runtime-revoke
 * @see docs/adr/0083-opt-in-muted-runtime-evaluation-endpoint.md
 */

import fs from 'node:fs';
import net from 'node:net';

import { GRANT_OPEN_FLAGS } from './mcp_runtime.mjs';

/**
 * Read and verify the private grant file without following symlinks.
 *
 * @param {string} grantFile Absolute `0600` grant path.
 * @returns {{token: string, generation: number}} Grant token and epoch.
 * @throws {Error} On symlink, bad mode, bad owner, bad size or bad payload.
 */
function readGrant(grantFile) {
  const fd = fs.openSync(grantFile, GRANT_OPEN_FLAGS);
  try {
    const opened = fs.fstatSync(fd);
    if (!opened.isFile()) throw new Error('grant not a regular file');
    if ((opened.mode & 0o7777) !== 0o600) throw new Error('grant mode invalid');
    if (typeof process.getuid === 'function' && opened.uid !== process.getuid()) {
      throw new Error('grant owner invalid');
    }
    if (opened.size <= 0 || opened.size > 4096) throw new Error('grant size invalid');
    const grant = JSON.parse(fs.readFileSync(fd, 'utf8'));
    if (typeof grant.token !== 'string' || grant.token.length < 32
      || grant.token.length > 256 || !Number.isInteger(grant.generation)) {
      throw new Error('grant payload invalid');
    }
    return { token: grant.token, generation: grant.generation };
  } finally {
    fs.closeSync(fd);
  }
}

/**
 * Send the revoke control message and await its ack.
 *
 * @param {string} endpoint Literal `127.0.0.1:<port>` address.
 * @param {string} token Verified grant token.
 * @param {number} generation Grant generation epoch.
 * @returns {Promise<void>} Resolves when the listener acknowledged revocation.
 * @throws {Error} On timeout, malformed ack or connection error.
 */
async function sendRevoke(endpoint, token, generation) {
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
        version: 'strdl/1', method: 'revoke', token, generation,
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

const [endpoint, grantFile, rawGeneration] = process.argv.slice(2);
try {
  const grant = readGrant(grantFile);
  const generation = Number(rawGeneration);
  if (generation !== grant.generation) throw new Error('revoke generation mismatch');
  await sendRevoke(endpoint, grant.token, generation);
  process.stdout.write('{"revoked":true}\n');
} catch (error) {
  process.stderr.write(`${error instanceof Error ? error.message : String(error)}\n`);
  process.exitCode = 1;
}
