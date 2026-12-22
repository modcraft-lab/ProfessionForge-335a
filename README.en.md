# ProfessionForge (3.3.5a)

[![Version](https://img.shields.io/badge/Version-0.1.0-D49B35.svg?style=for-the-badge)](CHANGELOG.md)
[![WoW](https://img.shields.io/badge/WoW-3.3.5a_%2812340%29-1E6FA8.svg?style=for-the-badge)](https://www.warmane.com/)
[![Interface](https://img.shields.io/badge/Interface-30300-2D8A4E.svg?style=for-the-badge)](#installation)
[![Locales](https://img.shields.io/badge/Locales-enUS_%7C_enGB_%7C_ruRU-C4932E.svg?style=for-the-badge)](#8-localization--standalone-design)
[![Dependencies](https://img.shields.io/badge/Dependencies-None_%28Standalone%29-6F42C1.svg?style=for-the-badge)](#architecture--warmane-safety)
[![License](https://img.shields.io/badge/License-MIT-555555.svg?style=for-the-badge)](LICENSE)

> [Українська версія (README.md)](README.md) · [Changelog (CHANGELOG.md)](CHANGELOG.md) · [Architecture & Constraints (ARCHITECTURE.md)](ARCHITECTURE.md) · [Current Status (docs/STATUS.md)](docs/STATUS.md)

Standalone profession crafting, multi-profession queue, missing recipe tracker, shopping list, and 1–450 leveling planner for **WoW: Wrath of the Lich King 3.3.5a (build 12340)**. Built for **Warmane (Lordaeron / Icecrown)** on `enUS` and `ruRU` clients (compatible with **ElvUI**), running without `Skillet`, `Ackis Recipe List`, `Ace`, or any external libraries.

Bundles complete 3.3.5a data for all **11 professions**: **3,556 recipes**, **5,927 items**, **1,176 NPCs**, **59 objects**, **127 quests**, **16 specializations**, **121 zones and instances**, **57 factions**, and **5 seasonal holidays** in both `enUS` and `ruRU`. All data tables are reproducibly generated from stock 3.3.5a client MPQ/DBC files and a SHA-256 pinned **AzerothCore WotLK** database commit.

---

## Origin & Sources

Designed in the same visual language and engineering discipline as **[DungeonJourney (3.3.5a)](https://github.com/modcraft-lab/DungeonJourney-335a)** to replace the legacy `Skillet` + `Ackis Recipe List` pairing. Written from scratch for `Interface 30300` (Lua 5.1) — zero code copied from Skillet (GPL v3) and zero code or data copied from Ackis Recipe List (All Rights Reserved).

| Source                                                           | Used For                                                                                                                                                                                                                                                                                                     | Notes                                                                                                                    |
| :--------------------------------------------------------------- | :----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | :----------------------------------------------------------------------------------------------------------------------- |
| **WoW 3.3.5a Client (build 12340)**                              | `Spell.dbc`, `SkillLineAbility.dbc`, `SkillLine.dbc`, `SpellIcon.dbc`, `ItemDisplayInfo.dbc`, `ItemExtendedCost.dbc`, `FactionTemplate.dbc`, `Faction.dbc`, `Holidays.dbc`, `HolidayNames.dbc`, `DungeonEncounter.dbc`, `AreaTable.dbc`, `Map.dbc`, `WorldMapArea.dbc`, `DungeonMap.dbc`, `World\Maps\*.adt` | Bilingual names, icons, reagents, skill thresholds, recipe groups, ADT terrain-based zone coordinates, and holiday names |
| **AzerothCore WotLK** _(commit `ea4963623764`)_                  | `item_template*`, `trainer*`, `npc_vendor`, `game_event*`, `*_loot_template`, `creature*`, `gameobject*`, `quest_template*`, `conditions`, `gossip_menu_option`, `instance_encounters`, `disables`, `skill_discovery_template`                                                                               | Recipe acquisition sources, vendors, seasonal events, drop chances, trainers, and pricing                                |
| **TradeSkillMaster 2.8.3 / Auctionator** _(optional at runtime)_ | Public price APIs (`TSMAPI:GetItemValue` → `DBMarket` / `DBMinBuyout` / `DBHistorical`; `Atr_GetAuctionBuyout`) via `pcall`                                                                                                                                                                                  | Completely optional; toggleable in Settings                                                                              |

---

## Features

### 1. Recipe Window (11 Professions, 3,556 Recipes)

- **Standard window replacement**: opens in place of Blizzard's `TradeSkillFrame` for your own professions (Alchemy, Blacksmithing including `Socket Bracer` and `Socket Gloves`, Enchanting, Engineering, Inscription, Jewelcrafting, Leatherworking, Tailoring, Smelting, Cooking, First Aid). Linked professions from other players and Runeforging use the standard window; a **Standard window** button switches back anytime.
- **Instant open without rescan loops**: recipe names, icons, reagents, and groups live in `Data/`, so the list renders immediately on `TRADE_SKILL_SHOW` without waiting on server item cache queries.
- **Dedicated workspaces & one-click Craft filters**: top-level **`Craft` | `Levelling` | `Specializations`** workspaces keep each workflow spacious, while **Craft** keeps direct 4-row one-click search (`X` clear), sorting (`By group / By skill / By source`), filters (`Known / Unknown / All`, `Can make / Can learn`, `Gives skill`, `Favourites`), and **4 quality toggles** (`Common / Uncommon / Rare / Epic`), **`+++` / `++` / `+`** difficulty marks, and configurable left-hand badge (character level, skill, or hidden).
- **No truncated names**: draggable splitter widens the recipe list up to `+320 px` (right-click resets); long recipe and reagent names wrap cleanly onto multiple lines without colliding with the `Back` button.
- **5-tier craftable forecast**: Bags (green), Bank (blue), Mail & same-realm/faction Alts (violet), permanent Merchants (yellow), and crafting intermediate reagents via known non-cooldown recipes (orange).

### 2. Multi-Profession Queue with Reagent Reservation

- **One cross-profession queue per character**, saved across logins (`ProfessionForgeCharDB`).
- **Skillet-style shared reagent reservation**: adding recipes to the queue reserves their reagents immediately — craftable counts in the recipe list, reagent table, and `Max` button reflect the remaining free stock, and reagent tooltips display how many units are reserved by the queue.
- **Automatic intermediate steps**: missing craftable reagents are queued ahead of their parent recipe directly from live bag counts, preventing counter drift from disenchanting or other addons.
- **Smooth 60+ FPS dual-layer crafting progress bar** (ElvUI-smooth warm-gold per-item castbar with spark on top + emerald overall-batch strip with section dividers below, zero idle overhead), key binding (`Key Bindings → ProfessionForge`), inline error reporting (`UIErrorsFrame`), and full respect for 3.3.5a protected action rules (one click per batch).

### 3. Missing Recipe Tracker

- **3,493 recipes with known sources** (trainers, vendors, conversations, readable objects, quests, player-crafted patterns, discoveries, mob/chest/container drops, world drops) + 45 unused client spells + 18 unknown-source recipes (mostly removed Classic Naxxramas 60).
- **Character requirement checks**: skill, character level, specialization spell, item reputation, NPC talkability faction standing (e.g. Aldor / Scryers, The Mag'har, Timbermaw Hold), prerequisite quest completion (`GetQuestsCompleted`), achievements, and **seasonal holiday tags** (`Feast of Winter Veil`, `Pilgrim's Bounty`, etc.).
- **Terrain-accurate coordinates (ADT)** plus dungeon/raid locations for scripted bosses (Trial of the Crusader, Karazhan, Violet Hold, Black Morass, Stratholme) via `instance_encounters` + `DungeonEncounter.dbc`.
- `Shift+Click` on pattern items or quest starters in _Where to learn_ links them to chat or fills the auction search.

### 4. 1–450 Leveling Planner & Pricing

- **Full-window 3-column 1–450 Levelling workspace** for all 11 professions: top **1–450 skill ruler**, segmented **`By market`** (lowest net gold for Warmane auction prices, reagent availability, and city trainer access with a deep-green tail guard) vs **`Wowhead`** (classic WotLK 1–450 Wowhead guide progressions for all 11 professions with automatic gap-free bridging on excluded steps and a **`Guide link`** button to copy the exact profession guide URL) switches, **`Use stock`** toggle (spends reagents already in bags and bank first and deducts them from remaining gold cost), and **`?` info button** showing how the plan is calculated, the profession's Wowhead guide URL, live `TSM AuctionDB` scan age with stale warning (`> 3` days), and scan tips; left pane shows **6 symmetrical Rank Stage cards (`1–75` … `375–450`)** that filter the route and materials to any rank stage on click; middle pane renders a metro-style route with sequential pool readiness, expandable selected step details, cross-step intermediate reuse, and craftable tools (`TotemCategory.dbc`); right pane renders a live Materials Checklist (`Ready: N / M`, 3-color bags/bank/alts progress bars) plus **All materials** for the compact Shopping window. Reference TSM 2.8.3 import groups covering 1,631 items are included in [docs/TSM_GROUPS.md](docs/TSM_GROUPS.md).
- **Robust offline & auction pricing**: permanent non-holiday merchants → `TSM 2.8.3` (`DBMarket` / `DBMinBuyout` / `DBHistorical`) → `Auctionator` → known non-cooldown crafts → fallback tier estimate (items with `SellPrice = 0` such as enchanting dusts/essences/shards/crystals, `Dragon's Eye`, `Black Diamond`, and `Northern Spices` are tiered by item level, quality, and class instead of costing 0 copper).
- Special-currency recipes (Dalaran tokens, Dream Shards) carry a high virtual penalty so trainer/gold recipes win whenever available; auction profit deducts the **5% AH cut** and never highlights recipes with guessed reagent costs as profitable.

### 5. Profession Specializations (5 Professions, 16 Specializations)

- Full-window **Specializations** workspace for Alchemy, Blacksmithing (with visual tree connectors for Sword/Hammer/Axe sub-specializations), Leatherworking, Tailoring, and Engineering with official bilingual `Spell.dbc` descriptions and extra craft proc bonuses (`skill_extra_item_template`).
- **34 quests verified against all 12 AzerothCore availability rules**: live status (`Done` / `In quest log` / `Available` / `Locked`), unmet requirement breakdown, NPC quest givers with coordinates, and turn-in items with live `have / need` counts (bags + bank), Shift-click linking, and click-to-open crafting recipe.
- **Unlearning and switching rules** (150g or level-tiered 25g/50g/100g, trainers and _Book "Soothsaying for Dummies"_ in Tanaris `65, 19`) plus a **Show spec recipes** toggle that filters the left list to exclusive recipes of the selected branch.

### 6. Shopping List, Bank, Mail & Alts

- Separate **Shopping list** window opening at banks, auction houses, and **only at merchants** that actually sell items missing for your queue.
- **Buy reagents** button above `MerchantFrame` with 1.5 s double-click guard and `isUsable` filtering.
- Exact-amount bank withdrawal with **profession bag support** (`GetItemFamily`) and bag/bank persistence on `PLAYER_LOGOUT`.

### 7. Passive Warmane Data Auditor (`/pf audit`)

- Runs passively with zero extra server requests: compares live `TRADE_SKILL_SHOW`, `TRAINER_SHOW`, and `MERCHANT_SHOW` data against `Data/`, and logs empirical non-grey skill-up rates (`skillups`) during normal crafting.
- `/pf audit` prints a summary in chat; detailed discrepancies are stored in `ProfessionForgeDB.audit` for offline verification against Warmane.

### 8. Localization & Standalone Design

- Full **English (`enUS` / `enGB`)** and **Russian (`ruRU`)** interface and database, switchable live without `/reload` (`/pf en`, `/pf ru`, `/pf auto`, or Settings).
- English clients skip loading `ruRU*.lua` to minimize memory usage. Auction searches always send client-language item names even when the addon UI language differs.

---

## Architecture & Warmane Safety

- **Layers**: `Core → Locales → Data → Engine → Game → UI`. `Data/` and `Engine/` contain pure Lua 5.1 with zero WoW API calls for fast offline testing.
- **Warmane safety**: single `OnUpdate` in `Core/Timer.lua` (hidden when idle); single `SetHyperlink` in `Core/ItemQuery.lua` with `>= 0.35s` single-item hover throttling and per-session negative cache.
- **Verification & Privacy**: custom linter `node tools/check.mjs` (Lua 5.1 syntax, `WoW.exe 12340` globals/methods/events, layer boundaries, localization, docs, Zero-PII & secret guard `lint_privacy.mjs`) + `luacheck 1.2.0` + bilingual offline test suite on `fengari`.

See [ARCHITECTURE.md](ARCHITECTURE.md), [docs/SECURITY.md](docs/SECURITY.md), [docs/DATA.md](docs/DATA.md), [docs/UI.md](docs/UI.md), and [docs/DECISIONS.md](docs/DECISIONS.md).

---

## Installation

1. Copy [`ProfessionForge/`](ProfessionForge/) into your client AddOns directory:
   ```text
   <WoW 3.3.5a>\Interface\AddOns\ProfessionForge
   ```
   _(Ensure `ProfessionForge.toc` sits directly inside `Interface\AddOns\ProfessionForge\`.)_
2. Enable **ProfessionForge (3.3.5a)** in the character screen **AddOns** menu.
3. Open any profession or type `/pf`.

---

## Controls & Commands

- **Recipes & reagents**: `Shift+Click` links to chat or auction search, `Ctrl+Click` opens Dressing Room, clicking a reagent opens its crafting recipe.
- **Skill bar**: click to link the currently open profession into chat.
- **Column splitter**: `Left-drag` widens the recipe list, `Right-click` resets width.

| Command                            | Action                                              |
| :--------------------------------- | :-------------------------------------------------- |
| `/pf` (`/professionforge`)         | Toggle the main window                              |
| `/pf auto` \| `/pf en` \| `/pf ru` | Switch UI language live without `/reload`           |
| `/pf forget <Name>`                | Remove a deleted character from reagent tracking    |
| `/pf audit`                        | Show passive Warmane discrepancy & skill-up summary |
| `/pf audit clear`                  | Clear the audit log                                 |

---

## Project Structure

```text
ProfessionForge-335a/
├── README.md / README.en.md          # Ukrainian and English overview
├── CHANGELOG.md                      # Version history
├── ARCHITECTURE.md                   # Technical architecture & 3.3.5a constraints
├── LICENSE                           # MIT License
├── AGENTS.md                         # Contributor and agent rules
├── docs/                             # STATUS, ROADMAP, FEATURES, DATA, UI, DECISIONS, IDEAS, HANDOFF, sessions/
├── tools/                            # Data generators (MPQ/DBC + AzerothCore), linter, preview, offline tests
└── ProfessionForge/                  # Addon folder for Interface\AddOns\
    ├── ProfessionForge.toc           # Manifest (Interface 30300, 43 Lua files)
    ├── Bindings.xml                  # Queue key binding
    ├── Core/                         # Events, timer, SavedVariables (profiles), throttled ItemQuery
    ├── Locales/                      # Locale.lua, ruRU.lua, generated enUS_Names.lua & ruRU_Names.lua
    ├── Data/                         # Generated Professions.lua, Recipes.lua, Items.lua, Sources.lua, Specs.lua
    ├── Engine/                       # Pure Lua logic: Recipes, Craftable, Queue, Sources, Levelling, Specs
    ├── Game/                         # WoW API layer: TradeSkill, Storage, Bags, Queue, Shopping, Character, Prices, Plan, Audit
    ├── Media/                        # Place icons and star (.tga)
    └── UI/                           # Theme, virtualized list, main window, details, queue, levelling, specializations, shopping, settings
```

## Verification & Building from Source

Requires Node.js 22+ (no npm packages required). To regenerate `Data/`, copy `tools/local.example.json` to `tools/local.json` and point it to your 3.3.5a client:

```powershell
node tools/fetch_sources.mjs
node tools/check.mjs
node --test "tools/test/*.test.mjs"
```

---

## License

Released under the [MIT License](LICENSE). Data tables are reproducibly generated from AzerothCore WotLK and stock 3.3.5a client files without copying third-party addon code or databases.
