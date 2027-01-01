#!/usr/bin/env node
/**
 * Build the offline, name-only sound voice catalogue from the pinned LSP.
 *
 * Reads `strudel-samples-2026-12-25` from the installed
 * `strudel-lsp-server@1.9.4` snapshot and writes a name-only derivative with
 * provenance metadata to `lua/strdl/data/sound-voices.json`. No map JSON or
 * audio is vendored. Opt-in developer generator: never called from `setup()`,
 * the sidebar, the picker, `make check`, `make verify` or CI. See ADR-0103.
 *
 * Usage: node scripts/build-sound-voices.mjs
 *   STRDL_LSP_SNAPSHOT overrides the snapshot module path.
 *   STRDL_DATA_ROOT overrides the user data prefix containing the LSP install.
 *
 * @module scripts.build-sound-voices
 */

import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const TARGET = join(ROOT, 'lua', 'strdl', 'data', 'sound-voices.json');
const EXPECTED_ID = 'strudel-samples-2026-12-25';
const EXPECTED_COUNT = 1059;
const EXPECTED_SOURCES = 7;
const EXPECTED_PIN = '1.9.4';

/**
 * One snapshot source record.
 *
 * @typedef {object} SnapshotSource
 * @property {string} id - Source id.
 * @property {string} repo - Upstream repository.
 * @property {string} commit - Pinned commit.
 * @property {string} path - Map JSON path.
 * @property {string} url - Upstream map URL.
 * @property {string} digest - Content digest.
 * @property {string} origin - Origin category.
 * @property {string} licenseNote - Verbatim upstream license note.
 * @property {number} count - Number of names from this source.
 */

/**
 * One name-only snapshot entry.
 *
 * @typedef {object} SnapshotName
 * @property {string} name - Voice handle name.
 * @property {string} origin - Origin category.
 * @property {string} source - Upstream source description.
 */

/**
 * Parsed pinned LSP snapshot.
 *
 * @typedef {object} SnapshotData
 * @property {number} schemaVersion - Snapshot schema version.
 * @property {string} id - Snapshot identifier.
 * @property {Array<Record<string, any>>} packages - Upstream package records.
 * @property {SnapshotSource[]} sources - Registered map sources.
 * @property {SnapshotName[]} names - Name-only voice handles.
 */

/**
 * One generated voice record.
 *
 * @typedef {object} GeneratedVoice
 * @property {string} name - Voice handle name.
 * @property {string} origin - Origin category.
 * @property {string} source - Upstream source description.
 * @property {string} category - Source-derived category id.
 * @property {boolean} network - Whether the category is map-derived.
 */

/**
 * Generated name-only dataset.
 *
 * @typedef {object} GeneratedDataset
 * @property {string} version - Dataset schema version.
 * @property {Record<string, any>} source - Provenance metadata.
 * @property {string} license - Derivative license.
 * @property {string} transformation - Transformation description.
 * @property {GeneratedVoice[]} entries - Ordered voice entries.
 */

/**
 * Resolve the pinned LSP snapshot module path.
 *
 * @returns {string} Absolute path to `sampleNames.js`.
 * @throws {Error} When the snapshot cannot be located.
 */
function snapshot_path() {
  if (process.env.STRDL_LSP_SNAPSHOT) {
    return process.env.STRDL_LSP_SNAPSHOT;
  }
  const dataRoot = process.env.STRDL_DATA_ROOT
    || join(process.env.HOME || '', '.local', 'share', 'nvim', 'strdl');
  return join(dataRoot, 'npm', 'node_modules', 'strudel-lsp-server',
    'dist', 'src', 'languageDatabase', 'sampleNames.js');
}

/**
 * Map one name entry's `source` string to its registered source id.
 *
 * @param {SnapshotName} entry - Name-only snapshot entry.
 * @param {SnapshotSource[]} sources - Snapshot source records.
 * @returns {string|null} Source id, or null for offline groups.
 */
