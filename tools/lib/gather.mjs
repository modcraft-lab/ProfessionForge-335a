// Extracts gathering sources (Mining, Herbalism, Skinning, Fishing), Milling/Prospecting yields,
// and 1-450 gathering levelling progressions from local AzerothCore SQL + client Lock.dbc / AreaTable.dbc / ADT.
import { openLocale } from './client.mjs';
import { Dbc } from './dbc.mjs';
import { openPlaces } from './places.mjs';
import { readTable } from './sql.mjs';
import { lootFinder } from './loot.mjs';

const LOCALES = { enUS: 0, ruRU: 8 };
const LOOT = ['Entry', 'Item', 'Reference', 'Chance', 'GroupId', 'MinCount', 'MaxCount'];
const CAPITAL = 0x100;
const MIN_WORLD_SPAWNS = 10;

// Selects top zones with faction fairness: guarantees up to 3 zones usable by Alliance and up to 3 usable by Horde.
function pickZones(zoneScores, zoneSide, limit = 3) {
  const ranked = [...zoneScores.entries()].filter(([, w]) => w > 0).sort((a, b) => b[1] - a[1] || a[0] - b[0]);
  const out = [], seen = new Set();
  let aCount = 0, hCount = 0;
  for (const [zone] of ranked) {
    const side = zoneSide(zone);
    const needA = side !== 'Horde' && aCount < limit;
    const needH = side !== 'Alliance' && hCount < limit;
    if (!needA && !needH) {
      if (aCount >= limit && hCount >= limit) break;
      continue;
    }
    if (!seen.has(zone)) {
      seen.add(zone);
      out.push(side ? [zone, side] : [zone]);
      if (side !== 'Horde') aCount++;
      if (side !== 'Alliance') hCount++;
    }
  }
  return out;
}

function skinSkillForLevel(lvl) {
  if (lvl <= 10) return 1;
  if (lvl <= 20) return (lvl - 10) * 10;
  return lvl * 5;
}

