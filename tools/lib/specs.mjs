// Extracts profession specializations, their exclusive recipes, proc bonuses, switching rules and
// AzerothCore-verified quest chains (matching all 12 quest availability checks of DungeonJourney).
import { openLocale } from './client.mjs';
import { Dbc } from './dbc.mjs';
import { openPlaces } from './places.mjs';
import { readTable } from './sql.mjs';

const LOCALES = { enUS: 0, ruRU: 8 };
const ALLIANCE = 1101, HORDE = 690;
const SOOTHSAYING_BOOK = 177226; // Book "Soothsaying for Dummies", Steamwheedle Port, Tanaris

// The 5 professions with specializations in 3.3.5a and their 16 specialization spells.
// Quest chains and switch NPCs/objects are verified against AzerothCore SQL below.
const SPEC_DEFS = [
  // Alchemy (171) — switch: 150g at current master (verified against gossip_menu_option BoxMoney = 1500000), free relearn
  { line: 171, id: 28675, quests: [[10905], [10897]], unlearn: [1500000], relearn: 0, switchNpcs: [17909] },
  { line: 171, id: 28677, quests: [[10906], [10902]], unlearn: [1500000], relearn: 0, switchNpcs: [19052] },
  { line: 171, id: 28672, quests: [[10907], [10899]], unlearn: [1500000], relearn: 0, switchNpcs: [22427] },

  // Blacksmithing (164) — switch: 25g (<=50) / 50g (51-65) / 100g (66+) at trainer, 20g relearn
  { line: 164, id: 9788, quests: [[5283, 5301]], unlearn: [250000, 500000, 1000000], relearn: 200000, switchNpcs: [5164, 11177] },
  { line: 164, id: 9787, quests: [[5284, 5302]], unlearn: [250000, 500000, 1000000], relearn: 200000, switchNpcs: [11146, 11178], dropSubFirst: true },
  { line: 164, id: 17039, parent: 9787, quests: [[5307]], unlearn: [250000, 500000, 1000000], relearn: 200000, switchNpcs: [11193] },
  { line: 164, id: 17040, parent: 9787, quests: [[5305]], unlearn: [250000, 500000, 1000000], relearn: 200000, switchNpcs: [11191] },
  { line: 164, id: 17041, parent: 9787, quests: [[5306]], unlearn: [250000, 500000, 1000000], relearn: 200000, switchNpcs: [11192] },

  // Leatherworking (165) — unlearn at trainer (25g/50g/100g by level), switch via Soothsaying book in Tanaris (100g)
  { line: 165, id: 10656, quests: [[5141, 5145]], unlearn: [250000, 500000, 1000000], relearn: 1000000, switchNpcs: [7866, 7867], switchObject: SOOTHSAYING_BOOK },
  { line: 165, id: 10658, quests: [[5144, 5146]], unlearn: [250000, 500000, 1000000], relearn: 1000000, switchNpcs: [7868, 7869], switchObject: SOOTHSAYING_BOOK },
  { line: 165, id: 10660, quests: [[5143, 5148]], unlearn: [250000, 500000, 1000000], relearn: 1000000, switchNpcs: [7870, 7871], switchObject: SOOTHSAYING_BOOK },

  // Tailoring (197) — unlearn 150g at current master in Shattrath, learn new spec for 20g
  { line: 197, id: 26798, quests: [[10831]], unlearn: [1500000], relearn: 200000, switchNpcs: [22208] },
  { line: 197, id: 26797, quests: [[10832]], unlearn: [1500000], relearn: 200000, switchNpcs: [22213] },
  { line: 197, id: 26801, quests: [[10833]], unlearn: [1500000], relearn: 200000, switchNpcs: [22212] },

  // Engineering (202) — unlearn & switch via Book "Soothsaying for Dummies" in Tanaris (150g)
  { line: 202, id: 20219, quests: [[3630, 3632, 3634, 3635, 3637], [3641, 3643]], unlearn: [1500000], relearn: 0, switchObject: SOOTHSAYING_BOOK },
  { line: 202, id: 20222, quests: [[3526, 3629, 3633, 4181], [3639]], unlearn: [1500000], relearn: 0, switchObject: SOOTHSAYING_BOOK },
];

