/**
 * Deterministic gating specs for the generated visual-matrix checklist.
 *
 * Validates that `scripts/visual-matrix.mjs` enumerates the six v1.0.0 inline
 * graphics calls across the 1-5 layer combinations, renders complete case
 * buffers and
 * writes stable, versioned files that describe the hidden-engine visual
 * contract. Generation uses temporary directories and local fakes only —
 * never a real browser capture, LSP server, network or visible window.
 *
 * @module tests.helper.visual-matrix
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

import {
  EXTRAS,
  MATRIX_VERSION,
  REPO_ROOT,
  WIDGETS,
  buildCases,
  caseSteps,
  casesDir,
  generateMatrixFiles,
  main,
  renderCase,
} from '../../scripts/visual-matrix.mjs';

/**
 * Canonical set of v1.0.0 inline graphics methods the matrix must cover.
 *
 * An explicit list keeps the gate honest: adding a widget without extending
 * the generated combinations and case buffers fails the coverage assertion.
 * `_animate` is deliberately absent while upstream Pattern.animate is under
 * development; a guard below fails if it returns to the matrix early.
 */

/**
 * Case shape exported by the matrix generator.
 *
 * @typedef {import('../../scripts/visual-matrix.mjs').MatrixCase} MatrixCase
 */

const EXPECTED_METHODS = [
  '_pianoroll', '_punchcard', '_spiral', '_pitchwheel', '_scope', '_spectrum',
];

