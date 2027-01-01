#!/usr/bin/env node
/**
 * Opt-in real probe of WebAudioFont bank availability and MIDI zone coverage.
 *
 * Checks HTTP status, parseable zone metadata and coverage of the scaffold
 * pitch frame (C2-E4 = 36..64, F3-A4 = 53..69) for the 21 registered
 * `GM_FONTS` keys and ten ranked Wave 2 candidates. Reads zone numbers from
 * upstream text with a regex instead of evaluating remote JavaScript. Never
 * launches Chromium, grants audio consent, installs anything or calls
 * `setup()`; never part of `make check`, `make verify` or CI.
 *
 * @module tests.integration.real-gm-fonts
 */

import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

import { GM_FONTS } from '../../runtime-helper/public/soundfonts.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const DATASET = join(ROOT, 'lua', 'strdl', 'data', 'gm-voices.json');

/** Lowest MIDI note used by the generated bass layer (`c:major`, degree 0). */
const MIN_MIDI = 36;
/** Highest MIDI note in the generated chorus lead arc (degree 9). */
const MAX_MIDI = 64;
/** Lowest and highest MIDI notes in the default chord voicing range. */
const CHORD_LOW = 53;
const CHORD_HIGH = 69;
/** Candidate bank suffixes probed for unregistered Wave 2 programs. */
const BANK_SUFFIXES = Object.freeze([
  'JCLive_sf2_file', 'FluidR3_GM_sf2_file', 'Aspirin_sf2_file',
  'Chaos_sf2_file', 'GeneralUserGS_sf2_file',
]);
/** Ranked Wave 2 programs with their upstream GM program number prefixes. */
const WAVE2 = Object.freeze({
  gm_electric_bass_finger: '0330',
  gm_drawbar_organ: '0160',
  gm_overdriven_guitar: '0290',
  gm_alto_sax: '0650',
  gm_vibraphone: '0110',
  gm_clavinet: '0070',
  gm_pad_warm: '0890',
  gm_choir_aahs: '0520',
  gm_acoustic_guitar_steel: '0250',
  gm_tuba: '0580',
});

/**
 * Print a SKIP notice and exit cleanly when the opt-in gate is off.
 *
 * @param {string} reason - Reason printed to stdout.
 * @returns {never} Exits with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_GM_FONTS !== '1') {
  skip('real GM font probe disabled; set STRDL_REAL_GM_FONTS=1');
}

const dataset = JSON.parse(readFileSync(DATASET, 'utf8'));
const FONT_BASE = dataset.source.font_base;

/**
 * Parsed zone summary for one WebAudioFont bank.
 *
 * @typedef {object} ZoneSummary
 * @property {number} zones - Number of parsed key zones.
 * @property {number|null} low - Lowest `keyRangeLow` value.
 * @property {number|null} high - Highest `keyRangeHigh` value.
 */

/**
 * Coverage flags for the scaffold pitch frame.
 *
 * @typedef {object} CoverageFlags
 * @property {boolean} lead_bass - Covers MIDI 36..64.
 * @property {boolean} chords - Covers MIDI 53..69.
 */

/**
 * One probed bank result.
 *
 * @typedef {object} BankResult
 * @property {string} bank - Bank basename without `.js`.
 * @property {number} status - HTTP status, or 0 on transport error.
 * @property {boolean} ok - True when parseable zones were found.
 * @property {number} [zones] - Parsed zone count.
 * @property {number|null} [low] - Lowest MIDI key.
 * @property {number|null} [high] - Highest MIDI key.
 * @property {boolean} [lead_bass] - Lead/bass frame coverage.
 * @property {boolean} [chords] - Chord frame coverage.
 * @property {string} [error] - Transport error message.
 */

/**
 * One probed voice result.
 *
 * @typedef {object} VoiceResult
 * @property {string} name - GM voice name.
 * @property {boolean} registered - True for `GM_FONTS` keys.
 * @property {number} usable_banks - Banks covering both pitch frames.
 * @property {BankResult[]} banks - Probed bank results.
 */

/**
 * Parse zone ranges from a WebAudioFont data file without executing it.
 *
 * @param {string} text - Raw response text.
 * @returns {ZoneSummary} Zone summary.
 */
function parse_zones(text) {
  const lows = [...text.matchAll(/keyRangeLow\s*:\s*(\d+)/g)]
    .map((match) => Number(match[1]));
  const highs = [...text.matchAll(/keyRangeHigh\s*:\s*(\d+)/g)]
    .map((match) => Number(match[1]));
  return {
    zones: Math.min(lows.length, highs.length),
    low: lows.length ? Math.min(...lows) : null,
    high: highs.length ? Math.max(...highs) : null,
  };
}

