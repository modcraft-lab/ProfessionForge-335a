# ProfessionForge (3.3.5a)

[![Version](https://img.shields.io/badge/Version-1.0.0-D49B35.svg?style=for-the-badge)](CHANGELOG.md)
[![WoW](https://img.shields.io/badge/WoW-3.3.5a_%2812340%29-1E6FA8.svg?style=for-the-badge)](https://www.warmane.com/)
[![Interface](https://img.shields.io/badge/Interface-30300-2D8A4E.svg?style=for-the-badge)](#installation)
[![Locales](https://img.shields.io/badge/Locales-enUS_%7C_enGB_%7C_ruRU-C4932E.svg?style=for-the-badge)](#10-localization--standalone-design)
[![Dependencies](https://img.shields.io/badge/Dependencies-None_%28Standalone%29-6F42C1.svg?style=for-the-badge)](#architecture--warmane-safety)
[![License](https://img.shields.io/badge/License-MIT-555555.svg?style=for-the-badge)](LICENSE)

> [Українська версія (README.md)](README.md) · **[User Guide (UK)](docs/USER_GUIDE.md)** · **[TSM 4 / TSM 2.8.3 Guide & Import Presets (UK)](docs/TSM_GUIDE.md)** · [Changelog (CHANGELOG.md)](CHANGELOG.md) · [Security & Zero-PII (docs/SECURITY.md)](docs/SECURITY.md)

Standalone profession crafting, multi-profession queue, missing recipe tracker, autonomous world map & vendor hints, 1–450 crafting & gathering leveling planner, specializations, craft cooldown alerts, and 100% in-game cross-account sync for **WoW: Wrath of the Lich King 3.3.5a (build 12340)**. Built for **Warmane (Lordaeron / Icecrown)** on `enUS` and `ruRU` clients (fully compatible with **ElvUI**), running without `Skillet`, `Ackis Recipe List`, `Ace`, or any external libraries.

Bundles complete 3.3.5a data for all **14 professions** (`11` crafting + `3` gathering): **3,556 recipes**, **5,927 items**, **1,271 NPCs**, **59 objects**, **127 quests**, **16 specializations (34 quests)**, **122 zones & instances** (`72` outdoor `WorldMapArea.dbc` maps), **57 factions**, **14 tool categories**, and **5 seasonal holidays** in both `enUS` and `ruRU`. All data tables are reproducibly generated from stock 3.3.5a client MPQ/DBC files and a SHA-256 pinned **AzerothCore WotLK** database commit.

---

## Screenshots

> Release screenshots are being added to [`docs/screenshots/`](docs/screenshots/README.md).

---

## Origin & Sources

Designed in the same visual language and engineering discipline as **[DungeonJourney (3.3.5a)](https://github.com/modcraft-lab/DungeonJourney-335a)** to cleanly replace the legacy `Skillet` + `Ackis Recipe List` pairing. Written from scratch for `Interface 30300` (Lua 5.1) — zero code copied from Skillet (GPL v3), zero code or data copied from Ackis Recipe List (All Rights Reserved), and zero text copied from Wowhead.

| Source | Used For | Notes |
| :--- | :--- | :--- |
| **WoW 3.3.5a Client (build 12340)** | `Spell.dbc`, `SkillLineAbility.dbc`, `SkillLine.dbc`, `SpellIcon.dbc`, `ItemDisplayInfo.dbc`, `ItemExtendedCost.dbc`, `TotemCategory.dbc`, `Lock.dbc`, `FactionTemplate.dbc`, `Faction.dbc`, `Holidays.dbc`, `HolidayNames.dbc`, `DungeonEncounter.dbc`, `AreaTable.dbc`, `Map.dbc`, `WorldMapArea.dbc`, `DungeonMap.dbc`, `World\Maps\*.adt` | Bilingual names, icons, reagents, skill thresholds, recipe groups, ADT terrain-based zone coordinates, outdoor map files, and holiday names |
| **AzerothCore WotLK** _(commit `ea4963623764`)_ | `item_template*`, `trainer*`, `npc_vendor`, `game_event*`, `*_loot_template` (incl. `milling`, `prospecting`, `skinning`, `fishing`), `creature*`, `gameobject*`, `quest_template*`, `conditions`, `gossip_menu_option`, `instance_encounters`, `disables`, `skill_discovery_template`, `skill_extra_item_template` | Recipe acquisition sources, vendors, seasonal events, drop chances, gathering nodes, milling/prospecting yields, specializations, trainers, and pricing |
| **TSM 4 / TSM 2.8.3 / Auctionator** _(optional)_ | Public price APIs (`TSM_API.GetCustomPriceValue`, `TSM_AuctionDB_GetRealmData`, `TSMAPI:GetItemValue`, `Atr_GetAuctionBuyout`) via `pcall` | Completely optional; full comparison and ready-to-import presets in [docs/TSM_GUIDE.md](docs/TSM_GUIDE.md) |
| **DungeonJourney (3.3.5a)** _(optional)_ | Public `DungeonJourney.UI:PrepareBoss` / `Prepare` bridge | Clicking `[DJ]` rows in _Where to learn_ jumps directly to the matching boss or dungeon |

---

## Features

### 1. Craft Workspace — 14 Professions on a Vertical Rail, 6 Reagent Sources

- **Vertical `30×30 px` profession rail (`42 px`):** Favourites (`★`), **11 crafting professions** (with emerald ready-cooldown dots and hover timers), and **3 pure gathering professions** (Herbalism, Skinning, Fishing) in one clean column with zero scrollbar.
- **Standard window replacement:** opens in place of `TradeSkillFrame` for your own professions (including Blacksmithing `Socket Bracer` / `Socket Gloves`); linked professions and Runeforging stay on the standard window, and a **Standard window** button switches anytime.
- **4 distinct one-click filter tiers (no dropdowns):** search with `X` clear + sort (`By group / By skill / By source`), connected 3-way scope bar (`Known | Unknown | All`), 3 equal filter chips (`Can make / Can learn | Gives skill | Favourites`), and a compact quality swatch micro-strip (`Common / Uncommon / Rare / Epic`).
- **Unified 6-source icon language (`UI.MaterialCells`):** Bags (green), Bank (blue), Others — same-account alts & mail (violet), **Acc.** — synced other-account characters (cyan), Vendor (yellow), and Craft intermediates (orange). Reagent holders are shown directly on the Craft card and global WoW `GameTooltip`.
- **Resizable list column** (up to `+320 px`, right-click resets), `+++`/`++`/`+` skill-up marks, and DirectX 9-optimized single-quad panels.

### 2. Multi-Profession Queue with Reagent Reservation

- **One cross-profession queue per character** persisted across logins (`ProfessionForgeCharDB`) with automatic intermediate crafts.
- **Shared reagent reservation:** queued recipes immediately reserve their materials so adjacent craftable counts, reagent tables, and `Max` reflect remaining free stock.
- **Smooth 60 FPS dual-layer `CraftBar`** (warm-gold per-item castbar with spark on top + emerald batch progress bar below, `0 ms` idle) and an instant **Stop** button (`/stopcasting` parented on `UIParent`, fully safe across `InCombatLockdown`).
- **Shopping list:** opens at banks, auction houses, and only at merchants selling needed items; supports profession bags on bank withdrawal (`GetItemFamily`) and client-locale AH search.

### 3. 1–450 Leveling Planner (Crafting + Gathering) & Interactive Alternatives

- **Full-window `Levelling` workspace (`1206 px`):** top `1–450` skill ruler with **6 horizontal Rank Stage cards (`1–75` … `375–450`)** right below it, bottom-to-top metro route on the left with a draggable column splitter, spacious live Materials Checklist on the right (`Ready: N / M`, 4-color Bags/Bank/Others/Acc. bars), and a resizable **`All materials`** window.
- **Modes:**
  - **`By market (TSM)`** — lowest gold route using live Warmane prices (`TSM 4`, `TSM 2.8.3`, `Auctionator`, synced prices, or safe fallback estimates) with deep-green tail and unlisted-AH guards;
  - **`Wowhead`** — authentic WotLK 1–450 routes for all 11 professions with interchangeable recipe groups (`Engine/Guides.lua`), automatic cheapest-market selection, and **`Guide link`** copy box;
  - **`+ Fishing`** (Cooking) — pure-fish 1–450 route at `0g` paired with Fishing skill & zone hints;
  - **`Use stock`** — consumes owned bag/bank stock first (mixing alternatives within a band).
- **Visible, 1-click step alternatives (`+N alt.`):** every multi-option step expands distinct-material alternatives with stock icons and aligned prices; click to pin, click the green `(chosen)` row again to return to auto.
- **Gathering synergies (Levels 1–3):** full 1–450 leveling views for Herbalism, Skinning, and Fishing with faction-aware top farming zones; real mineable veins for Mining smelting gaps (`340–350`, `375–450`); reagent tooltips show gathering zones, Milling/Prospecting yields vs raw cost, and cross-account alt hints (`Can gather / craft: ...`).

### 4. Missing Recipe Tracker, Autonomous World Map Pins, Vendors & DungeonJourney

- **3,493 recipes with verified sources**, checking specializations, `questDone`, NPC reputation (`npcFaction`), seasonal holidays, and terrain-accurate ADT coordinates.
- **Autonomous World Map recipe pins (`UI/MapPins.lua`):** dark-gold book medallions across all 72 outdoor `WorldMapArea.dbc` zones (hidden on underground dungeon floors and cleared immediately once a pattern is in your bags; `WorldMapTooltip` flips left on the right half of the map).
- **Vendor, trainer & NPC indicators (`UI/VendorBadges.lua`):** header banners above `MerchantFrame` and `ClassTrainerFrame`, per-slot icons on vendor goods (hidden on Buyback), world NPC mouseover tooltip lines (`0 ms` in combat), and optional **`[DJ]`** boss/dungeon jumps into `DungeonJourney`.

### 5. Profession Specializations (5 Professions, 16 Branches, 34 Quests)

- Full-window **`Specializations`** workspace for Alchemy, Blacksmithing (with 1 px sub-specialization tree), Leatherworking, Tailoring, and Engineering: official `Spell.dbc` descriptions, proc bonuses, live 34-quest status chain, switching costs/rules, and exclusive recipe filtering.

### 6. Craft Cooldown Reminders (`/pf cd`)

- Tracks all learned long craft cooldowns (39 Alchemy Transmutations grouped as one shared timer, _Icy Prism_, _Brilliant Glass_, _Glacial Bag_, Research, etc.) with emerald ready dots on the profession rail and a single chat alert when ready.

### 7. 100% In-Game Cross-Account Mesh Sync (`PFG1`)

- Automatic mutual sync of bags, bank, mail, learned professions, and **fresh auction prices (`syncPrices`)** across accounts using standard 3.3.5a `SendAddonMessage` — zero external tools or file copying.
- Two-pane **`Settings`** with a 14-row right-hand Sync panel, in-place **`From friends / guild`** picker with same-account `own alt` guard, `<= 220`-byte chunking, `0.4 s` throttling, automatic combat pause, and multi-hop mesh relay.

### 8. Optional TSM 4, TSM 2.8.3 & Auctionator Integration

- Works cleanly with **TSM 4 (4.14.x backport)**, **TSM 2.8.3**, and **Auctionator**, automatically selecting the newest prices between local scans and cross-account sync.
- Side-by-side comparison of TSM 4 vs TSM 2.8.3 plus ready-to-import Zero-PII group & operation presets (1,631 items) are documented in [docs/TSM_GUIDE.md](docs/TSM_GUIDE.md) and [docs/TSM_GROUPS.md](docs/TSM_GROUPS.md).

### 9. Passive Warmane Data Auditor (`/pf audit on`)

- Disabled by default in **1.0.0** (`0` SavedVariables growth); opt-in via `/pf audit on` to passively record server discrepancies without extra queries.

### 10. Localization & Standalone Design

- Complete **English (`enUS` / `enGB`)** and **Russian (`ruRU`)** interface and database, switchable live without `/reload` (`/pf en`, `/pf ru`, `/pf auto`). English clients skip loading `ruRU*.lua`.

---

## Architecture & Warmane Safety

- **Layers:** `Core → Locales → Data → Engine → Game → UI` (54 Lua files, every hand-written file `<= 600` lines). `Data/` and `Engine/` have zero WoW API calls.
- **Warmane safety:** single `OnUpdate` in `Core/Timer.lua` (`0 ms` idle), single throttled `SetHyperlink` in `Core/ItemQuery.lua` (`>= 0.35 s`), `xpcall` callback isolation in live WoW, full combat deferral for `Sync` and `Storage`.
- **Quality & Zero-PII:** custom linter `node tools/check.mjs` (Lua 5.1, `WoW.exe 12340` API/method/event checks, layer boundaries, missing & unused translations, docs, dynamic Zero-PII scanner `lint_privacy.mjs` + Git `pre-commit` hook) + `luacheck 1.2.0` + **166 automated offline tests** in `enUS` and `ruRU`.

See [ARCHITECTURE.md](ARCHITECTURE.md), [docs/SECURITY.md](docs/SECURITY.md), [docs/DATA.md](docs/DATA.md), and [docs/DECISIONS.md](docs/DECISIONS.md).

---

## Installation

1. Copy [`ProfessionForge/`](ProfessionForge/) into your client AddOns directory:
   ```text
   <WoW 3.3.5a>\Interface\AddOns\ProfessionForge
   ```
   _(Ensure `ProfessionForge.toc` sits directly inside `Interface\AddOns\ProfessionForge\`.)_
2. Enable **ProfessionForge (3.3.5a)** in the character-select AddOns screen.
3. Open any profession or type `/pf`.

---

## Controls & Slash Commands

- **Recipes & reagents:** `Shift+Click` links to chat or auction search; `Ctrl+Click` opens Dressing Room; clicking a reagent opens its crafting recipe.
- **Skill bar:** click to link the open profession into chat.
- **Column splitters** (`Craft` and `Levelling`): drag to resize, right-click to reset.

| Command | Action |
| :--- | :--- |
| `/pf` (`/professionforge`) | Toggle main window |
| `/pf auto` \| `/pf en` \| `/pf ru` | Switch interface language live without `/reload` |
| `/pf cd` | Print status of all tracked craft cooldowns |
| `/pf sync` \| `add` \| `remove` \| `now` | Manage cross-account sync peers and manual sync |
| `/pf forget <Name>` | Forget a deleted character's reagents |
| `/pf audit [on\|off\|clear]` | Control passive Warmane auditor *(off by default)* |

---

## License

Released under the **[MIT License](LICENSE)**.
