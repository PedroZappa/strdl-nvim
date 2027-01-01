#!/usr/bin/env node
/**
 * Generate real-engine fixtures for every instrument preset from Lua.
 *
 * Runs `strdl.scaffold.instrument_presets()` / `generate()` in headless Neovim
 * so the fixture set never drifts from the Lua preset catalogue. Opt-in
 * developer generator: never called from `setup()`, `make check`, `make verify`
 * or CI.
 *
 * Usage: node scripts/build-genre-fixtures.mjs
 *
 * @module scripts.build-genre-fixtures
 */

import { spawnSync } from 'node:child_process';
import { mkdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

/** Absolute repository root. */
const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/** Default fixture destination. */
const TARGET = join(ROOT, 'tests', 'fixtures', 'genre-presets');

/**
 * Generate all preset fixtures through Neovim's Lua runtime.
 *
 * @param {string} dir - Absolute fixture directory.
 * @returns {number} Process exit status.
 */
function generate(dir) {
  mkdirSync(dir, { recursive: true });
  const lua = [
    'local scaffold = require("strdl.scaffold")',
    'local dir = os.getenv("STRDL_GENRE_FIXTURES_DIR")',
    'assert(dir, "STRDL_GENRE_FIXTURES_DIR is required")',
    'local count = 0',
    'for _, preset in ipairs(scaffold.instrument_presets()) do',
    '  local lines, err = scaffold.generate({',
    '    instruments = preset.instruments,',
    '    layer_voices = preset.layer_voices,',
    '    layers = { drums = true, bass = true, synth = true,',
    '      counter = true, chords = true },',
    '  })',
    '  assert(lines, "generate failed for " .. preset.id .. ": "',
    '    .. tostring(err and err.message or err))',
    '  local fh = assert(io.open(dir .. "/" .. preset.id .. ".strudel", "w"))',
    '  fh:write(table.concat(lines, "\\n") .. "\\n")',
    '  fh:close()',
    '  count = count + 1',
    'end',
    'print("[genre-fixtures] wrote " .. count .. " presets to " .. dir)',
  ].join('\n');
  const result = spawnSync('nvim', [
    '--headless', '--noplugin', '-u', 'NONE', '-i', 'NONE',
    '--cmd', `set rtp+=${ROOT}`,
    '--cmd', 'lua ' + lua,
    '-c', 'qa!',
  ], {
    cwd: ROOT,
    env: { ...process.env, STRDL_GENRE_FIXTURES_DIR: dir },
    encoding: 'utf8',
  });
  if (result.error) {
    throw new Error(`Neovim launch failed: ${result.error.message}`);
  }
  process.stdout.write(result.stdout || '');
  if (result.status !== 0) {
    process.stderr.write(result.stderr || '');
  }
  return result.status ?? 1;
}

const dir = process.argv[2] ? resolve(process.argv[2]) : TARGET;
process.exitCode = generate(dir);
