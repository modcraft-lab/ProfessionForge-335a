// Extracts exact Disenchant loot tables and item -> DisenchantID mappings from AzerothCore SQL.
import { readTable } from './sql.mjs';

const LOOT = ['Entry', 'Item', 'Reference', 'Chance', 'GroupId', 'MinCount', 'MaxCount'];

function round(x, digits = 4) {
  const m = 10 ** digits;
  return Math.round(x * m) / m;
}

// Evaluates disenchant_loot_template groups using AzerothCore loot rules:
// within GroupId > 0, explicit Chance rows take their percentage and Chance == 0 rows split (100 - sum).
function buildLootMap(rows) {
  const byEntry = new Map();
  for (const r of rows) {
    if (r.Reference) continue;
    (byEntry.get(r.Entry) ?? byEntry.set(r.Entry, []).get(r.Entry)).push(r);
  }
  const out = new Map();
  const extraItems = new Set();
  for (const [entry, list] of [...byEntry.entries()].sort((a, b) => a[0] - b[0])) {
    const left = new Map(), equal = new Map();
    for (const r of list) {
      if (r.GroupId) {
        if (r.Chance) left.set(r.GroupId, (left.get(r.GroupId) ?? 100) - r.Chance);
        else equal.set(r.GroupId, (equal.get(r.GroupId) ?? 0) + 1);
      }
    }
    const entries = [];
    for (const r of list) {
      const pct = r.Chance || (r.GroupId ? Math.max(0, left.get(r.GroupId) ?? 100) / equal.get(r.GroupId) : 0);
      const prob = Math.min(1, Math.abs(pct) / 100);
      if (prob <= 0) continue;
      const min = Math.max(1, r.MinCount || 1);
      const max = Math.max(min, r.MaxCount || min);
      entries.push([r.Item, round(prob), min, max]);
      extraItems.add(r.Item);
    }
    entries.sort((a, b) => b[1] - a[1] || a[0] - b[0]);
    if (entries.length) out.set(entry, entries);
  }
  return { loot: out, extraItems };
}

export function readDisenchant(itemIds) {
  const { loot, extraItems } = buildLootMap(readTable('disenchant_loot_template', LOOT));
  const wanted = new Set(itemIds);
  const items = new Map();
  for (const row of readTable('item_template', ['entry', 'DisenchantID', 'RequiredDisenchantSkill'])) {
    if (!wanted.has(row.entry) || !row.DisenchantID || !loot.has(row.DisenchantID)) continue;
    const reqSkill = Math.max(1, row.RequiredDisenchantSkill || 1);
    items.set(row.entry, [row.DisenchantID, reqSkill]);
  }
  return { loot, items, extraItems };
}
