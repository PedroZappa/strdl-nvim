#!/usr/bin/env node
/**
 * Enforce an 80-column width for prose in tracked Markdown files.
 *
 * `--check` reports violations and `--fix` reflows prose in place. Markdown
 * tables, fenced code blocks and single atomic tokens that cannot fit (long
 * links, inline code spans or bare URLs) are exempt: wrapping them changes
 * document structure or meaning rather than presentation.
 *
 * @module scripts.md-width
 */

import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';

const WIDTH = 80;

/**
 * List tracked Markdown files from the repository root.
 *
 * @returns {string[]} Relative paths of tracked `.md` files.
 */
function trackedMarkdown() {
  const output = execFileSync('git', ['ls-files', '*.md'], { encoding: 'utf8' });
  return output.split('\n').filter(Boolean);
}

/**
 * Split a line into its structural prefix and prose content.
 *
 * The prefix preserves leading indentation, block quotes, list markers and
 * task-list markers so continuation lines keep the same visual nesting.
 *
 * @param {string} line - Original Markdown line without its newline.
 * @returns {{prefix: string, content: string, cont: string}} Prefix, prose and
 * continuation indentation.
 */
function splitPrefix(line) {
  const leading = /^[ \t]*/.exec(line)?.[0] ?? '';
  let rest = line.slice(leading.length);
  let quote = '';
  while (rest.startsWith('>')) {
    quote += '>';
    rest = rest.slice(1);
    if (rest.startsWith(' ')) {
      quote += ' ';
      rest = rest.slice(1);
    }
  }
  const marker = /^(?:\d+[.)]|[-*+])(?: +\[[ xX]\])? +/.exec(rest)?.[0] ?? '';
  return {
    prefix: leading + quote + marker,
    content: rest.slice(marker.length),
    cont: leading + quote + ' '.repeat(marker.length),
  };
}

/**
 * Split prose into whitespace-separated tokens, keeping Markdown atoms whole.
 *
 * Links, inline code spans, autolinks, bare URLs and HTML tags are never split
 * because a break inside them changes rendering or the linked target.
 *
 * @param {string} content - Prose content without its structural prefix.
 * @returns {string[]} Tokens in source order.
 */
function tokenize(content) {
  const pattern =
    /(\[[^\]]*\]\([^)]*\)|`[^`]*`|<https?:\/\/[^>]*>|https?:\/\/\S+|<[^>]+>|\S+)/g;
  const raw = [...content.matchAll(pattern)].map((match) => match[1]);
  /** @type {string[]} */
  const tokens = [];
  for (const token of raw) {
    if (tokens.length > 0 && /^[,.;:!?\]})]+$/.test(token)) {
      tokens[tokens.length - 1] += token;
    } else {
      tokens.push(token);
    }
  }
  /** @type {string[]} */
  const merged = [];
  for (let index = 0; index < tokens.length; index++) {
    if (/^[\(\[{]+$/.test(tokens[index]) && index + 1 < tokens.length) {
      tokens[index + 1] = tokens[index] + tokens[index + 1];
    } else {
      merged.push(tokens[index]);
    }
  }
  return merged;
}

/**
 * Reflow one prose line to at most 80 columns.
 *
 * @param {string} line - Original Markdown line without its newline.
 * @returns {string[]} One or more replacement lines.
 */
function reflow(line) {
  const { prefix, content, cont } = splitPrefix(line);
  const tokens = tokenize(content.trim());
  if (tokens.length === 0) return [line];
  /** @type {string[]} */
  const result = [];
  let current = prefix;
  for (const token of tokens) {
    const next = current === prefix ? current + token : current + ' ' + token;
    if (current !== prefix && next.length > WIDTH) {
      result.push(current);
      current = cont + token;
    } else {
      current = next;
    }
  }
  result.push(current);
  return result;
}

/**
 * Reflow every prose line in one Markdown document.
 *
 * @param {string} text - Full Markdown document.
 * @returns {string} Document with prose wrapped to 80 columns.
 */
function formatDocument(text) {
  const lines = text.split('\n');
  const result = [];
  let fenced = false;
  for (const line of lines) {
    const trimmed = line.trimStart();
    if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      fenced = !fenced;
      result.push(line);
      continue;
    }
    const exempt =
      fenced ||
      trimmed.startsWith('|') ||
      /^\s*#{1,6}\s/.test(line) ||
      trimmed.startsWith('<!--');
    if (exempt) {
      result.push(line);
    } else {
      result.push(...reflow(line));
    }
  }
  return result.join('\n');
}

/**
 * Find prose lines that exceed the width and cannot be wrapped further.
 *
 * @param {string} text - Full Markdown document.
 * @param {string} path - Relative file path for diagnostics.
 * @returns {string[]} Diagnostics for violating lines.
 */
function checkDocument(text, path) {
  /** @type {string[]} */
  const results = [];
  let fenced = false;
  text.split('\n').forEach((line, index) => {
    const trimmed = line.trimStart();
    if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      fenced = !fenced;
      return;
    }
    if (fenced || trimmed.startsWith('|') || trimmed.startsWith('<!--')) return;
    if (line.length <= WIDTH) return;
    const { prefix, content } = splitPrefix(line);
    const longest = Math.max(0, ...tokenize(content.trim()).map((t) => t.length));
    if (longest + prefix.length > WIDTH) return;
    results.push(`${path}:${index + 1}: ${line.length} columns`);
  });
  return results;
}

/**
 * Run the requested mode across all tracked Markdown files.
 *
 * @returns {void} Nothing; exits nonzero when `--check` finds violations.
 */
function main() {
  const mode = process.argv[2];
  if (mode !== '--check' && mode !== '--fix') {
    throw new Error('usage: md-width.mjs --check|--fix');
  }
  /** @type {string[]} */
  const problems = [];
  for (const path of trackedMarkdown()) {
    const text = readFileSync(path, 'utf8');
    if (mode === '--fix') {
      const formatted = formatDocument(text);
      if (formatted !== text) writeFileSync(path, formatted);
    } else {
      problems.push(...checkDocument(text, path));
    }
  }
  if (mode === '--check') {
    if (problems.length > 0) {
      console.error(`Markdown prose exceeds ${WIDTH} columns:\n${problems.join('\n')}`);
      process.exitCode = 1;
    } else {
      console.log(`[md-width] prose within ${WIDTH} columns`);
    }
  }
}

main();
