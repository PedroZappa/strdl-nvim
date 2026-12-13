# Documentation comment style

This document is the source of truth for **in-code documentation** in
`strdl.nvim`. User-facing help belongs in `doc/strdl.txt`; product decisions
belong in `SPEC.md` and `docs/adr/`. This file only governs comments that live
next to the code.

Two dialects are used, both are Doxygen/Javadoc-family conventions:

- **Lua** uses LDoc-style `---` blocks (three dashes).
- **JavaScript / MJS** uses JSDoc `/** ... */` blocks.

The rules below are mandatory for every non-vendored `.lua`, `.js` and `.mjs`
file. Vendored code (`runtime-helper/node_modules/**`,
`runtime-helper/public/vendor/**`) is third-party and is never edited.

## 1. What must be documented

Every source file, test file, harness file and script must have:

1. **A module-level doc block** at the very top of the file (after an optional
   shebang), describing the file's responsibility and, where relevant, its
   collaborators and contracts. Use `@module` (Lua) or `@module` (JSDoc).
2. **A doc block before every function definition**, including `local`
   functions and private helpers. Anonymous callbacks passed inline to an API
   do not need their own block; named functions do.
3. **A doc block before every class, exported constant, type/table shape and
   non-obvious constant** whose meaning is not self-evident from its name.
4. **Documentation of side effects, errors and contracts** — not a restatement
   of the code.

For tests, document the module, every named helper function, and each
behaviour group (one short line explaining what is under test). This repo uses
three group forms: `describe(...)` in some specs, `test.run('name', ...)`
elsewhere, and an exported array of `{ name, fn() }` cases in the Node helper
tests. Add one short block above the group form in use. Individual `it` /
`test.run` cases and `fn()` entries are self-describing and do not need their
own doc blocks.

## 2. Lua (LDoc)

A doc block starts with `---`. Continuation lines are plain `--`. Tags are
`-- @tag ...`. Keep the first line a short imperative summary; add longer
explanation as `--` lines before the tags.

```lua
--- Resolve the effective configuration from user and project sources.
--
-- Merges `project` into `opts`, migrates legacy keys, validates the result and
-- publishes non-modal notices. Never mutates either input table.
-- @param opts table|nil Explicit setup() options; wins over `project`.
-- @param project table|nil Project-file config; migrated before merging.
-- @return boolean Whether validation succeeded.
-- @return table Config table on success, or a list of error strings on failure.
-- @see config.defaults
function M.setup_sources(opts, project) ... end
```

Module header:

```lua
--- Configuration schema, validation and migration for strdl.nvim.
-- Owns the canonical defaults and the `config_version = 1` contract.
-- @module strdl.config
```

### Lua tag vocabulary

| Tag | Use |
| --- | --- |
| `@module strdl.foo` | File-level identity; first block in the file. |
| `@param {type} name Description` | One per parameter, including `self`. Optional params use `[name]`. |
| `@return {type} Description` | One per returned value, in order. |
| `@field {type} name Description` | Document a field of a documented table. |
| `@throws Description` | Error conditions that propagate to the caller. |
| `@see symbol` | Cross-reference to a related function or document. |
| `@note Text` | Constraints, safety rules, or non-obvious behaviour. |
| `@private` | Internal helper not part of the module API. |

Types are informal but consistent: `string`, `number`, `boolean`, `table`,
`function`, `nil`, `userdata`, `thread`, `any`, `string[]`, `table<string,any>`,
`bufnr`, `client`, `callback`. Use `|` for unions, e.g. `string|false`.

## 3. JavaScript / MJS (JSDoc)

Use `/** ... */`. Keep the first line a short summary, then a blank ` *` line,
then a longer description, then tags. Types go in braces; parameters use a
dash and optional/default notation.

```js
/**
 * Build a protocol request envelope.
 *
 * Rejects non-integer ids and empty method names so malformed envelopes never
 * reach the helper transport.
 *
 * @param {number} id - Integer request identifier.
 * @param {string} method - Non-empty method name.
 * @param {object} [params={}] - JSON-serialisable parameters.
 * @returns {{version: string, id: number, method: string, params: object}} Envelope.
 * @throws {TypeError} If `id` or `method` is invalid.
 */
export function request(id, method, params = {}) { ... }
```

Module header:

```js
/**
 * Wire protocol for the strdl.nvim <-> hidden-helper channel.
 *
 * Envelopes are `version: 'strdl/1'` and are newline-delimited JSON.
 * @module strdl-helper/protocol
 */
```

### JS tag vocabulary

| Tag | Use |
| --- | --- |
| `@module name` | File-level identity; first block in the file. |
| `@param {type} name - Description` | One per parameter; `[name]` optional, `[name=val]` with default. |
| `@returns {type} Description` | Return value semantics (always `returns`, never `@return`). |
| `@typedef {object} Name` | Reused object shape, followed by `@property`. |
| `@property {type} name - Description` | Field of a `@typedef` or class. |
| `@throws {Type} Description` | Error conditions. |
| `@see name` | Cross-reference. |
| `@private` | Internal helper. |

## 4. Accuracy rules

- Describe the **contract**, not the implementation line-by-line. Prefer "why"
  and "what the caller can rely on" over "how".
- If a function validates, mutates, writes a file, starts a process, emits an
  event or touches Neovim global state, say so explicitly.
- Keep tags in sync with signatures. Never document a parameter that does not
  exist, and never claim a return value the function does not produce.
- Do not add `@author`, generated dates, or other Doxygen boilerplate that adds
  no information.
- Comments are not a substitute for tests: behaviour changes still need test
  updates under `docs/TEST_PLAN.md`.

## 5. Enforcement

`make docs-check` runs `scripts/check-doc-comments.mjs`, which fails when a
non-vendored Lua/JS/MJS file lacks a module doc block or when a named function
definition lacks a doc block immediately above it. The target is part of
`make check` and `make verify`.

Agents must add these comments **in the same change as the code**. A change that
adds or modifies a function without updating its doc block is incomplete.
