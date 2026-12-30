/**
 * Gating specs for shared `--resume` verdict aggregation.
 *
 * Verifies that `passed_ids` reads every result log in chronological order,
 * accepts `pass` and `p` verdicts, lets a later fail or skip override an
 * earlier pass, and ignores `note` records. Pure local filesystem fixtures;
 * no interactive wizard or browser is launched.
 *
 * @module tests.helper.wizard-resume
 */

import assert from 'node:assert/strict';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { passed_ids } from '../../scripts/wizard-resume.mjs';

export default [
  {
    name: 'resume aggregates passes across every result log',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-resume-spec-'));
      try {
        const first = join(dir, 'a.jsonl');
        const second = join(dir, 'b.jsonl');
        const third = join(dir, 'c.jsonl');
        writeFileSync(first, [
          JSON.stringify({ case_id: 'A1', status: 'pass' }),
          JSON.stringify({ case_id: 'A2', status: 'pass' }),
          '',
        ].join('\n'));
        writeFileSync(second, JSON.stringify({ case_id: 'A3', status: 'p' }) + '\n');
        // A single failed case in the latest log must not erase earlier passes.
        writeFileSync(third, JSON.stringify({ case_id: 'A4', status: 'fail' }) + '\n');
        const passed = passed_ids([first, second, third]);
        assert.deepEqual([...passed].sort(), ['A1', 'A2', 'A3'],
          'passes from all logs are kept while failures stay unrun');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'a later fail or skip overrides an earlier pass but notes do not',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-resume-spec-'));
      try {
        const first = join(dir, 'a.jsonl');
        const second = join(dir, 'b.jsonl');
        writeFileSync(first, [
          JSON.stringify({ case_id: 'B1', status: 'pass' }),
          JSON.stringify({ case_id: 'B2', status: 'p' }),
          JSON.stringify({ case_id: 'B3', status: 'pass' }),
        ].join('\n') + '\n');
        writeFileSync(second, [
          JSON.stringify({ case_id: 'B1', status: 'fail' }),
          JSON.stringify({ case_id: 'B2', status: 'note', note: 'loud' }),
          JSON.stringify({ case_id: 'B3', status: 's' }),
          JSON.stringify({ case_id: 'B4', status: 'pass' }),
        ].join('\n') + '\n');
        const passed = passed_ids([first, second, join(dir, 'missing.jsonl')]);
        assert.deepEqual([...passed].sort(), ['B2', 'B4'],
          'latest verdict wins and missing logs are tolerated');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
];
