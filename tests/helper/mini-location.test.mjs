/**
 * Deterministic specs for mini-notation source-location selection.
 *
 * Checks that a hap's colour-argument location cannot replace the note token
 * when the transpiler supplies the mini-notation ranges. Pure Node checks with
 * plain objects; no browser, helper process or visible window is involved.
 *
 * @module tests.helper.mini-location
 */
import assert from 'node:assert/strict';

import {
  MAX_MINI_LOCATIONS, selectMiniLocation, selectVoiceLocation,
} from '../../runtime-helper/public/mini-location.mjs';

/**
 * Source location selected for a pattern event.
 *
 * @typedef {object} MiniLocation
 * @property {number} start - Location start offset.
 * @property {number} end - Location end offset.
 */

/**
 * Typed alias for the selector used with deliberately malformed inputs.
 *
 * @type {function(unknown, unknown=, unknown=): MiniLocation}
 */
const pickMini = /** @type {function(unknown, unknown=, unknown=): MiniLocation} */ (/** @type {unknown} */ (selectMiniLocation));


/** Source-range selection cases for pattern events. */
export default [
  {
    name: 'mini-location selection falls back safely',
    fn() {
      assert.equal(pickMini(null, null), null, 'no locations yields null');
      assert.equal(pickMini([], [[1, 2]]), null, 'empty locations yields null');
      assert.equal(/** @type {MiniLocation} */ (pickMini([{ start: 1, end: 2 }], null)).start, 1,
        'a single location is returned unchanged');
      assert.equal(/** @type {MiniLocation} */ (pickMini([{ start: 4, end: 5 }], [])).end, 5,
        'an empty mini list still returns a usable location');
      assert.equal(/** @type {MiniLocation} */ (pickMini([{ start: 'x' }, { start: 3, end: 4 }], [[3, 4]])).start, 3,
        'malformed ranges are skipped');
    },
  },
  {
    name: 'mini-location selection uses the hap label to skip a sample name',
    fn() {
      const source = 'stack(\nnote("c4 e4 g4").s("saw")._pianoroll()\n)';
      const note = source.indexOf('c4');
      const sample = source.indexOf('saw');
      const locations = [
        { start: sample, end: sample + 3 },
        { start: note, end: note + 2 },
      ];
      const miniLocations = [[sample, sample + 3], [note, note + 2]];
      assert.deepEqual(pickMini(locations, miniLocations, { source, label: 'c4' }),
        locations[1], 'the note token wins over the earlier sample range');
      assert.deepEqual(pickMini(locations, null, { source, label: 'c4' }),
        locations[1], 'the label hint also wins without transpiler ranges');
      assert.deepEqual(pickMini(locations, miniLocations, { source, label: 'saw' }),
        locations[0], 'a sample-only hap keeps its sample range');
    },
  },
  {
    name: 'mini-location selection skips a chained synth argument for the note pattern',
    fn() {
      const source = [
        'BASS: s("~ c3 ~ c3 ~ c3 ~ c3")',
        '  .n("<0 2 1 4 3 1 2 0>".slow(2))',
        '  .s("sawtooth")',
      ].join('\n');
      const pattern = source.indexOf('c3');
      const notes = source.indexOf('0 2 1');
      const synth = source.indexOf('sawtooth');
      const locations = [
        { start: synth, end: synth + 8 },
        { start: notes, end: notes + 5 },
        { start: pattern, end: pattern + 2 },
      ];
      const miniLocations = locations.map((range) => [range.start, range.end]);
      const options = { source, label: 'sawtooth' };
      assert.deepEqual(pickMini(locations, miniLocations, options), locations[2],
        'the primary s(...) mini pattern wins over a chained synth argument');
      assert.deepEqual(pickMini(locations, null, options), locations[2],
        'the fallback also skips the synth argument');
      const drums = 's("bd ~ ~ ~").s("sawtooth")';
      const bd = drums.indexOf('bd');
      const saw = drums.indexOf('sawtooth');
      const drumLocations = [{ start: saw, end: saw + 8 }, { start: bd, end: bd + 2 }];
      assert.deepEqual(pickMini(drumLocations, null, { source: drums, label: 'bd' }),
        drumLocations[1], 'a primary sample mini still wins for drum events');
    },
  },
  {
    name: 'mini-location selection marks voiced chord symbols, not the chained synth',
    fn() {
      const source = '"<C7 Am7 Dm7 G7>".voicing().s("sawtooth")';
      const c7 = source.indexOf('C7');
      const am7 = source.indexOf('Am7');
      const dm7 = source.indexOf('Dm7');
      const g7 = source.indexOf('G7');
      const saw = source.indexOf('sawtooth');
      const miniLocations = [
        [c7, c7 + 2], [am7, am7 + 3], [dm7, dm7 + 3], [g7, g7 + 2], [saw, saw + 8],
      ];
      const synthetic = { start: source.indexOf('<'), end: source.indexOf('<') + 2 };
      const synth = { start: saw, end: saw + 8 };
      const am7Hap = [synth, { start: am7, end: am7 + 3 }, synthetic];
      const dm7Hap = [synth, { start: dm7, end: dm7 + 3 }, synthetic];
      const g7Hap = [synth, { start: g7, end: g7 + 2 }, synthetic];
      const c7Hap = [synth, synthetic];
      assert.deepEqual(pickMini(am7Hap, miniLocations, { source, label: 'A3' }),
        { start: am7, end: am7 + 3 }, 'Am7 hap marks its own chord symbol');
      assert.deepEqual(pickMini(dm7Hap, miniLocations, { source, label: 'D4' }),
        { start: dm7, end: dm7 + 3 }, 'Dm7 hap marks its own chord symbol');
      assert.deepEqual(pickMini(g7Hap, miniLocations, { source, label: 'B4' }),
        { start: g7, end: g7 + 2 }, 'G7 hap marks its own chord symbol');
      assert.deepEqual(pickMini(c7Hap, miniLocations, { source, label: 'C4' }),
        { start: c7, end: c7 + 2 }, 'coarse <C range snaps to whole C7 without <');
      const colour = '"<C7 Am7>".voicing().s("sawtooth").color("#ff0000")';
      const hash = colour.indexOf('#ff0000');
      const colourHap = [
        { start: colour.indexOf('sawtooth'), end: colour.indexOf('sawtooth') + 8 },
        { start: colour.indexOf('C7'), end: colour.indexOf('C7') + 2 },
        { start: hash, end: hash + 7 },
      ];
      assert.deepEqual(pickMini(colourHap, null, { source: colour, label: 'C4' }),
        { start: colour.indexOf('C7'), end: colour.indexOf('C7') + 2 },
        'chained .color() argument does not take the chord mark');
    },
  },
  {
    name: 'mini-location selection keeps a note token ahead of a repeat count',
    fn() {
      const locations = [{ start: 619, end: 621 }, { start: 632, end: 633 }];
      const miniLocations = [[619, 621], [622, 624], [625, 627], [628, 630], [632, 633]];
      assert.deepEqual(pickMini(locations, miniLocations), { start: 619, end: 621 },
        'the transpiler range identifies the sounding note');
      const source = ' '.repeat(619) + 'c4' + ' '.repeat(11) + '2';
      assert.deepEqual(pickMini(locations, null, { source }), { start: 619, end: 621 },
        'a bare repeat count loses to the named note token');
    },
  },
  {
    name: 'mini-location selection skips an injected analyser id',
    fn() {
      const source = 'note("c4 e4")._scope(1)';
      const note = source.indexOf('c4');
      const id = source.indexOf('_scope(') + 7;
      const locations = [{ start: id, end: id + 1 }, { start: note, end: note + 2 }];
      const miniLocations = [[id, id + 1], [note, note + 2]];
      assert.deepEqual(pickMini(locations, miniLocations, { source }),
        { start: note, end: note + 2 }, 'the numeric analyser id never takes the mark');
      assert.deepEqual(pickMini(locations, null, { source }),
        { start: note, end: note + 2 }, 'the fallback also prefers the named note');
    },
  },
  {
    name: 'mini-location selection prefers the note token over chained arguments',
    fn() {
      const locations = [{ start: 29, end: 33 }, { start: 9, end: 10 }, { start: 34, end: 41 }];
      const miniLocations = [[7, 8], [9, 10], [11, 12]];
      const chosen = pickMini(locations, miniLocations);
      assert.deepEqual(chosen, { start: 9, end: 10 }, 'the colour argument does not win');
      assert.equal(locations[0].start, 29, 'inputs are not mutated');
      const none = pickMini([{ start: 29, end: 33 }], miniLocations);
      assert.deepEqual(none, { start: 29, end: 33 }, 'unmatched haps fall back');
      const narrow = pickMini([{ start: 29, end: 33 }, { start: 9, end: 10 }]);
      assert.deepEqual(narrow, { start: 9, end: 10 },
        'without mini ranges the narrowest note token beats the colour argument');
      const tie = pickMini([{ start: 20, end: 21 }, { start: 9, end: 10 }]);
      assert.deepEqual(tie, { start: 9, end: 10 }, 'equal widths choose the earliest range');
    },
  },
  {
    name: 'mini-location selection accepts both range shapes and bounds its set',
    fn() {
      const chosen = pickMini(
        [{ start: 2, end: 3 }, { start: 5, end: 6 }],
        [{ start: 5, end: 6 }, null, [NaN, 4]],
      );
      assert.deepEqual(chosen, { start: 5, end: 6 }, 'object and array ranges both match');
      const oversized = Array.from({ length: MAX_MINI_LOCATIONS + 1 }, (_, index) => [index, index + 1]);
      oversized[MAX_MINI_LOCATIONS] = [5000, 5001];
      const capped = pickMini(
        [{ start: 7, end: 8 }, { start: 5000, end: 5001 }], oversized,
      );
      assert.deepEqual(capped, { start: 7, end: 8 }, 'a range beyond the cap is not matched');
    },
  },
  {
    name: 'mini-location selection prefers a scale-degree token over the synth name',
    fn() {
      // Regression: S010-section-eval failed when decoupled scale-degree
      // patterns highlighted the synth argument instead of the mini-notation.
      const source = 'const SCALE = "c:major"\n'
        + 'const introNotes = "<0 2 4 6>"\n'
        + 'const introVoice = "sine"\n'
        + 'n(introNotes).scale(SCALE).sound(introVoice)';
      const degree = source.indexOf('0');
      const synth = source.indexOf('sine');
      const locations = [
        { start: synth, end: synth + 4 },
        { start: source.indexOf('major'), end: source.indexOf('major') + 5 },
        { start: source.indexOf(':') + 1, end: source.indexOf(':') + 2 },
        { start: degree, end: degree + 1 },
      ];
      const chosen = pickMini(locations, null, { source, label: 'C3' });
      assert.deepEqual(chosen, { start: degree, end: degree + 1 },
        'the degree inside <0 2 4 6> wins over the .sound() argument');
      const repeat = 'const introNotes = "<0 2 4>*2"; const v = "sine"';
      const r0 = repeat.indexOf('0');
      const r2 = repeat.indexOf('*2') + 1;
      const rv = repeat.indexOf('sine');
      assert.deepEqual(
        pickMini([{ start: rv, end: rv + 4 }, { start: r2, end: r2 + 1 },
          { start: r0, end: r0 + 1 }], null, { source: repeat, label: 'C3' }),
        { start: r0, end: r0 + 1 },
        'a repeat count is not mistaken for a scale-degree token',
      );
    },
  },
  {
    name: 'voice location selects the synth token for a second extmark',
    fn() {
      const source = 'const introNotes = "<0 2 4 6>"; const introVoice = "sine"';
      const degree = source.indexOf('0');
      const synth = source.indexOf('sine');
      const locations = [
        { start: synth, end: synth + 4 },
        { start: degree, end: degree + 1 },
      ];
      assert.deepEqual(
        selectVoiceLocation(locations, { source, label: 'sine' }),
        { start: synth, end: synth + 4 },
        'the synth binding is selected separately from the note token',
      );
      assert.equal(
        selectVoiceLocation(locations, { source, label: 'C3' }), null,
        'a computed note label does not select a voice token',
      );
      assert.equal(selectVoiceLocation(null, { source, label: 'sine' }), null);
    },
  },
  {
    name: 'voicing elsewhere in the buffer does not hijack unrelated hap locations',
    fn() {
      // Regression: S010 glitched on multi-layer buffers containing chords,
      // highlighting the synth name or the scale-type word instead of degrees.
      const source = 'const SCALE = "c:major:pentatonic"\n'
        + 'const introNotes = "<0 ~ 2 [4 6] ~>"\n'
        + 'const introVoice = "sine"\n'
        + 'const chords = chord("<C^7 Am7>").voicing().sound("sine")';
      const synth = source.indexOf('sine');
      const mode = source.indexOf('pentatonic');
      const degree = source.indexOf('0');
      const locs = [
        { start: synth, end: synth + 4 },
        { start: mode, end: mode + 10 },
        { start: degree, end: degree + 1 },
      ];
      assert.deepEqual(
        pickMini(locs, null, { source, label: 'C3' }),
        { start: degree, end: degree + 1 },
        'the scale degree wins over the synth and mode-name locations',
      );
    },
  },
  {
    name: 'voiced chord symbols win over a const chordsVoice binding',
    fn() {
      // Regression: generated scaffolds bind chordsVoice as a plain const, so
      // the .voicing() branch picked `"sine"` instead of the chord symbol.
      const source = 'const chordsNotes = "<Dm7 G7 C^7 Am7>"\n'
        + 'const chordsVoice = "sine"\n'
        + 'const chords = chord(chordsNotes).voicing().sound(chordsVoice)';
      const chord = source.indexOf('Dm7');
      const sine = source.indexOf('sine');
      const miniLocations = [[chord, chord + 3], [sine, sine + 4]];
      const locations = [
        { start: sine, end: sine + 4 },
        { start: chord, end: chord + 3 },
      ];
      assert.deepEqual(
        pickMini(locations, miniLocations, { source, label: 'F3' }),
        { start: chord, end: chord + 3 },
        'the chord symbol in chordsNotes marks the sounding chord',
      );
      assert.deepEqual(
        selectVoiceLocation(locations, { source, label: 'sine' }),
        { start: sine, end: sine + 4 },
        'the const chordsVoice binding gets the separate voice extmark',
      );
    },
  },
  {
    name: 'square-bracket bass mini-notation wins over its .sound("sine")',
    fn() {
      // Regression: .transpose(-12) turns degree 0 into named note "D2", so
      // labelled matching fails and the old selector lit the synth instead.
      const source = 'const bassNotes = "[- 0 - 4]*2"\n'
        + 'const bass = n(bassNotes).scale("d:minor").transpose(-12).sound("sine").gain(0.8)';
      const degree = source.indexOf('0');
      const repeat = source.indexOf('2', source.indexOf(']*2'));
      const sine = source.indexOf('sine');
      const miniLocations = [[degree, degree + 1], [sine, sine + 4]];
      const locations = [
        { start: sine, end: sine + 4 },
        { start: degree, end: degree + 1 },
        { start: repeat, end: repeat + 1 },
      ];
      assert.deepEqual(
        pickMini(locations, miniLocations, { source, label: 'D2' }),
        { start: degree, end: degree + 1 },
        'the degree in bassNotes is marked instead of the chained synth',
      );
      assert.deepEqual(
        selectVoiceLocation(locations, { source, label: 'sine' }),
        { start: sine, end: sine + 4 },
        'the synth binding still gets its own voice extmark',
      );
    },
  },
];
