// The one command to run before finishing any session: node tools/check.mjs
// Fast privacy-only mode (also used by Git pre-commit hook): node tools/check.mjs --privacy
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { ADDON } from './rules.mjs';
import { lintAddon } from './lib/lint_addon.mjs';
import { lintDocs } from './lib/lint_docs.mjs';
import { lintPrivacy } from './lib/lint_privacy.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const privacyOnly = process.argv.includes('--privacy');
const found = [];

if (privacyOnly) {
  const priv = lintPrivacy(root, (x) => found.push(x));
  const errors = found.filter((x) => x.level === 'error').length;
  for (const x of found) console.log(`${x.level.toUpperCase()} ${x.file}:${x.line} [${x.rule}] ${x.msg}`);
  console.log(`Privacy check: ${priv.scanned} files scanned, errors: ${errors}`);
  process.exitCode = errors ? 1 : 0;
} else {
  const addon = lintAddon(path.join(root, ADDON), (x) => found.push({ ...x, file: `${ADDON}/${x.file}` }));
  const docs = lintDocs(root, (x) => found.push(x), addon.version);
  const priv = lintPrivacy(root, (x) => found.push(x));

  const luacheck = path.join(root, 'tools/sources/luacheck/luacheck.exe');
  let second = 'not installed (node tools/fetch_sources.mjs)';
  if (fs.existsSync(luacheck)) {
    const r = spawnSync(luacheck, ['.', '--no-color', '--codes', '-q', '--formatter', 'plain'], { cwd: root, encoding: 'utf8' });
    // Exit code 1 means warnings, 2 and above errors.
    for (const line of r.stdout.split(/\r?\n/).filter(Boolean)) found.push({ level: 'error', rule: 'luacheck', file: line, line: '', msg: '' });
    if (r.status > 1 && !r.stdout.trim()) found.push({ level: 'error', rule: 'luacheck', file: 'luacheck', line: '', msg: r.stderr.trim() });
    second = 'ok';
  }

  const errors = found.filter((x) => x.level === 'error').length;
  for (const x of found) console.log(`${x.level.toUpperCase()} ${x.file}${x.line === '' ? '' : `:${x.line}`} [${x.rule}] ${x.msg}`);
  console.log(`Lua files: ${addon.files}${addon.files ? '' : ' (no addon code yet)'}, sessions: ${docs.sessions}, privacy: ${priv.scanned} files, errors: ${errors}, warnings: ${found.length - errors}, luacheck: ${second}`);
  process.exitCode = errors ? 1 : 0;
}
