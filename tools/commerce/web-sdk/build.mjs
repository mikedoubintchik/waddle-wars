import { build } from 'esbuild';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
const here = path.dirname(fileURLToPath(import.meta.url));
const outfile = process.argv[2];
if (!outfile) throw new Error('Usage: node build.mjs OUTPUT.js');
await build({ entryPoints: [path.join(here, 'entry.mjs')], bundle: true, format: 'iife',
  outfile: path.resolve(outfile), minify: true, legalComments: 'eof', target: ['es2022'] });
