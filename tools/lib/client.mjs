// Read-only access to the local 3.3.5a client (path comes from WOW335_DIR or tools/local.json)
// plus hard path-safety guards for local utilities (see docs/SECURITY.md).
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { MpqArchive } from './mpq.mjs';

const toolsDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

export function localConfig(baseToolsDir = toolsDir) {
  const local = path.join(baseToolsDir, 'local.json');
  if (!fs.existsSync(local)) return {};
  try { return JSON.parse(fs.readFileSync(local, 'utf8')) || {}; } catch { return {}; }
}

export function clientDir(baseToolsDir = toolsDir) {
  const cfg = localConfig(baseToolsDir);
  const dir = process.env.WOW335_DIR || cfg.wow335Dir;
  if (!dir || !fs.existsSync(dir)) {
    throw new Error('3.3.5a client not found. Set WOW335_DIR or copy tools/local.example.json to tools/local.json.');
  }
  return dir;
}

const normCmp = (p) => {
  const r = path.resolve(p);
  return process.platform === 'win32' ? r.toLowerCase() : r;
};

const isInside = (parent, child) => {
  const rel = path.relative(normCmp(parent), normCmp(child));
  return rel === '' || (!rel.startsWith('..') && !path.isAbsolute(rel));
};

// Hard barrier enforced before any utility writes inside the WoW directory (docs/SECURITY.md).
// kind: "addon" (ProfessionForge* folders only) | "savedvars" (allowed WTF SavedVariables only).
export function assertWritablePath(targetPath, opts = {}) {
  const cfg = opts.config ?? localConfig();
  const wowDir = opts.wowDir ?? process.env.WOW335_DIR ?? cfg.wow335Dir;
  if (!wowDir) throw new Error('Refusing write: wow335Dir is not configured.');

  const resolvedTarget = path.resolve(targetPath);
  const resolvedWow = path.resolve(wowDir);

  for (const pDir of cfg.protectedDirs || []) {
    if (pDir && isInside(pDir, resolvedTarget)) {
      throw new Error('Refusing write: target lies inside a protected directory (tools/local.json).');
    }
  }
  if (!isInside(resolvedWow, resolvedTarget) || normCmp(resolvedWow) === normCmp(resolvedTarget)) {
    throw new Error('Refusing write: target lies outside the configured 3.3.5a client directory.');
  }

  const rel = path.relative(resolvedWow, resolvedTarget).replace(/\\/g, '/');
  const kind = opts.kind || 'addon';
  if (kind === 'addon') {
    if (!/^Interface\/AddOns\/ProfessionForge(?:_[A-Za-z0-9-]+|Probe)?(?:\/|$)/i.test(rel)) {
      throw new Error(`Refusing write: addon utilities may only write inside Interface/AddOns/ProfessionForge* (got ${rel}).`);
    }
    return resolvedTarget;
  }
  if (kind === 'savedvars') {
    const allowed = opts.allowFiles || ['TradeSkillMaster_AuctionDB.lua', 'ProfessionForge.lua'];
    const m = /^WTF\/Account\/([^/]+)\/SavedVariables\/([^/]+)$/i.exec(rel);
    if (!m || m[1] === '.' || m[1] === '..') {
      throw new Error(`Refusing write: target is not a valid SavedVariables file path (${rel}).`);
    }
    const base = m[2].replace(/\.(tmp|bak)$/i, '');
    if (!allowed.some((f) => f.toLowerCase() === base.toLowerCase())) {
      throw new Error(`Refusing write: SavedVariables file "${m[2]}" is not on the allowlist.`);
    }
    return resolvedTarget;
  }
  throw new Error(`Refusing write: unknown write kind "${kind}".`);
}

function open(dir, names) {
  const archives = names.map((f) => path.join(dir, f)).filter((f) => fs.existsSync(f)).map((f) => new MpqArchive(f));
  if (!archives.length) throw new Error(`No archives in ${dir}`);
  return {
    archives,
    read(name) {
      for (const a of archives) if (a.hasFile(name)) return a.readFile(name);
      return null;
    },
    close() { for (const a of archives) a.close(); },
  };
}

// Stock archives only, newest patch first. Custom HD patches (patch-a, patch-x, ...) are skipped on purpose.
export function openLocale(locale) {
  const l = locale.toLowerCase();
  return open(path.join(clientDir(), 'Data', l), [`patch-${l}-3.mpq`, `patch-${l}-2.mpq`, `patch-${l}.mpq`, `locale-${l}.mpq`]);
}

// Terrain and other files shared by all languages.
export function openWorld() {
  return open(path.join(clientDir(), 'Data'), ['patch-3', 'patch-2', 'patch', 'lichking', 'expansion', 'common-2', 'common'].map((f) => `${f}.mpq`));
}

export function readExe() {
  const dir = clientDir();
  const exe = fs.readdirSync(dir).find((f) => f.toLowerCase() === 'wow.exe');
  if (!exe) throw new Error(`WoW.exe not found in ${dir}`);
  return fs.readFileSync(path.join(dir, exe));
}
