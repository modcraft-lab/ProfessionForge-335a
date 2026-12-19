// Builds tools/wow335/*.txt: the names that really exist in the 3.3.5a (12340) client.
// Source: Blizzard's own FrameXML from the client MPQs plus the string table of WoW.exe. Only names are stored.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { openLocale, readExe } from './lib/client.mjs';
import { MODERN } from './rules.mjs';
import { parseLua, analyze, callArgs } from './lib/lua.mjs';

const outDir = path.join(path.dirname(fileURLToPath(import.meta.url)), 'wow335');

// WoW.exe registers Lua functions from tables of {name pointer, code pointer}. Returns each table as a list of names.
function registrationTables(buf) {
  const pe = buf.readUInt32LE(0x3c);
  const base = buf.readUInt32LE(pe + 52);
  const first = pe + 24 + buf.readUInt16LE(pe + 20);
  const sections = [...Array(buf.readUInt16LE(pe + 6)).keys()].map((i) => {
    const o = first + i * 40;
    return { va: base + buf.readUInt32LE(o + 12), size: buf.readUInt32LE(o + 16), raw: buf.readUInt32LE(o + 20), code: (buf.readUInt32LE(o + 36) & 0x20) !== 0 };
  });
  const at = (va) => sections.find((x) => va >= x.va && va < x.va + x.size);
  const nameAt = (va) => {
    const x = at(va);
    if (!x || x.code) return null;
    const o = va - x.va + x.raw;
    const end = buf.indexOf(0, o);
    const name = end - o > 1 && end - o < 64 ? buf.toString('latin1', o, end) : '';
    return /^[A-Za-z_]\w+$/.test(name) ? name : null;
  };
  const tables = [];
  for (const x of sections.filter((q) => !q.code)) {
    for (let o = x.raw; o + 8 <= x.raw + x.size;) {
      const run = [];
      while (o + 8 <= x.raw + x.size) {
        const name = nameAt(buf.readUInt32LE(o));
        if (!name || !at(buf.readUInt32LE(o + 4))?.code) break;
        run.push(name); o += 8;
      }
      if (run.length) tables.push(run); else o += 4;
    }
  }
  return tables;
}

const client = openLocale('enUS');
const exeBuf = readExe();
const exeText = exeBuf.toString('latin1');
const exeRuns = exeText.match(/[\x20-\x7e]{3,}/g);
const exe = new Set(exeRuns);

const files = new Set();
for (const a of client.archives) {
  for (const line of a.readFile('(listfile)').toString('latin1').split(/\r?\n/)) {
    if (/^interface\\(framexml|addons\\blizzard_[^\\]+)\\.+\.(lua|xml)$/i.test(line)) files.add(line.toLowerCase());
  }
}

const declared = new Set(), strings = new Set(), reads = new Set(), events = new Set(), methodCalls = new Set();
let parsed = 0; const failed = [];
for (const name of [...files].sort()) {
  const buf = client.read(name);
  if (!buf) continue;
  const text = buf.toString('latin1').replace(/^\xEF\xBB\xBF/, '').replace(name.endsWith('.xml') ? /<!--[\s\S]*?-->/g : /^$/, '');
  const scan = (code, where) => {
    let chunk;
    try { chunk = parseLua(code); } catch (e) { failed.push(`${where}: ${e.message}`); return; }
    parsed++;
    const isStrings = /globalstrings\.lua$/.test(name);
    analyze(chunk, {
      read: (id) => reads.add(id.name),
      write: (id) => (isStrings ? strings : declared).add(id.name),
      node(n) {
        if (n.type !== 'CallExpression' || n.base.type !== 'MemberExpression') return;
        if (n.base.indexer === ':') methodCalls.add(n.base.identifier.name);
        if (n.base.identifier.name !== 'RegisterEvent') return;
        const a = callArgs(n)[0];
        if (a?.type === 'StringLiteral') events.add(a.value);
      },
    });
  };
  if (name.endsWith('.lua')) scan(text, name);
  else {
    for (const m of text.matchAll(/<(?!Attribute|Layer|Animation\b)\w+[^>]*?\bname="([A-Za-z_]\w*)"/g)) declared.add(m[1]);
    for (const m of text.matchAll(/<(On\w+|Script)(?:\s[^>]*[^>\/])?>([\s\S]*?)<\/\1>/g)) {
      const body = m[2].replace(/<!\[CDATA\[|\]\]>/g, '').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&amp;/g, '&');
      if (body.trim()) scan(`local self, event, button, elapsed, arg1, motion, down, delta, value = ...\n${body}`, name);
    }
  }
}
client.close();

// Lua aliases (wipe, tinsert, strfind, ...) come from a Lua source text embedded in WoW.exe.
const aliasEnd = exeText.indexOf('str.replace = strreplace');
const aliasText = exeText.slice(exeText.lastIndexOf('\0', aliasEnd), aliasEnd);
const aliases = [...aliasText.matchAll(/^([a-z]\w*)\s*=/gm)].map((m) => m[1]);
if (!aliases.includes('wipe')) throw new Error('Lua alias block not found in WoW.exe');

// Event names sit in one uninterrupted block of the string table.
const isEvent = (s) => /^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+$/.test(s);
const anchor = exeRuns.indexOf('UPDATE_TRADESKILL_RECAST');
for (const dir of [-1, 1]) for (let i = anchor; isEvent(exeRuns[i] ?? ''); i += dir) events.add(exeRuns[i]);

const api = new Set([...reads].filter((n) => !declared.has(n) && !strings.has(n) && exe.has(n)));
aliases.forEach((n) => api.add(n));
// A table holds either global functions or the methods of one widget. The Blizzard UI shows which:
// it mostly calls the names of a method table with a colon.
const methods = new Set(), known = new Set(api);
for (const t of registrationTables(exeBuf)) {
  const asGlobal = t.filter((n) => known.has(n)).length, asMethod = t.filter((n) => methodCalls.has(n)).length;
  if (asGlobal || asMethod) t.forEach((n) => (asMethod > asGlobal ? methods : api).add(n));
}

const notModern = Object.keys(MODERN).filter((n) => exe.has(n));
if (notModern.length) throw new Error(`rules.mjs MODERN lists names that 3.3.5a has: ${notModern.join(', ')}`);

const write = (file, set) => {
  const list = [...set].sort();
  fs.writeFileSync(path.join(outDir, file), list.join('\n') + '\n');
  console.log(`${file}: ${list.length}`);
};
fs.mkdirSync(outDir, { recursive: true });
write('api.txt', api);
write('framexml.txt', declared);
write('globalstrings.txt', strings);
write('events.txt', events);
write('methods.txt', methods);
console.log(`Lua chunks parsed: ${parsed}, failed: ${failed.length}`);
failed.slice(0, 10).forEach((f) => console.log('  ' + f));
