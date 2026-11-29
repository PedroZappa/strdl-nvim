import { access, cp, mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HELPER_ROOT = path.dirname(fileURLToPath(import.meta.url));
const VENDOR_ROOT = path.join(HELPER_ROOT, 'public', 'vendor', '@strudel');

const PACKAGES = [
  { key: 'web', specifier: '@strudel/web', entry: 'dist/index.mjs' },
  { key: 'repl', specifier: '@strudel/repl', entry: 'dist/index.mjs' },
  { key: 'draw', specifier: '@strudel/draw', entry: 'dist/index.mjs' },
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
  const targetRoot = path.join(VENDOR_ROOT, packageInfo.key);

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

  const shim = `export * from './${packageInfo.key}/${packageInfo.entry}';\n`;
  await writeFile(path.join(VENDOR_ROOT, `${packageInfo.key}.js`), shim, 'utf8');
}

await mkdir(VENDOR_ROOT, { recursive: true });
for (const packageInfo of PACKAGES) {
  await vendorPackage(packageInfo);
}

console.log(`Vendored Strudel packages into ${path.relative(HELPER_ROOT, VENDOR_ROOT)}`);