export function readGathering(itemIds, gatherIcons, gatherRanks, miningRanks, goodsIds = new Set(), recipes = []) {
  const wanted = new Set(itemIds);
  const reagentIds = new Set(recipes.flatMap((r) => r.reagents.map(([id]) => id)));
  const en = openLocale('enUS'), places = openPlaces();
  const lockDbc = new Dbc(en.read('DBFilesClient\\Lock.dbc'));
  const spellDbc = new Dbc(en.read('DBFilesClient\\Spell.dbc')), spellRow = spellDbc.index();
  const iecDbc = new Dbc(en.read('DBFilesClient\\ItemExtendedCost.dbc')), iecRow = iecDbc.index();
  const allItemRows = readTable('item_template', [
    'entry', 'class', 'subclass', 'bonding', 'RequiredSkill', 'RequiredSkillRank',
    'spellid_1', 'spelltrigger_1', 'spellcharges_1', 'spellcooldown_1', 'spellcategorycooldown_1',
  ]);
  const itemById = new Map(allItemRows.map((r) => [r.entry, r]));
  const skinnableIds = new Set(allItemRows
    .filter((r) => r.class === 7 && (r.subclass === 6 || r.subclass === 11))
    .map((r) => r.entry));

  // Lock.dbc: Type[k] == 2 -> LockType (2 = Herbalism, 3 = Mining), Skill[k] = required skill.
  const lockInfo = new Map();
  for (let i = 0; i < lockDbc.rows; i++) {
    const id = lockDbc.uint(i, 0);
    for (let k = 0; k < 8; k++) {
      if (lockDbc.uint(i, 1 + k) === 2) {
        const idx = lockDbc.uint(i, 9 + k), skill = lockDbc.uint(i, 17 + k);
        if (idx === 2) lockInfo.set(id, { kind: 'herb', skill });
        else if (idx === 3) lockInfo.set(id, { kind: 'mine', skill });
      }
    }
  }

  const zoneSide = (zoneId) => {
    const row = places.areaRow.get(zoneId);
    if (row === undefined) return null;
    const mask = places.areas.uint(row, 28);
    if (mask === 2) return 'Alliance';
    if (mask === 4) return 'Horde';
    return null;
  };
  const parentZone = (areaId) => {
    let id = areaId;
    while (id && !places.frames.has(id) && places.areaRow.has(id)) {
      const p = places.areas.uint(places.areaRow.get(id), 2);
      if (!p || p === id) break;
      id = p;
    }
    return places.frames.has(id) ? id : null;
  };

  const refRows = readTable('reference_loot_template', LOOT);
  const byRef = new Map();
  for (const r of refRows) { (byRef.get(r.Entry) ?? byRef.set(r.Entry, []).get(r.Entry)).push(r); }
  const find = lootFinder(refRows, wanted);

  // Expected yield per 1 cast (5 herbs/ores for Milling/Prospecting) following reference_loot_template groups.
  function expectedYield(rows) {
    const out = new Map();
    const walk = (list, mult) => {
      const left = new Map(), equal = new Map();
      for (const r of list) if (r.GroupId) {
        if (r.Chance) left.set(r.GroupId, (left.get(r.GroupId) ?? 100) - r.Chance);
        else equal.set(r.GroupId, (equal.get(r.GroupId) ?? 0) + 1);
      }
      for (const r of list) {
        const p = Math.min(1, Math.abs(r.Chance || (r.GroupId ? Math.max(0, left.get(r.GroupId) ?? 100) / equal.get(r.GroupId) : 0)) / 100);
        if (p <= 0) continue;
        if (r.Reference) {
          walk(byRef.get(Math.abs(r.Reference)) ?? [], mult * p * Math.max(1, r.MaxCount));
        } else if (wanted.has(r.Item)) {
          const avg = (Math.max(1, r.MinCount || 1) + Math.max(1, r.MaxCount || 1)) / 2;
          out.set(r.Item, (out.get(r.Item) ?? 0) + mult * p * avg);
        }
      }
    };
    walk(rows, 1);
    return out;
  }

  const gather = new Map(); // itemID -> { mine, herb, skin, fish, mill, prosp }
  const ensure = (id) => {
    if (!gather.has(id)) gather.set(id, {});
    return gather.get(id);
  };
  const usedObjects = new Map(); // objEntry -> enName
  const usedPlaces = new Set();
  const extraItems = new Set();

  // 1. Mining & Herbalism nodes (Lock.dbc + gameobject_template + gameobject_loot_template + gameobject spawns).
  const gos = readTable('gameobject_template', ['entry', 'type', 'name', 'Data0', 'Data1'])
    .filter((o) => o.type === 3 && lockInfo.has(o.Data0));
  const goLoot = find(readTable('gameobject_loot_template', LOOT));
  const goSpawns = readTable('gameobject', ['id', 'map', 'position_x', 'position_y', 'position_z']);
  const spawnsByGo = new Map();
  for (const s of goSpawns) { (spawnsByGo.get(s.id) ?? spawnsByGo.set(s.id, []).get(s.id)).push(s); }

  const nodesByKind = { mine: new Map(), herb: new Map() };
  for (const o of gos) {
    const lk = lockInfo.get(o.Data0);
    const drops = goLoot.get(o.Data1);
    if (!drops || !drops.size) continue;
    const sp = spawnsByGo.get(o.entry) ?? [];
    if (!sp.length) continue;
    const map = nodesByKind[lk.kind];
    const rec = map.get(o.name) ?? { name: o.name, entry: o.entry, bestSpawns: 0, skill: lk.skill, total: 0, zones: new Map(), items: new Map() };
    if (sp.length > rec.bestSpawns) { rec.entry = o.entry; rec.bestSpawns = sp.length; rec.skill = lk.skill; }
    for (const [it, ch] of drops) rec.items.set(it, Math.max(rec.items.get(it) ?? 0, ch));
    for (const s of sp) {
      if (places.mapType(s.map) !== 0) continue;
      const z = places.zoneAt(s.map, s.position_x, s.position_y, s.position_z);
      if (z) { rec.zones.set(z.zone, (rec.zones.get(z.zone) ?? 0) + 1); rec.total++; }
    }
    map.set(o.name, rec);
  }

  const cleanNodes = { mine: [], herb: [] };
  for (const kind of ['mine', 'herb']) {
    const list = [...nodesByKind[kind].values()].filter((r) => r.total >= MIN_WORLD_SPAWNS).sort((a, b) => a.skill - b.skill || b.total - a.total);
    cleanNodes[kind] = list;
    // Link each reagent item to its highest-chance / most abundant node of that kind.
    const itemBest = new Map();
    for (const node of list) {
      for (const [it, ch] of node.items) {
        if (ch < 0.05) continue;
        const score = ch * 1000 + Math.min(node.total, 500);
        const prev = itemBest.get(it);
        if (!prev || score > prev.score) itemBest.set(it, { node, score });
      }
    }
    for (const [it, { node }] of itemBest) {
      const zones = pickZones(node.zones, zoneSide, 3);
      if (!zones.length) continue;
      ensure(it)[kind] = { obj: node.entry, skill: Math.max(1, node.skill), zones };
      usedObjects.set(node.entry, node.name);
      for (const z of zones) usedPlaces.add(z[0]);
    }
  }

  // 2. Skinning (skinning_loot_template + creature_template + creature spawns).
  const creatures = readTable('creature_template', ['entry', 'minlevel', 'maxlevel', 'skinloot']);
  const spawns = readTable('creature', ['id1', 'map', 'position_x', 'position_y', 'position_z']);
  const spawnsByNpc = new Map();
  const zoneLevels = new Map(); // zoneId -> creature levels (also used to estimate zone fishing skill)
  for (const s of spawns) { (spawnsByNpc.get(s.id1) ?? spawnsByNpc.set(s.id1, []).get(s.id1)).push(s); }
  const skinLoot = find(readTable('skinning_loot_template', LOOT));
  const bySkin = new Map();
  for (const c of creatures) {
    const sp = spawnsByNpc.get(c.entry);
    if (!sp || !sp.length) continue;
    const zc = new Map();
    for (const s of sp) {
      if (places.mapType(s.map) !== 0) continue;
      const z = places.zoneAt(s.map, s.position_x, s.position_y, s.position_z);
      if (z) {
        zc.set(z.zone, (zc.get(z.zone) ?? 0) + 1);
        if (c.minlevel > 0 && c.maxlevel <= 80) {
          const arr = zoneLevels.get(z.zone) ?? [];
          if (arr.length < 400) arr.push(c.minlevel);
          zoneLevels.set(z.zone, arr);
        }
      }
    }
    const drops = skinLoot.get(c.skinloot);
    if (!drops || !zc.size) continue;
    for (const [item, ch] of drops) {
      if (ch < 0.005 || goodsIds.has(item) || !skinnableIds.has(item)) continue;
      const rec = bySkin.get(item) ?? { levels: [], zones: new Map() };
      for (let k = 0; k < Math.min(sp.length, 15); k++) rec.levels.push(c.minlevel, c.maxlevel);
      for (const [z, cnt] of zc) rec.zones.set(z, (rec.zones.get(z) ?? 0) + cnt * ch);
      bySkin.set(item, rec);
    }
  }
  for (const [it, rec] of bySkin) {
    rec.levels.sort((a, b) => a - b);
    const minLvl = Math.max(1, rec.levels[Math.floor(rec.levels.length * 0.1)] || 1);
    const maxLvl = Math.min(80, rec.levels[Math.floor(rec.levels.length * 0.9)] || minLvl);
    const zones = pickZones(rec.zones, zoneSide, 3);
    if (!zones.length) continue;
    ensure(it).skin = { min: minLvl, max: maxLvl, skill: skinSkillForLevel(minLvl), zones };
    for (const z of zones) usedPlaces.add(z[0]);
  }

  // 3. Fishing (fishing_loot_template + AreaTable.dbc + zone level estimate).
  const zoneFishSkill = (zoneId) => {
    const row = places.areaRow.get(zoneId);
    const frame = places.frames.get(zoneId);
    if (row === undefined || !frame) return 1;
    if (places.areas.uint(row, 4) & CAPITAL) return 1;
    const lvls = (zoneLevels.get(zoneId) ?? []).slice().sort((a, b) => a - b);
    const med = lvls.length ? lvls[Math.floor(lvls.length * 0.5)] : places.areas.int(row, 10) || 1;
    if (frame.map === 571) { // Northrend
      if (med >= 78 || zoneId === 4197 || zoneId === 210 || zoneId === 67) return 425;
      if (med >= 75) return 400;
      return 375;
    }
    if (frame.map === 530) { // Outland
      if (med >= 68) return 375;
      if (med >= 65) return 350;
      return 300;
    }
    if (med <= 12) return 1;
    if (med <= 22) return 55;
    if (med <= 32) return 130;
    if (med <= 42) return 205;
    if (med <= 52) return 255;
    return 330;
  };

  const fishLoot = find(readTable('fishing_loot_template', LOOT));
  const byFish = new Map();
  for (const [areaId, drops] of fishLoot) {
    const zone = parentZone(areaId);
    if (!zone) continue;
    const mapId = places.frames.get(zone).map;
    if (places.mapType(mapId) !== 0) continue;
    for (const [item, ch] of drops) {
      if (ch < 0.02 || goodsIds.has(item)) continue;
      const rec = byFish.get(item) ?? new Map();
      rec.set(zone, Math.max(rec.get(zone) ?? 0, ch));
      byFish.set(item, rec);
    }
  }
  for (const [it, zMap] of byFish) {
    const zones = pickZones(zMap, zoneSide, 3);
    if (!zones.length) continue;
    const skill = Math.min(...zones.map(([z]) => zoneFishSkill(z)));
    ensure(it).fish = { skill, zones };
    for (const z of zones) usedPlaces.add(z[0]);
  }

  // 4. Milling & Prospecting (exact expected yield per 5 herbs/ores + required skill rank from item_template).
  const addProcess = (table, key) => {
    const bySrc = new Map();
    for (const r of readTable(table, LOOT)) { (bySrc.get(r.Entry) ?? bySrc.set(r.Entry, []).get(r.Entry)).push(r); }
    const byOut = new Map();
    for (const [src, rows] of bySrc) {
      const reqSkill = Math.max(1, itemById.get(src)?.RequiredSkillRank || 1);
      for (const [prod, avg] of expectedYield(rows)) {
        if (avg < 0.02) continue;
        const list = byOut.get(prod) ?? [];
        list.push([src, Math.round(avg * 100) / 100, reqSkill]);
        byOut.set(prod, list);
      }
    }
    for (const [prod, list] of byOut) {
      list.sort((a, b) => b[1] - a[1] || a[0] - b[0]);
      const top = list.slice(0, 4);
      ensure(prod)[key] = top;
      for (const [src] of top) extraItems.add(src);
    }
  };
  addProcess('milling_loot_template', 'mill');
  addProcess('prospecting_loot_template', 'prosp');

  // 4b. Variable-output single-reagent breakdown spells without cooldown (e.g. Enchanting Abyssal Shatter).
  const spLootByEntry = new Map();
  for (const r of readTable('spell_loot_template', LOOT)) {
    (spLootByEntry.get(r.Entry) ?? spLootByEntry.set(r.Entry, []).get(r.Entry)).push(r);
  }
  for (const r of recipes) {
    if (r.item || r.enchant || r.cooldown || r.reagents.length !== 1) continue;
    const rows = spLootByEntry.get(r.id);
    if (!rows) continue;
    const [srcId, srcCnt] = r.reagents[0];
    for (const [prod, avg] of expectedYield(rows)) {
      if (avg < 0.02 || !reagentIds.has(prod)) continue;
      const list = ensure(prod).shatter ?? [];
      list.push([srcId, Math.round((avg / srcCnt) * 100) / 100, r.id]);
      ensure(prod).shatter = list;
      extraItems.add(srcId);
    }
  }

  // 4c. Bag-usable right-click trade-good conversions (join & split, no skill/cooldown required) from Spell.dbc.
  const conversions = new Map(); // targetItemID -> [ [srcItemID, srcCount, outCount], ... ]
  for (const it of allItemRows) {
    if (it.class !== 7 || it.bonding === 1 || it.RequiredSkill !== 0) continue;
    if (!it.spellid_1 || it.spelltrigger_1 !== 0 || it.spellcharges_1 !== -1) continue;
    if (it.spellcooldown_1 > 0 || it.spellcategorycooldown_1 > 0) continue;
    const s = spellRow.get(it.spellid_1);
    if (s === undefined || Math.max(spellDbc.uint(s, 29), spellDbc.uint(s, 30)) > 0) continue;
    const slots = [0, 1, 2].filter((k) => spellDbc.uint(s, 71 + k) === 24 || spellDbc.uint(s, 71 + k) === 157);
    if (slots.length !== 1) continue;
    const k = slots[0], outItem = spellDbc.uint(s, 107 + k);
    if (!outItem || outItem === it.entry || !reagentIds.has(outItem)) continue;
    const min = Math.max(1, spellDbc.int(s, 80 + k) + 1), max = Math.max(1, spellDbc.int(s, 80 + k) + spellDbc.uint(s, 74 + k));
    if (min !== max) continue;
    let extra = 0, singleSource = true;
    for (let idx = 0; idx < 8; idx++) {
      const rid = spellDbc.int(s, 52 + idx);
      if (rid > 0) {
        if (rid !== it.entry) { singleSource = false; break; }
        extra += spellDbc.uint(s, 60 + idx);
      }
    }
    if (!singleSource) continue;
    const list = conversions.get(outItem) ?? [];
    list.push([it.entry, 1 + extra, min]);
    conversions.set(outItem, list);
    extraItems.add(it.entry);
  }
  for (const list of conversions.values()) list.sort((a, b) => a[0] - b[0]);

  // 4d. Trade-good vendor exchanges (npc_vendor + ItemExtendedCost.dbc, non-BoP trade goods only).
  const seenSwap = new Set();
  for (const v of readTable('npc_vendor', ['entry', 'item', 'ExtendedCost'])) {
    if (!v.ExtendedCost || !iecRow.has(v.ExtendedCost) || !reagentIds.has(v.item)) continue;
    const sp = spawnsByNpc.get(v.entry);
    if (!sp || !sp.length) continue;
    const row = iecRow.get(v.ExtendedCost);
    if (iecDbc.uint(row, 1) || iecDbc.uint(row, 2)) continue;
    const reqs = [];
    for (let k = 0; k < 5; k++) {
      const rid = iecDbc.uint(row, 4 + k), rcnt = iecDbc.uint(row, 9 + k);
      if (rid > 0 && rcnt > 0) reqs.push([rid, rcnt]);
    }
    if (reqs.length !== 1) continue;
    const [srcId, srcCnt] = reqs[0];
    const srcIt = itemById.get(srcId);
    if (!srcIt || srcIt.class !== 7 || srcIt.bonding === 1) continue;
    const key = `${v.item}:${srcId}:${srcCnt}`;
    if (seenSwap.has(key)) continue;
    seenSwap.add(key);
    let zone = 0;
    for (const s of sp) {
      if (places.mapType(s.map) !== 0) continue;
      const z = places.zoneAt(s.map, s.position_x, s.position_y, s.position_z);
      if (z) { zone = z.zone; usedPlaces.add(zone); break; }
    }
    const list = ensure(v.item).swap ?? [];
    list.push(zone ? [srcId, srcCnt, zone] : [srcId, srcCnt]);
    ensure(v.item).swap = list;
    extraItems.add(srcId);
  }
  for (const g of gather.values()) {
    if (g.swap) g.swap.sort((a, b) => a[1] - b[1] || a[0] - b[0]);
  }

  // 5. Build 1-450 gathering levelling progressions for Mining (186), Herbalism (182), Skinning (393), Fishing (356).
  function buildNodeStages(kind, ranges) {
    const stages = [];
    for (const [from, to, minSk, maxSk] of ranges) {
      const nodes = cleanNodes[kind].filter((n) => n.skill >= minSk && n.skill <= maxSk)
        .sort((a, b) => a.skill - b.skill || b.total - a.total).slice(0, 4);
      if (!nodes.length) continue;
      const zSum = new Map();
      const objList = [];
      for (const n of nodes) {
        objList.push([n.entry, Math.max(1, n.skill)]);
        usedObjects.set(n.entry, n.name);
        for (const [z, c] of n.zones) zSum.set(z, (zSum.get(z) ?? 0) + c);
      }
      const zones = pickZones(zSum, zoneSide, 4);
      for (const z of zones) usedPlaces.add(z[0]);
      stages.push({ from, to, objs: objList, zones });
    }
    return stages;
  }

  const miningStages = buildNodeStages('mine', [
    [1, 65, 0, 64],
    [65, 125, 65, 124],
    [125, 175, 125, 174],
    [175, 230, 175, 229],
    [230, 275, 230, 274],
    [275, 325, 275, 324],
    [325, 350, 325, 349],
    [350, 400, 350, 399],
    [400, 450, 400, 450],
  ]);

  const herbStages = buildNodeStages('herb', [
    [1, 50, 0, 49],
    [50, 100, 50, 99],
    [100, 150, 100, 149],
    [150, 205, 150, 204],
    [205, 260, 205, 259],
    [260, 300, 260, 299],
    [300, 350, 300, 349],
    [350, 375, 350, 374],
    [375, 400, 375, 399],
    [400, 425, 400, 424],
    [425, 450, 425, 450],
  ]);

  const skinTiers = [
    [1, 100, [2318]],
    [100, 150, [2319]],
    [150, 205, [4234]],
    [205, 250, [4304]],
    [250, 300, [8170]],
    [300, 350, [21887]],
    [350, 400, [33568]],
    [400, 450, [33568, 38557, 38558, 38561, 44128]],
  ];
  const skinStages = [];
  for (const [from, to, items] of skinTiers) {
    const zSum = new Map();
    let minLvl = 80, maxLvl = 1;
    const valid = [];
    for (const it of items) {
      const r = bySkin.get(it);
      if (!r) continue;
      valid.push(it);
      const info = gather.get(it)?.skin;
      if (info) { minLvl = Math.min(minLvl, info.min); maxLvl = Math.max(maxLvl, info.max); }
      for (const [z, w] of r.zones) zSum.set(z, (zSum.get(z) ?? 0) + w);
    }
    const zones = pickZones(zSum, zoneSide, 4);
    for (const z of zones) usedPlaces.add(z[0]);
    if (valid.length && zones.length) skinStages.push({ from, to, items: valid, min: minLvl, max: maxLvl, zones });
  }

  const fishTiers = [
    [1, 75, [6291, 6303]],
    [75, 150, [6289, 6317, 6308]],
    [150, 225, [8365, 21153, 6362]],
    [225, 300, [4603, 13758, 13889]],
    [300, 375, [27422, 27425, 27435, 27438]],
    [375, 450, [41806, 41809, 41813, 41807, 41805]],
  ];
  const fishStages = [];
  for (const [from, to, items] of fishTiers) {
    const zSum = new Map();
    const valid = [];
    for (const it of items) {
      const m = byFish.get(it);
      if (!m) continue;
      valid.push(it);
      for (const [z, ch] of m) zSum.set(z, (zSum.get(z) ?? 0) + ch);
    }
    const zones = pickZones(zSum, zoneSide, 4);
    for (const z of zones) usedPlaces.add(z[0]);
    if (valid.length && zones.length) fishStages.push({ from, to, items: valid, zones });
  }

  const gatherProfs = {
    182: { spell: gatherIcons[182].spell, icon: gatherIcons[182].icon, paired: [171, 773], ranks: gatherRanks[182] ?? [], stages: herbStages },
    186: { spell: gatherIcons[186].spell, icon: gatherIcons[186].icon, paired: [164, 202, 755], ranks: miningRanks ?? [], stages: miningStages },
    393: { spell: gatherIcons[393].spell, icon: gatherIcons[393].icon, paired: [165], ranks: gatherRanks[393] ?? [], stages: skinStages },
    356: { spell: gatherIcons[356].spell, icon: gatherIcons[356].icon, paired: [185, 171], ranks: gatherRanks[356] ?? [], stages: fishStages },
  };

  // Bilingual names for added objects and places.
  const names = { objects: { enUS: {}, ruRU: {} }, places: { enUS: {}, ruRU: {} } };
  for (const [id, name] of usedObjects) names.objects.enUS[id] = name;
  for (const r of readTable('gameobject_template_locale', ['entry', 'locale', 'name'])) {
    if (r.locale === 'ruRU' && r.name && usedObjects.has(r.entry)) names.objects.ruRU[r.entry] = r.name;
  }
  for (const [locale, offset] of Object.entries(LOCALES)) {
    const c = openLocale(locale);
    const areas = new Dbc(c.read('DBFilesClient\\AreaTable.dbc')), areaRow = areas.index();
    for (const place of usedPlaces) {
      if (areaRow.has(place)) names.places[locale][place] = areas.string(areaRow.get(place), 11 + offset);
    }
    c.close();
  }

  en.close();
  places.close();
  return { gather, conversions, gatherProfs, names, extraItems };
}
