// Tests of the linter itself: node --test tools/test/check.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { lintAddon } from '../lib/lint_addon.mjs';
import { lintDocs } from '../lib/lint_docs.mjs';
import { REQUIRED_DOCS, SESSION_SECTIONS } from '../rules.mjs';

const HEAD = 'local _, PF = ...\n';
const GOOD = {
  'Core/Timer.lua': HEAD + 'PF.Core = {}\nlocal f = CreateFrame("Frame")\nf:SetScript("OnUpdate", function(self) self:Hide() end)\n',
  'Core/Database.lua': HEAD + 'function PF.Core.Load()\n  ProfessionForgeDB = ProfessionForgeDB or {}\n  return ProfessionForgeDB\nend\n',
  'Core/ItemQuery.lua': HEAD + 'function PF.Core.Query(id) GameTooltip:SetHyperlink("item:" .. id) end\n',
  'Locales/ruRU.lua': HEAD + 'PF.L = {}\nlocal L = PF.L\nL["Queue"] = "Очередь"\n',
  'Data/Recipes.lua': HEAD + 'PF.Data = { [2657] = { 2840 } }\n',
  'Engine/Queue.lua': HEAD + 'PF.Engine = {}\nfunction PF.Engine.Next(q)\n  for i, x in ipairs(q) do if x.left > 0 then return i, PF.Data[x.id] end end\nend\n',
  'Game/Craft.lua': HEAD + 'PF.Game = {}\nlocal f = CreateFrame("Frame", "ProfessionForgeCraft")\nf:RegisterEvent("TRADE_SKILL_SHOW")\nfunction PF.Game.Do(i, n)\n  DoTradeSkill(i, n)\n  while true do break; end\nend\n',
  'UI/Window.lua': HEAD + 'PF.UI = {}\nlocal L = PF.L\nfunction PF.UI.Title() return L["Queue"], UnitName("player") end\n',
};
const toc = (files) => `## Interface: 30300\n## Version: 0.1.0\n## SavedVariables: ProfessionForgeDB\n## SavedVariablesPerCharacter: ProfessionForgeCharDB\n${files.map((f) => f.replace('/', '\\')).join('\n')}\n`;

function tree(files) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pf-lint-'));
  for (const [f, text] of Object.entries(files)) {
    fs.mkdirSync(path.dirname(path.join(dir, f)), { recursive: true });
    fs.writeFileSync(path.join(dir, f), text);
  }
  return dir;
}
function run(fn, files, ...args) {
  const dir = tree(files); const found = [];
  try { fn(dir, (x) => found.push(x), ...args); } finally { fs.rmSync(dir, { recursive: true, force: true }); }
  return found;
}
const addon = (change = {}, tocText) => {
  const files = { ...GOOD, ...change };
  return run(lintAddon, { ...files, 'ProfessionForge.toc': tocText ?? toc(Object.keys(files)) });
};
const rules = (found) => [...new Set(found.map((x) => x.rule))].sort();

test('a correct addon has no findings', () => assert.deepEqual(addon(), []));

