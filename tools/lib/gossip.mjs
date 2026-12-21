// Recipes taught by talking to an NPC or reading an object. The server offers such a line only to those who do not know the recipe yet,
// so a condition "does not know this spell" on a line of a gossip menu tells what is taught, and its neighbours tell what is asked for.
import fs from 'node:fs';
import { Dbc } from './dbc.mjs';
import { readTable } from './sql.mjs';

const MENU_LINE = 15;                                        // condition source: one line of a gossip menu
const SKILL = 7, QUEST_DONE = 8, ACHIEVEMENT = 17, KNOWS = 25;
const QUEST_GIVER = 2, GOOBER = 10;                          // object types with a gossip menu, in Data3 and Data19
const SIDES = { 0: 'Horde', 1: 'Alliance' };                 // Achievement.dbc, field 1; anything else is for both

// -> Map recipe -> [{ npc or object, skill, spell to know first, quest, achievement, side }]
export function readGossip(client, taughtBy) {
  const achievements = new Dbc(client.read('DBFilesClient\\Achievement.dbc')), achievementRow = achievements.index();
  const lines = new Map();
  const fields = ['SourceTypeOrReferenceId', 'SourceGroup', 'SourceEntry', 'ElseGroup', 'ConditionTypeOrReference', 'ConditionValue1', 'ConditionValue2', 'NegativeCondition'];
  for (const c of readTable('conditions', fields)) if (c.SourceTypeOrReferenceId === MENU_LINE) {
    const key = [c.SourceGroup, c.SourceEntry, c.ElseGroup].join('/');
    if (!lines.has(key)) lines.set(key, { menu: c.SourceGroup, teaches: [], needs: {} });
    const line = lines.get(key), type = c.ConditionTypeOrReference;
    if (c.NegativeCondition) { if (type === KNOWS) line.teaches.push(...taughtBy(c.ConditionValue1)); }
    else if (type === KNOWS) line.needs.spell = c.ConditionValue1;
    else if (type === SKILL) line.needs.skill = Math.max(line.needs.skill ?? 0, c.ConditionValue2);
    else if (type === QUEST_DONE) line.needs.quest = c.ConditionValue1;
    else if (type === ACHIEVEMENT) {
      line.needs.achievement = c.ConditionValue1;
      line.needs.side = SIDES[achievements.uint(achievementRow.get(c.ConditionValue1), 1)];
    }
  }

  // A menu may also have a line that only explains what is needed. It asks for less, so the most demanding lines are the ones that teach.
  const menus = new Map(), demand = ({ needs }) => (needs.skill ?? 0) + 1000 * Object.values(needs).filter(Boolean).length;
  for (const line of lines.values()) for (const recipe of line.teaches) {
    if (!menus.has(line.menu)) menus.set(line.menu, new Map());
    const recipes = menus.get(line.menu), old = recipes.get(recipe) ?? [];
    const top = old.length ? demand(old[0]) : -1;
    if (demand(line) > top) recipes.set(recipe, [line]); else if (demand(line) === top) old.push(line);
  }

  const submenus = new Map();
  for (const o of readTable('gossip_menu_option', ['MenuID', 'ActionMenuID'])) if (o.ActionMenuID > 0) {
    if (!submenus.has(o.MenuID)) submenus.set(o.MenuID, new Set());
    submenus.get(o.MenuID).add(o.ActionMenuID);
  }
  const out = new Map();
  const teach = (menu, owner, seen = new Set()) => {
    if (!menu || seen.has(menu)) return;
    seen.add(menu);
    for (const [recipe, best] of menus.get(menu) ?? []) {
      if (!out.has(recipe)) out.set(recipe, []);
      for (const { needs } of best) if (!out.get(recipe).some((o) => JSON.stringify(o) === JSON.stringify({ ...owner, ...needs }))) out.get(recipe).push({ ...owner, ...needs });
    }
    for (const next of submenus.get(menu) ?? []) teach(next, owner, seen);
  };
  const scriptOf = new Map();
  for (const c of readTable('creature_template', ['entry', 'gossip_menu_id', 'ScriptName'])) {
    teach(c.gossip_menu_id, { npc: c.entry });
    scriptOf.set(c.entry, c.ScriptName);
  }
  for (const o of readTable('gameobject_template', ['entry', 'type', 'Data3', 'Data19'])) {
    if (o.type === QUEST_GIVER) teach(o.Data3, { object: o.entry });
    if (o.type === GOOBER) teach(o.Data19, { object: o.entry });
  }
  const { about, ...scripts } = JSON.parse(fs.readFileSync(new URL('../data/scripted.json', import.meta.url), 'utf8'));
  for (const [script, { teaches }] of Object.entries(scripts)) for (const { recipe, ...needs } of teaches) {
    if (scriptOf.get(needs.npc) !== script || !taughtBy(recipe).length || out.has(recipe)) throw new Error(`scripted.json: ${recipe} does not fit the tables`);
    out.set(recipe, [needs]);
  }
  return out;
}