const sideOfRaces = (mask) => (mask <= 0 || (mask & ALLIANCE && mask & HORDE) ? null : mask & ALLIANCE ? 'Alliance' : mask & HORDE ? 'Horde' : null);

export function readSpecs(recipes, acquisition) {
  const client = openLocale('enUS'), ruClient = openLocale('ruRU'), places = openPlaces();
  const spellsEn = new Dbc(client.read('DBFilesClient\\Spell.dbc')), spEnRow = spellsEn.index();
  const spellsRu = new Dbc(ruClient.read('DBFilesClient\\Spell.dbc')), spRuRow = spellsRu.index();
  const icons = new Dbc(client.read('DBFilesClient\\SpellIcon.dbc')), iconRow = icons.index();
  const factionTpl = new Dbc(client.read('DBFilesClient\\FactionTemplate.dbc')), ftRow = factionTpl.index();
  const factionDbc = new Dbc(client.read('DBFilesClient\\Faction.dbc')), fRow = factionDbc.index();
  const questSortDbc = new Dbc(client.read('DBFilesClient\\QuestSort.dbc')), qsRow = questSortDbc.index();
  const holidayNamesDbc = new Dbc(client.read('DBFilesClient\\HolidayNames.dbc'));
  const holidayNamesSet = new Set();
  for (let i = 0; i < holidayNamesDbc.rows; i++) holidayNamesSet.add(holidayNamesDbc.string(i, 1).toLowerCase());

  const iconName = (spellId) => {
    const row = spEnRow.get(spellId);
    const ic = row !== undefined ? spellsEn.uint(row, 133) : 0;
    return iconRow.has(ic) ? icons.string(iconRow.get(ic), 1).replace(/^.*\\/, '').trim() : '';
  };

  // Faction helpers (same rule as acquire.mjs and DungeonJourney #1/#9).
  const creature = new Map(readTable('creature_template', ['entry', 'name', 'faction', 'gossip_menu_id']).map((r) => [r.entry, r]));
  const gameobj = new Map(readTable('gameobject_template', ['entry', 'name']).map((r) => [r.entry, r]));
  const sideOfNpc = (entry) => {
    const f = creature.get(entry)?.faction;
    if (!ftRow.has(f)) return null;
    const row = ftRow.get(f);
    const enemies = factionTpl.uint(row, 5), fGroup = factionTpl.uint(row, 3), friends = factionTpl.uint(row, 4);
    const eA = Boolean(enemies & 2), eH = Boolean(enemies & 4);
    if (eA !== eH) return eA ? 'Horde' : 'Alliance';
    const fA = Boolean((fGroup | friends) & 2), fH = Boolean((fGroup | friends) & 4);
    return fA !== fH ? (fA ? 'Alliance' : 'Horde') : null;
  };
  const repFactionOfNpc = (entry) => {
    const f = creature.get(entry)?.faction;
    if (!ftRow.has(f)) return null;
    const fid = factionTpl.uint(ftRow.get(f), 1);
    return fRow.has(fid) && factionDbc.int(fRow.get(fid), 1) >= 0 ? fid : null;
  };

  // Verify Alchemy unlearn cost directly from gossip_menu_option (fails if AzerothCore ever changes it).
  const gossipOpts = readTable('gossip_menu_option', ['MenuID', 'OptionID', 'ActionMenuID', 'BoxMoney']);
  const byMenu = new Map();
  for (const g of gossipOpts) { if (!byMenu.has(g.MenuID)) byMenu.set(g.MenuID, []); byMenu.get(g.MenuID).push(g); }
  for (const npcId of [17909, 19052, 22427]) {
    const menu = creature.get(npcId)?.gossip_menu_id;
    const subMenus = (byMenu.get(menu) ?? []).map((o) => o.ActionMenuID).filter(Boolean);
    const fee = subMenus.flatMap((m) => byMenu.get(m) ?? []).map((o) => o.BoxMoney).find((v) => v > 0);
    if (fee !== 1500000) throw new Error(`Alchemy unlearn fee changed on NPC ${npcId}: got ${fee}`);
  }

  // Exclusive recipes per specialization (computed directly from acquisition sources).
  const specIds = new Set(SPEC_DEFS.map((s) => s.id));
  const recipesBySpec = new Map([...specIds].map((id) => [id, new Set()]));
  for (const r of recipes) {
    for (const s of acquisition.sources.get(r.id) ?? []) {
      if (s[0] === 'trainer' && s[5] && specIds.has(s[5])) recipesBySpec.get(s[5]).add(r.id);
      else if (s[0] === 'item') {
        const p = acquisition.patterns.get(s[1]);
        if (p?.spell && specIds.has(p.spell)) recipesBySpec.get(p.spell).add(r.id);
      } else if (s[0] === 'gossip' && s[1].spell && specIds.has(s[1].spell)) recipesBySpec.get(s[1].spell).add(r.id);
    }
  }

  // Extra item procs from AzerothCore skill_extra_item_template (both spec aggregates and exact per-recipe map).
  const recipeIdSet = new Set(recipes.map((r) => r.id));
  const extraBySpec = new Map();
  const procs = new Map();
  for (const row of readTable('skill_extra_item_template', ['spellId', 'requiredSpecialization', 'additionalCreateChance', 'additionalMaxNum'])) {
    if (!specIds.has(row.requiredSpecialization)) continue;
    const e = extraBySpec.get(row.requiredSpecialization) ?? { count: 0, chance: row.additionalCreateChance, max: row.additionalMaxNum };
    e.count++;
    e.chance = Math.max(e.chance, row.additionalCreateChance);
    e.max = Math.max(e.max, row.additionalMaxNum);
    extraBySpec.set(row.requiredSpecialization, e);
    if (recipeIdSet.has(row.spellId)) {
      procs.set(row.spellId, [row.requiredSpecialization, row.additionalCreateChance, row.additionalMaxNum]);
    }
  }

  // AzerothCore quest tables + all 12 DungeonJourney quest availability conditions.
  const quests = new Map(readTable('quest_template', ['ID', 'MinLevel', 'QuestSortID', 'AllowableRaces', 'LogTitle', 'StartItem',
    'RequiredItemId1', 'RequiredItemId2', 'RequiredItemId3', 'RequiredItemId4', 'RequiredItemId5', 'RequiredItemId6',
    'RequiredItemCount1', 'RequiredItemCount2', 'RequiredItemCount3', 'RequiredItemCount4', 'RequiredItemCount5', 'RequiredItemCount6']).map((q) => [q.ID, q]));
  const addons = new Map(readTable('quest_template_addon', ['ID', 'MaxLevel', 'AllowableClasses', 'PrevQuestID', 'NextQuestID',
    'ExclusiveGroup', 'RequiredSkillID', 'RequiredSkillPoints', 'RequiredMinRepFaction', 'RequiredMinRepValue',
    'RequiredMaxRepFaction', 'RequiredMaxRepValue', 'BreadcrumbForQuestId']).map((a) => [a.ID, a]));
  const disabledQuests = new Set(readTable('disables', ['sourceType', 'entry']).filter((d) => d.sourceType === 1).map((d) => d.entry));
  const conds = readTable('conditions', ['SourceTypeOrReferenceId', 'SourceEntry', 'ElseGroup', 'ConditionTypeOrReference', 'ConditionValue1', 'ConditionValue2', 'NegativeCondition'])
    .filter((c) => c.SourceTypeOrReferenceId === 19);

  // Reverse NextQuestID index and ExclusiveGroup index.
  const nextToPrev = new Map(), exclGroups = new Map();
  for (const a of addons.values()) {
    if (a.NextQuestID > 0) {
      if (!nextToPrev.has(a.NextQuestID)) nextToPrev.set(a.NextQuestID, []);
      nextToPrev.get(a.NextQuestID).push(a.ID);
    }
    if (a.ExclusiveGroup > 0) {
      if (!exclGroups.has(a.ExclusiveGroup)) exclGroups.set(a.ExclusiveGroup, []);
      exclGroups.get(a.ExclusiveGroup).push(a.ID);
    }
  }
  const qStarters = new Map();
  for (const s of readTable('creature_queststarter', ['id', 'quest'])) {
    if (!qStarters.has(s.quest)) qStarters.set(s.quest, []);
    qStarters.get(s.quest).push(s.id);
  }

  // Spawn coordinates for any NPC or object not already in acquisition.npcs / acquisition.objects.
  const cSpawns = new Map();
  for (const s of readTable('creature', ['id1', 'map', 'position_x', 'position_y', 'position_z'])) {
    if (!cSpawns.has(s.id1)) cSpawns.set(s.id1, []);
    cSpawns.get(s.id1).push(s);
  }
  const oSpawns = new Map();
  for (const s of readTable('gameobject', ['id', 'map', 'position_x', 'position_y', 'position_z'])) {
    if (!oSpawns.has(s.id)) oSpawns.set(s.id, []);
    oSpawns.get(s.id).push(s);
  }
  const extraPlaces = new Set(), extraFactions = new Set(), extraItems = new Set(), extraQuests = new Set(), extraNpcs = new Set(), extraObjects = new Set();

  const ensureNpc = (id) => {
    extraNpcs.add(id);
    if (acquisition.npcs.has(id)) return;
    const sp = (cSpawns.get(id) ?? [])[0];
    const at = sp ? places.zoneAt(sp.map, sp.position_x, sp.position_y, sp.position_z) : null;
    const place = at?.zone ?? (sp ? -sp.map : null);
    const faction = repFactionOfNpc(id);
    if (place) extraPlaces.add(place);
    if (faction) extraFactions.add(faction);
    acquisition.npcs.set(id, { place, x: at?.x ?? null, y: at?.y ?? null, side: sideOfNpc(id), more: false, faction, event: null });
  };
  const ensureObject = (id) => {
    extraObjects.add(id);
    if (acquisition.objects.has(id)) return;
    const sp = (oSpawns.get(id) ?? [])[0];
    const at = sp ? places.zoneAt(sp.map, sp.position_x, sp.position_y, sp.position_z) : null;
    const place = at?.zone ?? (sp ? -sp.map : null);
    if (place) extraPlaces.add(place);
    acquisition.objects.set(id, { place, x: at?.x ?? null, y: at?.y ?? null, side: null, more: false, faction: null, event: null });
  };

  // Audit and pack one quest with all 12 AzerothCore availability conditions + spells.
  const questData = new Map();
  const buildQuest = (qid, spec) => {
    if (disabledQuests.has(qid)) throw new Error(`Specialization quest ${qid} is disabled in disables.sql`);
    const q = quests.get(qid);
    if (!q) throw new Error(`Specialization quest ${qid} is missing from quest_template.sql`);
    const a = addons.get(qid) ?? {};
    // #12 Holiday check
    if (q.QuestSortID < 0 && qsRow.has(-q.QuestSortID) && holidayNamesSet.has(questSortDbc.string(qsRow.get(-q.QuestSortID), 1).toLowerCase())) {
      throw new Error(`Specialization quest ${qid} belongs to a seasonal holiday`);
    }
    // #1/#2 Side & race mask (inherit side when all prerequisite quests belong to one side, e.g. Q3643).
    let side = sideOfRaces(q.AllowableRaces);
    const races = q.AllowableRaces > 0 && q.AllowableRaces !== ALLIANCE && q.AllowableRaces !== HORDE ? q.AllowableRaces : null;
    // #3 Class mask
    const classes = a.AllowableClasses > 0 ? a.AllowableClasses : null;
    // #6 Earlier quests (PrevQuestID + any quest whose NextQuestID points here + conditions type 8)
    const prev = new Set();
    if (a.PrevQuestID > 0) prev.add(a.PrevQuestID);
    for (const p of nextToPrev.get(qid) ?? []) prev.add(p);
    if (!side && prev.size > 0) {
      const prevSides = new Set([...prev].map((pid) => sideOfRaces(quests.get(pid)?.AllowableRaces ?? 0)));
      if (prevSides.size === 1) side = [...prevSides][0];
    }
    // Check AzerothCore conditions rows (sourceType 19) and fail if any unmapped type appears.
    const needsItem = [], forbidsItem = [], needsSpell = [], forbidsSpell = [];
    if (spec.parent) needsSpell.push(spec.parent);
    for (const c of conds.filter((x) => x.SourceEntry === qid)) {
      if (c.ConditionTypeOrReference === 8 && !c.NegativeCondition) prev.add(c.ConditionValue1);
      else if (c.ConditionTypeOrReference === 2) (c.NegativeCondition ? forbidsItem : needsItem).push(c.ConditionValue1);
      else if (c.ConditionTypeOrReference === 25) (c.NegativeCondition ? forbidsSpell : needsSpell).push(c.ConditionValue1);
      else throw new Error(`Unmapped condition type ${c.ConditionTypeOrReference} on specialization quest ${qid}`);
    }
    // #7 Exclusive group (other quests in the same group)
    const excl = (a.ExclusiveGroup > 0 ? exclGroups.get(a.ExclusiveGroup) ?? [] : []).filter((id) => id !== qid);
    // #8 Reputation
    const minRep = a.RequiredMinRepFaction > 0 ? [a.RequiredMinRepFaction, a.RequiredMinRepValue] : null;
    const maxRep = a.RequiredMaxRepFaction > 0 ? [a.RequiredMaxRepFaction, a.RequiredMaxRepValue] : null;
    if (minRep) extraFactions.add(minRep[0]);
    if (maxRep) extraFactions.add(maxRep[0]);
    // #9 Quest givers (with faction talkability via PF.Data.npcs)
    const givers = (qStarters.get(qid) ?? []).sort((x, y) => x - y);
    givers.forEach(ensureNpc);
    // Turn-in items (skip StartItem given by the quest giver itself, e.g. delivery letters or beacons).
    const items = [];
    for (let i = 1; i <= 6; i++) {
      const itemId = q[`RequiredItemId${i}`], count = q[`RequiredItemCount${i}`];
      if (itemId > 0 && count > 0 && itemId !== q.StartItem) { items.push([itemId, count]); extraItems.add(itemId); }
    }
    extraQuests.add(qid);
    for (const p of prev) extraQuests.add(p);
    const out = {
      side, races, classes,
      minLevel: q.MinLevel || null, maxLevel: a.MaxLevel || null,
      skill: a.RequiredSkillID ? [a.RequiredSkillID, a.RequiredSkillPoints || 0] : null,
      prev: [...prev].sort((x, y) => x - y),
      exclusive: excl.sort((x, y) => x - y),
      minRep, maxRep,
      needsItem, forbidsItem, needsSpell, forbidsSpell,
      givers, items,
    };
    questData.set(qid, out);
    return qid;
  };

  // Assemble specs grouped by profession.
  const byLine = new Map();
  for (const def of SPEC_DEFS) {
    const chain = def.quests.map((group) => group.map((qid) => buildQuest(qid, def)));
    (def.switchNpcs ?? []).forEach(ensureNpc);
    if (def.switchObject) ensureObject(def.switchObject);

    // Derive minimum skill and character level directly from the verified AzerothCore quests.
    const firstQuests = chain[0].map((qid) => questData.get(qid));
    const skill = Math.min(...firstQuests.map((q) => q.skill?.[1] ?? 0));
    const level = Math.min(...firstQuests.map((q) => q.minLevel ?? 0));
    const extra = extraBySpec.get(def.id);
    const entry = {
      id: def.id,
      icon: iconName(def.id),
      parent: def.parent || null,
      skill, level,
      recipes: [...recipesBySpec.get(def.id)].sort((a, b) => a - b),
      extra: extra ? [extra.count, extra.chance, extra.max] : null,
      steps: chain,
      unlearn: def.unlearn,
      relearn: def.relearn || null,
      switchNpcs: def.switchNpcs ?? [],
      switchObject: def.switchObject || null,
      dropSubFirst: def.dropSubFirst || null,
    };
    if (!byLine.has(def.line)) byLine.set(def.line, []);
    byLine.get(def.line).push(entry);
  }

  // Bilingual names & descriptions for all specs, quests, NPCs, objects, places, factions.
  const names = {
    specs: { enUS: {}, ruRU: {} },
    specDesc: { enUS: {}, ruRU: {} },
  };
  for (const def of SPEC_DEFS) {
    const re = spEnRow.get(def.id), rr = spRuRow.get(def.id);
    if (re === undefined || rr === undefined) throw new Error(`Spec spell ${def.id} missing from Spell.dbc`);
    names.specs.enUS[def.id] = spellsEn.string(re, 136);
    names.specs.ruRU[def.id] = spellsRu.string(rr, 144);
    names.specDesc.enUS[def.id] = spellsEn.string(re, 170).replace(/\r?\n/g, ' ').trim();
    names.specDesc.ruRU[def.id] = spellsRu.string(rr, 178).replace(/\r?\n/g, ' ').trim();
  }

  // Merge any newly referenced NPCs, objects, quests, places, factions into acquisition.names.
  for (const id of extraNpcs) if (!acquisition.names.npcs.enUS[id]) acquisition.names.npcs.enUS[id] = creature.get(id).name;
  for (const id of extraObjects) if (!acquisition.names.objects.enUS[id]) acquisition.names.objects.enUS[id] = gameobj.get(id).name;
  for (const id of extraQuests) if (!acquisition.names.quests.enUS[id] && quests.has(id)) acquisition.names.quests.enUS[id] = quests.get(id).LogTitle;
  for (const [kind, table, key, col, set] of [
    ['npcs', 'creature_template_locale', 'entry', 'Name', extraNpcs],
    ['objects', 'gameobject_template_locale', 'entry', 'name', extraObjects],
    ['quests', 'quest_template_locale', 'ID', 'Title', extraQuests],
  ]) {
    for (const r of readTable(table, [key, 'locale', col])) {
      if (r.locale === 'ruRU' && r[col] && set.has(r[key])) acquisition.names[kind].ruRU[r[key]] = r[col];
    }
  }
  for (const [locale, offset] of Object.entries(LOCALES)) {
    const c = openLocale(locale), dbc = (name) => new Dbc(c.read(`DBFilesClient\\${name}.dbc`));
    const areas = dbc('AreaTable'), maps = dbc('Map'), rep = dbc('Faction');
    const aRow = areas.index(), mRow = maps.index(), rRow = rep.index();
    for (const p of extraPlaces) {
      if (!acquisition.names.places[locale][p]) acquisition.names.places[locale][p] = p > 0 ? areas.string(aRow.get(p), 11 + offset) : maps.string(mRow.get(-p), 5 + offset);
    }
    for (const f of extraFactions) {
      if (!acquisition.names.factions[locale][f]) acquisition.names.factions[locale][f] = rep.string(rRow.get(f), 23 + offset);
    }
    c.close();
  }

  client.close();
  ruClient.close();
  places.close();
  return { byLine, quests: questData, procs, items: extraItems, names };
}
