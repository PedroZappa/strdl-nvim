import { access, cp, mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HELPER_ROOT = path.dirname(fileURLToPath(import.meta.url));
const VENDOR_ROOT = path.join(HELPER_ROOT, 'public', 'vendor');
const STRUDEL_ROOT = path.join(VENDOR_ROOT, '@strudel');

const PACKAGES = [
  { key: 'web', specifier: '@strudel/web', entry: 'dist/index.mjs', scoped: true },
  { key: 'repl', specifier: '@strudel/repl', entry: 'dist/index.mjs', scoped: true },
  { key: 'reference', specifier: '@strudel/reference', entry: 'dist/index.mjs', scoped: true },
  { key: 'draw', specifier: '@strudel/draw', entry: 'dist/index.mjs', scoped: true },
  { key: 'hydra', specifier: '@strudel/hydra', entry: 'dist/index.mjs', scoped: true },
  { key: 'hydra-synth', specifier: 'hydra-synth', entry: 'dist/hydra-synth.js', scoped: false },
];

async function requireFile(file) {
  try {
    await access(file);
  } catch {
    throw new Error(`Missing ${file}. Run "npm install" in runtime-helper first.`);
  }
}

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
