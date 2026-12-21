# Changelog

Notable changes to **ProfessionForge (3.3.5a)**. Follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

### Added

- **Smooth 60+ FPS dual-layer crafting progress bar** (`Core/Timer.lua`, `UI/CraftStatus.lua`): replaced 0.1 s polling with zero-allocation per-frame updates via `Core.OnFrame` (auto-hides on idle for 0 ms overhead); multi-item batches show a 13 px warm-gold ElvUI/Quartz-style per-item castbar with spark on top and a 4 px emerald overall-batch progress strip below with subtle per-item section dividers for 2–25 items (collapsing into one unified gold bar for single crafts).
- **Performance & Warmane raid-combat audit optimizations** (`Game/Storage.lua`, `Game/Character.lua`, `Game/Audit.lua`, `UI/Window.lua`): deferred `Storage` reagent snapshots while `InCombatLockdown()` (flushed on `PLAYER_REGEN_ENABLED` / `PLAYER_LOGOUT`, 0 ms in combat) and switched post-bag-update scans from all ~1,200 reagents to incremental bag+known checks (~15× fewer `GetItemCount` calls); filtered no-op `QUEST_LOG_UPDATE` progress ticks so mob kills no longer invalidate `Plan` caches; added O(1) spell-name lookup and early `unit ~= "player"` exit in `Game/Audit.lua`; removed duplicate full refresh on `UI.OpenProfession` (~2× faster window open).
- **Wowhead-grade 1–450 levelling planner upgrades for all 11 professions (M6+)** (`tools/lib/acquire.mjs`, `tools/build_data.mjs`, `Data/Professions.lua`, `Engine/Levelling.lua`, `Game/Plan.lua`, `UI/PlanPanel.lua`, `UI/ShoppingWindow.lua`, `Locales/ruRU.lua`):
  - Tracked crafted intermediates across steps (bolts, powder, wire, settings, cloth rolls, rods) with exact net material deduction (`Levelling.Materials`), exact net gold accounting (zero double-counting), anti-oscillation producer completion, and tooltips showing `"Keep N for later steps"` and `"Uses from earlier steps"`.
  - Generated `PF.Data.tools` from `TotemCategory.dbc` (`14` tool categories, including cascading Runed Rods and _Gnomish Army Knife_) and automatically inserted missing craftable tools before they are needed (skipping any tool already satisfied in bags/bank).
  - Attached friendly trainer NPC sets to all `66` profession ranks (`11 × 6`) so hovering `Trainer: <rank>` lists up to 6 faction trainers with coordinates (current zone first).
  - Added an **All materials** button on the Levelling tab opening `ProfessionForgeShopping` in plan mode (`Plan: <profession>`) with net raw materials, missing vendor tools, bank withdrawals, merchant purchases and one-click auction searches.
