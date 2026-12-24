// Where every recipe is learned: trainers, recipe items (bought, dropped, quest rewards), quests, discoveries.
import { openLocale } from './client.mjs';
import { Dbc } from './dbc.mjs';
import { readGossip } from './gossip.mjs';
import { lootFinder } from './loot.mjs';
import { openPlaces } from './places.mjs';
import { readTable } from './sql.mjs';
import { PROFESSIONS, GATHER_PROFESSIONS } from './recipes.mjs';

const LOCALES = { enUS: 0, ruRU: 8 };
const LEARN = 36;                     // spell effect: teaches another spell
const SKILL = 118;                    // spell effect: a rank of a profession
const ON_USE = 0, ON_LEARN = 6;       // how an item casts its spell
const ALLIANCE = 1101, HORDE = 690;   // race masks
const CHEST = 3, FISHING = 25;        // game object types with loot
const NPC_TRAINER = 16, NPC_VENDOR = 128;
const LOOT = ['Entry', 'Item', 'Reference', 'Chance', 'GroupId', 'MaxCount'];
const WORLD_DROP = 12;                // more different owners than this is a world drop
const RARE = 1 / 50;                  // owners this much worse than the best one are not worth a visit
const HOME = 0.6;                     // share of spawns in one zone that makes it the only zone to name

const group = (rows, key) => {
  const out = new Map();
  for (const r of rows) if (out.has(r[key])) out.get(r[key]).push(r); else out.set(r[key], [r]);
  return out;
};
const push = (map, key, value) => { if (!map.has(key)) map.set(key, []); if (!map.get(key).includes(value)) map.get(key).push(value); };
const sideOfRaces = (mask) => (mask <= 0 || (mask & ALLIANCE && mask & HORDE) ? null : mask & ALLIANCE ? 'Alliance' : mask & HORDE ? 'Horde' : null);

