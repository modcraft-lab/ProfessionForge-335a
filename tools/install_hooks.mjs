// Installs or removes the local Git pre-commit privacy guard (docs/SECURITY.md).
// Usage: node tools/install_hooks.mjs [--uninstall]
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const hookPath = path.join(root, '.git', 'hooks', 'pre-commit');
const MARKER = '# ProfessionForge privacy pre-commit guard';
const SCRIPT = `#!/bin/sh
${MARKER}
node tools/check.mjs --privacy
`;

if (!fs.existsSync(path.join(root, '.git'))) {
  console.error('Not a git repository.');
  process.exit(1);
}

if (process.argv.includes('--uninstall')) {
  if (fs.existsSync(hookPath) && fs.readFileSync(hookPath, 'utf8').includes(MARKER)) {
    fs.unlinkSync(hookPath);
    console.log('Removed pre-commit privacy hook.');
  } else {
    console.log('No ProfessionForge pre-commit hook installed.');
  }
} else {
  fs.mkdirSync(path.dirname(hookPath), { recursive: true });
  fs.writeFileSync(hookPath, SCRIPT, { mode: 0o755 });
  console.log(`Installed pre-commit privacy hook at ${path.relative(root, hookPath)}`);
}
