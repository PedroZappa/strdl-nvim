#!/usr/bin/env node
/**
 * On-demand General MIDI soundfont registration for the hidden Strudel page.
 *
 * The pinned `@strudel/web` bundle comments out its `registerSoundfonts()`
 * bootstrap, leaving `gm_*` names silent. This module registers the bounded
 * set of GM instruments used by our audited presets and wizard cases using
 * the same MIT-licensed WebAudioFont data host as upstream Strudel, fetched
 * only when a note actually sounds. No soundfont files are bundled.
 *
 * @module strdl-helper/public/soundfonts
 */

const FONT_BASE = 'https://felixroos.github.io/webaudiofontdata/sound';

/**
 * One WebAudioFont sample zone.
 *
 * @typedef {object} FontZone
 * @property {number} keyRangeLow - Lowest MIDI note covered.
 * @property {number} keyRangeHigh - Highest MIDI note covered.
 * @property {number} originalPitch - Sampled MIDI pitch in cents.
 * @property {number} coarseTune - Coarse tune offset.
 * @property {number} fineTune - Fine tune offset.
 * @property {number} [loopStart] - Loop start sample index.
 * @property {number} [loopEnd] - Loop end sample index.
 * @property {number} sampleRate - Sample rate of the decoded payload.
 * @property {string} file - Base64 PCM payload.
 */

/**
 * Parsed WebAudioFont preset.
 *
 * @typedef {object} FontPreset
 * @property {FontZone[]} zones - Pitch zones in the preset.
 */

/**
 * Decoded sample and its tuning metadata.
 *
 * @typedef {object} SoundfontPitch
 * @property {AudioBuffer} buffer - Decoded audio buffer.
 * @property {FontZone} zone - Zone used for decoding.
 */

/**
 * Subset of `@strudel/web` exports used by the soundfont loader.
 *
 * @typedef {object} StrudelWeb
 * @property {function(string, function(number, object, function(): void): Promise<object>, object): void} registerSound
 * @property {function(number): number} freqToMidi
 * @property {function(string): number} noteToMidi
 * @property {function(number|object, number): number} getSoundIndex
 * @property {function(): AudioContext} getAudioContext
 * @property {function(Array<number|undefined>): number[]} getADSRValues
 * @property {function(AudioParam, number, number, number, number, number, number, number, number, string): void} getParamADSR
 * @property {function(AudioParam, object, number): OscillatorNode|null|undefined} getVibratoOscillator
 * @property {function(AudioParam, object, number, number): void} getPitchEnvelope
 */

/**
 * Bounded GM instrument catalogue: name -> WebAudioFont preset candidates.
 *
 * Preset spellings follow upstream `@strudel/soundfonts/gm.mjs`; descriptive
 * aliases (such as `gm_electric_piano_1`) resolve to the same sound.
 *
 * @type {Record<string, string[]>}
 */
