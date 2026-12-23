// Checks the addon source tree: Lua 5.1 syntax, real 3.3.5a names, layer rules, .toc, localization.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseLua, analyze, callArgs } from './lua.mjs';
import * as R from '../rules.mjs';

const listDir = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'wow335');
const names = (f) => fs.readFileSync(path.join(listDir, f), 'utf8').split(/\r?\n/).filter(Boolean);
const EVENTS = new Set(names('events.txt'));
const KNOWN = new Set([...names('api.txt'), ...names('framexml.txt'), ...names('globalstrings.txt'), ...R.WOW_STD, ...R.SAVED_VARIABLES]);
const METHODS = new Set([...names('methods.txt'), ...R.STRING_METHODS]);
const PURE = new Set(R.LUA_STD);
const CYRILLIC = /[\xD0-\xD3][\x80-\xBF]/;

export function walkFiles(dir, base = dir) {
  if (!fs.existsSync(dir)) return [];
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = path.join(dir, e.name);
    return e.isDirectory() ? walkFiles(p, base) : [path.relative(base, p).replace(/\\/g, '/')];
  });
}

const layerOf = (rel) => (rel.includes('/') ? rel.split('/')[0] : null);

function lintFile(rel, text, report, keys) {
  const layer = layerOf(rel);
  const lines = text.split(/\r?\n/);
  const generated = layer === 'Data' || layer === 'Locales';
  // "-- lint: allow <rule>: <reason>" on the same line or the line above. The reason is required.
  const allowed = (rule, line) => [line, line - 1].some((n) => {
    const m = /--\s*lint:\s*allow\s+([\w-]+)\s*:\s*\S/.exec(lines[n - 1] ?? '');
    return m && m[1] === rule;
  });
  const add = (rule, loc, msg, level = 'error') => {
    const line = loc?.start?.line ?? 1;
    if (!allowed(rule, line)) report({ level, rule, file: rel, line, msg });
  };

  if (!R.LAYERS[layer]) { add('layer', null, `file must be in one of: ${R.LAYER_ORDER.join(', ')}`); return; }
  if (text.startsWith('\xEF\xBB\xBF')) add('encoding', null, 'save as UTF-8 without BOM: Lua 5.1 fails on the BOM');
  if (!generated && lines.length > R.LIMITS.fileLines) add('file-size', null, `${lines.length} lines, limit ${R.LIMITS.fileLines}: split the file by task`);

  let chunk;
  try { chunk = parseLua(text.replace(/^\xEF\xBB\xBF/, '')); } catch (e) {
    add('syntax', { start: { line: e.line ?? 1 } }, e.message.replace(/^\[[\d:]+\]\s*/, ''));
    return;
  }

  const first = chunk.body.find((s) => s.type === 'LocalStatement' && s.init.length === 1 && s.init[0].type === 'VarargLiteral');
  if (first?.variables[1]?.name !== R.NS) add('namespace', null, `the file must start with: local _, ${R.NS} = ...`);

  const confined = (id) => {
    for (const c of R.CONFINED) if (c.name.test(id.name) && !c.where.test(rel)) add(c.rule, id.loc, `${id.name}: ${c.why}`);
  };
  const modern = (id) => { if (Object.hasOwn(R.MODERN, id.name)) add('modern-api', id.loc, `${id.name} does not exist in 3.3.5a; use ${R.MODERN[id.name]}`); };

  analyze(chunk, {
    read(id) {
      confined(id);
      if (R.PURE_LAYERS.includes(layer)) {
        if (!PURE.has(id.name)) add('pure-layer', id.loc, `${id.name}: ${layer}/ may use only the Lua 5.1 standard library`);
      } else if (!KNOWN.has(id.name)) add('unknown-global', id.loc, `${id.name} is not a local and not a 3.3.5a global`);
    },
    write(id) {
      confined(id);
      if (R.SAVED_VARIABLES.includes(id.name)) return;
      if (!R.ALLOWED_GLOBAL_WRITES.some((r) => r.test(id.name))) add('global-write', id.loc, `${id.name} is written to the global table; make it local`);
    },
    unused(x) {
      if (x.name === '_' || x.name === 'self' || x.name === R.NS || x.kind === 'param' || x.kind === 'loop') return;
      add('unused-local', x.loc, `${x.name} is never read`, 'warning');
    },
    fnEnd(fn) {
      const loc = fn.node.loc;
      if (fn.constants.size > R.LIMITS.constants) add('lua-limit', loc, `${fn.constants.size} constants in one function, limit ${R.LIMITS.constants}`);
      if (fn.maxLocals > R.LIMITS.locals) add('lua-limit', loc, `${fn.maxLocals} active locals, limit ${R.LIMITS.locals}`);
      if (fn.upvalues.size > R.LIMITS.upvalues) add('lua-limit', loc, `${fn.upvalues.size} upvalues, limit ${R.LIMITS.upvalues}`);
    },
    node(n) {
      const made = n.type === 'FunctionDeclaration' ? [n.identifier] : n.type === 'AssignmentStatement' ? n.variables : [];
      made.forEach((x) => { if (x?.type === 'MemberExpression') keys.ownMethods.add(x.identifier.name); });
      if (n.type === 'CallExpression' && n.base.indexer === ':' && !Object.hasOwn(R.MODERN, n.base.identifier.name)) {
        keys.methods.push({ name: n.base.identifier.name, loc: n.base.identifier.loc, add });
      }
      if (n.type === 'StringLiteral' && layer !== 'Locales' && layer !== 'Data') {
        keys.literals.add(n.value);
        if (CYRILLIC.test(n.value ?? '')) add('hardcoded-text', n.loc, 'translated text belongs in Locales/');
      }
      if (n.type === 'MemberExpression') {
        modern(n.identifier);
        if (n.base.type === 'Identifier' && n.base.name === R.NS) {
          const name = n.identifier.name;
          const target = R.LAYER_ALIASES[name] ?? name;
          if (!R.LAYERS[target]) add('namespace', n.loc, `${R.NS}.${name}: only ${R.LAYER_ORDER.join(', ')} and L live on ${R.NS}`);
          else if (!R.LAYERS[layer].includes(target)) add('layer', n.loc, `${layer}/ must not use ${R.NS}.${name}; allowed: ${R.LAYERS[layer].join(', ')}`);
        }
      }
      if (n.type === 'IndexExpression' && n.index.type === 'StringLiteral') {
        const b = n.base;
        const isL = (b.type === 'Identifier' && b.name === 'L') || (b.type === 'MemberExpression' && b.identifier.name === 'L' && b.base.name === R.NS);
        if (isL && layer !== 'Locales') keys.used.push({ key: n.index.value, rel, loc: n.loc, add });
      }
      if (/CallExpression$/.test(n.type)) {
        const args = callArgs(n);
        const method = n.base.type === 'MemberExpression' ? n.base.identifier.name : null;
        for (const c of R.CONFINED_METHODS) if (method === c.name && !c.where.test(rel)) add(c.rule, n.loc, `${c.name}: ${c.why}`);
        if (method === 'RegisterEvent' && args[0]?.type === 'StringLiteral' && !EVENTS.has(args[0].value)) {
          add('unknown-event', n.loc, `${args[0].value} is not a 3.3.5a event`);
        }
        if ((method === 'SetScript' || method === 'HookScript') && args[0]?.value === 'OnUpdate' && args[1]?.type !== 'NilLiteral' && !R.ONUPDATE_FILES.test(rel)) {
          add('on-update', n.loc, 'OnUpdate runs every frame; use PF.Core.Timer');
        }
        if (n.base.type === 'Identifier' && n.base.name === 'CreateFrame' && args[1]?.type === 'StringLiteral' && !args[1].value.startsWith(R.ADDON)) {
          add('frame-name', n.loc, `global frame name "${args[1].value}" must start with ${R.ADDON}`);
        }
      }
    },
  });

  if (layer === 'Locales') {
    const locale = /(?:^|\/)([a-z]{2}[A-Z]{2})/.exec(rel)?.[1];
    if (locale) {
      const set = (keys.defined[locale] ??= new Set());
      const locs = (keys.definedLocs[locale] ??= new Map());
      analyze(chunk, { node(n) {
        if (n.type === 'TableKey' && n.key.type === 'StringLiteral') {
          set.add(n.key.value);
          locs.set(n.key.value, { loc: n.loc, add });
        }
        if (n.type === 'AssignmentStatement') n.variables.forEach((x) => {
          if (x.type === 'IndexExpression' && x.index.type === 'StringLiteral') {
            set.add(x.index.value);
            locs.set(x.index.value, { loc: x.loc, add });
          }
        });
      } });
    }
  }
}

