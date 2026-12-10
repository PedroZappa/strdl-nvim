import assert from 'node:assert/strict';

import { CASES, render_case_buffer } from '../../scripts/sidebar-manual.mjs';

export default [
  {
    name: 'sidebar checklist case buffer contains that case commands',
    fn() {
      const testCase = CASES[0];
      const text = render_case_buffer(testCase);
      assert.ok(text.includes(`CASE ${testCase.id}`), 'case id is shown');
      assert.ok(text.includes(testCase.title), 'case title is shown');
      for (const step of testCase.steps) {
        assert.ok(text.includes(step), `step is shown: ${step}`);
      }
      assert.ok(text.includes(testCase.check), 'check criterion is shown');
      assert.ok(text.includes('note('), 'usable pattern lines are present');
      assert.ok(text.includes('tests/fixtures/sidebar/checklist.strudel'), 'full checklist is referenced');
    },
  },
  {
    name: 'every sidebar checklist case renders a distinct buffer',
    fn() {
      const rendered = CASES.map((testCase) => render_case_buffer(testCase));
      assert.equal(new Set(rendered).size, CASES.length, 'each case has its own commands');
      assert.ok(CASES.length >= 18, 'picker case is included');
    },
  },
];
