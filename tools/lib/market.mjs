// Extracts Enchanting scroll + Vellum mappings, crafted container loot yields (Icy Prism, Brilliant Glass, Tarot),
// and complete forward Milling / Prospecting / Shatter yield tables from Spell.dbc + AzerothCore SQL.
import { openLocale } from './client.mjs';
import { Dbc } from './dbc.mjs';
import { readTable } from './sql.mjs';

const LOOT = ['Entry', 'Item', 'Reference', 'Chance', 'GroupId', 'MinCount', 'MaxCount'];
// Vellum item IDs by target equipment class (4 = Armor, 2 = Weapon) and Spell.dbc target min level (col 38: 0 / <=35 / >35).
const VELLUM = {
  4: [38682, 37602, 43145], // Armor Vellum, Armor Vellum II, Armor Vellum III
  2: [39349, 39350, 43146], // Weapon Vellum, Weapon Vellum II, Weapon Vellum III
};
const EQUIP_CLASS_COL = 68;
const TARGET_MIN_LVL_COL = 38;

function round(x, digits = 4) {
  const m = 10 ** digits;
  return Math.round(x * m) / m;
}

function buildExpectedYield(byRef) {
  return (rows) => {
    const out = new Map();
    const walk = (list, mult) => {
      const left = new Map(), equal = new Map();
      for (const r of list) {
        if (r.GroupId) {
          if (r.Chance) left.set(r.GroupId, (left.get(r.GroupId) ?? 100) - r.Chance);
          else equal.set(r.GroupId, (equal.get(r.GroupId) ?? 0) + 1);
        }
      }
      for (const r of list) {
        const pct = r.Chance || (r.GroupId ? Math.max(0, left.get(r.GroupId) ?? 100) / equal.get(r.GroupId) : 0);
        const p = Math.min(1, Math.abs(pct) / 100);
        if (p <= 0) continue;
        if (r.Reference) {
          walk(byRef.get(Math.abs(r.Reference)) ?? [], mult * p * Math.max(1, r.MaxCount || 1));
        } else if (r.Item > 0) {
          const min = Math.max(1, r.MinCount || 1);
          const max = Math.max(min, r.MaxCount || min);
          out.set(r.Item, (out.get(r.Item) ?? 0) + mult * p * (min + max) / 2);
        }
      }
    };
    walk(rows, 1);
    return out;
  };
}

export function readMarket(recipes) {
  const en = openLocale('enUS');
  const spellDbc = new Dbc(en.read('DBFilesClient\\Spell.dbc')), spRow = spellDbc.index();
  const itemRows = readTable('item_template', ['entry', 'class', 'subclass', 'bonding', 'RequiredSkillRank', 'spellid_1']);
  const itemById = new Map(itemRows.map((r) => [r.entry, r]));
  const scrollBySpell = new Map();
  for (const it of itemRows) {
    if (it.spellid_1 && it.class === 0 && it.subclass === 6) scrollBySpell.set(it.spellid_1, it);
  }

  const refRows = readTable('reference_loot_template', LOOT);
  const byRef = new Map();
  for (const r of refRows) (byRef.get(r.Entry) ?? byRef.set(r.Entry, []).get(r.Entry)).push(r);
  const expectedYield = buildExpectedYield(byRef);

  const extraItems = new Set();

  // 1. Enchanting recipe -> { scrollItemId, vellumItemId }.
  const scrolls = new Map();
  for (const r of recipes) {
    if (!r.enchant) continue;
    const sc = scrollBySpell.get(r.id);
    if (!sc) continue;
    const row = spRow.get(r.id);
    if (row === undefined) continue;
    const eqClass = spellDbc.int(row, EQUIP_CLASS_COL);
    const tierList = VELLUM[eqClass];
    if (!tierList) continue;
    const minLvl = spellDbc.int(row, TARGET_MIN_LVL_COL);
    const tier = minLvl > 35 ? 2 : minLvl > 0 ? 1 : 0;
    const vellum = tierList[tier];
    scrolls.set(r.id, [sc.entry, vellum]);
    extraItems.add(sc.entry);
    extraItems.add(vellum);
  }

  // 2. Crafted container items that open into loot (e.g. Icy Prism, Brilliant Glass, Darkmoon Tarot).
  const itemLootByEntry = new Map();
  for (const r of readTable('item_loot_template', LOOT)) {
    (itemLootByEntry.get(r.Entry) ?? itemLootByEntry.set(r.Entry, []).get(r.Entry)).push(r);
  }
  const containers = new Map();
  for (const r of recipes) {
    if (r.enchant || !r.item || containers.has(r.item)) continue;
    const rows = itemLootByEntry.get(r.item);
    if (!rows) continue;
    const drops = [];
    for (const [outId, avg] of expectedYield(rows)) {
      if (avg < 0.001 || !itemById.has(outId)) continue;
      drops.push([outId, round(avg)]);
      extraItems.add(outId);
    }
    drops.sort((a, b) => b[1] - a[1] || a[0] - b[0]);
    if (drops.length) containers.set(r.item, drops);
  }

  // 3. Complete forward Milling & Prospecting tables: [srcItem] = { reqSkill, { { outItem, avgPer5 }, ... } }.
  const buildProcess = (table) => {
    const bySrc = new Map();
    for (const r of readTable(table, LOOT)) {
      (bySrc.get(r.Entry) ?? bySrc.set(r.Entry, []).get(r.Entry)).push(r);
    }
    const out = new Map();
    for (const [src, rows] of [...bySrc.entries()].sort((a, b) => a[0] - b[0])) {
      if (!itemById.has(src)) continue;
      const req = Math.max(1, itemById.get(src)?.RequiredSkillRank || 1);
      const drops = [];
      for (const [prod, avg] of expectedYield(rows)) {
        if (avg < 0.005 || !itemById.has(prod)) continue;
        drops.push([prod, round(avg)]);
        extraItems.add(prod);
      }
      drops.sort((a, b) => b[1] - a[1] || a[0] - b[0]);
      if (drops.length) {
        out.set(src, { req, out: drops });
        extraItems.add(src);
      }
    }
    return out;
  };
  const prosp = buildProcess('prospecting_loot_template');
  const mill = buildProcess('milling_loot_template');

  // 4. Complete forward single-reagent Shatter spells (e.g. Abyssal Shatter).
  const spLootByEntry = new Map();
  for (const r of readTable('spell_loot_template', LOOT)) {
    (spLootByEntry.get(r.Entry) ?? spLootByEntry.set(r.Entry, []).get(r.Entry)).push(r);
  }
  const shatter = new Map();
  for (const r of recipes) {
    if (r.item || r.enchant || r.cooldown || r.reagents.length !== 1) continue;
    const rows = spLootByEntry.get(r.id);
    if (!rows) continue;
    const [src, count] = r.reagents[0];
    const drops = [];
    for (const [prod, avg] of expectedYield(rows)) {
      if (avg < 0.005 || !itemById.has(prod)) continue;
      drops.push([prod, round(avg)]);
      extraItems.add(prod);
    }
    drops.sort((a, b) => b[1] - a[1] || a[0] - b[0]);
    if (drops.length) {
      shatter.set(r.id, { src, count, out: drops });
      extraItems.add(src);
    }
  }

  en.close();
  return { scrolls, containers, processes: { prosp, mill, shatter }, extraItems };
}
