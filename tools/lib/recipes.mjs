// Extracts every profession recipe from the client tables. Used by the data generator and the survey.
import { openLocale } from './client.mjs';
import { Dbc } from './dbc.mjs';

// Skill line -> the spell that opens the profession window (its apprentice rank).
export const PROFESSIONS = { 171: 2259, 164: 2018, 333: 7411, 202: 4036, 773: 45357, 755: 25229, 165: 2108, 197: 3908, 186: 2656, 185: 2550, 129: 3273 };
export const GATHER_PROFESSIONS = { 182: 9134, 393: 8613, 356: 7620 };
const LOCALES = { enUS: 0, ruRU: 8 };
const CREATE = new Set([24, 157]), ENCHANT = new Set([53, 54, 156]);
const F = { focus: 18, cooldown: 29, equipClass: 68, equipSubclasses: 69, equipSlots: 70, categoryCooldown: 30, tool: 50, reagent: 52, reagentCount: 60, effect: 71, dieSides: 74, basePoints: 80,
  item: 107, icon: 133, name: 136, toolCategory: 222 };

export function readRecipes() {
  const clients = Object.fromEntries(Object.keys(LOCALES).map((l) => [l, openLocale(l)]));
  const table = (name) => Object.fromEntries(Object.entries(clients).map(([l, c]) => [l, new Dbc(c.read(`DBFilesClient\\${name}.dbc`))]));
  const index = (t) => Object.fromEntries(Object.entries(t).map(([l, d]) => [l, d.index()]));
  const named = (t, ids, field) => {
    const at = index(t);
    return Object.fromEntries(Object.keys(LOCALES).map((l) => [l, Object.fromEntries([...ids].sort((a, b) => a - b)
      .map((id) => [id, at[l].has(id) ? t[l].string(at[l].get(id), field + LOCALES[l]) : '']))]));
  };

  const spells = table('Spell'), spell = spells.enUS, row = spell.index();
  const ability = new Dbc(clients.enUS.read('DBFilesClient\\SkillLineAbility.dbc'));
  const icons = new Dbc(clients.enUS.read('DBFilesClient\\SpellIcon.dbc')), iconRow = icons.index();
  const displays = new Dbc(clients.enUS.read('DBFilesClient\\ItemDisplayInfo.dbc')), displayRow = displays.index();
  const iconName = (id) => (iconRow.has(id) ? icons.string(iconRow.get(id), 1).replace(/^.*\\/, '').trim() : '');

  const recipes = new Map(), rejected = [];
  for (let i = 0; i < ability.rows; i++) {
    const profession = ability.uint(i, 1), id = ability.uint(i, 2), s = row.get(id);
    if (!PROFESSIONS[profession] || s === undefined || recipes.has(id)) continue;
    const reagents = [];
    for (let k = 0; k < 8; k++) if (spell.int(s, F.reagent + k) > 0) reagents.push([spell.uint(s, F.reagent + k), spell.uint(s, F.reagentCount + k)]);
    const slot = [0, 1, 2].find((k) => CREATE.has(spell.uint(s, F.effect + k)) || ENCHANT.has(spell.uint(s, F.effect + k)));
    if (!reagents.length || slot === undefined) continue;
    const yellow = ability.uint(i, 11), grey = ability.uint(i, 10);
    if (!grey) { rejected.push({ id, name: spell.string(s, F.name), reason: 'no skill thresholds' }); continue; }
    const base = spell.int(s, F.basePoints + slot);
    const enchant = ENCHANT.has(spell.uint(s, F.effect + slot));
    recipes.set(id, {
      id, profession, yellow, grey, enchant, reagents,
      equip: { class: spell.int(s, F.equipClass), subclasses: spell.int(s, F.equipSubclasses), slots: spell.int(s, F.equipSlots) },
      item: spell.uint(s, F.item + slot),
      min: enchant ? 1 : Math.max(1, base + 1),
      max: enchant ? 1 : Math.max(1, base + spell.uint(s, F.dieSides + slot)),
      icon: iconName(spell.uint(s, F.icon)),
      focus: spell.uint(s, F.focus),
      toolItems: [0, 1].map((k) => spell.uint(s, F.tool + k)).filter(Boolean),
      tools: [0, 1].map((k) => spell.uint(s, F.toolCategory + k)).filter(Boolean),
      cooldown: Math.max(spell.uint(s, F.cooldown), spell.uint(s, F.categoryCooldown)) / 1000,
    });
  }

  const all = [...recipes.values()].sort((a, b) => a.id - b.id);
  // Words for recipe groups: item subclasses, equipment slots and the word for weapons in general.
  const subclasses = table('ItemSubClass'), classes = table('ItemClass');
  const words = Object.fromEntries(Object.entries(LOCALES).map(([l, offset]) => {
    const t = subclasses[l], subclass = {};
    for (let i = 0; i < t.rows; i++) subclass[`${t.uint(i, 0)}/${t.uint(i, 1)}`] = t.string(i, 27 + offset) || t.string(i, 10 + offset);
    const slot = Object.fromEntries([...clients[l].read('interface\\framexml\\globalstrings.lua').toString('utf8').matchAll(/^INVTYPE_(\w+) = "(.*?)"/gm)].map((m) => [m[1], m[2]]));
    return [l, { subclass, slot, weapon: classes[l].string(classes[l].index().get(2), 3 + offset) }];
  }));
  const skill = table('SkillLine'), skillRow = skill.enUS.index();
  const allProfIds = [...Object.keys(PROFESSIONS), ...Object.keys(GATHER_PROFESSIONS)].map(Number);
  const RU_SHORT_FOCUSES = {
    1: 'Наковальня', 3: 'Горн', 4: 'Очаг', 543: 'Черная кузня', 623: 'Черная наковальня',
    663: 'Алхимическая лаборатория', 883: 'Лунный колодец', 1362: 'Наковальня Ледяного грохота',
    1423: 'Алтарь Теней', 1613: 'Призрачный очаг',
  };
  const focuses = named(table('SpellFocusObject'), new Set(all.map((r) => r.focus).filter(Boolean)), 1);
  for (const [id, text] of Object.entries(RU_SHORT_FOCUSES)) {
    if (focuses.ruRU[id]) focuses.ruRU[id] = text;
  }
  const result = {
    recipes: all, rejected, words,
    gatherIcons: Object.fromEntries(Object.entries({ ...GATHER_PROFESSIONS, 186: 2575 }).map(([id, sp]) => [id, { spell: sp, icon: iconName(spell.uint(row.get(sp), F.icon)) }])),
    professions: Object.fromEntries(Object.entries(PROFESSIONS).map(([id, open]) => [id, { spell: open, icon: iconName(skill.enUS.uint(skillRow.get(Number(id)), 37)), linkable: skill.enUS.uint(skillRow.get(Number(id)), 55) === 1 }])),
    names: {
      recipes: named(spells, all.map((r) => r.id), F.name),
      professions: named(skill, allProfIds, 3),
      tools: named(table('TotemCategory'), new Set(all.flatMap((r) => r.tools)), 1),
      focuses,
    },
    displayIcon: (id) => (displayRow.has(id) ? displays.string(displayRow.get(id), 5) : ''),
  };
  Object.values(clients).forEach((c) => c.close());
  return result;
}