function lintToc(root, files, report) {
  const toc = `${R.ADDON}.toc`;
  const add = (line, msg) => report({ level: 'error', rule: 'toc', file: toc, line, msg });
  if (!fs.existsSync(path.join(root, toc))) { add(1, 'file not found'); return null; }
  const lines = fs.readFileSync(path.join(root, toc), 'utf8').split(/\r?\n/);
  const meta = (k) => lines.map((l) => new RegExp(`^##\\s*${k}:\\s*(.*?)\\s*$`).exec(l)?.[1]).find(Boolean);
  if (meta('Interface') !== '30300') add(1, '## Interface must be 30300');
  if (!/^\d+\.\d+\.\d+$/.test(meta('Version') ?? '')) add(1, '## Version must be X.Y.Z');
  const saved = [meta('SavedVariables'), meta('SavedVariablesPerCharacter')].filter(Boolean).join(',').split(/\s*,\s*/).filter(Boolean);
  if (saved.sort().join() !== [...R.SAVED_VARIABLES].sort().join()) add(1, `SavedVariables must be exactly: ${R.SAVED_VARIABLES.join(', ')}`);

  const listed = new Set(); let last = 0;
  lines.forEach((raw, i) => {
    const f = raw.trim().replace(/\\/g, '/');
    if (!f || f.startsWith('#')) return;
    if (listed.has(f)) add(i + 1, `${f} is listed twice`);
    listed.add(f);
    if (!files.includes(f)) { add(i + 1, `${f} does not exist (check the letter case)`); return; }
    const rank = R.LAYER_ORDER.indexOf(layerOf(f));
    if (rank >= 0 && rank < last) add(i + 1, `${f} loads after a later layer; order: ${R.LAYER_ORDER.join(' -> ')}`);
    last = Math.max(last, rank);
  });
  files.filter((f) => f.endsWith('.lua') && !listed.has(f)).forEach((f) => add(1, `${f} is not listed, so the game never loads it`));
  return meta('Version');
}

