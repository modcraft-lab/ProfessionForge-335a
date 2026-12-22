// Generates reference TradeSkillMaster 2.8.3 (WoW 3.3.5a) group import strings from ProfessionForge/Data/*
// and writes docs/TSM_GROUPS.md with scan recommendations per profession.
//
// Usage: node tools/build_tsm_groups.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createVM } from './lib/wow_vm.mjs';
import { readTable } from './lib/sql.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

// Extra tradeable profession materials that combine via right-click, prospecting, salvage, vellum enchanting or JC dailies
// rather than appearing as a direct Spell.dbc TradeSkill reagent (verified against AzerothCore 3.3.5a item_template + loot tables).
const EXTRA_TRADEABLE = [
  { id: 22575, cls: 7, sub: 10, ilvl: 65, q: 1, maker: 0, en: 'Mote of Life', ru: 'Частица жизни' },
  { id: 22576, cls: 7, sub: 10, ilvl: 65, q: 1, maker: 0, en: 'Mote of Mana', ru: 'Частица маны' },
  { id: 34053, cls: 7, sub: 12, ilvl: 80, q: 3, maker: 0, en: 'Small Dream Shard', ru: 'Маленький осколок грез' },
  { id: 38682, cls: 7, sub: 14, ilvl: 1, q: 1, maker: 773, en: 'Armor Vellum', ru: 'Материал для свитка брони' },
  { id: 37602, cls: 7, sub: 14, ilvl: 40, q: 1, maker: 773, en: 'Armor Vellum II', ru: 'Материал для свитка брони II' },
  { id: 43145, cls: 7, sub: 14, ilvl: 65, q: 1, maker: 773, en: 'Armor Vellum III', ru: 'Материал для свитка брони III' },
  { id: 39349, cls: 7, sub: 15, ilvl: 1, q: 1, maker: 773, en: 'Weapon Vellum', ru: 'Материал для свитка оружия' },
  { id: 39350, cls: 7, sub: 15, ilvl: 40, q: 1, maker: 773, en: 'Weapon Vellum II', ru: 'Материал для свитка оружия II' },
  { id: 43146, cls: 7, sub: 15, ilvl: 65, q: 1, maker: 773, en: 'Weapon Vellum III', ru: 'Материал для свитка оружия III' },
  { id: 46849, cls: 7, sub: 4, ilvl: 80, q: 2, maker: 0, en: 'Titanium Powder', ru: 'Титановый порошок' },
  { id: 43297, cls: 7, sub: 4, ilvl: 80, q: 2, maker: 0, en: 'Damaged Necklace', ru: 'Поврежденное ожерелье' },
  { id: 22459, cls: 3, sub: 8, ilvl: 70, q: 4, maker: 333, en: 'Void Sphere', ru: 'Сфера Бездны' },
  { id: 22460, cls: 3, sub: 8, ilvl: 70, q: 3, maker: 333, en: 'Prismatic Sphere', ru: 'Радужная сфера' },
  { id: 17771, cls: 7, sub: 7, ilvl: 60, q: 5, maker: 186, en: 'Elementium Bar', ru: 'Элементиевый слиток' },
  { id: 22788, cls: 7, sub: 9, ilvl: 67, q: 1, maker: 0, en: 'Flame Cap', ru: 'Огненный зев' },
  { id: 22797, cls: 7, sub: 9, ilvl: 70, q: 1, maker: 0, en: 'Nightmare Seed', ru: 'Зерно кошмарника' },
  { id: 42780, cls: 12, sub: 0, ilvl: 80, q: 1, maker: 0, en: 'Relic of Ulduar', ru: 'Реликвия Ульдуара' },
];