export function readAcquisition(recipes) {
  const known = new Set(recipes.map((r) => r.id));
  const client = openLocale('enUS'), places = openPlaces();
  const spells = new Dbc(client.read('DBFilesClient\\Spell.dbc')), spellRow = spells.index();
  const lessons = (id) => {
    const row = spellRow.get(id);
    return row === undefined ? [] : [0, 1, 2].filter((k) => spells.uint(row, 71 + k) === LEARN).map((k) => spells.uint(row, 116 + k)).filter((s) => known.has(s));
  };
  const lessonsFor = new Set([...spellRow.keys()].flatMap(lessons)); // recipes some spell teaches
  const taughtBy = (id) => (known.has(id) ? [id] : lessons(id));

  // Seasonal holidays (Holidays.dbc -> HolidayNames.dbc) and disabled quests.
  const holidaysDbc = new Dbc(client.read('DBFilesClient\\Holidays.dbc')), holidayRow = holidaysDbc.index();
  const holidayNamesDbc = new Dbc(client.read('DBFilesClient\\HolidayNames.dbc'));
  const holidayByName = new Map();
  for (let i = 0; i < holidayNamesDbc.rows; i++) holidayByName.set(holidayNamesDbc.string(i, 1).toLowerCase(), holidayNamesDbc.uint(i, 0));
  const holidayNameOf = (holidayId) => {
    const row = holidayRow.get(holidayId);
    return row !== undefined ? (holidaysDbc.uint(row, 49) || null) : null;
  };
  const eventHoliday = new Map();
  for (const e of readTable('game_event', ['eventEntry', 'holiday'])) {
    const h = e.holiday && holidayNameOf(e.holiday);
    if (h) eventHoliday.set(e.eventEntry, h);
  }
  const tempCreatureGuids = new Set(), creatureGuidHoliday = new Map();
  for (const r of readTable('game_event_creature', ['eventEntry', 'guid'])) if (r.eventEntry > 0) {
    tempCreatureGuids.add(r.guid);
    if (eventHoliday.has(r.eventEntry)) creatureGuidHoliday.set(r.guid, eventHoliday.get(r.eventEntry));
  }
  const tempObjectGuids = new Set(), objectGuidHoliday = new Map();
  for (const r of readTable('game_event_gameobject', ['eventEntry', 'guid'])) if (r.eventEntry > 0) {
    tempObjectGuids.add(r.guid);
    if (eventHoliday.has(r.eventEntry)) objectGuidHoliday.set(r.guid, eventHoliday.get(r.eventEntry));
  }
  const questSortDbc = new Dbc(client.read('DBFilesClient\\QuestSort.dbc')), questSortRow = questSortDbc.index();
  const holidayOfSort = (sortId) => {
    if (sortId >= 0 || !questSortRow.has(-sortId)) return null;
    const name = questSortDbc.string(questSortRow.get(-sortId), 1).toLowerCase();
    if (holidayByName.has(name)) return holidayByName.get(name);
    for (const [hName, hId] of holidayByName) if (hName.startsWith(name)) return hId;
    return null;
  };
  const disabledQuests = new Set(readTable('disables', ['sourceType', 'entry']).filter((d) => d.sourceType === 1).map((d) => d.entry));

  // Creatures, factions (hostility, Alliance/Horde side, and player reputation factions).
  const creatures = readTable('creature_template', ['entry', 'difficulty_entry_1', 'difficulty_entry_2', 'difficulty_entry_3', 'name', 'subname', 'minlevel', 'maxlevel', 'faction', 'npcflag', 'unit_flags', 'lootid', 'skinloot', 'pickpocketloot']);
  const creature = new Map(creatures.map((c) => [c.entry, c]));
  const normal = new Map(creatures.flatMap((c) => [1, 2, 3].map((k) => c[`difficulty_entry_${k}`]).filter(Boolean).map((hard) => [hard, c.entry])));
  const factions = new Dbc(client.read('DBFilesClient\\FactionTemplate.dbc')), factionRow = factions.index();
  const factionDbc = new Dbc(client.read('DBFilesClient\\Faction.dbc')), factionDbcRow = factionDbc.index();
  const factionInfo = (npc) => {
    const row = factionRow.get(creature.get(npc)?.faction);
    if (row === undefined) return { hostile: false, side: null, repFaction: null };
    const enemies = factions.uint(row, 5), friends = factions.uint(row, 3) | factions.uint(row, 4);
    const hates = (mask, faction) => Boolean((enemies & mask) || [6, 7, 8, 9].some((f) => factions.uint(row, f) === faction));
    const a = hates(2, 469), h = hates(4, 67);
    const fId = factions.uint(row, 1), fRow = factionDbcRow.get(fId);
    const hasRep = fRow !== undefined && factionDbc.int(fRow, 1) >= 0;
    // A monster faction without a player reputation track (e.g. BWL Krixix) can never become friendly.
    // A reputation faction that starts Unfriendly (e.g. Timbermaw Hold) can, and is gated by repFaction instead.
    if (!hasRep && ((enemies & 1) || (a && h))) return { hostile: true, side: null, repFaction: null };
    const side = a && !h ? 'Horde' : h && !a ? 'Alliance' : (friends & 2) && !(friends & 4) ? 'Alliance' : (friends & 4) && !(friends & 2) ? 'Horde' : null;
    const repFaction = fId !== 469 && fId !== 67 && hasRep ? fId : null;
    return { hostile: false, side, repFaction };
  };
  const sideOf = (npc) => factionInfo(npc).side;
  const isHostile = (npc) => factionInfo(npc).hostile;
  const repFactionOf = (npc) => factionInfo(npc).repFaction;

  // Trainers (only real friendly NPCs with the trainer flag; skip PTR/Tournament dummy NPCs with unit_flags=768 and empty subname).
  const isDummyTrainer = (c) => c.unit_flags === 768 && !c.subname;
  const taught = new Map(), trainerNpcs = new Map();
  for (const t of readTable('creature_default_trainer')) {
    const c = creature.get(t.CreatureId);
    if (c && (c.npcflag & NPC_TRAINER) && !isHostile(t.CreatureId) && !isDummyTrainer(c)) push(trainerNpcs, t.TrainerId, t.CreatureId);
  }
  for (const t of readTable('trainer_spell')) for (const id of taughtBy(t.SpellId)) {
    const at = taught.get(id) ?? { npcs: new Set(), price: t.MoneyCost, skill: t.ReqSkillRank, level: t.ReqLevel, spells: [t.ReqAbility1, t.ReqAbility2, t.ReqAbility3].filter(Boolean) };
    for (const npc of trainerNpcs.get(t.TrainerId) ?? []) at.npcs.add(npc);
    taught.set(id, at);
  }

  // Items that teach a recipe (and tool categories for crafted/vendor tools).
  const patterns = new Map();
  const itemFields = ['entry', 'name', 'class', 'Quality', 'BuyPrice', 'BuyCount', 'AllowableRace', 'RequiredLevel', 'RequiredSkillRank', 'requiredspell', 'RequiredReputationFaction', 'RequiredReputationRank', 'bonding', 'startquest', 'TotemCategory'];
  const spellFields = [1, 2, 3, 4, 5].flatMap((k) => [`spellid_${k}`, `spelltrigger_${k}`]);
  const allItems = readTable('item_template', [...itemFields, ...spellFields]);
  for (const r of allItems) {
    const teaches = new Set([1, 2, 3, 4, 5].flatMap((k) => // An enchanting scroll casts the enchant itself on use, so on use only a learning spell counts.
      (r[`spelltrigger_${k}`] === ON_LEARN ? taughtBy(r[`spellid_${k}`]) : r[`spelltrigger_${k}`] === ON_USE ? lessons(r[`spellid_${k}`]) : [])));
    if (teaches.size) patterns.set(r.entry, { item: r, teaches: [...teaches], vendors: [], drops: [], quests: [], chests: [], containers: [], crafted: [] });
  }

  // Quests: as a reward item, or teaching the recipe directly.
  const questGivers = new Map(), questObjects = new Map(), questRows = new Map(), questRecipes = new Map();
  for (const r of readTable('creature_queststarter')) if (!isHostile(r.id)) push(questGivers, r.quest, r.id);
  for (const r of readTable('gameobject_queststarter')) push(questObjects, r.quest, r.id);
  const rewardFields = [...[1, 2, 3, 4].map((k) => `RewardItem${k}`), ...[1, 2, 3, 4, 5, 6].map((k) => `RewardChoiceItemID${k}`)];
  const allQuests = readTable('quest_template', ['ID', 'LogTitle', 'MinLevel', 'QuestLevel', 'QuestSortID', 'AllowableRaces', 'RewardSpell', 'RewardDisplaySpell', 'StartItem', ...rewardFields]);
  const questSkill = new Map(readTable('quest_template_addon', ['ID', 'RequiredSkillID', 'RequiredSkillPoints']).filter((r) => r.RequiredSkillID).map((r) => [r.ID, r]));
  for (const q of allQuests) {
    const use = () => questRows.set(q.ID, q);
    for (const f of rewardFields) if (patterns.has(q[f])) { const list = patterns.get(q[f]).quests; if (!list.includes(q.ID)) list.push(q.ID); use(); }
    for (const id of [...taughtBy(q.RewardSpell), ...taughtBy(q.RewardDisplaySpell)]) { push(questRecipes, id, q.ID); use(); }
  }
  // A quest nobody gives may start from an item.
  const starterOf = new Map();
  for (const r of allItems) if (questRows.has(r.startquest) && !questGivers.has(r.startquest) && !questObjects.has(r.startquest)) starterOf.set(r.startquest, r.entry);
  for (const r of recipes) if (patterns.has(r.item)) patterns.get(r.item).crafted.push(r.id);

  // Vendors. A negative item means "everything that vendor sells".
  const stock = group(readTable('npc_vendor', ['entry', 'item', 'maxcount', 'ExtendedCost']), 'entry');
  const sell = (npc, rows, seen, event = null) => {
    const c = creature.get(npc);
    if (!c || !(c.npcflag & NPC_VENDOR) || isHostile(npc)) return;
    for (const r of rows ?? []) {
      if (r.item < 0) { if (!seen.has(-r.item)) sell(npc, stock.get(-r.item), seen.add(-r.item), event); continue; }
      const p = patterns.get(r.item);
      if (!p || p.vendors.some((v) => v.npc === npc)) continue;
      p.vendors.push({ npc, limited: r.maxcount > 0, cost: r.ExtendedCost, event });
    }
  };
  for (const [npc, rows] of stock) sell(npc, rows, new Set([npc]));
  const spawns = readTable('creature', ['guid', 'id1', 'id2', 'id3', 'map', 'position_x', 'position_y', 'position_z']);
  const npcOfSpawn = new Map(spawns.map((s) => [s.guid, s.id1]));
  for (const r of readTable('game_event_npc_vendor', ['eventEntry', 'guid', 'item', 'maxcount', 'ExtendedCost'])) {
    if (npcOfSpawn.has(r.guid)) sell(npcOfSpawn.get(r.guid), [r], new Set(), eventHoliday.get(r.eventEntry) ?? null);
  }

  // Loot.
  const wanted = new Set(patterns.keys()), find = lootFinder(readTable('reference_loot_template', LOOT), wanted);
  const lootOf = (table, field) => {
    const loot = find(readTable(table, LOOT));
    for (const c of creatures) for (const [item, chance] of loot.get(c[field]) ?? []) {
      const npc = normal.get(c.entry) ?? c.entry, drops = patterns.get(item).drops, old = drops.find((d) => d.npc === npc);
      if (old) old.chance = Math.max(old.chance, chance); else drops.push({ npc, chance });
    }
  };
  lootOf('creature_loot_template', 'lootid');
  lootOf('skinning_loot_template', 'skinloot');
  lootOf('pickpocketing_loot_template', 'pickpocketloot');
  const objects = new Map(readTable('gameobject_template', ['entry', 'type', 'name', 'Data1']).map((o) => [o.entry, o]));
  const chestLoot = find(readTable('gameobject_loot_template', LOOT));
  for (const o of objects.values()) if (o.type === CHEST || o.type === FISHING) {
    for (const [item, chance] of chestLoot.get(o.Data1) ?? []) patterns.get(item).chests.push({ object: o.entry, chance });
  }
  for (const [container, items] of find(readTable('item_loot_template', LOOT))) for (const [item, chance] of items) patterns.get(item).containers.push({ item: container, chance });

  const gossip = readGossip(client, taughtBy), discovered = new Map();
  for (const d of readTable('skill_discovery_template')) for (const id of taughtBy(d.spellId)) discovered.set(id, d.reqSpell);
  const ability = new Dbc(client.read('DBFilesClient\\SkillLineAbility.dbc')), automatic = new Set();
  // Field 4 is a class mask: bandages come by themselves only to Death Knights, everyone else goes to a trainer.
  for (let i = 0; i < ability.rows; i++) {
    if (ability.uint(i, 9) && !ability.uint(i, 4) && known.has(ability.uint(i, 2))) automatic.add(ability.uint(i, 2));
  }

  // Dungeon/raid maps for scripted bosses that are not placed in creature.sql.
  const encounters = new Dbc(client.read('DBFilesClient\\DungeonEncounter.dbc')), encounterRow = encounters.index();
  const bossMap = new Map();
  for (const e of readTable('instance_encounters', ['entry', 'creditType', 'creditEntry'])) {
    if (e.creditType === 0 && e.creditEntry && encounterRow.has(e.entry)) {
      const mapId = encounters.uint(encounterRow.get(e.entry), 1);
      bossMap.set(e.creditEntry, -mapId);
      if (normal.has(e.creditEntry)) bossMap.set(normal.get(e.creditEntry), -mapId);
    }
  }

  // Places. An owner of several spawns gets the zone with most of them and the spawn nearest to their middle.
  function locate(list) {
    const zones = new Map();
    for (const s of list) {
      const type = places.mapType(s.map), inside = type === 0 && places.zoneAt(s.map, s.position_x, s.position_y, s.position_z);
      const key = inside ? inside.zone : type === 0 ? null : -s.map;
      if (key) { if (!zones.has(key)) zones.set(key, []); zones.get(key).push(inside || {}); }
    }
    const best = [...zones].sort((a, b) => b[1].length - a[1].length || a[0] - b[0])[0];
    if (!best) return null;
    const [place, points] = best;
    if (place < 0) return { place };
    if (points.length < HOME * list.length) return { place, more: true };
    const mx = points.reduce((s, p) => s + p.x, 0) / points.length, my = points.reduce((s, p) => s + p.y, 0) / points.length;
    const p = points.reduce((a, b) => ((b.x - mx) ** 2 + (b.y - my) ** 2 < (a.x - mx) ** 2 + (a.y - my) ** 2 ? b : a));
    return { place, x: p.x, y: p.y };
  }
  const spawnsOf = new Map(), permSpawnsOf = new Map();
  for (const s of spawns) for (const id of new Set([s.id1, s.id2, s.id3])) if (id) {
    if (!spawnsOf.has(id)) spawnsOf.set(id, []);
    spawnsOf.get(id).push(s);
    if (!tempCreatureGuids.has(s.guid)) {
      if (!permSpawnsOf.has(id)) permSpawnsOf.set(id, []);
      permSpawnsOf.get(id).push(s);
    }
  }
  const objectSpawns = group(readTable('gameobject', ['guid', 'id', 'map', 'position_x', 'position_y', 'position_z']), 'id');
  const holidayOfSpawns = (list, tempGuids, guidHoliday) => {
    if (!list?.length || !list.every((s) => tempGuids.has(s.guid))) return null;
    const hs = new Set(list.map((s) => guidHoliday.get(s.guid)).filter(Boolean));
    return hs.size === 1 ? [...hs][0] : null;
  };
  const npcEvent = (id) => holidayOfSpawns(spawnsOf.get(id), tempCreatureGuids, creatureGuidHoliday);
  const objectEvent = (id) => holidayOfSpawns(objectSpawns.get(id), tempObjectGuids, objectGuidHoliday);

  // What the addon needs: one list of sources for each recipe and the tables they refer to.
  const out = { sources: new Map(), trainers: [], patterns: new Map(), npcs: new Map(), objects: new Map(), quests: new Map(), costs: new Map(), factions: new Set(), events: new Set(), containers: new Set() };
  // Ranks of each profession (11 crafting + 3 pure gathering), Apprentice first: [price, skill, character level, trainerSetId].
  out.ranks = {};
  out.gatherRanks = {};
  const rankNpcs = new Map();
  const rankOf = new Map();
  const allRankLines = { ...PROFESSIONS, ...GATHER_PROFESSIONS };
  for (let i = 0; i < spells.rows; i++) for (let k = 0; k < 3; k++) {
    if (spells.uint(i, 71 + k) === SKILL && allRankLines[spells.uint(i, 110 + k)]) rankOf.set(spells.uint(i, 0), [spells.uint(i, 110 + k), spells.int(i, 80 + k)]);
  }
  for (const t of readTable('trainer_spell')) {
    const row = spellRow.get(t.SpellId);
    for (let k = 0; row !== undefined && k < 3; k++) {
      const rank = spells.uint(row, 71 + k) === LEARN && rankOf.get(spells.uint(row, 116 + k));
      if (rank) {
        const bucket = PROFESSIONS[rank[0]] ? out.ranks : out.gatherRanks;
        (bucket[rank[0]] ??= [])[rank[1]] ??= [t.MoneyCost, t.ReqSkillRank, t.ReqLevel];
        const key = `${rank[0]}:${rank[1]}`;
        if (!rankNpcs.has(key)) rankNpcs.set(key, new Set());
        for (const npc of trainerNpcs.get(t.TrainerId) ?? []) rankNpcs.get(key).add(npc);
      }
    }
  }
  const npcPlace = (id) => {
    if (!out.npcs.has(id)) {
      const p = locate(spawnsOf.get(id) ?? []) ?? (bossMap.has(id) ? { place: bossMap.get(id) } : null);
      const ev = npcEvent(id), fac = repFactionOf(id);
      out.npcs.set(id, p && { ...p, side: sideOf(id), faction: fac, event: ev });
    }
    return out.npcs.get(id);
  };
  const objectPlace = (id) => {
    if (!out.objects.has(id)) {
      const p = locate(objectSpawns.get(id) ?? []);
      out.objects.set(id, p && { ...p, event: objectEvent(id) });
    }
    return out.objects.get(id);
  };
  const questById = new Map(allQuests.map((q) => [q.ID, q]));
  const useQuest = (id) => {
    const q = questById.get(id);
    if (!q || disabledQuests.has(id)) return false;
    const item = starterOf.get(id), npc = (questGivers.get(id) ?? []).find(npcPlace), object = npc ? null : (questObjects.get(id) ?? []).find(objectPlace);
    if (!npc && !object && !item) return false; // nobody gives it: removed from the game
    if (item) out.containers.add(item); // needs a name
    const event = holidayOfSort(q.QuestSortID) ?? (npc ? npcEvent(npc) : object ? objectEvent(object) : null);
    if (event) out.events.add(event);
    out.quests.set(id, { name: q.LogTitle, level: q.MinLevel, side: sideOfRaces(q.AllowableRaces) ?? (npc ? sideOf(npc) : null), npc, object, item, skill: questSkill.get(id)?.RequiredSkillPoints, event });
    return true;
  };
  // The same name in the same place is one owner, with its best chance. Owners a visit is wasted on are left out.
  const distinct = (list, key, place, nameOf) => {
    const best = new Map(), top = Math.max(...list.map((o) => o.chance));
    for (const o of [...list].sort((a, b) => b.chance - a.chance || a[key] - b[key])) {
      const id = `${nameOf(o[key])}/${place(o[key])?.place}`;
      if (o.chance >= top * RARE && !best.has(id)) best.set(id, o);
    }
    return [...best.values()];
  };
  // Profession tools (TotemCategory.dbc): for each tool category used by recipes, which recipe crafts it (if any)
  // and every item in the game that satisfies it (higher-tier Runed Rods and Gnomish Army Knife satisfy lower tools).
  out.tools = new Map();
  const totemDbc = new Dbc(client.read('DBFilesClient\\TotemCategory.dbc')), totemRow = totemDbc.index();
  const usedToolCats = new Set(recipes.flatMap((r) => r.tools));
  const craftByItem = new Map();
  for (const r of [...recipes].sort((a, b) => a.yellow - b.yellow || a.id - b.id)) {
    if (r.item && !r.enchant && !craftByItem.has(r.item)) craftByItem.set(r.item, r.id);
  }
  const toolVendorItems = new Set(recipes.flatMap((r) => r.toolItems));
  for (const cat of [...usedToolCats].sort((a, b) => a - b)) {
    const reqRow = totemRow.get(cat);
    if (reqRow === undefined) continue;
    const reqType = totemDbc.uint(reqRow, 18), reqMask = totemDbc.uint(reqRow, 19) >>> 0;
    const sat = allItems.filter((i) => {
      if (!i.TotemCategory || i.name.startsWith('zz')) return false;
      const ir = totemRow.get(i.TotemCategory);
      return ir !== undefined && totemDbc.uint(ir, 18) === reqType && (((totemDbc.uint(ir, 19) & reqMask) >>> 0) === reqMask);
    });
    const directCraft = sat.filter((i) => i.TotemCategory === cat && craftByItem.has(i.entry))
      .map((i) => craftByItem.get(i.entry)).sort((a, b) => a - b)[0] ?? null;
    const itemIds = sat.map((i) => i.entry).sort((a, b) => a - b);
    if (!directCraft) for (const i of sat) if (i.TotemCategory === cat && i.BuyPrice > 0) toolVendorItems.add(i.entry);
    out.tools.set(cat, { recipe: directCraft, items: itemIds });
  }
  out.toolItems = toolVendorItems;

  // Reagents and vendor tools that some permanent, non-holiday merchant always has and sells for money: { price, count, side }.
  out.goods = new Map();
  const reagents = new Set([...recipes.flatMap((r) => r.reagents.map(([id]) => id)), ...toolVendorItems]);
  for (const i of allItems) if (reagents.has(i.entry) && i.BuyPrice > 0) {
    const sides = new Set();
    const sells = (rows, seen) => (rows ?? []).some((r) => (r.item < 0 ? !seen.has(-r.item) && sells(stock.get(-r.item), seen.add(-r.item)) : r.item === i.entry && !r.maxcount && !r.ExtendedCost));
    for (const [npc, rows] of stock) {
      const c = creature.get(npc);
      if (permSpawnsOf.has(npc) && c && (c.npcflag & NPC_VENDOR) && !isHostile(npc) && sells(rows, new Set([npc]))) sides.add(sideOf(npc));
    }
    if (sides.size) out.goods.set(i.entry, { price: i.BuyPrice, count: Math.max(1, i.BuyCount), side: sides.size === 1 ? [...sides][0] : null });
  }
  const percent = (chance) => Number((chance * 100).toPrecision(2));
  const setIds = new Map();
  for (const [item, p] of patterns) {
    const i = p.item, quests = p.quests.filter(useQuest);
    const placed = { vendors: p.vendors.filter((v) => npcPlace(v.npc)), drops: p.drops.filter((d) => npcPlace(d.npc)), chests: p.chests.filter((c) => objectPlace(c.object)) };
    // Some bosses, chests and vendors are placed by a script, so the tables do not tell where. They count when there is nothing better.
    const known = quests.length + p.containers.length + p.crafted.length + placed.vendors.length + placed.drops.length + placed.chests.length > 0;
    const { vendors, drops, chests: boxes } = known ? placed : p;
    const droppers = distinct(drops, 'npc', npcPlace, (id) => creature.get(id).name), chests = distinct(boxes, 'object', objectPlace, (id) => objects.get(id).name);
    const levels = droppers.map((d) => creature.get(d.npc).minlevel).sort((x, y) => x - y), world = droppers.length > WORLD_DROP;
    const vendorEvents = new Set(vendors.map((v) => v.event || npcEvent(v.npc)));
    const event = vendors.length > 0 && !vendorEvents.has(null) && vendorEvents.size === 1 ? [...vendorEvents][0] : null;
    const pattern = {
      name: i.name, quality: i.Quality, skill: i.RequiredSkillRank, level: i.RequiredLevel, side: sideOfRaces(i.AllowableRace), spell: i.requiredspell, bound: i.bonding === 1,
      faction: i.RequiredReputationFaction, standing: i.RequiredReputationRank, price: i.BuyPrice,
      cost: vendors.find((v) => v.cost)?.cost ?? 0,
      limited: vendors.filter((v) => v.limited).map((v) => v.npc),
      vendors: vendors.map((v) => v.npc), event, quests,
      drops: world ? [] : droppers.map((d) => [d.npc, percent(d.chance)]),
      world: world ? [levels[Math.floor(levels.length * 0.1)], levels[Math.floor(levels.length * 0.9)]] : null,
      chests: chests.length > WORLD_DROP ? [] : chests.map((c) => [c.object, percent(c.chance)]),
      crafted: p.crafted,
      containers: p.containers.map((c) => [c.item, percent(c.chance)]),
    };
    p.found = vendors.length + quests.length + droppers.length + chests.length + p.containers.length + p.crafted.length > 0;
    if (!p.found) continue;
    out.patterns.set(item, pattern);
    if (pattern.faction) out.factions.add(pattern.faction);
    if (pattern.event) out.events.add(pattern.event);
    if (pattern.cost) out.costs.set(pattern.cost, null);
    p.containers.forEach((c) => out.containers.add(c.item));
  }
  const itemsOf = new Map(), lost = new Map();
  for (const [item, p] of patterns) for (const id of p.teaches) push(p.found ? itemsOf : lost, id, item);
  for (const { id } of recipes) {
    const list = [], t = taught.get(id), npcs = t ? [...t.npcs].filter((npc) => npcPlace(npc)).sort((x, y) => x - y) : [];
    if (automatic.has(id)) list.push(['auto']);
    if (npcs.length) {
      const key = npcs.join();
      if (!setIds.has(key)) setIds.set(key, out.trainers.push(npcs));
      list.push(['trainer', setIds.get(key), t.price, t.skill, t.level, ...t.spells.slice(0, 1)]);
    }
    for (const item of itemsOf.get(id) ?? []) list.push(['item', item]);
    for (const quest of questRecipes.get(id) ?? []) if (useQuest(quest)) list.push(['quest', quest]);
    const teachers = (gossip.get(id) ?? []).filter(({ npc }) => !npc || !isHostile(npc));
    const standing = teachers.filter(({ npc, object }) => (npc ? npcPlace(npc) : objectPlace(object)));
    for (const { npc, object, quest, ...needs } of standing.length ? standing : teachers) {
      list.push(['gossip', { npc, object, ...needs, quest: quest && useQuest(quest) ? quest : null }]);
    }
    if (discovered.has(id)) list.push(['discovery', discovered.get(id)]);
    if (!list.length && !lost.has(id) && !lessonsFor.has(id)) list.push(['unused']);
    out.sources.set(id, list);
  }
  for (const bucket of [out.ranks, out.gatherRanks]) {
    for (const [line, list] of Object.entries(bucket)) {
      for (let i = 0; i < list.length; i++) {
        const npcs = [...(rankNpcs.get(`${line}:${i}`) ?? [])].filter((npc) => npcPlace(npc)).sort((x, y) => x - y);
        if (npcs.length) {
          const key = npcs.join();
          if (!setIds.has(key)) setIds.set(key, out.trainers.push(npcs));
          list[i].push(setIds.get(key));
        }
      }
    }
  }
  // Drop the ones that were only looked at, such as the many owners of a world drop.
  const talks = [...out.sources.values()].flat().filter(([kind]) => kind === 'gossip').map(([, g]) => g);
  const inUse = {
    npcs: new Set([...talks.map((g) => g.npc), ...out.trainers.flat(), ...[...out.quests.values()].map((q) => q.npc), ...[...out.patterns.values()].flatMap((p) => [...p.vendors, ...p.drops.map(([npc]) => npc)])]),
    objects: new Set([...talks.map((g) => g.object), ...[...out.quests.values()].map((q) => q.object), ...[...out.patterns.values()].flatMap((p) => p.chests.map(([object]) => object))]),
  };
  for (const kind of ['npcs', 'objects']) for (const [id, at] of out[kind]) {
    if (!inUse[kind].has(id)) out[kind].delete(id);
    else if (!at) out[kind].set(id, { place: null, side: kind === 'npcs' ? sideOf(id) : null, faction: kind === 'npcs' ? repFactionOf(id) : null, event: kind === 'npcs' ? npcEvent(id) : objectEvent(id) });
    else {
      if (at.faction) out.factions.add(at.faction);
      if (at.event) out.events.add(at.event);
    }
  }
  for (const at of out.npcs.values()) { if (at.faction) out.factions.add(at.faction); if (at.event) out.events.add(at.event); }
  for (const at of out.objects.values()) if (at.event) out.events.add(at.event);

  // Prices in honor, arena points and items.
  const extended = new Dbc(client.read('DBFilesClient\\ItemExtendedCost.dbc')), extendedRow = extended.index();
  for (const id of out.costs.keys()) {
    const row = extendedRow.get(id), items = [0, 1, 2, 3, 4].map((k) => [extended.uint(row, 4 + k), extended.uint(row, 9 + k)]).filter(([item]) => item);
    out.costs.set(id, { honor: extended.uint(row, 1), arena: extended.uint(row, 2), items });
  }
  const npcPlaces = new Set([...out.npcs.values()].map((at) => at.place).filter((p) => p && p > 0));
  out.mapFiles = new Map([...places.mapFiles].filter(([, area]) => npcPlaces.has(area)).sort(([a], [b]) => a.localeCompare(b)));
  client.close();
  places.close();

  // Names in both languages.
  const uses = { npcs: new Set(out.npcs.keys()), objects: new Set(out.objects.keys()), quests: new Set(out.quests.keys()) };
  const used = new Set([...out.npcs.values(), ...out.objects.values()].map((at) => at.place).filter(Boolean));
  out.names = { npcs: { enUS: {}, ruRU: {} }, objects: { enUS: {}, ruRU: {} }, quests: { enUS: {}, ruRU: {} }, places: { enUS: {}, ruRU: {} }, factions: { enUS: {}, ruRU: {} }, events: { enUS: {}, ruRU: {} } };
  for (const id of uses.npcs) out.names.npcs.enUS[id] = creature.get(id).name;
  for (const id of uses.objects) out.names.objects.enUS[id] = objects.get(id).name;
  for (const [id, q] of out.quests) out.names.quests.enUS[id] = q.name;
  for (const [kind, table, key, column] of [['npcs', 'creature_template_locale', 'entry', 'Name'], ['objects', 'gameobject_template_locale', 'entry', 'name'], ['quests', 'quest_template_locale', 'ID', 'Title']]) {
    for (const r of readTable(table, [key, 'locale', column])) if (r.locale === 'ruRU' && r[column] && uses[kind].has(r[key])) out.names[kind].ruRU[r[key]] = r[column];
  }
  for (const [locale, offset] of Object.entries(LOCALES)) {
    const c = openLocale(locale), dbc = (name) => new Dbc(c.read(`DBFilesClient\\${name}.dbc`));
    const areas = dbc('AreaTable'), maps = dbc('Map'), reputation = dbc('Faction'), holidayNames = dbc('HolidayNames');
    const areaRow = areas.index(), mapRow = maps.index(), reputationRow = reputation.index(), hNameRow = holidayNames.index();
    for (const place of used) out.names.places[locale][place] = place > 0 ? areas.string(areaRow.get(place), 11 + offset) : maps.string(mapRow.get(-place), 5 + offset);
    for (const id of out.factions) out.names.factions[locale][id] = reputation.string(reputationRow.get(id), 23 + offset);
    for (const id of out.events) out.names.events[locale][id] = holidayNames.string(hNameRow.get(id), 1 + offset);
    c.close();
  }
  out.lost = lost; // recipe -> items that teach it but come from nowhere
  return out;
}
