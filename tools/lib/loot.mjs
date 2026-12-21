// Finds which loot lists drop the wanted items and how often, following references between the AzerothCore loot tables.

// rows of one loot list -> Map(item -> chance 0..1). Rows of a group exclude each other; a zero chance shares what is left.
function chances(rows, wanted, reference) {
  const out = new Map();
  const add = (item, p) => { if (p > 0) out.set(item, 1 - (1 - (out.get(item) ?? 0)) * (1 - p)); };
  const left = new Map(), equal = new Map();
  for (const r of rows) if (r.GroupId) {
    if (r.Chance) left.set(r.GroupId, (left.get(r.GroupId) ?? 100) - r.Chance);
    else equal.set(r.GroupId, (equal.get(r.GroupId) ?? 0) + 1);
  }
  for (const r of rows) {
    const p = Math.min(1, Math.abs(r.Chance || (r.GroupId ? Math.max(0, left.get(r.GroupId) ?? 100) / equal.get(r.GroupId) : 0)) / 100);
    if (!r.Reference) { if (wanted.has(r.Item)) add(r.Item, p); continue; }
    for (const [item, q] of reference(Math.abs(r.Reference))) add(item, p * (1 - (1 - q) ** Math.max(1, r.MaxCount)));
  }
  return out;
}

const byEntry = (rows) => {
  const out = new Map();
  for (const r of rows) if (out.has(r.Entry)) out.get(r.Entry).push(r); else out.set(r.Entry, [r]);
  return out;
};

// Returns a function: rows of a loot table -> Map(entry -> Map(item -> chance)), only entries that drop a wanted item.
export function lootFinder(referenceRows, wanted) {
  const lists = byEntry(referenceRows), memo = new Map();
  const reference = (id) => {
    if (!memo.has(id)) {
      memo.set(id, new Map()); // a list that refers to itself adds nothing
      memo.set(id, chances(lists.get(id) ?? [], wanted, reference));
    }
    return memo.get(id);
  };
  return (rows) => new Map([...byEntry(rows)].map(([entry, list]) => [entry, chances(list, wanted, reference)]).filter(([, items]) => items.size));
}