// Exported raw data from ProfessionForge Lua tables (stays 100% synced with Data/*).
function loadProfessionData() {
  const vm = createVM('ruRU');
  const helper = `
local _, PF = ...
local Recipes = PF.Engine.Recipes
local items, goods, sources = PF.Data.items, PF.Data.goods, PF.Data.sources
local enItems, ruItems = PF.Locales.names.enUS.items, PF.Locales.names.ruRU.items

function ExportTsmData()
    local reagents, maker, specTurnins = {}, {}, {}
    for id, r in pairs(PF.Data.recipes) do
        local src = sources[id]
        local unused = src and #src == 1 and src[1][1] == "unused"
        if not unused then
            local line = r[1]
            local prod = not Recipes.IsEnchant(id) and Recipes.Product(id)
            if prod and not maker[prod] then maker[prod] = line end
            for item in Recipes.Reagents(id) do
                reagents[item] = reagents[item] or {}
                reagents[item][line] = true
            end
        end
    end
    for _, q in pairs(PF.Data.specQuests or {}) do
        for _, it in ipairs(q.items or {}) do specTurnins[it[1]] = true end
    end

    local rLines, pLines, sLines = {}, {}, {}
    for item, lineMap in pairs(reagents) do
        local d = items[item]
        if d and not d[9] and not goods[item] then
            local lines = {}
            for l in pairs(lineMap) do table.insert(lines, l) end
            table.sort(lines)
            table.insert(rLines, table.concat({
                item, d[2] or 0, d[3] or 0, d[4] or 0, d[6] or 0,
                maker[item] or 0, table.concat(lines, "+"), enItems[item] or "", ruItems[item] or ""
            }, "\\t"))
        end
    end

    local seenProd = {}
    for id, r in pairs(PF.Data.recipes) do
        local src = sources[id]
        local unused = src and #src == 1 and src[1][1] == "unused"
        local prod = not unused and not Recipes.IsEnchant(id) and Recipes.Product(id)
        if prod and not seenProd[prod] and not reagents[prod] and not goods[prod] then
            seenProd[prod] = true
            local d = items[prod]
            if d and not d[9] then
                local yellow = Recipes.Thresholds(id)
                table.insert(pLines, table.concat({
                    prod, r[1], yellow, d[2] or 0, d[3] or 0, d[4] or 0, d[6] or 0,
                    enItems[prod] or "", ruItems[prod] or ""
                }, "\\t"))
            end
        end
    end

    for item in pairs(specTurnins) do
        local d = items[item]
        if d and not d[9] and not reagents[item] and not goods[item] then
            table.insert(sLines, table.concat({ item, enItems[item] or "", ruItems[item] or "" }, "\\t"))
        end
    end
    return table.concat(rLines, "\\n") .. "\\n===PROD===\\n" .. table.concat(pLines, "\\n") .. "\\n===SPEC===\\n" .. table.concat(sLines, "\\n")
end
`;
  const tmp = path.join(root, 'tools', '.tsm_export_tmp.lua');
  fs.writeFileSync(tmp, helper, 'utf8');
  try {
    vm.run('tools/.tsm_export_tmp.lua');
    const [rRaw, pRaw, sRaw] = vm.call('ExportTsmData', '').split('\n===PROD===\n').flatMap((part, i) =>
      i === 1 ? part.split('\n===SPEC===\n') : [part]
    );
    const reagents = rRaw.split('\n').filter(Boolean).map((l) => {
      const [id, q, cls, sub, ilvl, maker, lines, en, ru] = l.split('\t');
      return { id: +id, q: +q, cls: +cls, sub: +sub, ilvl: +ilvl, maker: +maker, lines, en, ru };
    });
    const products = pRaw.split('\n').filter(Boolean).map((l) => {
      const [id, line, yellow, q, cls, sub, ilvl, en, ru] = l.split('\t');
      return { id: +id, line: +line, yellow: +yellow, q: +q, cls: +cls, sub: +sub, ilvl: +ilvl, en, ru };
    });
    const specTurnins = sRaw.split('\n').filter(Boolean).map((l) => {
      const [id, en, ru] = l.split('\t');
      return { id: +id, en, ru };
    });
    return { reagents, products, specTurnins };
  } finally {
    fs.unlinkSync(tmp);
  }
}

const PEARLS = new Set([4611, 5498, 5500, 7971, 13926, 24478, 24479, 36783, 36784]);
const CLASSIC_GEMS_QUEST = new Set([11754, 18335]); // Black Diamond, Pristine Black Diamond
const RAID_ORBS = new Set([12811, 17010, 17011, 20520, 22682, 23572, 30183, 32428, 34664, 42780, 43102, 45087, 47556, 49908]);
const HOLIDAY_COOK = new Set([17194, 17196, 17202, 44834, 44835, 44853, 44854, 44855, 46784, 46793, 46796, 46797]);
const STONE_RAW = new Set([2835, 2836, 2838, 7912, 12365, 12809, 22202, 22203]);
const STONE_GRIND = new Set([3470, 3478, 3486, 7966, 12644]);
const ENCH_RODS = new Set([6338, 11128, 11144, 16206, 25843, 25844, 25845, 41745]);
const ORE_IDS = new Set([2770, 2771, 2772, 2775, 2776, 3858, 7911, 10620, 11370, 18562, 23424, 23425, 23426, 23427, 36909, 36910, 36912]);

