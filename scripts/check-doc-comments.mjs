/**
 * Enforce in-code documentation coverage for strdl.nvim.
 *
 * Scans every non-vendored `.lua`, `.js` and `.mjs` file and fails when:
 *   - the file has no module-level doc block near the top, or
 *   - a named function definition has no doc block immediately above it.
 *
 * The rules and tag vocabulary live in `docs/DOCUMENTATION_STYLE.md`; this
 * script only checks structural presence, not prose quality. Anonymous
 * callbacks passed inline to an API are intentionally not checked.
 *
 * @module scripts/check-doc-comments
 */

import { readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { cyan, green, red, yellow } from './wizard-colors.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, '..');

const SKIP_DIRS = new Set(['.git', 'node_modules', 'vendor']);
const SOURCE_EXTENSIONS = new Set(['.lua', '.js', '.mjs']);

/**
 * Recursively collect source files that must carry documentation.
 *
 * @param {string} dir - Absolute directory to walk.
 * @param {string[]} out - Accumulator of absolute file paths.
 * @returns {string[]} Absolute paths of documentation-bearing source files.
 */
function collectFiles(dir, out) {
  for (const entry of readdirSync(dir)) {
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) {
      if (!SKIP_DIRS.has(entry)) {
        collectFiles(full, out);
      }
      continue;
    }
    const dot = entry.lastIndexOf('.');
    if (dot !== -1 && SOURCE_EXTENSIONS.has(entry.slice(dot))) {
      out.push(full);
    }
  }
  return out;
}

/**
 * Find the first meaningful line of a file, ignoring shebangs and blanks.
 *
 * @param {string[]} lines - File lines split on newlines.
 * @returns {number} Zero-based index of the first meaningful line.
 */
function firstMeaningfulLine(lines) {
  for (let i = 0; i < lines.length; i += 1) {
    const text = lines[i].trim();
    if (text === '' || text.startsWith('#!')) {
      continue;
    }
    return i;
  }
  return 0;
}

/**
 * Check whether a module-level doc block starts at or before a line.
 *
 * @param {string[]} lines - File lines.
 * @param {number} limit - Highest line index to inspect.
 * @param {'lua'|'js'} kind - Documentation dialect.
 * @returns {boolean} True when a module doc block is present.
 */
function hasModuleDoc(lines, limit, kind) {
  for (let i = 0; i <= Math.min(limit, lines.length - 1); i += 1) {
    const text = lines[i].trim();
    if (kind === 'lua' && text.startsWith('---')) {
      return true;
    }
    if (kind === 'js' && text.startsWith('/**')) {
      return true;
    }
  }
  return false;
}

/**
 * Check that a function definition is immediately preceded by a doc block.
 *
 * @param {string[]} lines - File lines.
 * @param {number} index - Zero-based index of the function definition.
 * @param {'lua'|'js'} kind - Documentation dialect.
 * @returns {boolean} True when the previous contiguous comment block is a doc block.
 */
function hasFunctionDoc(lines, index, kind) {
  if (index === 0) {
    return false;
  }
  const previous = lines[index - 1];
  if (kind === 'lua') {
    if (!previous.trimStart().startsWith('--')) {
      return false;
    }
  } else if (!/^\s*(\*|\*\/)/.test(previous)) {
    return false;
  }

  for (let i = index - 1; i >= 0; i -= 1) {
    const text = lines[i].trim();
    const isComment = kind === 'lua'
      ? text.startsWith('--')
      : text.startsWith('*') || text.startsWith('*/') || text.startsWith('/**');
    if (!isComment) {
      return false;
    }
    if (kind === 'lua' && text.startsWith('---')) {
      return true;
    }
    if (kind === 'js' && text.startsWith('/**')) {
      return true;
    }
  }
  return false;
}

const LUA_FUNCTION = /^(?:local\s+function\s+\w[\w.]*|function\s+\w[\w.:]*|\w[\w.]*\s*=\s*function\b)/;
const JS_FUNCTION = new RegExp([
  '^(?:export\\s+)?(?:default\\s+)?(?:async\\s+)?function\\s+\\w+',
  '^(?:export\\s+)?(?:default\\s+)?class\\s+\\w+',
  '^(?:export\\s+)?(?:const|let|var)\\s+\\w+\\s*=\\s*(?:async\\s+)?(?:function\\b|\\([^)]*\\)\\s*=>|\\w+\\s*=>)',
].join('|'));

/**
 * Report all documentation gaps in a single file.
 *
 * @param {string} file - Absolute path to the file.
 * @returns {string[]} Human-readable problems, empty when the file is clean.
 */
function checkFile(file) {
  const lines = readFileSync(file, 'utf8').split(/\r?\n/);
  const dot = file.lastIndexOf('.');
  const ext = file.slice(dot);
  const kind = ext === '.lua' ? 'lua' : 'js';
  const problems = [];

  if (!hasModuleDoc(lines, firstMeaningfulLine(lines) + 4, kind)) {
    problems.push('missing module doc block at top of file');
  }

  const pattern = kind === 'lua' ? LUA_FUNCTION : JS_FUNCTION;
  for (let i = 0; i < lines.length; i += 1) {
    if (!pattern.test(lines[i])) {
      continue;
    }
    if (!hasFunctionDoc(lines, i, kind)) {
      problems.push(`line ${i + 1}: missing doc block before function definition`);
    }
  }
  return problems;
}

const files = collectFiles(ROOT, []).sort();
const failures = [];
for (const file of files) {
  const problems = checkFile(file);
  if (problems.length > 0) {
    failures.push({ file: relative(ROOT, file).split(sep).join('/'), problems });
  }
}

if (failures.length > 0) {
  console.error(`${red('Documentation check failed')} for ${failures.length} of ${files.length} files:`);
  for (const failure of failures) {
    console.error(`\n${cyan(failure.file)}`);
    for (const problem of failure.problems) {
      console.error(`  ${yellow(`- ${problem}`)}`);
    }
  }
  process.exit(1);
}

console.log(`${green('[docs-check]')} ${files.length} files have module and function doc blocks`);