export default [
  {
    name: 'visual-matrix catalog covers the six v1.0.0 inline graphics calls',
    fn() {
      assert.deepEqual(WIDGETS.map((widget) => widget.method), EXPECTED_METHODS);
      assert.equal(new Set(WIDGETS.map((widget) => widget.id)).size, WIDGETS.length);
      for (const widget of WIDGETS) {
        assert.ok(widget.pattern.includes(`${widget.method}(`), widget.id);
        assert.ok(widget.data.length > 0, widget.id);
      }
      assert.equal(EXTRAS.length, 4);
      assert.ok(!WIDGETS.some((widget) => widget.method === '_animate'),
        '_animate stays out of the v1.0.0 matrix');
      assert.ok(!EXTRAS.some((extra) => extra.lines.join('\n').includes('_animate(')),
        'no extra case uses _animate');
    },
  },
  {
    name: 'visual-matrix combinations cover every 1-5 widget layer exactly once',
    fn() {
      const cases = buildCases();
      assert.equal(cases.length, 66);
      /** @type {Record<number, number>} */
      const counts = { 1: 0, 2: 0, 3: 0, 4: 0, 5: 0 };
      for (const testCase of cases.filter((item) => item.kind === 'combination')) {
        counts[testCase.size] += 1;
        assert.equal(testCase.lines.length, testCase.size, testCase.id);
        assert.equal(testCase.methods.length, testCase.size, testCase.id);
      }
      assert.deepEqual(counts, { 1: 6, 2: 15, 3: 20, 4: 15, 5: 6 });
      assert.equal(new Set(cases.map((item) => item.id)).size, cases.length);
      assert.ok(!cases.some((item) => item.lines.join('\n').includes('_animate(')),
        'no generated case uses _animate');
      for (const widget of WIDGETS) {
        assert.ok(cases.some((item) => item.kind === 'combination' && item.size === 1 && item.widgets[0] === widget.id), widget.id);
      }
    },
  },
  {
    name: 'visual-matrix ordered mode expands to literal permutations',
    fn() {
      const cases = buildCases({ ordered: true });
      assert.equal(cases.length, 1240);
      const pairs = cases.filter((item) => item.kind === 'combination' && item.size === 2);
      assert.equal(pairs.length, 30);
      assert.ok(pairs.some((item) => item.id === 'P007-pianoroll-punchcard'));
      assert.ok(pairs.some((item) => item.id === 'P008-punchcard-pianoroll'));
      assert.equal(new Set(cases.map((item) => item.id)).size, cases.length);
    },
  },
  {
    name: 'visual-matrix case buffers carry the case id, steps, and check',
    fn() {
      const cases = buildCases();
      const testCase = /** @type {MatrixCase} */ (/** @type {unknown} */ (cases.find((item) => item.id === 'C001-pianoroll')));
      const text = renderCase(testCase);
      assert.ok(text.includes(`CASE ${testCase.id}`), 'case id is shown');
      assert.ok(text.includes('_pianoroll'), 'graphics method is shown');
      for (const step of caseSteps(testCase)) {
        assert.ok(text.includes(step), `step is shown: ${step}`);
      }
      assert.ok(text.includes(testCase.check), 'check criterion is shown');
      assert.ok(text.includes('docs/VISUAL_MATRIX.md'), 'full matrix is referenced');

      const negative = /** @type {MatrixCase} */ (/** @type {unknown} */ (cases.find((item) => item.id === 'E002-no-widget')));
      assert.ok(
        caseSteps(negative).some((step) => step.includes('zero inline images')),
        'negative case gets a zero-image step',
      );
    },
  },
  {
    name: 'visual-matrix analyser cases require re-evaluation after audio consent',
    fn() {
      const cases = buildCases();
      const steps = caseSteps(/** @type {MatrixCase} */ (/** @type {unknown} */ (cases.find((item) => item.id === 'C005-scope'))));
      const consent = steps.findIndex((step) => step.includes(':StrdlEnableAudio'));
      assert.ok(consent >= 0, 'an analyser case shows the audio grant step');
      assert.ok(
        steps[consent + 1]?.includes(':StrdlEval') && steps[consent + 1].includes('again'),
        'the grant is followed by a re-evaluation that starts the set',
      );
      assert.ok(
        renderCase(/** @type {MatrixCase} */ (/** @type {unknown} */ (cases.find((item) => item.id === 'C005-scope')))).includes(steps[consent + 1]),
        'the generated buffer carries the re-evaluation step',
      );

      const plainSteps = caseSteps(/** @type {MatrixCase} */ (/** @type {unknown} */ (cases.find((item) => item.id === 'C001-pianoroll'))));
      assert.ok(!plainSteps.some((step) => step.includes(':StrdlEnableAudio')), 'no grant step without analysers');
      assert.ok(!plainSteps.some((step) => step.includes(':StrdlEval again')), 'no re-eval step without analysers');
    },
  },
  {
    name: 'visual-matrix generates one .strudel file per case plus a versioned manifest',
    async fn() {
      const root = await mkdtemp(path.join(os.tmpdir(), 'strdl-matrix-'));
      try {
        const { dir, cases, manifest } = generateMatrixFiles({ root });
        assert.equal(dir, casesDir({ root }));
        assert.equal(manifest.version, MATRIX_VERSION);
        assert.equal(manifest.mode, 'combinations');
        assert.equal(manifest.case_count, cases.length);
        const files = await readdir(dir);
        assert.equal(files.length, cases.length + 1); // cases + manifest.json
        const source = await readFile(path.join(dir, 'C001-pianoroll.strudel'), 'utf8');
        assert.match(source, /@strdl title: Visual matrix C001-pianoroll/);
        assert.match(source, /Manual test sequence:/);
        assert.match(source, /_pianoroll\(\)/);
        const negative = await readFile(path.join(dir, 'E002-no-widget.strudel'), 'utf8');
        assert.doesNotMatch(negative, /_\w+\(/);
      } finally {
        await rm(root, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'visual-matrix --generate rewrites existing case files',
    async fn() {
      const root = await mkdtemp(path.join(os.tmpdir(), 'strdl-matrix-cli-'));
      try {
        generateMatrixFiles({ root });
        const file = path.join(casesDir({ root }), 'C001-pianoroll.strudel');
        await writeFile(file, 'stale case content\n');
        await main(['--generate'], { root });
        const source = await readFile(file, 'utf8');
        assert.match(source, /CASE C001-pianoroll/, 'existing case is regenerated');
        assert.match(source, /_pianoroll\(\)/, 'case pattern is restored');
      } finally {
        await rm(root, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'visual-matrix generation is byte-for-byte deterministic',
    async fn() {
      const first = await mkdtemp(path.join(os.tmpdir(), 'strdl-matrix-a-'));
      const second = await mkdtemp(path.join(os.tmpdir(), 'strdl-matrix-b-'));
      try {
        const a = generateMatrixFiles({ root: first });
        const b = generateMatrixFiles({ root: second });
        const names = await readdir(a.dir);
        assert.deepEqual(names, await readdir(b.dir));
        for (const name of names) {
          assert.equal(
            await readFile(path.join(a.dir, name), 'utf8'),
            await readFile(path.join(b.dir, name), 'utf8'),
            name,
          );
        }
      } finally {
        await rm(first, { recursive: true, force: true });
        await rm(second, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'visual matrix prompt can relaunch the current case',
    fn() {
      const source = readFileSync(path.join(REPO_ROOT, 'scripts/visual-matrix.mjs'), 'utf8');
      assert.ok(source.includes('[r]elaunch'), 'prompt and help offer relaunch');
      assert.ok(source.includes("answer === 'r'"), 'r is handled');
      assert.ok(source.includes('relaunchCase();'), 'the current case is relaunched');
    },
  },
];
