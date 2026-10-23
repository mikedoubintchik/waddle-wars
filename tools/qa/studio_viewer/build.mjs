import { build } from 'esbuild';
import { mkdir, copyFile, readFile, writeFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const output = path.resolve(here, '../../../qa_shots/studio-viewer-build');
await mkdir(output, { recursive: true });
await build({ entryPoints: [path.join(here, 'viewer.mjs')], outfile: path.join(output, 'penguin-model.js'),
  bundle: true, minify: true, format: 'esm', platform: 'browser', target: ['es2022'], legalComments: 'inline' });
await copyFile(path.join(here, 'node_modules/three/LICENSE'), path.join(output, 'model-viewer-LICENSE.txt'));
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
const receipt = { schema: 1, three_version: '0.180.0', esbuild_version: '0.25.12',
  source_sha256: digest(await readFile(path.join(here, 'viewer.mjs'))),
  lock_sha256: digest(await readFile(path.join(here, 'package-lock.json'))),
  bundle_sha256: digest(await readFile(path.join(output, 'penguin-model.js'))) };
await writeFile(path.join(output, 'model-viewer-build.json'), JSON.stringify(receipt, null, 2) + '\n');
console.log(JSON.stringify({ output, ...receipt }, null, 2));
