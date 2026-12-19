// The one command to run before finishing any session: node tools/check.mjs
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { ADDON } from './rules.mjs';
import { lintAddon } from './lib/lint_addon.mjs';
import { lintDocs } from './lib/lint_docs.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const found = [];
const addon = lintAddon(path.join(root, ADDON), (x) => found.push({ ...x, file: `${ADDON}/${x.file}` }));
const docs = lintDocs(root, (x) => found.push(x), addon.version);

for (const x of found) console.log(`${x.level.toUpperCase()} ${x.file}:${x.line} [${x.rule}] ${x.msg}`);
const errors = found.filter((x) => x.level === 'error').length;
console.log(`Lua files: ${addon.files}${addon.files ? '' : ' (no addon code yet)'}, sessions: ${docs.sessions}, errors: ${errors}, warnings: ${found.length - errors}`);
process.exitCode = errors ? 1 : 0;