function expTier(ilvl, classicMax, tbcMax) {
  if (ilvl <= classicMax) return 'Класика';
  if (ilvl <= tbcMax) return 'Запределля';
  return 'Нордскол';
}

// Classifies every tradeable crafting reagent into a single clean Ukrainian TSM 2.8.3 subgroup path (` separated).
function classifyReagent(r) {
  // 1. Enchanting (including Greater Cosmic Essence 34055 which Blizzard misfiled under Elemental 7:10, and Vellums 7:14/7:15)
  if (r.cls === 7 && (r.sub === 14 || r.sub === 15)) return 'Зачарування`Пергаменти для чар';
  if (r.id === 34055) return 'Зачарування`Нордскол';
  if (r.cls === 7 && r.sub === 12) {
    if (ENCH_RODS.has(r.id)) return 'Зачарування`Заготовки жезлів';
    if (r.id >= 34052) return 'Зачарування`Нордскол';
    if (r.id >= 22445) return 'Зачарування`Запределля';
    return 'Зачарування`Класика';
  }

  // 2. Metal & Stone (7:7)
  if (r.cls === 7 && r.sub === 7) {
    if (STONE_RAW.has(r.id)) return 'Каміння`Сировина';
    if (STONE_GRIND.has(r.id)) return 'Каміння`Шліфувальне';
    if (ORE_IDS.has(r.id)) {
      if (r.id >= 36909) return 'Руда`Нордскол';
      if (r.id >= 23424) return 'Руда`Запределля';
      return 'Руда`Класика';
    }
    if (r.id >= 36913) return 'Злитки`Нордскол';
    if (r.id >= 23445) return 'Злитки`Запределля';
    return 'Злитки`Класика';
  }

  // 3. Gems & Pearls (3:* + Black Diamonds + Blue Pearl)
  if (PEARLS.has(r.id)) return 'Самоцвіти`Перлини';
  if (CLASSIC_GEMS_QUEST.has(r.id)) return 'Самоцвіти`Класика';
  if (r.cls === 3) {
    if (r.id >= 36917) return 'Самоцвіти`Нордскол';
    if (r.id >= 21929) return 'Самоцвіти`Запределля';
    return 'Самоцвіти`Класика';
  }

  // 4. Herbs (7:9 + Fire Leaf 39970)
  if ((r.cls === 7 && r.sub === 9) || r.id === 39970) {
    if (r.id >= 36901) return 'Трави`Нордскол';
    if (r.id >= 22785) return 'Трави`Запределля';
    return 'Трави`Класика';
  }

  // 5. Leather & Scales (7:6 + Brilliant Chromatic Scale 12607, Red Whelp Scale 7287, Gorilla Hair 4096)
  if (r.cls === 7 && r.sub === 6) {
    if (r.id >= 33567) return 'Шкіра і луска`Нордскол';
    if (r.id >= 21887 && r.id !== 20381 && r.id !== 20498 && r.id !== 20500 && r.id !== 20501) return 'Шкіра і луска`Запределля';
    return 'Шкіра і луска`Класика';
  }
  if (r.id === 12607 || r.id === 7287) return 'Шкіра і луска`Класика';

  // 6. Cloth & Silk (7:5)
  if (r.cls === 7 && r.sub === 5) {
    if (r.id >= 33470) return 'Тканина і павутина`Нордскол';
    if (r.id >= 21840) return 'Тканина і павутина`Запределля';
    return 'Тканина і павутина`Класика';
  }

  // 7. Elements (7:10)
  if (r.cls === 7 && r.sub === 10) {
    if (r.id >= 35622) return 'Стихії`Нордскол';
    if (r.id >= 21884) return 'Стихії`Запределля';
    return 'Стихії`Класика';
  }

  // 8. Inscription Pigments & Inks (blended into 7:11 and 7:1 by Blizzard)
  if (r.lines === '773' && r.cls === 7 && r.sub === 11) return 'Начертання`Барвники';
  if (r.lines === '773' && r.cls === 7 && r.sub === 1) return 'Начертання`Чорнила';

  // 9. Jewelcrafting intermediates (7:4)
  if (r.cls === 7 && r.sub === 4) return 'Напівфабрикати`Ювелірка';

  // 10. Engineering parts, devices, explosives (7:1, 7:2, 7:3)
  if (r.cls === 7 && (r.sub === 1 || r.sub === 2 || r.sub === 3)) {
    if (r.id === 9061) return 'Напівфабрикати`Алхімія'; // Goblin Rocket Fuel
    return 'Напівфабрикати`Інженерія';
  }

  // 11. Alchemy oils, potions, elixirs, flasks used as crafting reagents
  if ((r.cls === 0 && (r.sub === 1 || r.sub === 2 || r.sub === 3 || r.sub === 8))
      || [6370, 6371, 9210, 13423, 40195, 44958].includes(r.id)) {
    return 'Напівфабрикати`Алхімія';
  }

  // 12. Cooking (7:8, 0:5, Northern Spices 43007, Alchemy fish 6358/6359/13422/13757/40199, Dig Rat 5051, Holidays)
  if (HOLIDAY_COOK.has(r.id)) return 'Кулінарія`Свята';
  if (r.id === 43007 || r.id === 40199) return 'Кулінарія`Нордскол';
  if (r.id === 6358 || r.id === 6359 || r.id === 13422 || r.id === 13757 || r.id === 5051) return 'Кулінарія`Класика';
  if (r.cls === 7 && r.sub === 8) {
    if (r.id === 21024) return 'Кулінарія`Класика';
    return `Кулінарія\`${expTier(r.ilvl, 55, 65)}`;
  }
  if (r.cls === 0 && r.sub === 5) {
    return `Кулінарія\`${expTier(r.ilvl, 55, 65)}`;
  }

  // 13. Raid orbs & rare drops vs misc reagents
  if (RAID_ORBS.has(r.id)) return 'Рідкісні і трофеї`Сфери і рейди';
  return 'Рідкісні і трофеї`Трофеї і інше';
}

