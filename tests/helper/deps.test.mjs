/**
 * Deterministic checks for helper dependency pin consistency.
 *
 * Verifies that optional runtime dependencies in `runtime-helper/package.json`
 * are exact versions matching `runtime-helper/package-lock.json`, so `npm
 * install` and `npm ci` resolve the same audited packages (R-129).
 * No install, network or browser is involved.
 *
 * @module tests.helper.deps
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const pkg = JSON.parse(readFileSync(new URL('../../runtime-helper/package.json', import.meta.url), 'utf8'));
const lock = JSON.parse(readFileSync(new URL('../../runtime-helper/package-lock.json', import.meta.url), 'utf8'));

export default [
  {
    name: 'optional runtime dependencies are exact-pinned to the lockfile',
    fn() {
      const optional = pkg.optionalDependencies || {};
      assert.ok(Object.keys(optional).length > 0, 'optional dependencies exist');
      for (const [name, spec] of Object.entries(optional)) {
        assert.match(spec, /^\d+\.\d+\.\d+$/, `${name} uses an exact pin`);
        const locked = lock.packages?.[`node_modules/${name}`];
        assert.ok(locked, `${name} is in package-lock.json`);
        assert.equal(locked.version, spec, `${name} matches the lockfile version`);
        assert.equal(typeof locked.integrity, 'string', `${name} has integrity metadata`);
      }
      assert.equal(optional['playwright-core'], '1.65.1', 'playwright-core is pinned exactly');
      assert.deepEqual(lock.packages?.['']?.optionalDependencies, optional,
        'lockfile root declares the same exact optional pins as package.json');
    },
  },
];