export function lintAddon(root, report, opts = {}) {
  const files = walkFiles(root);
  if (!files.length) return { files: 0, version: null };
  const lua = files.filter((f) => f.endsWith('.lua'));
  const keys = { used: [], defined: {}, definedLocs: {}, literals: new Set(), methods: [], ownMethods: new Set() };
  for (const f of lua) lintFile(f, fs.readFileSync(path.join(root, f), 'latin1'), report, keys);
  for (const m of keys.methods) {
    if (!METHODS.has(m.name) && !keys.ownMethods.has(m.name)) m.add('unknown-method', m.loc, `:${m.name}() is not a 3.3.5a widget method and is not defined in the addon`);
  }
  for (const [locale, set] of Object.entries(keys.defined)) {
    if (locale === 'enUS') continue; // English text is the key itself
    for (const u of keys.used) if (!set.has(u.key)) u.add('missing-translation', u.loc, `no ${locale} text for "${u.key}"`);
    if (opts.checkUnusedTranslations !== false && set.size > 1) {
      for (const [k, info] of keys.definedLocs[locale] ?? []) {
        if (!keys.literals.has(k)) info.add('unused-translation', info.loc, `${locale} key "${k}" is not used anywhere`, 'warning');
      }
    }
  }
  return { files: lua.length, version: lintToc(root, files, report) };
}