export const GM_FONTS = Object.freeze({
  gm_piano: ['0000_JCLive_sf2_file', '0000_FluidR3_GM_sf2_file'],
  gm_epiano1: ['0040_JCLive_sf2_file', '0040_FluidR3_GM_sf2_file',
    '0040_Aspirin_sf2_file', '0040_Chaos_sf2_file'],
  gm_electric_piano_1: ['0040_JCLive_sf2_file', '0040_FluidR3_GM_sf2_file',
    '0040_Aspirin_sf2_file', '0040_Chaos_sf2_file'],
  gm_harpsichord: ['0060_JCLive_sf2_file', '0060_FluidR3_GM_sf2_file'],
  gm_accordion: ['0210_JCLive_sf2_file', '0210_FluidR3_GM_sf2_file'],
  gm_acoustic_guitar_nylon: ['0240_JCLive_sf2_file', '0240_Aspirin_sf2_file'],
  gm_electric_guitar_muted: ['0280_JCLive_sf2_file', '0280_Aspirin_sf2_file'],
  gm_acoustic_bass: ['0320_JCLive_sf2_file', '0320_FluidR3_GM_sf2_file'],
  gm_synth_bass_1: ['0380_Chaos_sf2_file', '0380_FluidR3_GM_sf2_file'],
  gm_violin: ['0400_JCLive_sf2_file', '0400_Aspirin_sf2_file'],
  gm_cello: ['0420_JCLive_sf2_file', '0420_Aspirin_sf2_file'],
  gm_string_ensemble_1: ['0480_JCLive_sf2_file', '0480_Aspirin_sf2_file'],
  gm_trumpet: ['0560_FluidR3_GM_sf2_file', '0560_JCLive_sf2_file',
    '0560_Aspirin_sf2_file', '0560_Chaos_sf2_file'],
  gm_trombone: ['0570_Aspirin_sf2_file', '0570_FluidR3_GM_sf2_file'],
  gm_french_horn: ['0600_Aspirin_sf2_file', '0600_FluidR3_GM_sf2_file'],
  gm_brass_section: ['0610_JCLive_sf2_file', '0610_Aspirin_sf2_file'],
  gm_tenor_sax: ['0660_JCLive_sf2_file', '0660_Aspirin_sf2_file',
    '0660_Chaos_sf2_file', '0660_GeneralUserGS_sf2_file'],
  gm_clarinet: ['0710_JCLive_sf2_file', '0710_Aspirin_sf2_file'],
  gm_flute: ['0730_JCLive_sf2_file', '0730_Aspirin_sf2_file'],
  gm_oboe: ['0680_JCLive_sf2_file', '0680_Chaos_sf2_file'],
  gm_bassoon: ['0700_Aspirin_sf2_file', '0700_FluidR3_GM_sf2_file'],
});

/**
 * Ranked Wave 2 audition candidates, mapped to the first bank that passed the
 * opt-in `make real-gm-fonts` HTTP and MIDI zone probe (C2-E4 and F3-A4).
 *
 * These names are NOT part of `GM_FONTS` and are registered only when an
 * operator explicitly opts in with `STRDL_WAVE2_AUDITION=1` for a listening
 * session. Promotion into `GM_FONTS` requires provenance review and human
 * listening verdicts (ADR-0104, R-154).
 *
 * @type {Readonly<Record<string, string[]>>}
 */
export const WAVE2_CANDIDATES = Object.freeze({
  gm_electric_bass_finger: ['0330_JCLive_sf2_file'],
  gm_drawbar_organ: ['0160_JCLive_sf2_file'],
  gm_overdriven_guitar: ['0290_JCLive_sf2_file'],
  gm_alto_sax: ['0650_JCLive_sf2_file'],
  gm_vibraphone: ['0110_JCLive_sf2_file'],
  gm_clavinet: ['0070_JCLive_sf2_file'],
  gm_pad_warm: ['0890_JCLive_sf2_file'],
  gm_choir_aahs: ['0520_JCLive_sf2_file'],
  gm_acoustic_guitar_steel: ['0250_JCLive_sf2_file'],
  gm_tuba: ['0580_JCLive_sf2_file'],
});

/** @type {Map<string, Promise<FontPreset>>} */
const fontCache = new Map();
/** @type {Map<string, Promise<SoundfontPitch>>} */
const bufferCache = new Map();

/**
 * Fetch and parse one WebAudioFont preset on demand.
 *
 * @param {string} name - WebAudioFont preset basename.
 * @returns {Promise<FontPreset>} Parsed preset containing `zones`.
 */
async function loadFont(name) {
  if (!fontCache.has(name)) {
    fontCache.set(name, (async () => {
      const url = `${FONT_BASE}/${name}.js`;
      const text = await fetch(url).then((response) => {
        if (!response.ok) throw new Error(`${response.status} ${url}`);
        return response.text();
      });
      const separator = text.indexOf('={');
      if (separator === -1) throw new Error(`unrecognized font data: ${name}`);
      return /** @type {FontPreset} */ (Function(`return {${text.slice(separator + 2)}`)());
    })());
  }
  return /** @type {Promise<FontPreset>} */ (fontCache.get(name));
}

/**
 * Decode the base64 PCM payload of one zone into an AudioBuffer.
 *
 * @param {FontZone} zone - WebAudioFont zone with `file` and `sampleRate`.
 * @param {AudioContext} context - Active WebAudio context.
 * @returns {Promise<AudioBuffer>} Decoded audio buffer.
 */