const CASES = [
  ['syntax', 'UI/Window.lua', HEAD + 'PF.UI = {}\ngoto done\n'],
  ['syntax', 'UI/Window.lua', HEAD + 'PF.UI = { a = 1 | 2 }\n'],
  ['namespace', 'UI/Window.lua', 'local x = 1\nprint(x)\n'],
  ['unknown-global', 'UI/Window.lua', HEAD + 'PF.UI = C_Timer.After\n'],
  ['unknown-global', 'UI/Window.lua', HEAD + 'PF.UI = undefinedName\n'],
  ['global-write', 'UI/Window.lua', HEAD + 'PF.UI = {}\nleaked = 1\n'],
  ['modern-api', 'UI/Window.lua', HEAD + 'PF.UI = {}\nfunction PF.UI.X(f) f:SetShown(true) end\n'],
  ['layer', 'Engine/Queue.lua', HEAD + 'PF.Engine = {}\nfunction PF.Engine.X() return PF.Game.Do end\n'],
  ['layer', 'Game/Craft.lua', HEAD + 'PF.Game = {}\nfunction PF.Game.X() PF.UI.Title() end\n'],
  ['pure-layer', 'Engine/Queue.lua', HEAD + 'PF.Engine = { now = GetTime() }\n'],
  ['craft-api', 'UI/Window.lua', HEAD + 'PF.UI = {}\nfunction PF.UI.X() DoTradeSkill(1, 1) end\n'],
  ['saved-variables', 'UI/Window.lua', HEAD + 'PF.UI = ProfessionForgeDB\n'],
  ['server-query', 'UI/Window.lua', HEAD + 'PF.UI = {}\nGameTooltip:SetHyperlink("item:1")\n'],
  ['unknown-event', 'Game/Craft.lua', HEAD + 'PF.Game = CreateFrame("Frame")\nPF.Game:RegisterEvent("TRADE_SKILL_LIST_UPDATE")\n'],
  ['on-update', 'UI/Window.lua', HEAD + 'PF.UI = CreateFrame("Frame")\nPF.UI:SetScript("OnUpdate", print)\n'],
  ['frame-name', 'UI/Window.lua', HEAD + 'PF.UI = CreateFrame("Frame", "MyWindow")\n'],
  ['hardcoded-text', 'UI/Window.lua', HEAD + 'PF.UI = { "Очередь" }\n'],
  ['unknown-method', 'UI/Window.lua', HEAD + 'PF.UI = CreateFrame("Frame")\nPF.UI:SetSparkle(1)\n'],
  ['missing-translation', 'UI/Window.lua', HEAD + 'PF.UI = { PF.L["Missing"] }\n'],
  ['unused-local', 'UI/Window.lua', HEAD + 'PF.UI = {}\nlocal waste = 1\n'],
  ['encoding', 'UI/Window.lua', '\uFEFF' + HEAD + 'PF.UI = {}\n'],
  ['file-size', 'UI/Window.lua', HEAD + 'PF.UI = {}\n' + '\n'.repeat(700)],
  ['lua-limit', 'UI/Window.lua', HEAD + 'PF.UI = {}\ndo\n' + Array.from({ length: 201 }, (_, i) => `local v${i} = 1; print(v${i})`).join('\n') + '\nend\n'],
];
CASES.forEach(([rule, file, text], i) => test(`${rule} (${i + 1})`, () => assert.deepEqual(rules(addon({ [file]: text })), [rule])));

test('a suppression needs a reason', () => {
  const bad = (c) => ({ 'UI/Window.lua': HEAD + `PF.UI = CreateFrame("Frame")\n${c}\nPF.UI:SetScript("OnUpdate", print)\n` });
  assert.deepEqual(addon(bad('-- lint: allow on-update: drag, removed on mouse up')), []);
  assert.deepEqual(rules(addon(bad('-- lint: allow on-update'))), ['on-update']);
});

test('.toc: unlisted file, missing file, wrong order', () => {
  const list = Object.keys(GOOD);
  assert.deepEqual(rules(addon({}, toc(list.slice(0, -1)))), ['toc']);
  assert.deepEqual(rules(addon({}, toc([...list, 'UI/Nope.lua']))), ['toc']);
  assert.deepEqual(rules(addon({}, toc([...list].reverse()))), ['toc']);
});

test('documentation rules', () => {
  const s = 'docs/sessions/2026-01-02-01-start.md';
  const session = SESSION_SECTIONS.map((h) => `## ${h}\n`).join('\n');
  const good = { ...Object.fromEntries(REQUIRED_DOCS.map((f) => [f, 'text\n'])), [s]: session };
  good['docs/STATUS.md'] = '[last](sessions/2026-01-02-01-start.md)\n';
  good['CHANGELOG.md'] = '## [0.1.0]\n';
  assert.deepEqual(run(lintDocs, good, '0.1.0'), []);
  assert.deepEqual(rules(run(lintDocs, good, '0.2.0')), ['version']);
  assert.deepEqual(rules(run(lintDocs, { ...good, [s]: '## Мета\n' }, '0.1.0')), ['session']);
  assert.deepEqual(rules(run(lintDocs, { ...good, 'docs/STATUS.md': 'old\n' }, '0.1.0')), ['session']);
  assert.deepEqual(rules(run(lintDocs, { ...good, 'README.md': '[x](nope.md)\n' }, '0.1.0')), ['doc-link']);
  const { 'docs/UI.md': _, ...without } = good;
  assert.deepEqual(rules(run(lintDocs, without, '0.1.0')), ['docs']);
});
