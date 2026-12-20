// Read-only access to the local 3.3.5a client (path comes from WOW335_DIR or tools/local.json).
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { MpqArchive } from './mpq.mjs';

const toolsDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

export function clientDir() {
  let dir = process.env.WOW335_DIR;
  const local = path.join(toolsDir, 'local.json');
  if (!dir && fs.existsSync(local)) dir = JSON.parse(fs.readFileSync(local, 'utf8')).wow335Dir;
  if (!dir || !fs.existsSync(dir)) {
    throw new Error('3.3.5a client not found. Set WOW335_DIR or copy tools/local.example.json to tools/local.json.');
  }
  return dir;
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
