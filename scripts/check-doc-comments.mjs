/**
 * Enforce in-code documentation coverage for strdl.nvim.
 *
 * Scans every non-vendored `.lua`, `.js` and `.mjs` file and fails when:
 *   - the file has no module-level doc block near the top, or
 *   - a named function definition has no doc block immediately above it.
 *
 * For every non-vendored Lua file it additionally checks that:
 *   - tags use the LuaLS `---@tag` prefix;
 *   - `@param` names match the function signature in order;
 *   - functions carry `@param`/`@return` tags with allowed type tokens;
 *   - `@module` names match the file's module path.
 *
 * For JSDoc files it also checks that documented `@param` names agree with
 * the function signature, that typed functions carry `@returns`, that JSDoc
 * type tokens use the documented vocabulary and that `@module` agrees with
 * the file path. The rules and tag vocabulary live in
 * `docs/DOCUMENTATION_STYLE.md`; this script checks structural presence and
 * declared contract agreement, not prose quality. Anonymous callbacks passed
 * inline to an API are intentionally not checked; named helpers nested inside
 * other functions are covered.
 *
 * @module scripts/check-doc-comments
 */

import { readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { cyan, green, red, yellow } from './wizard-colors.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, '..');

const SKIP_DIRS = new Set(['.git', 'node_modules', 'vendor']);
const SOURCE_EXTENSIONS = new Set(['.lua', '.js', '.mjs']);

/** Base type tokens allowed in `@param` and `@return` annotations. */
const BASE_TYPES = new Set([
  'nil', 'any', 'boolean', 'true', 'false', 'string', 'number', 'integer',
  'table', 'thread', 'userdata', 'lightuserdata',
  'bufnr', 'client', 'callback', 'window',
]);

/** Base JSDoc type tokens allowed in JavaScript annotations. */
const JS_BASE_TYPES = new Set([
  'string', 'number', 'boolean', 'bigint', 'symbol', 'undefined', 'null',
  'void', 'never', 'unknown', 'any', 'object',
  'Buffer', 'Error', 'Date', 'Map', 'Set', 'Array', 'Record', 'Promise',
  'AsyncIterableIterator', 'Callable',
]);

const LUA_FUNCTION = /^(?:local\s+function\s+\w[\w.]*|function\s+\w[\w.:]*|\w[\w.]*\s*=\s*function\b)/;
const JS_FUNCTION = new RegExp([
  '^\\s*(?:export\\s+)?(?:default\\s+)?(?:async\\s+)?function\\s+\\w+',
  '^\\s*(?:export\\s+)?(?:default\\s+)?class\\s+\\w+',
  '^\\s*(?:export\\s+)?(?:const|let|var)\\s+\\w+\\s*=\\s*(?:async\\s+)?(?:function\\b|\\([^)]*\\)\\s*=>|\\w+\\s*=>)',
].join('|'));

/** LuaLS annotation tag line; the leading `---@` makes it machine-readable. */
const TAG_LINE = /^\s*---@(\w+)\s*(.*)$/;
/** Legacy documentation tag with two dashes; not consumed by LuaLS. */
const OLD_TAG_LINE = /^\s*--\s+@(\w+)\s*(.*)$/;

/**
 * One annotation tag parsed from a documentation block.
 *
 * @typedef {object} ParsedTag
 * @property {string} tag - Tag name without the leading `@`.
 * @property {string[]} words - Whitespace-separated words after the tag.
 */

/**
 * Typed JSDoc tags collected from one documentation block.
 *
 * @typedef {object} TypedJsDoc
 * @property {string|null} module - Declared module name, if any.
 * @property {{type: string|null, name: string}[]} params - `@param` tags.
 * @property {{type: string|null, name: string}[]} returns - `@returns` tags.
 */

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
 * Collect the contiguous comment block immediately above a definition.
 *
 * @param {string[]} lines - File lines.
 * @param {number} index - Zero-based index of the definition.
 * @param {'lua'|'js'} kind - Documentation dialect.
 * @returns {string[]} Comment lines, outermost first; empty when none.
 */
function docBlockLines(lines, index, kind) {
  const block = [];
  for (let i = index - 1; i >= 0; i -= 1) {
    const text = lines[i].trim();
    const isComment = kind === 'lua'
      ? text.startsWith('--')
      : text.startsWith('*') || text.startsWith('*/') || text.startsWith('/**');
    if (!isComment) {
      break;
    }
    block.unshift(lines[i]);
  }
  return block;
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

  const block = docBlockLines(lines, index, kind);
  for (const line of block) {
    const text = line.trim();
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
 * Split a comma-separated list while respecting nesting and quoted strings.
 *
 * @param {string} text - Content between parentheses.
 * @param {string} [separator=','] - Delimiter to split on.
 * @returns {string[]} Trimmed top-level items.
 */
function splitTopLevel(text, separator = ',') {
  const parts = [];
  let start = 0;
  let depth = 0;
  let quote = null;
  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (quote) {
      if (ch === '\\') {
        i += 1;
      } else if (ch === quote) {
        quote = null;
      }
      continue;
    }
    if (ch === "'" || ch === '"') {
      quote = ch;
    } else if (ch === '(' || ch === '[' || ch === '{' || ch === '<') {
      depth += 1;
    } else if (ch === ')' || ch === ']' || ch === '}' || ch === '>') {
      depth -= 1;
    } else if (ch === separator && depth === 0) {
      parts.push(text.slice(start, i).trim());
      start = i + 1;
    }
  }
  parts.push(text.slice(start).trim());
  return parts.filter((part) => part.length > 0);
}

/**
 * Extract the raw parameter parts of a function signature.
 *
 * @param {string[]} lines - File lines.
 * @param {number} index - Zero-based index of the function definition.
 * @returns {string[]|null} Trimmed parameter parts, or null when unparseable.
 */
function extractParamParts(lines, index) {
  const text = lines.slice(index).join('\n');
  const open = text.indexOf('(');
  if (open === -1) {
    return null;
  }
  let depth = 0;
  let quote = null;
  let close = -1;
  for (let i = open; i < text.length; i += 1) {
    const ch = text[i];
    if (quote) {
      if (ch === '\\') {
        i += 1;
      } else if (ch === quote) {
        quote = null;
      }
      continue;
    }
    if (ch === "'" || ch === '"') {
      quote = ch;
    } else if (ch === '(') {
      depth += 1;
    } else if (ch === ')') {
      depth -= 1;
      if (depth === 0) {
        close = i;
        break;
      }
    }
  }
  if (close === -1) {
    return null;
  }
  return splitTopLevel(text.slice(open + 1, close));
}

/**
 * Extract declared parameter names from a Lua function definition.
 *
 * @param {string[]} lines - File lines.
 * @param {number} index - Zero-based index of the function definition.
 * @returns {string[]|null} Parameter names, including implicit `self` for colon
 *   methods, or null when the signature cannot be parsed.
 */
function parseFunctionParams(lines, index) {
  const parts = extractParamParts(lines, index);
  if (parts === null) {
    return null;
  }
  const names = parts.map((part) => part.match(/^(\.\.\.|[A-Za-z_][\w.:]*)/)?.[1] ?? null);
  if (names.some((name) => name === null)) {
    return null;
  }
  const colon = /^\s*(?:local\s+)?function\s+[\w.]*:[\w.]+\s*\(/.test(lines[index]);
  const declared = /** @type {string[]} */ (names);
  return colon ? ['self', ...declared] : declared;
}

/**
 * Extract declared parameter names from a JavaScript function definition.
 *
 * @param {string[]} lines - File lines.
 * @param {number} index - Zero-based index of the function definition.
 * @returns {string[]} Parameter names; destructured parameters are skipped.
 */
function parseJsParams(lines, index) {
  const parts = extractParamParts(lines, index);
  if (parts === null) {
    return [];
  }
  return parts
    .map((part) => part.match(/^(\.\.\.|[A-Za-z_$][\w$]*)/)?.[1] ?? null)
    .filter((name) => name !== null);
}

/**
 * Extract documented parameter names from a JSDoc block.
 *
 * @param {string[]} block - Contiguous comment lines above a definition.
 * @returns {string[]} Parameter names; dotted property tags are skipped.
 */
function parseJsDocParams(block) {
  const names = [];
  for (const line of block) {
    const text = line.trim();
    if (!/^\*\s*@param\b/.test(text)) {
      continue;
    }
    let rest = text.slice(text.indexOf('@param') + 6).trim();
    if (rest.startsWith('{')) {
      let depth = 0;
      let end = -1;
      for (let i = 0; i < rest.length; i += 1) {
        if (rest[i] === '{') {
          depth += 1;
        } else if (rest[i] === '}') {
          depth -= 1;
          if (depth === 0) {
            end = i;
            break;
          }
        }
      }
      if (end === -1) {
        continue;
      }
      rest = rest.slice(end + 1).trim();
    }
    const match = rest.match(/^(\[[^\]]+\]|[A-Za-z_$][\w$.]*)/);
    if (!match) {
      continue;
    }
    const name = match[1].replace(/^\[|\]$/g, '').split('=')[0].trim();
    if (name !== '' && !name.includes('.')) {
      names.push(name);
    }
  }
  return names;
}

/**
 * Extract a balanced `{type}` expression starting at a position in a line.
 *
 * @param {string} text - Comment line to inspect.
 * @param {number} start - Index of the opening brace.
 * @returns {string|null} Type text between the braces, or null when unbalanced.
 */
function extractBracedType(text, start) {
  if (text[start] !== '{') {
    return null;
  }
  let depth = 0;
  let quote = null;
  for (let i = start; i < text.length; i += 1) {
    const ch = text[i];
    if (quote) {
      if (ch === '\\') {
        i += 1;
      } else if (ch === quote) {
        quote = null;
      }
      continue;
    }
    if (ch === "'" || ch === '"') {
      quote = ch;
    } else if (ch === '{') {
      depth += 1;
    } else if (ch === '}') {
      depth -= 1;
      if (depth === 0) {
        return text.slice(start + 1, i);
      }
    }
  }
  return null;
}

/**
 * Parse typed JSDoc tags of a documentation block.
 *
 * @param {string[]} block - Contiguous comment lines above a definition.
 * @returns {TypedJsDoc} Typed tags collected from the block.
 */
function parseTypedJsDoc(block) {
  /** @type {TypedJsDoc} */
  const result = { module: null, params: [], returns: [] };
  const logical = [];
  for (const line of block) {
    const text = line.trim().replace(/^\*\s*/, '');
    if (/^@\w+/.test(text)) {
      logical.push(text);
    } else if (text !== '' && logical.length > 0) {
      logical[logical.length - 1] += ` ${text}`;
    }
  }
  for (const text of logical) {
    const match = /^@(\w+)\b(.*)$/.exec(text);
    if (!match) {
      continue;
    }
    const [, tag, rest] = match;
    const open = rest.indexOf('{');
    const type = open === -1 ? null : extractBracedType(rest, open);
    if (tag === 'module') {
      result.module = rest.trim().split(/\s+/)[0] ?? null;
      continue;
    }
    if (tag !== 'param' && tag !== 'returns') {
      continue;
    }
    const after = type === null ? rest.trim() : rest.slice(rest.indexOf('{') + type.length + 2).trim();
    const name = tag === 'param'
      ? (after.match(/^(\[[^\]]+\]|[A-Za-z_$][\w$.]*)/)?.[1] ?? '')
      : '';
    result[tag === 'param' ? 'params' : 'returns'].push({
      type,
      name: name.replace(/^\[|\]$/g, '').split('=')[0].trim(),
    });
  }
  return result;
}

/**
 * Validate a JSDoc type expression against the documented vocabulary.
 *
 * @param {string|null} expression - Type text from a JSDoc tag.
 * @returns {boolean} True when every token is an allowed JSDoc type.
 */
function validJsType(expression) {
  if (expression === null || expression.trim() === '') {
    return false;
  }
  const text = expression.trim();
  if (splitTopLevel(text, '|').length > 1) {
    return splitTopLevel(text, '|').every(validJsType);
  }
  if (text.endsWith('[]')) {
    return validJsType(text.slice(0, -2));
  }
  if (text.startsWith('[') && text.endsWith(']')) {
    return splitTopLevel(text.slice(1, -1)).every(validJsType);
  }
  const generic = /^([\w.$]+)<(.*)>$/.exec(text);
  if (generic) {
    const [, base, inner] = generic;
    return JS_BASE_TYPES.has(base) && splitTopLevel(inner).every(validJsType);
  }
  if (text.startsWith('{') && text.endsWith('}')) {
    const body = text.slice(1, -1).trim();
    if (body === '') {
      return false;
    }
    return splitTopLevel(body).every((part) => {
      const colon = part.indexOf(':');
      if (colon === -1) {
        return validJsType(part);
      }
      return validJsType(part.slice(colon + 1));
    });
  }
  const fn = /^function\s*\((.*)\)(?::\s*(.*))?$/.exec(text);
  if (fn) {
    const params = fn[1].trim() === '' ? [] : splitTopLevel(fn[1]);
    return params.every(validJsType) && (fn[2] === undefined || validJsType(fn[2]));
  }
  if (/^import\('[^']+'\)\.[\w]+(?:<.*>)?$/.test(text) || /^'[^']*'$/.test(text)) {
    return true;
  }
  return JS_BASE_TYPES.has(text) || /^[A-Z][A-Za-z0-9_]*$/.test(text);
}

/**
 * Derive the expected `@module` name of a JavaScript file from its path.
 *
 * @param {string} relativePath - POSIX-style path relative to the repository.
 * @returns {string} Normalised module name used by the JSDoc blocks.
 */
function expectedJsModule(relativePath) {
  return relativePath
    .replace(/(\.test|\.spec)?\.(js|mjs)$/, '')
    .replace(/^runtime-helper\//, 'strdl-helper/')
    .replace(/_/g, '-')
    .split('.')
    .join('/');
}

/**
 * Check whether a JavaScript signature contains a destructured parameter.
 *
 * @param {string[]} lines - File lines.
 * @param {number} index - Zero-based index of the function definition.
 * @returns {boolean} True when a destructuring pattern is present.
 */
function hasDestructuredParam(lines, index) {
  const parts = extractParamParts(lines, index);
  return parts !== null && parts.some((part) => /^[\[{]/.test(part));
}

/**
 * Parse the annotation tags of a documentation block.
 *
 * @param {string[]} block - Contiguous comment lines above a definition.
 * @returns {{tags: ParsedTag[], legacy: string[]}} Parsed tags and legacy prefixes.
 */
function parseTags(block) {
  const tags = [];
  const legacy = [];
  for (const line of block) {
    const old = OLD_TAG_LINE.exec(line);
    if (old) {
      legacy.push(old[1]);
      continue;
    }
    const match = TAG_LINE.exec(line);
    if (!match) {
      continue;
    }
    const [, tag, rest] = match;
    const words = rest.trim().split(/\s+/).filter(Boolean);
    tags.push({ tag, words });
  }
  return { tags, legacy };
}

/**
 * Validate a LuaLS type expression against the documented vocabulary.
 *
 * @param {string} expression - Type text from an annotation.
 * @returns {boolean} True when every token is an allowed type.
 */
function validType(expression) {
  const cleaned = expression.trim().replace(/^\?/, '').replace(/\?$/, '');
  if (cleaned === '') {
    return false;
  }
  return splitTopLevel(cleaned, '|').every((part) => {
    let token = part.trim();
    while (token.endsWith('[]')) {
      token = token.slice(0, -2).trim();
    }
    if (token.startsWith('table<') && token.endsWith('>')) {
      const inner = token.slice(6, -1);
      return splitTopLevel(inner).every(validType);
    }
    if (token.startsWith('fun(') || token.startsWith('{')) {
      return true;
    }
    return BASE_TYPES.has(token);
  });
}

/**
 * Derive the require path of a Lua file from its repository-relative path.
 *
 * @param {string} relativePath - POSIX-style path relative to the repository.
 * @returns {string} Expected `@module` name.
 */
function expectedModule(relativePath) {
  let name = relativePath.replace(/^lua\//, '').replace(/\.lua$/, '').split('/').join('.');
  if (name.endsWith('.init')) {
    name = name.slice(0, -5);
  }
  return name;
}

/**
 * Apply the typed annotation rules to one Lua file report.
 *
 * @param {string[]} lines - File lines.
 * @param {string} relativePath - POSIX-style path relative to the repository.
 * @param {string[]} problems - Accumulator of human-readable problems.
 * @returns {void}
 */
function checkTypedLua(lines, relativePath, problems) {
  const start = firstMeaningfulLine(lines);
  const moduleBlock = [];
  for (let i = start; i < lines.length; i += 1) {
    const text = lines[i].trim();
    if (text === '' || text.startsWith('--')) {
      moduleBlock.push(lines[i]);
      continue;
    }
    break;
  }
  const moduleTags = parseTags(moduleBlock).tags.filter((item) => item.tag === 'module');
  if (moduleTags.length === 0) {
    problems.push("missing ---@module '<name>' annotation at top of file");
  } else {
    const name = moduleTags[0].words[0];
    if (name !== `'${expectedModule(relativePath)}'`) {
      problems.push(`@module ${name} does not match ${expectedModule(relativePath)}`);
    }
  }

  for (let i = 0; i < lines.length; i += 1) {
    if (!LUA_FUNCTION.test(lines[i])) {
      continue;
    }
    const block = docBlockLines(lines, i, 'lua');
    const { tags, legacy } = parseTags(block);
    if (legacy.length > 0) {
      problems.push(`line ${i + 1}: @${legacy[0]} uses legacy '-- @' prefix; use '---@'`);
      continue;
    }
    const params = tags.filter((item) => item.tag === 'param');
    const returns = tags.filter((item) => item.tag === 'return');
    const signature = parseFunctionParams(lines, i);
    if (signature === null) {
      problems.push(`line ${i + 1}: cannot parse function signature`);
      continue;
    }
    if (signature.length > 0) {
      const names = params.map((item) => item.words[0]);
      if (names.length !== signature.length || names.some((name, index) => name !== signature[index])) {
        problems.push(
          `line ${i + 1}: @param names (${names.join(', ') || 'none'}) do not match signature (${signature.join(', ')})`,
        );
      }
    }
    if (returns.length === 0) {
      problems.push(`line ${i + 1}: missing @return tag for typed function`);
    }
    for (const item of [...params, ...returns]) {
      const type = item.words[item.tag === 'param' ? 1 : 0];
      if (!type || !validType(type)) {
        problems.push(`line ${i + 1}: @${item.tag} has unsupported type '${type || ''}'`);
      }
    }
  }
}

/**
 * Report all documentation gaps in a single Lua file.
 *
 * @param {string} source - File contents.
 * @param {string} relativePath - POSIX-style path relative to the repository.
 * @param {boolean} typed - Whether full annotation rules apply.
 * @returns {string[]} Human-readable problems, empty when the file is clean.
 */
function checkLuaSource(source, relativePath, typed) {
  const lines = source.split(/\r?\n/);
  const problems = [];
  if (!hasModuleDoc(lines, firstMeaningfulLine(lines) + 4, 'lua')) {
    problems.push('missing module doc block at top of file');
  }
  for (let i = 0; i < lines.length; i += 1) {
    if (!LUA_FUNCTION.test(lines[i])) {
      continue;
    }
    if (!hasFunctionDoc(lines, i, 'lua')) {
      problems.push(`line ${i + 1}: missing doc block before function definition`);
    }
  }
  if (typed) {
    checkTypedLua(lines, relativePath, problems);
  }
  return problems;
}

/**
 * Report all documentation gaps in a single JavaScript file.
 *
 * @param {string} source - File contents.
 * @param {boolean} typed - Whether full typed JSDoc rules apply.
 * @param {string} [relativePath=''] - Repository-relative path for @module checks.
 * @returns {string[]} Human-readable problems, empty when the file is clean.
 */
function checkJsSource(source, typed, relativePath = '') {
  const lines = source.split(/\r?\n/);
  const problems = [];
  if (!hasModuleDoc(lines, firstMeaningfulLine(lines) + 4, 'js')) {
    problems.push('missing module doc block at top of file');
  }
  for (let i = 0; i < lines.length; i += 1) {
    if (!JS_FUNCTION.test(lines[i]) || hasFunctionDoc(lines, i, 'js')) {
      continue;
    }
    problems.push(`line ${i + 1}: missing doc block before function definition`);
  }
  if (typed) {
    const start = firstMeaningfulLine(lines);
    const moduleBlock = [];
    for (let i = start; i < lines.length; i += 1) {
      const text = lines[i].trim();
      if (text === '' || text.startsWith('*') || text.startsWith('/*') || text.startsWith('/**')) {
        moduleBlock.push(lines[i]);
        continue;
      }
      break;
    }
    if (relativePath !== '') {
      const name = parseTypedJsDoc(moduleBlock).module;
      const expected = expectedJsModule(relativePath);
      if (name === null) {
        problems.push(`missing @module ${expected} annotation at top of file`);
      } else if (name.replace(/[._]/g, (ch) => (ch === '.' ? '/' : '-')) !== expected) {
        problems.push(`@module ${name} does not match ${expected}`);
      }
    }
    for (let i = 0; i < lines.length; i += 1) {
      if (!JS_FUNCTION.test(lines[i]) || /^\s*(?:export\s+)?(?:default\s+)?class\s/.test(lines[i])) {
        continue;
      }
      const block = docBlockLines(lines, i, 'js');
      if (!block.some((line) => line.trim().startsWith('/**'))) {
        continue;
      }
      const typedDoc = parseTypedJsDoc(block);
      const names = typedDoc.params
        .map((item) => item.name)
        .filter((name) => name !== '' && !name.includes('.'));
      const signature = parseJsParams(lines, i);
      if (signature.length > 0) {
        const documented = [...names].sort().join(',');
        const declared = [...signature].sort().join(',');
        if (names.length === 0 && !hasDestructuredParam(lines, i)) {
          problems.push(`line ${i + 1}: missing @param tags for signature (${signature.join(', ')})`);
        } else if (documented !== declared) {
          problems.push(
            `line ${i + 1}: @param names (${names.join(', ')}) do not match signature (${signature.join(', ')})`,
          );
        }
      }
      if (typedDoc.returns.length === 0) {
        problems.push(`line ${i + 1}: missing @returns tag for typed function`);
      }
      const typedTags = [
        ...typedDoc.params.map((item) => ({ tag: 'param', type: item.type })),
        ...typedDoc.returns.map((item) => ({ tag: 'returns', type: item.type })),
      ];
      for (const item of typedTags) {
        if (!validJsType(item.type)) {
          problems.push(`line ${i + 1}: @${item.tag} has unsupported JSDoc type '${item.type ?? ''}'`);
        }
      }
    }
  }
  return problems;
}

/**
 * Report all documentation gaps in a single file.
 *
 * @param {string} file - Absolute path to the file.
 * @param {string} root - Absolute repository root.
 * @returns {string[]} Human-readable problems, empty when the file is clean.
 */
function checkFile(file, root) {
  const source = readFileSync(file, 'utf8');
  const relativePath = relative(root, file).split(sep).join('/');
  const dot = file.lastIndexOf('.');
  const ext = file.slice(dot);
  if (ext !== '.lua') {
    return checkJsSource(source, true, relativePath);
  }
  return checkLuaSource(source, relativePath, true);
}

/**
 * Scan the repository and print all documentation problems.
 *
 * @returns {void}
 */
function main() {
  const files = collectFiles(ROOT, []).sort();
  const failures = [];
  for (const file of files) {
    const problems = checkFile(file, ROOT);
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
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  main();
}

export { checkLuaSource, checkJsSource, checkFile, collectFiles, expectedModule, validType };