async function decodeZone(zone, context) {
  if (!zone || typeof zone.file !== 'string' || zone.file === '') {
    throw new Error('soundfont zone has no sample data');
  }
  const binary = atob(zone.file);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return context.decodeAudioData(bytes.buffer);
}

/**
 * Resolve the buffer and tuning metadata for one soundfont pitch.
 *
 * @param {string} name - WebAudioFont preset basename.
 * @param {number} midi - MIDI note number.
 * @param {AudioContext} context - Active WebAudio context.
 * @returns {Promise<SoundfontPitch>} Sample and zone.
 */
async function fontPitch(name, midi, context) {
  const key = `${name}:::${midi}`;
  if (!bufferCache.has(key)) {
    bufferCache.set(key, (async () => {
      const preset = await loadFont(name);
      const zones = Array.isArray(preset.zones) ? preset.zones : [];
      const zone = zones.find((item) => item.keyRangeLow <= midi
        && item.keyRangeHigh + 1 >= midi);
      if (!zone) throw new Error(`no soundfont zone for ${name} at ${midi}`);
      return { buffer: await decodeZone(zone, context), zone };
    })());
  }
  return /** @type {Promise<SoundfontPitch>} */ (bufferCache.get(key));
}

/**
 * Register all bounded GM names with the Strudel playback instance.
 *
 * Each name plays through an enveloped BufferSource; fonts and decoded
 * buffers are cached and fetched only when a note triggers them.
 *
 * @param {StrudelWeb} web - The `@strudel/web` namespace exports.
 * @param {Record<string, string[]>} [extraFonts={}] - Optional audition-only
 *   names registered alongside the audited `GM_FONTS` catalogue.
 * @returns {void} Nothing; registers sounds as a side effect.
 */
export function registerGmSoundfonts(web, extraFonts = {}) {
  if (!web || typeof web.registerSound !== 'function') return;
  for (const [name, fonts] of Object.entries({ ...GM_FONTS, ...extraFonts })) {
    web.registerSound(name, async (time, value, onended) => {
      const noteValue = /** @type {{note?: string|number, freq?: number, n?: number, duration: number, attack?: number, decay?: number, sustain?: number, release?: number}} */ (value);
      const midi = typeof noteValue.note === 'number' ? noteValue.note
        : (noteValue.freq ? web.freqToMidi(noteValue.freq)
          : web.noteToMidi(noteValue.note ?? 'c3'));
      const font = fonts[web.getSoundIndex(noteValue.n ?? 0, fonts.length)];
      const context = web.getAudioContext();
      const { buffer, zone } = await fontPitch(font, midi, context);
      const source = context.createBufferSource();
      source.buffer = buffer;
      const detune = zone.originalPitch - 100 * zone.coarseTune - zone.fineTune;
      source.playbackRate.value = 2 ** ((100 * midi - detune) / 1200);
      const loopStart = typeof zone.loopStart === 'number' ? zone.loopStart : 0;
      const loopEnd = typeof zone.loopEnd === 'number' ? zone.loopEnd : 0;
      if (loopStart > 1 && loopStart < loopEnd) {
        source.loop = true;
        source.loopStart = loopStart / zone.sampleRate;
        source.loopEnd = loopEnd / zone.sampleRate;
      }
      const [attack, decay, sustain, release] = web.getADSRValues([
        noteValue.attack, noteValue.decay, noteValue.sustain, noteValue.release,
      ]);
      const gain = context.createGain();
      source.connect(gain);
      const holdEnd = time + noteValue.duration;
      web.getParamADSR(gain.gain, attack, decay, sustain, release,
        0, 0.3, time, holdEnd, 'linear');
      const vibrato = web.getVibratoOscillator(source.detune, value, time);
      web.getPitchEnvelope(source.detune, value, time, holdEnd);
      source.start(time);
      source.stop(holdEnd + release + 0.01);
      source.onended = () => {
        source.disconnect();
        if (vibrato) vibrato.stop();
        gain.disconnect();
        onended();
      };
      return { node: gain, stop: () => {} };
    }, { type: 'soundfont', prebake: true, fonts });
  }
}