/**
 * Check whether parsed zones cover the scaffold lead/bass and chord frames.
 *
 * `fontPitch` accepts `keyRangeLow <= midi <= keyRangeHigh + 1`.
 *
 * @param {ZoneSummary} summary - Parsed zones.
 * @returns {CoverageFlags} Coverage flags.
 */
function coverage(summary) {
  if (summary.zones === 0 || summary.low === null || summary.high === null) {
    return { lead_bass: false, chords: false };
  }
  return {
    lead_bass: summary.low <= MIN_MIDI && summary.high + 1 >= MAX_MIDI,
    chords: summary.low <= CHORD_LOW && summary.high + 1 >= CHORD_HIGH,
  };
}

/**
 * Fetch one WebAudioFont bank and summarise its zone coverage.
 *
 * @param {string} bank - Bank basename without `.js`.
 * @returns {Promise<BankResult>} Structured bank result.
 */
async function probe_bank(bank) {
  const url = `${FONT_BASE}/${bank}.js`;
  try {
    const response = await fetch(url);
    if (!response.ok) {
      return { bank, status: response.status, ok: false };
    }
    const text = await response.text();
    const zones = parse_zones(text);
    return { bank, status: response.status, ok: zones.zones > 0,
      ...zones, ...coverage(zones) };
  } catch (error) {
    return { bank, status: 0, ok: false,
      error: error instanceof Error ? error.message : String(error) };
  }
}

/**
 * Probe every candidate bank for one registered GM voice in bounded batches.
 *
 * @param {string} name - Registered GM voice name.
 * @returns {Promise<VoiceResult>} Voice result with bank summaries.
 */
async function probe_registered(name) {
  const banks = GM_FONTS[name] || [];
  const results = [];
  for (let i = 0; i < banks.length; i += 4) {
    const batch = await Promise.all(banks.slice(i, i + 4).map(probe_bank));
    results.push(...batch);
  }
  return {
    name,
    registered: true,
    usable_banks: results.filter((item) => item.ok
      && item.lead_bass && item.chords).length,
    banks: results,
  };
}

/**
 * Probe one ranked Wave 2 program until a usable bank is found.
 *
 * @param {[string, string]} pair - GM voice name and program prefix.
 * @returns {Promise<VoiceResult>} Advisory voice result.
 */
async function probe_candidate([name, prefix]) {
  const banks = BANK_SUFFIXES.map((suffix) => `${prefix}_${suffix}`);
  for (let i = 0; i < banks.length; i += 4) {
    const batch = await Promise.all(banks.slice(i, i + 4).map(probe_bank));
    const usable = batch.find((item) => item.ok
      && item.lead_bass && item.chords);
    if (usable) {
      return { name, registered: false, usable_banks: 1, banks: [usable] };
    }
  }
  return { name, registered: false, usable_banks: 0, banks: [] };
}

/**
 * Run the probe, print a structured summary and optionally write a report.
 *
 * @returns {Promise<void>} Resolves after printing the results.
 */
async function main() {
  const registered = [];
  const names = Object.keys(GM_FONTS).sort();
  for (let i = 0; i < names.length; i += 4) {
    const batch = await Promise.all(names.slice(i, i + 4).map(probe_registered));
    registered.push(...batch);
  }
  const candidates = [];
  for (const pair of Object.entries(WAVE2)) {
    candidates.push(await probe_candidate(pair));
  }
  const broken = registered.filter((item) => item.usable_banks === 0)
    .map((item) => item.name);
  const report = {
    version: 'strdl/gm-font-probe/1',
    font_base: FONT_BASE,
    pitch_frame: { min_midi: MIN_MIDI, max_midi: MAX_MIDI,
      chord_low: CHORD_LOW, chord_high: CHORD_HIGH },
    registered,
    wave2_advisory: candidates,
    broken,
  };
  const out = process.argv.indexOf('--out');
  if (out !== -1 && process.argv[out + 1]) {
    writeFileSync(process.argv[out + 1], `${JSON.stringify(report, null, 2)}\n`);
  }
  console.log(JSON.stringify({
    version: report.version,
    registered_checked: registered.length,
    registered_usable: registered.length - broken.length,
    wave2_usable: candidates.filter((item) => item.usable_banks > 0).length,
    broken,
  }, null, 2));
  if (broken.length > 0) {
    process.exitCode = 1;
  }
}

await main();
