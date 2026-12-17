/**
 * Project-wide JSDoc aliases for non-vendored JavaScript files.
 *
 * Loaded through `jsconfig.json` so JSDoc blocks can use named callable and
 * shape tokens that TypeScript understands without repeating inline function
 * types in every file. This is a type-only file; it emits no runtime code and
 * is never part of the documentation-coverage source scan.
 *
 * @module types/js-strdl
 */

/** Generic callable used for hooks, sinks, callbacks and test seams. */
type Callable = (...args: any[]) => unknown;

/**
 * Minimal shape of the optional Playwright launch surface.
 *
 * The helper imports `playwright-core` lazily and must type-check without the
 * optional dependency installed, so the gate uses this ambient declaration
 * instead of installing browser tooling. Casting the launch result to
 * `unknown` at the call site keeps the declared shape narrow.
 */
declare module 'playwright-core' {
  /** Browser handle closed during helper cleanup. */
  interface BrowserHandle {
    close(): Promise<void>;
  }

  /** Chromium launcher used by the hidden engine. */
  interface ChromiumHandle {
    launch(options: object): Promise<BrowserHandle>;
  }

  /** Exported Chromium launcher. */
  const chromium: ChromiumHandle;
}