- **Profession specializations tab (M7 / F5)** (`tools/lib/specs.mjs`, `Data/Specs.lua`, `Engine/Specs.lua`, `Game/Character.lua`, `UI/SpecsPanel.lua`, `UI/PlanPanel.lua`, `UI/QueuePanel.lua`, `UI/Window.lua`, `UI/RecipesView.lua`, `Locales/ruRU.lua`): added a third right-column tab (**Specializations**) covering all 5 professions and 16 specializations (Alchemy, Blacksmithing incl. Sword/Hammer/Axe sub-specializations, Leatherworking, Tailoring, Engineering) with official bilingual `Spell.dbc` descriptions, proc bonuses (`skill_extra_item_template`), 34 AzerothCore-verified quests (all 12 availability checks, live quest-log tracking via `QUEST_LOG_UPDATE`, completed quests, turn-in item `have / need` counts with recipe jump & Shift-click), unlearn/switch fees (verified against `gossip_menu_option`) and NPCs / Tanaris _Book "Soothsaying for Dummies"_, plus a **Show spec recipes** filter button and quick-jump buttons on professions without specs.
- **Search box clear (`X`) button** (`UI/RecipesView.lua`, `Locales/ruRU.lua`): appears inside the search box whenever text is typed, shifts the recipe counter left without overlap, and clears/unfocuses the search on click.
- **Skill-up difficulty marks (`+++` / `++` / `+`) and item quality filter (M3)** (`Engine/Recipes.lua`, `UI/Theme.lua`, `UI/List.lua`, `UI/RecipesView.lua`, `Locales/ruRU.lua`): orange/yellow/green learned and learnable recipes append `+++`, `++`, `+` via `UI.FitName` (never clipped on long names); a 4-button quality filter row (`Common`, `Uncommon`, `Rare`, `Epic` including Legendary `>= 4`) sits on `UI.grid`, combines freely and resets via `Reset search`.
- **Jewelcrafting 1–450 Wowhead benchmark (F4)** (`docs/F4_JEWELCRAFTING_BENCHMARK.md`, `Game/Prices.lua`, `Game/Plan.lua`, `Engine/Levelling.lua`): compared ProfessionForge against the standard WotLK 3.3.5a guide on real Warmane Lordaeron TSM prices (`1,830g` vs `~4,977g`); fixed unpriced same-profession intermediates (`Delicate Copper Wire`, etc.) to price from their same-profession non-cooldown recipe instead of `SellPrice × 4`, and added a virtual `10g` scoring penalty (`GUESS_PENALTY`) when auction data is active so listed AH items win over unlisted ones.
- **Skillet-style shared reagent reservation in the queue** (`Engine/Queue.lua`, `Game/Bags.lua`, `UI/Sources.lua`, `UI/RecipeDetails.lua`, `UI/PlanPanel.lua`): `Queue.Reserve()` deducts reagents already committed to queued recipes from free bag/bank/other counts so adjacent recipes in the list, the reagent table and the `Max` button show how many more can still be crafted; reagent tooltips display `Reserved by the queue`, the status line reports when bag reagents are reserved, and `Queue.Plan()` / `PlanPanel` continue reading physical stock.
- **Passive Warmane in-game data auditor** (`Game/Audit.lua`, `Core/Database.lua`, `UI/Window.lua`): verifies live `TRADE_SKILL_SHOW` (missing spell IDs, difficulty colors, min/max made, reagent counts), `TRAINER_SHOW` (profession rank costs and required levels), and `MERCHANT_SHOW` (`PF.Data.goods` stock/currency/price) against `PF.Data` with zero extra server traffic, and measures empirical non-grey skill-up rates (`skillups`). Accessible via `/pf audit` and `/pf audit clear`.
- **Seasonal holiday tracking, NPC reputation talkability and scripted boss instances** (`tools/sources.json`, `tools/lib/acquire.mjs`, `tools/build_data.mjs`, `Engine/Sources.lua`, `UI/WhereToLearn.lua`): added `game_event*`, `gossip_menu_option`, `instance_encounters` and `disables` from pinned AzerothCore `ea4963623764`; tagged holiday recipes with bilingual names from `Holidays.dbc`/`HolidayNames.dbc`, mapped 11 unspawned scripted dungeon/raid bosses (Trial of the Crusader, Karazhan, Violet Hold, Black Morass, Old Hillsbrad, Stratholme) via `DungeonEncounter.dbc`, tracked NPC reputation factions (`npcFaction`, e.g. Aldor/Scryers, The Mag'har, Timbermaw Hold) and `questDone` prerequisites (`GetQuestsCompleted`).
- **Warmane-safe throttled item query** (`Core/ItemQuery.lua`): hovering an uncached item displays its bundled name immediately and queues a single server query (`>= 0.35s` interval, per-session negative cache, matching `DungeonJourney`).
- **Bilingual GitHub documentation and MIT license** (`README.md`, `README.en.md`, `LICENSE`): complete feature overview, source provenance table, exact database counts, Warmane safety notes, commands, project structure and MIT license in `DungeonJourney` style.

### Fixed

- **Stop button now immediately cancels the active craft cast (including 1-of-1 long casts)** (`UI/Theme.lua`, `UI/RecipeDetails.lua`, `UI/QueuePanel.lua`, `Game/Queue.lua`): previously `Queue.Stop()` only called `StopTradeSkillRepeat()`, which cancels remaining queued repeats but cannot abort the running cast (`SpellStopCasting` is protected in 3.3.5a). Added a `SecureActionButtonTemplate` overlay (`UI.StopOverlay`, combat-guarded with `InCombatLockdown()`) whose `PreClick` cancels repeats via `Queue.Stop()` and whose secure `type = "macro"` `"/stopcasting"` immediately cancels the current cast without `ADDON_ACTION_BLOCKED`, reporting `Stopped`.
- **Missing Blacksmithing prismatic socket perks** (`tools/lib/recipes.mjs`, `Data/Recipes.lua`): included `Spell.dbc` effect `156` (`SPELL_EFFECT_ENCHANT_ITEM_PRISMATIC`), adding `55628` (_Socket Bracer_) and `55641` (_Socket Gloves_) in the Wrist and Hands groups (3,556 recipes total).
- **Hostile raid boss listed as a friendly Mining trainer** (`tools/lib/acquire.mjs`, `Data/Sources.lua`): `sideOf()` treated NPCs hostile to both factions (`enemies & 1` without a player reputation track) as neutral, placing _Master Elemental Shaper Krixix_ (Blackwing Lair) in trainers and the Mining levelling plan; also enforced `npcflag` checks (`& 16` for trainers, `& 128` for vendors) and `FactionGroup`/`FriendGroup` detection for 11 sanctuary faction NPCs.
- **Seasonal holiday reagents listed as year-round merchant goods** (`tools/lib/acquire.mjs`, `Data/Items.lua`): `PF.Data.goods` now requires a permanent non-event spawn (`game_event_creature`), removing 12 Pilgrim's Bounty and Winter Veil items from infinite vendor stock.
- **Loot probability math, gossip submenus, per-vendor limited stock and `VerifiedBuild` sign** (`tools/lib/loot.mjs`, `tools/lib/gossip.mjs`, `tools/lib/acquire.mjs`, `tools/build_data.mjs`): fixed `Reference` entries with `MaxCount > 1` (`p * (1 - (1 - q)^MaxCount)` instead of `1 - (1 - p * q)^MaxCount`) and ungrouped zero-chance rows; followed `gossip_menu_option.ActionMenuID` submenus and positive `KNOWS` conditions; tracked limited stock per vendor; checked `VerifiedBuild > 0` so negative unverified builds (`-12340`) no longer override client `Spell.dbc` Russian names.
- **Levelling plan and pricing bugs** (`Engine/Levelling.lua`, `Game/Plan.lua`, `Game/Prices.lua`, `Engine/Recipes.lua`, `Engine/Craftable.lua`):
  - 44 reagents with `SellPrice = 0` (all Enchanting dusts/essences/shards/crystals, _Dragon's Eye_, _Black Diamond_, _Northern Spices_) are now tiered by item level, quality and class instead of costing 0 copper.
  - Special-currency recipes (Dalaran tokens, Dream Shards) carry a 500g virtual penalty in plan scoring so Jewelcrafting and Enchanting no longer pick token/shard recipes over trainers while Cooking 425–450 still bridges cleanly.
  - Filtered out unlearned specialization recipes (`source.spell`), seasonal holiday recipes (`source.event`) and hostile `npcFaction` sources from `Game/Plan.lua`.
  - Fixed racial skill bonus caps (+5 Draenei JC, +10 Blood Elf Enchanting, +15 Gnome Engineering) so all 5 trainer rank visits appear instead of 0.
  - Fixed `step.cost` consistency with rounded `step.crafts`; prevented `Prices.Item` from pricing reagents via unknown foreign professions or cooldown transmutes, and allowed `Craftable.Spend` to skip cooldown makers (`Truesilver Bar`) in favor of non-cooldown makers.
  - Added `DBMarket → DBMinBuyout → DBHistorical` fallback for TSM 2.8.3, deducted the 5% AH cut in `Prices.Profit`, and suppressed green profit highlights when reagent costs are guessed.
- **Gameplay & UI bugs** (`Game/Shopping.lua`, `Game/TradeSkill.lua`, `Game/Storage.lua`, `Game/Queue.lua`, `UI/*.lua`):
  - Bank withdrawal (`Shopping.Take`) now supports matching profession bags (`GetItemFamily`), checks `CursorHasItem()` inside the loop, and `Shopping.Offers` respects `isUsable`.
  - `ShoppingWindow` auto-opens at merchants only when that merchant actually sells missing items, and searches the AH using the client locale name (`Locales.ClientName`).
  - `TradeSkill.lua` clears stale `trade.known` entries on full `TRADE_SKILL_SHOW` scans and expands hidden categories before `DoTradeSkill`; `Storage.lua` flushes bag counts on `PLAYER_LOGOUT`.
  - `Queue.lua` & `CraftStatus.lua` preserve craft duration between consecutive casts in a batch (no blinking timer), stop repeating when an active entry is removed/reduced, and clear failed pre-start batches.
  - Fixed layout overlaps: `QueuePanel` status text no longer collides with the 4-line missing list while crafting; `Back` button sits left of the star and narrows multi-line recipe titles cleanly; `RecipesView` source labels have fixed width and Favourites ignore stale `Unknown` scope; `WhereToLearn` supports Shift-click on pattern/starter items and distinguishes headings with different requirements; `PlanPanel` hides "character level 0" when a rank has no level requirement; `Window.lua` cancels splitter drag on `OnHide`.

## [0.1.0] - not released

### Added

- Addon window (`/pf`): recipes of all 11 professions with icons, skill levels, reagents and requirements, without opening the profession first.
- The window opens instead of the standard one when a profession is opened. "Standard window" switches back; other players' professions and runeforging always use the standard window.
- How many times a recipe can be made from the bags, and how many more with the bank, with the mail and other characters, and with missing reagents crafted first. Each place has its own color and icon in the list. Counted from the items themselves, so spells of other addons cannot change it.
- "Create" with an amount, a slider (drag or mouse wheel) and "Max" with the number that can be made; the amount counts down while crafting.
- Filters that combine: can make, gives skill, favourites.
- Favourites: a star on every recipe and one list for all professions.
- Shopping list for the queue. It opens at merchants, the bank and the auction house: buys what is missing, takes exact amounts from the bank, searches the auction.
- A table of reagents in even columns: needed, bags, bank, others. The tooltip tells which character has them and when that was seen.
- Shift-click on a recipe, a reagent, a queue row or an item of the shopping list puts its link into the chat or the auction search; Ctrl-click shows it in the dressing room. A click on the skill bar links the profession.
- The buttons at the top of the window are as wide as their labels need when the font is large.
- The window takes a third less room without the queue. The queue panel opens with the first recipe and closes with the last one, at merchants, the bank, the guild bank, the auction house and the mail. A button shows or hides it at any time.
- A button in the merchant window buys what the queue needs. It shows the total price, its tooltip lists the items.
- The forecast counts reagents that merchants always have: how many more can be made if the rest is bought. The reagent tooltip shows the price, the shopping list marks what a merchant sells.
- Recipes of equal skill are sorted by name, as in the standard window. Before a recipe stands the character level its product needs, or the skill, or nothing: a choice in the settings.
- Levelling plan to 450 next to the queue: what to craft from which skill to which, about how many times, what it costs, when to visit the trainer and what he asks. Prices come from TradeSkillMaster or Auctionator when one is installed. Recipes worth selling at the auction are green. A recipe can be left out of the plan, a step goes to the queue with one click, and the plan lists what the bags and the bank lack.
- Long names are no longer cut: the name of a recipe takes more lines beside its icon, reagent names take two lines, the crafting status names the recipe.
- A golden bar shows the running batch: it fills smoothly over all its crafts, says which craft of how many runs and counts down the time. By hand it stands in place of the slider, for the queue under its status. In the lists of what is missing a long name is shortened so that the number stays whole.
- A second drag of the gap no longer jumps to another width: the width follows the cursor from where the drag began.
- The skill bar links only the profession the client has open; another profession shown in the window, learned or not, no longer links the last one opened.
- Coins no longer run into the next number: the addon draws them itself, as high as the line and with room between them. The amount cells of the list are as wide as the widest amount ("999+"), so it no longer covers the bag count.
- The list of recipes can be made wider by dragging the gap after it; a right click gives back the first width.
- Shift-click puts into the auction search also items the game has not seen yet, such as a reagent of a profession the character does not have.
- "Prices from the auction addon" in the settings: the levelling plan can use merchant prices only.
- Settings profiles: choose, create from the current one, reset, delete. Earlier settings become the shared profile.
- Where to learn every recipe: trainers, vendors, conversations, quests, drops, chests, objects to read, recipes made by players, discoveries, with the zone, coordinates, price and drop chance. What the character still lacks (skill, level, reputation) is red. NPCs of the other faction are left out. Recipes that nothing in the game files teaches are marked as probably not in the game.
- The list shows the kind of source next to a recipe still to learn, groups recipes by source, and "Can learn" keeps those within reach now.
- Reagents in the mail and with other characters of the same realm and faction are remembered. `/pf forget Name` removes a deleted character.
- Settings: what opens by itself, which places are counted, crafting of missing reagents, purchases without a click (off by default), window size, opacity, language.
- The reason why "Create" did not work, next to the button. The game shows it behind the window.
- Collapsible groups for all recipes: gear by material and slot, enchants by slot, other items by kind. A button switches to a plain list by skill level.
- Required character level of the crafted item.
- Crafting queue for different recipes and professions. Missing reagents are crafted first, one click starts each batch. It shows what is missing, what is in the bank and why crafting stopped.
- Key binding "Queue: next or stop".
- Search by recipe and reagent, filters for known and unknown recipes, a click on a reagent opens its recipe.
- English and Russian, switched with `/pf en`, `/pf ru` or `/pf auto` without a reload.
- Russian names for every item; the name the game server gives is used first.
- `tools/build_data.mjs`: builds the recipe, item and name tables from the client and AzerothCore.
- `tools/preview.mjs`: draws the windows outside the game to check alignment.
- `tools/test/addon.lua`: audits all recipes and tests the addon outside the game in both languages.
- `tools/check.mjs` now rejects widget methods that 3.3.5a does not have.
- Project documentation, session journal and roadmap.
- `tools/check.mjs`: checks Lua 5.1 syntax, 3.3.5a names, layer rules, the `.toc`, translations and the documentation.
- `tools/build_wow_api.mjs`: builds the lists of 3.3.5a functions, frames, strings and events from the game client.
- `tools/fetch_sources.mjs`: downloads the pinned AzerothCore tables and luacheck, and verifies their SHA-256.
- `tools/probe/ProfessionForgeProbe`: temporary in-game test addon for stage M0.
- `tools/probe_recipes.mjs`: counts the recipes in the client tables.
