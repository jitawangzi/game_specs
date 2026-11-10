// Preparation-only measurement; no test subprocesses or assertions are removed.
import { cp, mkdtemp, rm, readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { pathToFileURL } from 'node:url';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';
const source = process.argv[2];
const { copyRuntime } = await import(pathToFileURL(join(source, 'scripts/tests/fixtures/runtime-copy.mjs')));
const rows = [];
async function inventory(root, relative = '') {
  const files = {};
  for (const e of await readdir(join(root, relative), { withFileTypes: true })) {
    const p = join(relative, e.name);
    if (e.isDirectory()) Object.assign(files, await inventory(root, p));
    else { const bytes = await readFile(join(root, p)); files[p] = { bytes: bytes.length, hash: createHash('sha256').update(bytes).digest('hex') }; }
  }
  return files;
}
for (let round = 0; round < 5; round++) {
  const root = await mkdtemp(join(tmpdir(), 'sop-preparation-measure-'));
  const records = {};
  try {
    for (const mode of round % 2 ? ['optimized', 'original'] : ['original', 'optimized']) {
      const destination = join(root, mode), start = performance.now();
      if (mode === 'original') for (const dir of ['scripts', 'schemas', 'config']) await cp(join(source, dir), join(destination, dir), { recursive: true });
      else await copyRuntime(source, destination);
      const elapsedMs = performance.now() - start;
      const files = await inventory(destination);
      records[mode] = files;
      rows.push({ round, mode, elapsedMs, files: Object.keys(files).length, bytes: Object.values(files).reduce((n, f) => n + f.bytes, 0) });
    }
    const runtime = Object.fromEntries(Object.entries(records.original).filter(([p]) => !p.startsWith(join('scripts', 'tests') + (process.platform === 'win32' ? '\\' : '/'))));
    assert.deepEqual(records.optimized, runtime, 'Runtime bytes differ');
  } finally { await rm(root, { recursive: true, force: true }); }
}
console.log(JSON.stringify({ scope: 'preparation-only; same current source; alternating order; runtime byte comparison passed', rows }, null, 2));