function source_id(entry, sources) {
  for (const source of sources) {
    const path = String(source.path || '');
    if (path !== '' && String(entry.source || '').endsWith(path)) {
      return String(source.id);
    }
  }
  return null;
}

/**
 * Validate the snapshot and compose the name-only derivative dataset.
 *
 * @param {SnapshotData} snapshot - Parsed `generatedSampleNames` object.
 * @param {string} installedVersion - Version from the installed LSP package.json.
 * @returns {GeneratedDataset} Serializable catalogue with provenance and entries.
 * @throws {Error} When the snapshot id, pin, source count or name count drifts.
 */
function build_dataset(snapshot, installedVersion) {
  if (snapshot.id !== EXPECTED_ID) {
    throw new Error(`unexpected snapshot id: ${String(snapshot.id)}`);
  }
  if (!Array.isArray(snapshot.sources)
    || snapshot.sources.length !== EXPECTED_SOURCES) {
    throw new Error(`expected ${EXPECTED_SOURCES} snapshot sources`);
  }
  if (!Array.isArray(snapshot.names)
    || snapshot.names.length !== EXPECTED_COUNT) {
    throw new Error(`expected ${EXPECTED_COUNT} snapshot names`);
  }
  if (installedVersion !== EXPECTED_PIN) {
    throw new Error(`expected strudel-lsp-server@${EXPECTED_PIN}, got ${installedVersion}`);
  }
  const packages = snapshot.packages || [];
  const sources = snapshot.sources.map((source) => ({
    id: source.id,
    repo: source.repo,
    commit: source.commit,
    path: source.path,
    url: source.url,
    digest: source.digest,
    origin: source.origin,
    licenseNote: source.licenseNote,
    count: source.count,
  }));
  const offlineOrigins = new Set([
    'soundfont', 'synth-waveform', 'synth-noise', 'zzfx-synth',
  ]);
  const entries = snapshot.names.map((entry) => {
    const id = source_id(entry, sources);
    const origin = String(entry.origin || '');
    const category = id || origin;
    if (!id && !offlineOrigins.has(origin)) {
      throw new Error(`unclassified voice origin: ${origin}`);
    }
    return {
      name: String(entry.name),
      origin,
      source: String(entry.source),
      category,
      network: id !== null,
    };
  }).sort((left, right) => left.name.localeCompare(right.name));
  return {
    version: 'strdl/sound-voices/1',
    source: {
      package: `strudel-lsp-server@${EXPECTED_PIN}`,
      snapshot_id: EXPECTED_ID,
      packages,
      sources,
      licenseNote: 'Name-only derivative of strudel-lsp-server snapshot; '
        + 'most sample-map repositories declare no repository license and '
        + 'upstream per-sample licenses are mixed; see source licenseNote '
        + 'fields verbatim.',
    },
    license: 'AGPL-3.0-or-later',
    transformation: 'Name-only extraction and source-derived category mapping; '
      + 'no map JSON, audio, waveform data or upstream source code vendored.',
    entries,
  };
}

/**
 * Load the snapshot, write the generated dataset and print a summary.
 *
 * @returns {Promise<void>} Resolves after writing the dataset.
 */
async function main() {
  const path = snapshot_path();
  if (!existsSync(path)) {
    throw new Error(`required input missing: ${path}`);
  }
  const packagePath = join(dirname(path), '..', '..', '..', 'package.json');
  if (!existsSync(packagePath)) {
    throw new Error(`required input missing: ${packagePath}`);
  }
  const installedVersion = JSON.parse(readFileSync(packagePath, 'utf8')).version;
  const module = await import(pathToFileURL(path).href);
  const dataset = build_dataset(module.generatedSampleNames, installedVersion);
  mkdirSync(dirname(TARGET), { recursive: true });
  writeFileSync(TARGET, `${JSON.stringify(dataset, null, 2)}\n`, 'utf8');
  const categories = new Set(dataset.entries.map((entry) => entry.category));
  process.stdout.write(`[sound-voices] wrote ${dataset.entries.length} names `
    + `in ${categories.size} categories to ${TARGET}\n`);
}

await main();