// Classifies high-demand WotLK level-80 crafted products (strictly disjoint from reagents) for AuctionDB profit & selling.
function classifyProduct(p) {
  // Cut WotLK gems (755, class 3: rare/epic/meta ilvl >= 80 + Northrend uncommon cuts 39900..39992 & Enchanted Pearl 42701)
  if (p.line === 755 && p.cls === 3) {
    if (p.ilvl >= 80) {
      if (p.sub === 6) return 'Ювелірка`Мета-самоцвіти';
      if (p.q === 4) return 'Ювелірка`Епічні самоцвіти';
      if (p.q === 3) return 'Ювелірка`Сині самоцвіти';
    }
    if ((p.id >= 39900 && p.id <= 39992) || p.id === 42701) return 'Ювелірка`Зелені і досконалі';
    return null;
  }
  // WotLK Alchemy flasks, potions & elixirs (171, WotLK item IDs >= 33000)
  if (p.line === 171 && p.id >= 33000 && p.cls === 0) {
    if (p.sub === 3) return 'Алхімія`Настої';
    if (p.sub === 1 || p.sub === 2) return 'Алхімія`Зілля і еліксири';
    return null;
  }
  // All Glyphs (class 16) + WotLK Inscription scrolls & Darkmoon Card of the North
  if (p.line === 773) {
    if (p.cls === 16) return 'Начертання`Символи';
    if (p.id === 44318) return 'Начертання`Карти Новолуния';
    if (p.id >= 37000 && (p.cls === 0 || p.cls === 4 || p.cls === 15)) return 'Начертання`Сувої і карти';
    return null;
  }
  // WotLK Raid Food & Feasts (185, WotLK item IDs >= 34000)
  if (p.line === 185 && p.id >= 34000 && p.yellow >= 350 && p.cls === 0 && p.sub === 5) {
    return 'Кулінарія`Рейдова їжа і бенкети';
  }
  // WotLK Enhancements (Belt Buckle, Weapon Chains, Leg Armor, Spellthreads), WotLK Bags & Engineering ammo/scopes/bombs/kits
  if (p.id >= 37500 && p.yellow >= 350) {
    if (p.cls === 1) return 'Покращення і сумки`Сумки';
    if (p.line === 164 && (p.cls === 0 || p.id === 41611)) return 'Покращення і сумки`Пряжка і ланцюги';
    if ((p.line === 165 || p.line === 197) && p.cls === 0 && p.sub === 6) return 'Покращення і сумки`Накладки і нитки';
    if (p.line === 202) {
      if (p.cls === 6 || (p.cls === 0 && p.sub === 6) || [41167, 41508, 44413, 44739].includes(p.id)) {
        return 'Покращення і сумки`Набої і приціли';
      }
      if ([37567, 40771, 40772, 41119, 42546, 42641, 44951].includes(p.id)) {
        return 'Покращення і сумки`Вибухівка і прилади';
      }
    }
  }
  return null;
}

