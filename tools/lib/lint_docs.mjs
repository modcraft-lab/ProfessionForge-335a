// Checks the documentation: required files, links, the session journal, and version consistency.
import fs from 'node:fs';
import path from 'node:path';
import * as R from '../rules.mjs';

export function lintDocs(root, report, tocVersion) {
  const read = (f) => fs.readFileSync(path.join(root, f), 'utf8');
  const add = (rule, file, msg, line = 1) => report({ level: 'error', rule, file, line, msg });

  const missing = R.REQUIRED_DOCS.filter((f) => !fs.existsSync(path.join(root, f)));
  missing.forEach((f) => add('docs', f, 'required document is missing'));

  const sessionDir = path.join(root, 'docs/sessions');
  const sessions = fs.existsSync(sessionDir) ? fs.readdirSync(sessionDir).filter((f) => f.endsWith('.md') && f !== 'TEMPLATE.md').sort() : [];
  for (const s of sessions) {
    const file = `docs/sessions/${s}`;
    if (!/^\d{4}-\d{2}-\d{2}-\d{2}-[a-z0-9-]+\.md$/.test(s)) add('session', file, 'name must be YYYY-MM-DD-NN-topic.md');
    const text = read(file);
    for (const h of R.SESSION_SECTIONS) if (!new RegExp(`^## ${h}\\s*$`, 'm').test(text)) add('session', file, `section "## ${h}" is missing`);
  }
  if (!missing.includes('docs/STATUS.md') && sessions.length && !read('docs/STATUS.md').includes(`sessions/${sessions.at(-1)}`)) {
    add('session', 'docs/STATUS.md', `must link to the latest session: sessions/${sessions.at(-1)}`);
  }

  const docs = [...new Set([...R.REQUIRED_DOCS.filter((f) => !missing.includes(f)), ...sessions.map((s) => `docs/sessions/${s}`)])];
  for (const f of docs) {
    read(f).split(/\r?\n/).forEach((line, i) => {
      for (const m of line.matchAll(/\]\((?!https?:|#|mailto:)([^)#\s]+)(?:#[^)]*)?\)/g)) {
        if (!fs.existsSync(path.join(root, path.dirname(f), decodeURI(m[1])))) add('doc-link', f, `broken link: ${m[1]}`, i + 1);
      }
    });
  }

  if (tocVersion && !missing.includes('CHANGELOG.md') && !read('CHANGELOG.md').includes(`## [${tocVersion}]`)) {
    add('version', 'CHANGELOG.md', `no section for version ${tocVersion} from the .toc`);
  }
  return { sessions: sessions.length };
}
