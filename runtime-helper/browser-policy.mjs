/**
 * Pure policy checks for operator-supplied hidden Chromium launch options.
 *
 * The plugin owns a headless Chromium process with the `window.strudelMirror`
 * bridge attached (ADR-0008, ADR-0026, R-126). Operator `launch_args` and `url`
 * escape hatches must never open an unauthenticated CDP TCP listener, attach
 * the bridge to a remote page, or weaken process isolation. These helpers are
 * dependency-free so the deterministic gate can enforce the policy without a
 * browser.
 *
 * @module strdl-helper/browser-policy
 */

/** Prefix of flags that open or configure a CDP debugging endpoint. */
const CDP_PREFIX = '--remote-debugging-';

/** Exact dangerous Chromium flags rejected outright. */
export const FORBIDDEN_LAUNCH_FLAGS = Object.freeze([
  '--remote-allow-origins',
  '--no-sandbox',
  '--disable-web-security',
  '--disable-site-isolation-trials',
  '--user-data-dir',
  '--headless',
  '--headless=new',
  '--headless=old',
]);

/** Loopback-only origins allowed for an operator-supplied page URL. */
const LOOPBACK_ORIGIN = /^http:\/\/(?:127\.0\.0\.1|localhost)(?::\d{1,5})?(?:\/|$)/;

/**
 * Validate operator-supplied Chromium launch arguments.
 *
 * Accepts an array (or undefined); unknown flags are allowed, dangerous CDP,
 * sandbox, profile and headless-override flags are rejected. Exact matches and
 * `--flag=value` forms are both checked for the forbidden list, and any flag
 * beginning with `--remote-debugging-` is rejected.
 *
 * @param {any} args - Candidate argument array.
 * @returns {string[]} Validated copy of the argument array.
 * @throws {Error} When a flag violates the launch policy.
 */
export function validateLaunchArgs(args) {
  if (args === undefined || args === null) return [];
  if (!Array.isArray(args) || !args.every((arg) => typeof arg === 'string')) {
    throw new Error('launch_args must be an array of strings');
  }
  for (const arg of args) {
    const flag = arg.split('=', 1)[0];
    if (flag.startsWith(CDP_PREFIX) || FORBIDDEN_LAUNCH_FLAGS.includes(flag)) {
      throw new Error(`launch_args rejects '${flag}': it would expose CDP or weaken Chromium isolation (R-126)`);
    }
  }
  return [...args];
}

/**
 * Validate an operator-supplied page URL against the loopback-only policy.
 *
 * @param {any} url - Candidate URL, or false/undefined for the bundled page.
 * @returns {string|boolean|undefined} Validated URL, or false/undefined.
 * @throws {Error} When the URL is non-loopback or uses another scheme.
 */
export function validatePageUrl(url) {
  if (url === undefined || url === null || url === false || url === '') {
    return url === false ? false : undefined;
  }
  if (typeof url !== 'string' || !LOOPBACK_ORIGIN.test(url)) {
    throw new Error('url must be an http://127.0.0.1 or http://localhost loopback URL (R-126)');
  }
  return url;
}
