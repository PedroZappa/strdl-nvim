#!/usr/bin/env node
/**
 * Shared `--resume` verdict aggregation for opt-in interactive wizards.
 *
 * Reads every result JSONL log in order (oldest to newest) and returns the
 * case ids whose latest verdict is a pass (`pass` or `p`). A later `fail`/`f`
 * or `skip`/`s` overrides an earlier pass, while `note` records never change a
 * verdict. Missing or unreadable files are skipped so a clean run can start.
 *
 * @module scripts.wizard-resume
 */

import { existsSync, readFileSync } from 'node:fs';

/**
 * Collect case ids whose latest recorded verdict is a pass.
 *
 * @param {string[]} files - Result JSONL paths in chronological order.
 * @returns {Set<string>} Case ids already validated by a person.
 */
export function passed_ids(files) {
  /** @type {Map<string, string>} */
  const latest = new Map();
  for (const file of files) {
    if (!existsSync(file)) continue;
    for (const line of readFileSync(file, 'utf8').split('\n')) {
      if (!line.trim()) continue;
      /** @type {{case_id?: string, status?: string}} */
      const record = JSON.parse(line);
      if (!record.case_id || !record.status || record.status === 'note') continue;
      latest.set(record.case_id, record.status);
    }
  }
  /** @type {Set<string>} */
  const passed = new Set();
  for (const [caseId, status] of latest) {
    if (status === 'pass' || status === 'p') passed.add(caseId);
  }
  return passed;
}
