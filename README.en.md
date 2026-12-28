# ProfessionForge (3.3.5a)

[![Version](https://img.shields.io/badge/Version-1.2.0-D49B35.svg?style=for-the-badge)](CHANGELOG.md)
[![WoW](https://img.shields.io/badge/WoW-3.3.5a_%2812340%29-1E6FA8.svg?style=for-the-badge)](https://www.warmane.com/)
[![Interface](https://img.shields.io/badge/Interface-30300-2D8A4E.svg?style=for-the-badge)](#installation)
[![Locales](https://img.shields.io/badge/Locales-enUS_%7C_enGB_%7C_ruRU-C4932E.svg?style=for-the-badge)](#localization--warmane-safety)
[![Dependencies](https://img.shields.io/badge/Dependencies-None_%28Standalone%29-6F42C1.svg?style=for-the-badge)](#localization--warmane-safety)
[![License](https://img.shields.io/badge/License-MIT-555555.svg?style=for-the-badge)](LICENSE)

> [Українська (README.md)](README.md) · **[User Guide (UK)](docs/USER_GUIDE.md)** · **[TSM 4 / TSM 2.8.3 & Import Presets (UK)](docs/TSM_GUIDE.md)** · [Changelog](CHANGELOG.md) · [Security (SECURITY.md)](docs/SECURITY.md)

Standalone professions addon for **WoW: Wrath of the Lich King 3.3.5a (build 12340)** targeting **Warmane (Lordaeron / Icecrown)** on `enUS` and `ruRU` clients (compatible with **ElvUI**). Replaces `Skillet` and `Ackis Recipe List`, adds 1–450 crafting & gathering leveling, specializations, cooldown reminders, world map recipe pins, and in-game cross-account sync — with zero `Ace` or external library dependencies.

Bundles data for all **14 professions** (`11` crafting + `3` gathering): **3,556 recipes**, **5,931 items**, **1,271 NPCs**, **59 objects**, **127 quests**, **16 specializations (34 quests)**, **122 zones & instances** (`72` outdoor `WorldMapArea.dbc` maps), **57 factions**, **14 tool categories**, **36 bag conversions**, and **5 holidays** in `enUS` and `ruRU`. Generated reproducibly from stock 3.3.5a client MPQ/DBC files and a SHA-256 pinned **AzerothCore WotLK** commit.

## Quick Links: Guides & TSM Import Presets

| What you need | Direct link |
| :--- | :--- |
| Using ProfessionForge **without TSM and with TSM**, queue, leveling, cooldowns | [docs/USER_GUIDE.md](docs/USER_GUIDE.md) _(UK)_ |
| Setting up **cross-account sync** (bags, mail, professions, auction prices) | [Cross-account sync](docs/USER_GUIDE.md#5-синхронізація-між-акаунтами) |
| **TSM 4 vs TSM 2.8.3 vs Auctionator** comparison | [TSM comparison](docs/TSM_GUIDE.md#1-порівняння-tsm-4-tsm-283-та-auctionator-на-335a) |
| **Ready-to-import TSM 4 strings** (1,631 items + operations) | [TSM 4 import](docs/TSM_GUIDE.md#3-варіант-a--імпорт-для-tradeskillmaster-4-414x-backport) |
| **TSM 2.8.3 group strings & operation formulas** | [TSM 2.8.3 setup](docs/TSM_GUIDE.md#4-варіант-b--налаштування-для-tradeskillmaster-283) · [Group strings](docs/TSM_GROUPS.md) |
| Warmane safety & Zero-PII policy | [docs/SECURITY.md](docs/SECURITY.md) |

---

## Screenshots

| Craft & Queue (6 reagent sources) | 1–450 Leveling with clickable alternatives (`+N alt.`) |
| :---: | :---: |
| ![Craft and Queue](docs/screenshots/02-craft-queue.jpg) | ![Leveling with alternatives](docs/screenshots/07-levelling-alternatives.jpg) |

| Profit gauge of an alternative: bars and the price breakdown |
| :---: |
| ![Profit gauge](docs/screenshots/18-levelling-profit-gauge.jpg) |

| Cooking `+ Fishing` synergy | Gathering 1–450 (farming zones & paired professions) |
| :---: | :---: |
| ![Cooking + Fishing](docs/screenshots/08-levelling-cooking-fishing.jpg) | ![Fishing 1-450](docs/screenshots/09-gathering-fishing.jpg) |

| World Map unlearned recipe pins | Settings & cross-account sync |
| :---: | :---: |
| ![World Map pins](docs/screenshots/16-worldmap-pins.jpg) | ![Settings and sync](docs/screenshots/17-settings-sync.jpg) |

<details>
<summary>More screenshots (merchant buy, unlearned badges, cooldowns, specializations, checklist)</summary>

| Merchant: one-click Buy reagents & Shopping list | Merchant: unlearned recipe badge & icons |
| :---: | :---: |
| ![Merchant buy](docs/screenshots/06-merchant-buy.jpg) | ![Vendor unlearned recipes](docs/screenshots/15-vendor-unlearned.jpg) |

| Specializations & quest chain | Standalone plan materials & alternatives |
| :---: | :---: |
| ![Specializations](docs/screenshots/14-specializations.jpg) | ![Plan materials](docs/screenshots/12-plan-materials.jpg) |

| Queue & Shopping list | Profession rail ready-cooldown tooltip |
| :---: | :---: |
| ![Queue and shopping](docs/screenshots/05-queue-shopping.jpg) | ![Cooldown tooltip](docs/screenshots/03-cooldown-tooltip.jpg) |

Full 18-screenshot index: [`docs/screenshots/`](docs/screenshots/README.md).
</details>

---

## Data Sources

Written from scratch for `Interface 30300` (Lua 5.1) alongside **[DungeonJourney (3.3.5a)](https://github.com/modcraft-lab/DungeonJourney-335a)** — zero code copied from Skillet (GPL v3), zero data copied from Ackis Recipe List (All Rights Reserved), and zero text copied from Wowhead.

| Source | Used For |
| :--- | :--- |
| **WoW 3.3.5a Client (12340)** | `Spell.dbc`, `SkillLineAbility.dbc`, `SkillLine.dbc`, `SpellIcon.dbc`, `ItemDisplayInfo.dbc`, `ItemExtendedCost.dbc`, `TotemCategory.dbc`, `Lock.dbc`, `FactionTemplate.dbc`, `Faction.dbc`, `Holidays.dbc`, `HolidayNames.dbc`, `DungeonEncounter.dbc`, `AreaTable.dbc`, `Map.dbc`, `WorldMapArea.dbc`, `DungeonMap.dbc`, `World\Maps\*.adt` |
| **AzerothCore WotLK** _(`ea4963623764`)_ | `item_template*`, `trainer*`, `npc_vendor`, `game_event*`, `*_loot_template` (`milling`, `prospecting`, `skinning`, `fishing`), `creature*`, `gameobject*`, `quest_template*`, `conditions`, `gossip_menu_option`, `instance_encounters`, `disables`, `skill_discovery_template`, `skill_extra_item_template` |
| **TSM 4 / TSM 2.8.3 / Auctionator** _(optional)_ | Public price APIs via `pcall` ([docs/TSM_GUIDE.md](docs/TSM_GUIDE.md)) |
| **DungeonJourney (3.3.5a)** _(optional)_ | One-click `[DJ]` boss/dungeon jump from _Where to learn_ |

---

## Highlights

- **Craft window:** vertical rail for all 14 professions + `★`, replaces `TradeSkillFrame` (with a `Standard window` switch), recipe/reagent search, sorting, scope & quality filters, `+++`/`++`/`+` difficulty marks, resizable list column.
- **6 reagent sources & universal conversions:** Bags, Bank, Others (same-account alts & mail), **Acc.** (synced other accounts), Vendor (coin marker for merchant goods), and From raw (bag joins/splits + single-reagent profession conversions at exact skill gates with `min–max` proc ranges). All 6 legend icons appear directly in the reagent table and Levelling checklist; hovering recipes shows full item/enchant tooltips, and reagent tooltips display consolidated `In stock`, `From raw`, and profitable Dalaran vendor swaps.
- **Multi-profession queue & shopping:** shared per-character queue with reagent reservation, automatic intermediate crafts, 60 FPS dual-layer castbar, combat-safe `Stop` button, and a shopping list for bank (with profession bags), merchants, and AH.
- **1–450 Leveling (crafting & gathering):** `1–450` ruler with 6 rank stage cards, **`By market (TSM)`**, **`Wowhead`** (interchangeable recipe groups), **`+ Fishing`** (0g Cooking), and **`Use stock`**, clickable per-step alternatives (`+N alt.`), draggable column splitter, 4-color materials checklist, 1–450 leveling for Herbalism/Skinning/Fishing, Mining gap veins, plus Milling/Prospecting & alt tooltips.
- **Missing recipes, World Map pins & vendors:** 3,493 sourced recipes checking specializations, `questDone`, NPC reputation, and holidays; autonomous pins on 72 outdoor maps (hidden on underground floors and once a pattern is in your bags); badges on `MerchantFrame` / `ClassTrainerFrame` / NPC tooltips; optional `[DJ]` link to `DungeonJourney`.
- **Specializations & cooldowns:** 5 professions / 16 branches / 34 quests with Blacksmithing tree and switch rules; cooldown tracker (`/pf cd`, 39 transmutes grouped into one timer, rail ready indicator).
- **Cross-account sync:** instant bag-change sync plus mail, professions, and full AH scan sync over `SendAddonMessage` that writes directly into **TSM 4** on other accounts (grouped by account with all its characters, in-place friends/guild picker, combat pause, chain relay).

---

## Localization & Warmane Safety

- **Locales:** `enUS` / `enGB` and `ruRU`, live switching without `/reload`. English clients skip `ruRU*.lua`.
- **Client safety:** strict layers `Core → Locales → Data → Engine → Game → UI` (54 files), single `OnUpdate` in `Core/Timer.lua`, single throttled `SetHyperlink` (`>= 0.35 s`) in `Core/ItemQuery.lua`, `xpcall` callback isolation in live WoW, combat pause for `Sync` and `Storage`.
- **Verification:** `node tools/check.mjs` (Lua 5.1, `WoW.exe 12340` API/events, layers, translations, Zero-PII) + `luacheck 1.2.0` + 168 offline tests (`enUS` and `ruRU`).

Details: [ARCHITECTURE.md](ARCHITECTURE.md), [docs/SECURITY.md](docs/SECURITY.md), [docs/DECISIONS.md](docs/DECISIONS.md).

---

## Installation

1. Copy [`ProfessionForge/`](ProfessionForge/) into `<WoW 3.3.5a>\Interface\AddOns\ProfessionForge` (`ProfessionForge.toc` directly inside it).
2. Enable **ProfessionForge (3.3.5a)** in the AddOns list.
3. Open any profession or type `/pf`.

---

## Commands

| Command | Action |
| :--- | :--- |
| `/pf` (`/professionforge`) | Toggle main window |
| `/pf auto` \| `/pf en` \| `/pf ru` | Switch language without `/reload` |
| `/pf cd` | Show tracked craft cooldowns |
| `/pf sync` \| `add` \| `remove` \| `now` | Manage cross-account sync |
| `/pf forget <Name>` | Remove a deleted character |
| `/pf audit [on\|off\|clear]` | Passive Warmane auditor *(off by default)* |

---

## License

**[MIT](LICENSE)**
