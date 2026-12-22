/**
 * Opt-in provisioning script that vendors Strudel and Hydra for the browser.
 *
 * Run explicitly after `npm install` in runtime-helper, never from the plugin's
 * setup path. For each entry in PACKAGES it verifies package.json, the built
 * entry file and LICENSE under node_modules, then copies `dist/`, metadata and
 * license into public/vendor. Scoped packages also receive a re-export shim so
 * the engine page can import them by bare specifier. The script writes files as
 * a side effect and exits with an error message if a source is missing.
 *
 * @module strdl-helper/vendor-strudel
 */

import { access, cp, mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

/**
 * Absolute directory of this script, anchor for all source and target paths.
 */
const HELPER_ROOT = path.dirname(fileURLToPath(import.meta.url));

/**
 * Target directory receiving the copied distributions and licenses.
 */
const VENDOR_ROOT = path.join(HELPER_ROOT, 'public', 'vendor');

/**
 * Target directory for packages published under the `@strudel` scope.
 */
const STRUDEL_ROOT = path.join(VENDOR_ROOT, '@strudel');

/**
 * Description of one package to vendor.
 *
 * @typedef {object} PackageInfo
 * @property {string} key - Directory/shim name used under the vendor tree.
 * @property {string} specifier - npm package specifier under node_modules.
 * @property {string} entry - Built entry file required from `dist/`.
 * @property {boolean} scoped - Whether the package belongs under `@strudel`.
 */

/**
 * Packages copied in order, with their entry files and scoping rules.
 */
const PACKAGES = [
  { key: 'core', specifier: '@strudel/core', entry: 'dist/index.mjs', scoped: true },
  { key: 'pattern', specifier: '@strudel/pattern', entry: 'dist/index.mjs', scoped: true },
  { key: 'fraction.js', specifier: 'fraction.js', entry: 'dist/fraction.mjs', scoped: false },
  { key: 'web', specifier: '@strudel/web', entry: 'dist/index.mjs', scoped: true },
  { key: 'repl', specifier: '@strudel/repl', entry: 'dist/index.mjs', scoped: true },
  { key: 'reference', specifier: '@strudel/reference', entry: 'dist/index.mjs', scoped: true },
  { key: 'draw', specifier: '@strudel/draw', entry: 'dist/index.mjs', scoped: true },
  { key: 'hydra', specifier: '@strudel/hydra', entry: 'dist/index.mjs', scoped: true },
  { key: 'hydra-synth', specifier: 'hydra-synth', entry: 'dist/hydra-synth.js', scoped: false },
];

/**
 * Assert that a required source file exists and is readable.
 *
 * @param {string} file - Absolute path expected to exist under node_modules.
 * @returns {Promise<void>} Resolves when the file is accessible.
 * @throws {Error} With a message instructing the operator to run `npm install`
 *   when the file is missing.
 * @private
 */
async function requireFile(file) {
  try {
    await access(file);
  } catch {
    throw new Error(`Missing ${file}. Run "npm install" in runtime-helper first.`);
  }
}

/**
 * Copy one package's built distribution, metadata and license into vendor/.
 *
 * Scoped packages land under `@strudel/<key>` and receive a top-level shim
 * that re-exports the built entry; unscoped packages land directly under the
 * vendor root. Existing target files are overwritten. A missing source aborts
 * via requireFile() before any copy begins.
 *
 * @param {PackageInfo} packageInfo - Package description from PACKAGES.
 * @returns {Promise<void>} Resolves after all files and the optional shim are
 *   written.
 * @throws {Error} If a required source file is missing or a write fails.
 * @private
 */
async function vendorPackage(packageInfo) {
  const sourceRoot = path.join(HELPER_ROOT, 'node_modules', packageInfo.specifier);
  const targetRoot = packageInfo.scoped
    ? path.join(STRUDEL_ROOT, packageInfo.key)
    : path.join(VENDOR_ROOT, packageInfo.key);

  await requireFile(path.join(sourceRoot, 'package.json'));
  await requireFile(path.join(sourceRoot, packageInfo.entry));
  await requireFile(path.join(sourceRoot, 'LICENSE'));

  await mkdir(targetRoot, { recursive: true });
  await cp(path.join(sourceRoot, 'dist'), path.join(targetRoot, 'dist'), {
    recursive: true,
    force: true,
  });
  await cp(path.join(sourceRoot, 'package.json'), path.join(targetRoot, 'package.json'), { force: true });
  await cp(path.join(sourceRoot, 'LICENSE'), path.join(targetRoot, 'LICENSE'), { force: true });

  if (packageInfo.scoped) {
    const shim = `export * from './${packageInfo.key}/${packageInfo.entry}';\n`;
    await writeFile(path.join(STRUDEL_ROOT, `${packageInfo.key}.js`), shim, 'utf8');
  }
}

await mkdir(STRUDEL_ROOT, { recursive: true });
for (const packageInfo of PACKAGES) {
  await vendorPackage(packageInfo);
}

console.log(`Vendored Strudel and Hydra packages into ${path.relative(HELPER_ROOT, VENDOR_ROOT)}`);