// Loads non-Spell.dbc WotLK tradeable products directly from pinned AzerothCore SQL tables:
// - 72 Perfect cut gems (skill_perfect_item_template)
// - 80 WotLK Scrolls of Enchant (item_template class=0, subclass=6, entry>=38950 excl. 45628, plus Mongoose 38925)
// - 43 Northrend Darkmoon individual cards (44260..44315), Decks (44259, 44276, 44294, 44326) & epic trinkets (42987..42990, 44253..44255)
function loadExtraSqlProducts() {
  const out = [];
  for (const r of readTable('skill_perfect_item_template', ['perfectItemType'])) {
    out.push({ id: r.perfectItemType, group: 'Ювелірка`Зелені і досконалі' });
  }
  const sqlItems = readTable('item_template', ['entry', 'name', 'class', 'subclass', 'bonding']);
  for (const r of sqlItems) {
    if (r.bonding === 1) continue;
    if (r.class === 0 && r.subclass === 6 && /^Scroll of Enchant /i.test(r.name)) {
      if ((r.entry >= 38950 && r.entry !== 45628) || r.entry === 38925) {
        out.push({ id: r.entry, group: 'Зачарування`Свитки чар' });
      }
    } else if (
      (r.entry >= 44260 && r.entry <= 44330 && /\b of (Nobles|Prisms|Undeath|Chaos)$/i.test(r.name))
      || [44259, 44276, 44294, 44326, 42987, 42988, 42989, 42990, 44253, 44254, 44255].includes(r.entry)
    ) {
      out.push({ id: r.entry, group: 'Начертання`Карти Новолуния' });
    }
  }
  return out;
}

// Exact JS port of TSM 2.8.3's TSM:ImportGroup() validation (TradeSkillMaster/Core/Groups.lua:1296).
function validateTsm283String(importStr) {
  const seen = new Map();
  let currentSub = '';
  for (const raw of importStr.split(',')) {
    const str = raw.trim();
    const noSpace = str.replace(/ /g, '');
    if (/^\d+$/.test(noSpace)) {
      const id = Number(noSpace);
      if (seen.has(id)) throw new Error(`Duplicate item ${id} in "${seen.get(id)}" and "${currentSub}"`);
      seen.set(id, currentSub);
    } else if (noSpace.startsWith('group:')) {
      const sub = str.slice(str.indexOf(':') + 1);
      if (!sub || sub.includes(',')) throw new Error(`Invalid group header "${str}"`);
      currentSub = sub;
    } else {
      throw new Error(`TSM 2.8.3 rejects token "${str}" (must be bare itemID or group:<path>)`);
    }
  }
  return seen;
}

function buildImportString(groupsMap, orderedKeys) {
  const tokens = [];
  for (const key of orderedKeys) {
    const ids = [...(groupsMap.get(key) || [])].sort((a, b) => a - b);
    if (ids.length === 0) continue;
    tokens.push(`group:${key}`);
    for (const id of ids) tokens.push(String(id));
  }
  const str = tokens.join(',');
  validateTsm283String(str);
  return str;
}

