// Privacy and security scanner for tracked repository files (docs/SECURITY.md).
// Never stores personal data in source code: local machine indicators are discovered dynamically at runtime.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

const BINARY_EXT = new Set([
  '.png', '.jpg', '.jpeg', '.gif', '.webp', '.tga', '.blp', '.ico',
  '.woff', '.woff2', '.ttf', '.otf', '.zip', '.7z', '.exe', '.dll', '.mpq', '.wdb',
]);
const SKIP_PREFIXES = ['tools/vendor/', 'tools/sources/', 'node_modules/', '.git/'];
const SKIP_EXACT = new Set(['tools/local.json']);
const GENERIC_USERS = new Set(['root', 'user', 'admin', 'administrator', 'runner', 'ubuntu', 'guest', 'default', 'system']);
const GENERIC_DIRS = new Set(['world of warcraft', 'wow', 'games', 'projects', 'documents', 'desktop', 'downloads', 'savedvariables', 'account']);

// Safe placeholder paths allowed in example configs and security docs.
const SAFE_DRIVE_PATH = /^[A-Za-z]:[\\/]Path[\\/]To(?:[\\/]|$)/i;
const SAFE_POSIX_USER = /^\/(?:Users|home)\/<[^>]+>/i;

const DRIVE_PATH_RE = /(?:^|[\s"'`(\[<=,;])([A-Za-z]:[\\/][^\s"'`<>|)\],;]+)/g;
const POSIX_HOME_RE = /(?:^|[\s"'`(\[<=,;])(\/(?:Users|home)\/[^\s"'`<>|)\],;]+)/g;

const SECRET_PATTERNS = [
  { re: /-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----/, label: 'private key block' },
  { re: /\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b/, label: 'GitHub token' },
  { re: /\bgithub_pat_[A-Za-z0-9_]{20,}\b/, label: 'GitHub fine-grained token' },
  { re: /\bAIza[0-9A-Za-z_-]{30,}\b/, label: 'Google API key' },
  { re: /\bsk-(?:proj-|live-|test-)?[A-Za-z0-9_-]{20,}\b/, label: 'API secret key' },
  { re: /https?:\/\/[^/\s:@]+:[^/\s:@]{4,}@/, label: 'URL with embedded password' },
];

const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const wholeWordRe = (term) => new RegExp(`(?<![A-Za-z0-9_])${esc(term)}(?![A-Za-z0-9_])`, 'i');

function listFiles(root) {
  const tracked = spawnSync('git', ['ls-files', '-z'], { cwd: root, encoding: 'utf8' });
  if (tracked.status === 0 && tracked.stdout) {
    const out = new Set(tracked.stdout.split('\0').filter(Boolean));
    const staged = spawnSync('git', ['diff', '--cached', '--name-only', '--diff-filter=ACMR', '-z'], { cwd: root, encoding: 'utf8' });
    if (staged.status === 0 && staged.stdout) {
      for (const f of staged.stdout.split('\0').filter(Boolean)) out.add(f);
    }
    return [...out].sort();
  }
  const out = [];
  const walk = (dir, rel = '') => {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const nextRel = rel ? `${rel}/${e.name}` : e.name;
      if (e.isDirectory()) {
        if (SKIP_PREFIXES.some((p) => `${nextRel}/`.startsWith(p))) continue;
        walk(path.join(dir, e.name), nextRel);
      } else out.push(nextRel);
    }
  };
  walk(root);
  return out.sort();
}

function discoverClientIdentifiers(wowDir) {
  const accounts = new Set();
  const characters = new Set();
  if (!wowDir) return { accounts, characters };
  const accRoot = path.join(wowDir, 'WTF', 'Account');
  if (!fs.existsSync(accRoot)) return { accounts, characters };
  let entries = [];
  try { entries = fs.readdirSync(accRoot, { withFileTypes: true }); } catch { return { accounts, characters }; }

  for (const e of entries) {
    if (!e.isDirectory()) continue;
    const acc = e.name;
    if (acc.length >= 4 && !GENERIC_DIRS.has(acc.toLowerCase())) accounts.add(acc);
    const svDir = path.join(accRoot, acc, 'SavedVariables');

    const adb = path.join(svDir, 'TradeSkillMaster_AuctionDB.lua');
    if (fs.existsSync(adb)) {
      try {
        const lines = fs.readFileSync(adb, 'utf8').split(/\r?\n/);
        let inPK = false;
        for (const line of lines) {
          if (line.includes('["profileKeys"]')) { inPK = true; continue; }
          if (inPK && /^\s*\},/.test(line)) { inPK = false; continue; }
          if (inPK) {
            const m = /\["([^"]+?)\s*-\s*[^"]+"\]/.exec(line);
            if (m && m[1].trim().length >= 4) characters.add(m[1].trim());
          }
        }
      } catch { /* ignore unreadable local file */ }
    }

    const pf = path.join(svDir, 'ProfessionForge.lua');
    if (fs.existsSync(pf)) {
      try {
        const text = fs.readFileSync(pf, 'utf8');
        for (const m of text.matchAll(/\["([A-Za-zА-Яа-яЁёІіЇїЄє]{4,20})"\]\s*=\s*\{\s*\r?\n\s*\["(?:items|faction|seen|mail)"\]/g)) {
          characters.add(m[1]);
        }
      } catch { /* ignore unreadable local file */ }
    }
  }
  return { accounts, characters };
}

function buildLocalChecks(root, opts) {
  const allFileChecks = [];
  const authoredOnlyChecks = [];

  let cfg = opts.localConfig;
  if (!cfg) {
    const localPath = path.join(root, 'tools', 'local.json');
    if (fs.existsSync(localPath)) {
      try { cfg = JSON.parse(fs.readFileSync(localPath, 'utf8')); } catch { cfg = {}; }
    } else cfg = {};
  }

  const addPathCheck = (rawPath, label) => {
    if (!rawPath || typeof rawPath !== 'string') return;
    const fwd = rawPath.replace(/\\/g, '/').replace(/\/+$/, '');
    const bwd = fwd.replace(/\//g, '\\');
    for (const variant of new Set([fwd, bwd])) {
      if (variant.length >= 6) allFileChecks.push({ re: new RegExp(esc(variant), 'i'), label });
    }
    const leaf = path.basename(fwd);
    if (leaf.length >= 5 && !GENERIC_DIRS.has(leaf.toLowerCase())) {
      allFileChecks.push({ re: wholeWordRe(leaf), label: `${label} folder name` });
    }
  };

  if (cfg.wow335Dir) addPathCheck(cfg.wow335Dir, 'local client path from tools/local.json');
  for (const p of cfg.protectedDirs || []) addPathCheck(p, 'protected path from tools/local.json');
  for (const term of cfg.privateTerms || []) {
    if (typeof term === 'string' && term.trim().length >= 3) {
      allFileChecks.push({ re: wholeWordRe(term.trim()), label: 'private term from tools/local.json' });
    }
  }

  const username = opts.username !== undefined ? opts.username : (!opts.skipSystem ? (() => {
    try { return os.userInfo().username; } catch { return ''; }
  })() : '');
  if (username && username.length >= 4 && !GENERIC_USERS.has(username.toLowerCase())) {
    allFileChecks.push({ re: wholeWordRe(username), label: 'local OS username' });
  }

  if (!opts.skipClientScan && cfg.wow335Dir) {
    const { accounts, characters } = discoverClientIdentifiers(cfg.wow335Dir);
    for (const acc of accounts) allFileChecks.push({ re: wholeWordRe(acc), label: 'local WoW account name from WTF/Account' });
    for (const ch of characters) authoredOnlyChecks.push({ re: wholeWordRe(ch), label: 'local WoW character name from WTF/Account' });
  }
  return { allFileChecks, authoredOnlyChecks };
}

const isGeneratedDataFile = (rel) =>
  rel.startsWith('tools/wow335/') ||
  rel.startsWith('ProfessionForge/Data/') ||
  /^ProfessionForge\/Locales\/[a-zA-Z]+_Names\.lua$/.test(rel);

export function lintPrivacy(root, report, opts = {}) {
  const add = (rule, file, line, msg) => report({ level: 'error', rule, file, line, msg });
  const files = (opts.files || listFiles(root)).map((f) => f.replace(/\\/g, '/'));
  const { allFileChecks, authoredOnlyChecks } = buildLocalChecks(root, opts);

  let scanned = 0;
  for (const rel of files) {
    if (SKIP_EXACT.has(rel) || SKIP_PREFIXES.some((p) => rel.startsWith(p))) continue;
    if (BINARY_EXT.has(path.extname(rel).toLowerCase())) continue;
    const full = path.join(root, rel);
    if (!fs.existsSync(full) || fs.statSync(full).isDirectory()) continue;

    scanned++;
    const lines = fs.readFileSync(full, 'utf8').split(/\r?\n/);
    const generated = isGeneratedDataFile(rel);

    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      const lineNo = i + 1;

      if (!generated) {
        for (const m of line.matchAll(DRIVE_PATH_RE)) {
          const hit = m[1];
          if (!SAFE_DRIVE_PATH.test(hit)) {
            add('privacy-path', rel, lineNo, 'local Windows path in tracked file; use <wow335Dir> or tools/local.json');
          }
        }
        for (const m of line.matchAll(POSIX_HOME_RE)) {
          const hit = m[1];
          if (!SAFE_POSIX_USER.test(hit)) {
            add('privacy-path', rel, lineNo, 'local home directory path in tracked file; use a generic placeholder');
          }
        }
      }

      for (const s of SECRET_PATTERNS) {
        if (s.re.test(line)) add('privacy-secret', rel, lineNo, `potential ${s.label} detected; remove from Git`);
      }

      if (!rel.startsWith('tools/wow335/')) {
        for (const c of allFileChecks) {
          if (c.re.test(line)) add('privacy-local', rel, lineNo, `matched ${c.label} (value redacted)`);
        }
      }
      if (!generated) {
        for (const c of authoredOnlyChecks) {
          if (c.re.test(line)) add('privacy-local', rel, lineNo, `matched ${c.label} (value redacted)`);
        }
      }
    }
  }
  return { scanned };
}
