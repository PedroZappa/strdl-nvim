/**
 * Deterministic specs for slider-call detection and stable id rewriting.
 *
 * No browser, Neovim window or network is involved.
 *
 * @module tests.helper.slider-options
 */
import assert from 'node:assert/strict';
import {
  SLIDER_ID_PREFIX, findSliderCalls, restoreSliderValues, rewriteSliderCalls, sliderId,
} from '../../runtime-helper/public/slider-options.mjs';

export default [
  {
    name: 'slider detection extracts bounded value, min, max and step',
    fn() {
      const calls = findSliderCalls('note("c4").gain(slider(0.5, 0, 1, 0.05))');
      assert.equal(calls.length, 1);
      assert.equal(calls[0].id, sliderId(calls[0].offset));
      assert.ok(calls[0].id.startsWith(SLIDER_ID_PREFIX));
      assert.equal(calls[0].value, 0.5);
      assert.equal(calls[0].min, 0);
      assert.equal(calls[0].max, 1);
      assert.equal(calls[0].step, 0.05);
      const defaults = findSliderCalls('gain(slider(0.25))');
      assert.equal(defaults[0].min, 0);
      assert.equal(defaults[0].max, 1);
      assert.ok(defaults[0].step > 0);
      assert.equal(findSliderCalls('// slider(0.5)\nnote("a.slider(0.3)")').length, 0,
        'comments and strings are ignored');
    },
  },
  {
    name: 'slider rewriting uses original buffer offsets for stable ids',
    fn() {
      const code = 'note("c4").pianoroll()\nnote("e4").gain(slider(0.4, 0, 1))';
      const target = 'note("c4")\nnote("e4").gain(slider(0.4, 0, 1))';
      const result = rewriteSliderCalls(code, target);
      assert.equal(result.sliders.length, 1);
      /** @type {{offset: number}} */
      const first = /** @type {any} */ (result.sliders[0]);
      assert.ok(result.code.includes(`sliderWithID(${first.offset}, 0.4, 0, 1)`),
        'rewritten code calls sliderWithID with the numeric buffer offset key');
      assert.ok(!result.code.includes('slider('), 'no raw slider() call remains');
      assert.equal(result.code.includes('pianoroll'), false, 'stripped code stays stripped');
      assert.equal(rewriteSliderCalls(code, 'note("c4")').code, 'note("c4")',
        'mismatched call counts return target unchanged');
    },
  },
  {
    name: 'slider metadata clamps values and bounds the control count',
    fn() {
      const call = findSliderCalls('gain(slider(5, 0, 2))')[0];
      assert.equal(call.value, 2, 'initial value is clamped to [min, max]');
      const many = Array.from({ length: 40 }, (_, i) => `gain(slider(${i}, 0, 40))`).join('\n');
      assert.equal(findSliderCalls(many).length, 40, '40 sliders are all tracked');
      const excessive = Array.from({ length: 200 }, (_, i) => `gain(slider(${i}, 0, 200))`).join('\n');
      assert.equal(findSliderCalls(excessive).length, 128, 'slider count is bounded at 128');
      assert.equal(findSliderCalls(42).length, 0, 'non-string input is safe');
    },
  },
  {
    name: 're-evaluation restores live slider values for unchanged calls',
    fn() {
      const code = 'note("c4 e4").gain(slider(0.5, 0, 1)).pianoroll()';
      const target = 'note("c4 e4").gain(slider(0.5, 0, 1))';
      const previous = rewriteSliderCalls(code, target).sliders;
      const offset = String(/** @type {any} */ (previous[0]).offset);
      const values = { [offset]: 0.5 };
      const next = rewriteSliderCalls(code, target).sliders;

      values[offset] = 0.5;
      restoreSliderValues({ [offset]: 0.9 }, previous, next, values);
      assert.equal(values[offset], 0.9, 'live gain survives a re-evaluation');

      const edited = 'note("c4 e4").gain(slider(0.8, 0, 1))';
      const editedSliders = rewriteSliderCalls(edited, edited).sliders;
      const editedValues = { [offset]: 0.8 };
      restoreSliderValues({ [offset]: 0.9 }, previous, editedSliders, editedValues);
      assert.equal(editedValues[offset], 0.8,
        'an edited initial slider value is not overwritten by the old live value');
    },
  },
];