function main() {
  const { reagents, products, specTurnins } = loadProfessionData();
  const reagentMap = new Map();
  const reagentIds = new Set();

  for (const r of [...reagents, ...EXTRA_TRADEABLE]) {
    if (reagentIds.has(r.id)) continue;
    reagentIds.add(r.id);
    const group = classifyReagent(r);
    if (!reagentMap.has(group)) reagentMap.set(group, []);
    reagentMap.get(group).push(r.id);
  }

  const reagentOrder = [
    'Руда`Класика', 'Руда`Запределля', 'Руда`Нордскол',
    'Злитки`Класика', 'Злитки`Запределля', 'Злитки`Нордскол',
    'Каміння`Сировина', 'Каміння`Шліфувальне',
    'Самоцвіти`Класика', 'Самоцвіти`Перлини', 'Самоцвіти`Запределля', 'Самоцвіти`Нордскол',
    'Трави`Класика', 'Трави`Запределля', 'Трави`Нордскол',
    'Шкіра і луска`Класика', 'Шкіра і луска`Запределля', 'Шкіра і луска`Нордскол',
    'Тканина і павутина`Класика', 'Тканина і павутина`Запределля', 'Тканина і павутина`Нордскол',
    'Зачарування`Класика', 'Зачарування`Запределля', 'Зачарування`Нордскол',
    'Зачарування`Заготовки жезлів', 'Зачарування`Пергаменти для чар',
    'Стихії`Класика', 'Стихії`Запределля', 'Стихії`Нордскол',
    'Начертання`Барвники', 'Начертання`Чорнила',
    'Кулінарія`Класика', 'Кулінарія`Запределля', 'Кулінарія`Нордскол', 'Кулінарія`Свята',
    'Напівфабрикати`Ювелірка', 'Напівфабрикати`Інженерія', 'Напівфабрикати`Алхімія',
    'Рідкісні і трофеї`Сфери і рейди', 'Рідкісні і трофеї`Трофеї і інше',
  ];

  // Verify no subgroup was missed from reagentOrder
  for (const k of reagentMap.keys()) {
    if (!reagentOrder.includes(k)) throw new Error(`Unordered reagent group: ${k}`);
  }

  const prodMap = new Map();
  const prodIds = new Set();
  for (const p of products) {
    if (reagentIds.has(p.id) || prodIds.has(p.id)) continue;
    const group = classifyProduct(p);
    if (!group) continue;
    prodIds.add(p.id);
    if (!prodMap.has(group)) prodMap.set(group, []);
    prodMap.get(group).push(p.id);
  }
  for (const ep of loadExtraSqlProducts()) {
    if (reagentIds.has(ep.id) || prodIds.has(ep.id)) continue;
    prodIds.add(ep.id);
    if (!prodMap.has(ep.group)) prodMap.set(ep.group, []);
    prodMap.get(ep.group).push(ep.id);
  }
  for (const s of specTurnins) {
    if (reagentIds.has(s.id) || prodIds.has(s.id)) continue;
    prodIds.add(s.id);
    const group = 'Квести спеціалізацій';
    if (!prodMap.has(group)) prodMap.set(group, []);
    prodMap.get(group).push(s.id);
  }

  const prodOrder = [
    'Ювелірка`Зелені і досконалі', 'Ювелірка`Сині самоцвіти', 'Ювелірка`Епічні самоцвіти', 'Ювелірка`Мета-самоцвіти',
    'Зачарування`Свитки чар',
    'Алхімія`Настої', 'Алхімія`Зілля і еліксири',
    'Начертання`Символи', 'Начертання`Сувої і карти', 'Начертання`Карти Новолуния',
    'Кулінарія`Рейдова їжа і бенкети',
    'Покращення і сумки`Пряжка і ланцюги', 'Покращення і сумки`Накладки і нитки',
    'Покращення і сумки`Сумки', 'Покращення і сумки`Набої і приціли', 'Покращення і сумки`Вибухівка і прилади',
    'Квести спеціалізацій',
  ];

  const allReagentsStr = buildImportString(reagentMap, reagentOrder);
  const allProductsStr = buildImportString(prodMap, prodOrder);

  // Cross-validate zero overlap between Reagents and Products so both can coexist in ONE TSM profile.
  validateTsm283String(`${allReagentsStr},${allProductsStr}`);

  // Build top-level category chunks for selective import.
  const topCats = [...new Set(reagentOrder.map((k) => k.split('`')[0]))];
  const catStrings = topCats.map((cat) => {
    const subKeys = reagentOrder.filter((k) => k.startsWith(`${cat}\``));
    const subMap = new Map();
    let count = 0;
    for (const k of subKeys) {
      const sub = k.slice(cat.length + 1);
      const ids = reagentMap.get(k) || [];
      subMap.set(sub, ids);
      count += ids.length;
    }
    return { cat, count, subKeys, str: buildImportString(subMap, subKeys.map((k) => k.slice(cat.length + 1))) };
  });

  const prodCats = [...new Set(prodOrder.map((k) => k.split('`')[0]))];
  const prodCatStrings = prodCats.map((cat) => {
    const subKeys = prodOrder.filter((k) => k === cat || k.startsWith(`${cat}\``));
    const subMap = new Map();
    let count = 0;
    for (const k of subKeys) {
      const sub = k === cat ? '' : k.slice(cat.length + 1);
      const ids = prodMap.get(k) || [];
      count += ids.length;
      if (sub) subMap.set(sub, ids);
      else subMap.set(cat, ids);
    }
    const str = subKeys.length === 1 && subKeys[0] === cat
      ? [...(prodMap.get(cat) || [])].sort((a, b) => a - b).join(',')
      : buildImportString(subMap, subKeys.map((k) => k.slice(cat.length + 1)));
    validateTsm283String(str);
    return { cat, count, str };
  });

  // Render docs/TSM_GROUPS.md
  const lines = [
    '# Еталонні групи TradeSkillMaster 2.8.3 і сканування аукціону',
    '',
    `Згенеровано автоматично з бази аддона (\`node tools/build_tsm_groups.mjs\`). Усі рядки перевірено за точним парсером \`TSM:ImportGroup\` із \`TradeSkillMaster/Core/Groups.lua\` для **TSM 2.8.3 (WoW 3.3.5a)**: голі ItemID без префікса \`i:\`, розділювач підгруп \`\` \` \`\`, **0 дублів**, **0 персональних (BoP) предметів**.`,
    '',
    '## Чому групи влаштовані саме так',
    '',
    '1. **Правило TSM 2.8.3:** один предмет у профілі може належати **лише одній групі**. Якщо розкладати реагенти по професіях (`Ковальство`, `Ювелірка`, `Інженерія`), спільні злитки, каміння і стихії перезапишуть одне одного. Тому реагенти згруповано за **типом матеріалу → доповненням (`Класика / Запределля / Нордскол`)** — 100 % покриття всіх 11 професій без жодного конфлікту.',
    '2. **Чисті списки для швидкого сканування:** виключено всі `BoP`-предмети (їх не буває на аукціоні) і 59 дешевих товарів постійних торговців (колби, нитки, флюс, пергамент — `ProfessionForge` уже знає їхні точні ціни без аукціону). Додано всі 7 частиць Запределля (`22572–22578`), усі 6 кристалізованих стихій Нордсколу та виправлено `Велику космічну субстанцію` (`34055`, яку Blizzard помилково відніс до стихій).',
    '3. **Нуль перетинів із товарами на продаж:** блок **«Товари 80-го рівня»** містить лише готові вироби, які не використовуються як реагенти, тому обидва дерева можна тримати в одному профілі TSM одночасно.',
    '',
    '## Як імпортувати в TSM 2.8.3',
    '',
    '1. Відкрийте `/tsm` → **Groups** → створіть нову кореневу групу (наприклад, `Професії Реагенти`).',
    '2. Виберіть її у дереві ліворуч → вкладка **Import/Export**.',
    '3. Якщо у вас уже є старі неповні групи (`Руда`, `Шкіра` тощо) і ви хочете перенести їхні предмети в нову чисту структуру, поставте галочку **Move Already Grouped Items** (Переміщувати вже згруповані предмети).',
    '4. Вставте рядок імпорту нижче в поле **Import String** і натисніть **Enter** або **Okay** — TSM автоматично створить усі підгрупи й розкладе предмети.',
    '5. Прив\'яжіть свої операції (`Shopping`, `Warehousing`) до кореневої групи — усі підгрупи успадкують їх автоматично.',
    '',
    '## Як правильно сканувати аукціон на Warmane',
    '',
    '- **Найшвидший спосіб (весь аукціон за 10–15 с):** вкладка аукціону **AuctionDB → Run GetAll Scan** (раз на 15 хвилин). Оновлює 100 % і реагентів, і готових виробів. Одразу після завершення обов\'язково зробіть **`/reload`** (інакше наступні скани гальмують). *У вечірній пік на Warmane `GetAll` іноді викидає з гри — тоді користуйтеся сканом груп нижче.*',
    '- **Надійний спосіб без дисконектів:** вкладка **AuctionDB → Scan Selected Groups**. Поставте галочки лише на ті категорії, які потрібні зараз (див. таблицю нижче), і натисніть **Scan Selected Groups** — оновить і `DBMarket`, і `DBMinBuyout` за 1–3 хвилини.',
    '- **Періодичність:** для точного плану прокачки оновлюйте ціни раз на 1–3 дні (у `AuctionDB` ринкова ціна зважується за останні 14 днів, тож скан кількамісячної давності дає застарілі маршрути).',
    '- **Кілька акаунтів:** база `AuctionDB` зберігається окремо для кожного акаунта (`WTF\\Account\\<АКАУНТ>\\SavedVariables\\TradeSkillMaster_AuctionDB.lua`). Якщо граєте на кількох акаунтах одного світу (Lordaeron Орда), можна відсканувати раз на одному акаунті й за бажання скопіювати цей файл на інші, коли гра закрита.',
    '',
    '- **Важливо про порожні вкладки «Предметы» в TSM 2.8.3 (особливість WoW 3.3.5a):** якщо після імпорту деякі підгрупи (наприклад, `Барвники`) виглядають порожніми на вкладці **Предметы** (хоча на вкладці **Импорт/Экспорт** усі ID є), це тому, що цих предметів ще немає у вашому локальному кеші клієнта `Cache\\WDB\\ruRU\\itemcache.wdb`. У 3.3.5a `GetItemInfo` повертає `nil` для некешованих предметів, тому скан за назвою (`Scan Selected Groups`) їх теж не побачить, доки клієнт хоч раз не отримає їхні посилання. **Рішення:** один раз запустіть на аукціоні **`AuctionDB → Run GetAll Scan`** (+ `/reload`) — це одразу заповнить `itemcache.wdb` (спільний для всіх акаунтів цього клієнта), і всі предмети з\'являться у вкладці «Предметы».',
    '',
    '## Які групи сканувати для кожної професії',
    '',
    '| Професія | Обов\'язкові групи реагентів (для плану 1–450) | Для пошуку вигідного продажу (80 р.) |',
    '| :--- | :--- | :--- |',
    '| **Алхімія** | `Трави`, `Стихії`, `Кулінарія` *(масляна риба)* | `Алхімія` *(Настої, Зілля і еліксири)* |',
    '| **Ковальство** | `Злитки`, `Каміння`, `Стихії`, `Самоцвіти` | `Покращення і сумки` *(Пряжка і ланцюги)* |',
    '| **Накладання чар** | `Зачарування` *(включно з Пергаментами для чар)*, `Стихії` | `Зачарування` *(Свитки чар)* |',
    '| **Інженерія** | `Злитки`, `Каміння`, `Тканина і павутина`, `Шкіра і луска`, `Стихії`, `Напівфабрикати → Інженерія` | `Покращення і сумки` *(Набої і приціли, Вибухівка і прилади)* |',
    '| **Начертання** | `Трави`, `Начертання` *(Барвники, Чорнила)* | `Начертання` *(Символи, Сувої і карти, Карти Новолуния)* |',
    '| **Ювелірна справа** | `Руда`, `Злитки`, `Каміння`, `Самоцвіти`, `Стихії`, `Напівфабрикати → Ювелірка` | `Ювелірка` *(Зелені і досконалі, Сині, Епічні, Мета-самоцвіти)* |',
    '| **Шкірництво** | `Шкіра і луска`, `Стихії` | `Покращення і сумки` *(Накладки і нитки)* |',
    '| **Кравецтво** | `Тканина і павутина`, `Стихії` | `Покращення і сумки` *(Накладки і нитки, Сумки)* |',
    '| **Виплавка** | `Руда`, `Злитки`, `Стихії` | `Злитки` |',
    '| **Кулінарія** | `Кулінарія` | `Кулінарія` *(Рейдова їжа і бенкети)* |',
    '| **Перша допомога** | `Тканина і павутина` | — |',
    '',
    '---',
    '',
    `## 1. Усі реагенти 11 професій — одним рядком (${reagentIds.size} предметів, ${reagentOrder.length} підгруп)`,
    '',
    'Створіть у TSM групу **`Професії Реагенти`** і вставте цей рядок у **Import String**:',
    '',
    '```text',
    allReagentsStr,
    '```',
    '',
    '### Окремі категорії реагентів (якщо зручніше імпортувати частинами)',
    '',
    'Створіть групу з відповідною назвою (наприклад, `Самоцвіти`) і вставте її рядок:',
    '',
  ];

  for (const c of catStrings) {
    lines.push(`#### ${c.cat} (${c.count} предметів)`);
    lines.push('');
    lines.push('```text');
    lines.push(c.str);
    lines.push('```');
    lines.push('');
  }

  lines.push('---');
  lines.push('');
  lines.push(`## 2. Готові товари 80-го рівня і квести спеціалізацій (${prodIds.size} предметів, 0 перетинів із реагентами)`);
  lines.push('');
  lines.push('Опціонально: створіть окрему групу **`Професії Товари 80`** — допоможе бачити прибуткові зелені рецепти в `ProfessionForge` і продавати крафт через TSM Auctioning. Можна імпортувати по одній професії нижче (менше навантаження на скан):');
  lines.push('');

  for (const c of prodCatStrings) {
    lines.push(`#### ${c.cat} (${c.count} предметів)`);
    lines.push('');
    lines.push('```text');
    lines.push(c.str);
    lines.push('```');
    lines.push('');
  }

  const outPath = path.join(root, 'docs', 'TSM_GROUPS.md');
  fs.writeFileSync(outPath, `${lines.join('\n')}\n`, 'utf8');

  console.log(`Generated ${outPath}`);
  console.log(`  Reagents: ${reagentIds.size} items in ${reagentOrder.length} subgroups (${allReagentsStr.length} chars)`);
  for (const c of catStrings) console.log(`    - ${c.cat}: ${c.count} items (${c.str.length} chars)`);
  console.log(`  Products: ${prodIds.size} items in ${prodOrder.length} subgroups (${allProductsStr.length} chars)`);
  for (const c of prodCatStrings) console.log(`    - ${c.cat}: ${c.count} items (${c.str.length} chars)`);
}

main();
