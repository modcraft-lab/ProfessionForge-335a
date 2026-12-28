# ProfessionForge (3.3.5a)

[![Version](https://img.shields.io/badge/Version-1.2.0-D49B35.svg?style=for-the-badge)](CHANGELOG.md)
[![WoW](https://img.shields.io/badge/WoW-3.3.5a_%2812340%29-1E6FA8.svg?style=for-the-badge)](https://www.warmane.com/)
[![Interface](https://img.shields.io/badge/Interface-30300-2D8A4E.svg?style=for-the-badge)](#встановлення)
[![Locales](https://img.shields.io/badge/Locales-enUS_%7C_enGB_%7C_ruRU-C4932E.svg?style=for-the-badge)](#локалізація-та-безпека-на-warmane)
[![Dependencies](https://img.shields.io/badge/Dependencies-None_%28Standalone%29-6F42C1.svg?style=for-the-badge)](#локалізація-та-безпека-на-warmane)
[![License](https://img.shields.io/badge/License-MIT-555555.svg?style=for-the-badge)](LICENSE)

> [English (README.en.md)](README.en.md) · **[Посібник користувача](docs/USER_GUIDE.md)** · **[TSM 4 / TSM 2.8.3 і коди імпорту](docs/TSM_GUIDE.md)** · [Історія змін](CHANGELOG.md) · [Безпека (SECURITY.md)](docs/SECURITY.md)

Автономний аддон професій для **WoW: Wrath of the Lich King 3.3.5a (build 12340)** під **Warmane (Lordaeron / Icecrown)**, клієнти `ruRU` та `enUS`, сумісний з **ElvUI**. Замінює `Skillet` і `Ackis Recipe List`, додає прокачку 1–450 (крафт і збір), спеціалізації, нагадування КД, мітки на карті світу та внутрішньоігрову синхронізацію між акаунтами. Не потребує `Ace` чи інших бібліотек.

У базі всі **14 професій** (`11` крафтових + `3` збиральні): **3 556 рецептів**, **5 931 предмет**, **1 271 NPC**, **59 об'єктів**, **127 завдань**, **16 спеціалізацій (34 квести)**, **122 зони й підземелля** (`72` карти `WorldMapArea.dbc`), **57 фракцій**, **14 категорій інструментів**, **36 сумкових конвертацій** і **5 свят** обома мовами. Таблиці генеруються зі стандартних MPQ/DBC клієнта 3.3.5a та закріпленого коміту **AzerothCore WotLK** (SHA-256).

## Швидка навігація: інструкції та пресети TSM

| Що потрібно | Пряме посилання |
| :--- | :--- |
| Робота з аддоном **без TSM і з TSM**, черга, прокачка, КД | [docs/USER_GUIDE.md](docs/USER_GUIDE.md) |
| Налаштування **синхронізації між акаунтами** (інвентар, пошта, ціни) | [Синхронізація між акаунтами](docs/USER_GUIDE.md#5-синхронізація-між-акаунтами) |
| Порівняння **TSM 4 vs TSM 2.8.3 vs Auctionator** | [Порівняння версій TSM](docs/TSM_GUIDE.md#1-порівняння-tsm-4-tsm-283-та-auctionator-на-335a) |
| **Готові коди імпорту для TSM 4** (1 631 предмет + усі операції) | [Імпорт для TSM 4](docs/TSM_GUIDE.md#3-варіант-a--імпорт-для-tradeskillmaster-4-414x-backport) |
| **Групи й формули операцій для TSM 2.8.3** | [Налаштування TSM 2.8.3](docs/TSM_GUIDE.md#4-варіант-b--налаштування-для-tradeskillmaster-283) · [Рядки груп](docs/TSM_GROUPS.md) |
| Безпека на Warmane і політика Zero-PII | [docs/SECURITY.md](docs/SECURITY.md) |

---

## Скріншоти

| Крафт і черга (6 джерел реагентів) | Прокачка 1–450 з вибором альтернатив (`+N alt.`) |
| :---: | :---: |
| ![Крафт і черга](docs/screenshots/02-craft-queue.jpg) | ![Прокачка з альтернативами](docs/screenshots/07-levelling-alternatives.jpg) |

| Вигідність альтернативи: стовпчики й розклад ціни в підказці |
| :---: |
| ![Вигідність альтернатив](docs/screenshots/18-levelling-profit-gauge.jpg) |

| Синергія Кулінарії `+ Fishing` | Прокачка збиральної професії (зони й парні профи) |
| :---: | :---: |
| ![Кулінарія + Рибальство](docs/screenshots/08-levelling-cooking-fishing.jpg) | ![Рибальство 1-450](docs/screenshots/09-gathering-fishing.jpg) |

| Мітки невивчених рецептів на карті світу | Налаштування й між-акаунтна синхронізація |
| :---: | :---: |
| ![Карта світу](docs/screenshots/16-worldmap-pins.jpg) | ![Налаштування і синхронізація](docs/screenshots/17-settings-sync.jpg) |

<details>
<summary>Більше скріншотів (закупівля, торговці, КД, спеціалізації, план матеріалів)</summary>

| Торговець: кнопка закупівлі й список | Торговець: позначка невивчених рецептів |
| :---: | :---: |
| ![Закупівля в торговця](docs/screenshots/06-merchant-buy.jpg) | ![Невивчені рецепти в торговця](docs/screenshots/15-vendor-unlearned.jpg) |

| Спеціалізації та квести | План матеріалів + альтернативи |
| :---: | :---: |
| ![Спеціалізації](docs/screenshots/14-specializations.jpg) | ![План матеріалів](docs/screenshots/12-plan-materials.jpg) |

| Черга і список закупок | Підказка готового КД на рейці |
| :---: | :---: |
| ![Черга і закупки](docs/screenshots/05-queue-shopping.jpg) | ![Готовий КД](docs/screenshots/03-cooldown-tooltip.jpg) |

Усі 18 скріншотів: [`docs/screenshots/`](docs/screenshots/README.md).
</details>

---

## Джерела даних

Написано з нуля під `Interface 30300` (Lua 5.1) у єдиній культурі з **[DungeonJourney (3.3.5a)](https://github.com/modcraft-lab/DungeonJourney-335a)** — без копіювання коду Skillet (GPL v3), даних Ackis Recipe List (All Rights Reserved) і текстів Wowhead.

| Джерело | Що використано |
| :--- | :--- |
| **Клієнт WoW 3.3.5a (12340)** | `Spell.dbc`, `SkillLineAbility.dbc`, `SkillLine.dbc`, `SpellIcon.dbc`, `ItemDisplayInfo.dbc`, `ItemExtendedCost.dbc`, `TotemCategory.dbc`, `Lock.dbc`, `FactionTemplate.dbc`, `Faction.dbc`, `Holidays.dbc`, `HolidayNames.dbc`, `DungeonEncounter.dbc`, `AreaTable.dbc`, `Map.dbc`, `WorldMapArea.dbc`, `DungeonMap.dbc`, `World\Maps\*.adt` |
| **AzerothCore WotLK** _(`ea4963623764`)_ | `item_template*`, `trainer*`, `npc_vendor`, `game_event*`, `*_loot_template` (`milling`, `prospecting`, `skinning`, `fishing`), `creature*`, `gameobject*`, `quest_template*`, `conditions`, `gossip_menu_option`, `instance_encounters`, `disables`, `skill_discovery_template`, `skill_extra_item_template` |
| **TSM 4 / TSM 2.8.3 / Auctionator** _(опційно)_ | Відкриті API цін через `pcall` ([docs/TSM_GUIDE.md](docs/TSM_GUIDE.md)) |
| **DungeonJourney (3.3.5a)** _(опційно)_ | Перехід до боса/підземелля по кліку `[DJ]` у «Где изучить» |

---

## Основні можливості

- **Вікно крафту (`Крафт`):** вертикальна рейка всіх 14 професій + `★`, заміна `TradeSkillFrame` (із кнопкою `Стандартное окно`), пошук за рецептом або реагентом, сортування, фільтри області й якості, `+++`/`++`/`+`, перетягувана ширина списку.
- **6 джерел реагентів і розумні конвертації:** Сумки, Банк, Другие (альти/пошта того ж акаунта), **Акк.** (інші синхронізовані акаунти), Торговец (монетка для товарів торговців) та Из сырья (збірка/розбирання стихій і субстанцій у сумках + переробки й трансмутації професіями з точними порогами навичок і діапазонами проків `min–max`). Усі 6 піктограм виведені в таблиці реагентів, чеклисті плану й легенді; наведення на рецепт показує картку предмета або чар, а на реагент — зведене `В наличии`, `Из сырья` і вигідні обміни в торговців Даларана.
- **Багатопрофесійна черга й закупки:** спільна черга на персонажа з резервуванням реагентів, автододаванням проміжних крафтів, 60 FPS двошаровим кастбаром і безпечною в бою кнопкою «Остановить»; список закупок для банку (з професійними сумками), торговців і аукціону.
- **Прокачка 1–450 (крафт і збір):** шкала `1–450` із 6 картками рангів, режими **`По рынку (TSM)`**, **`Wowhead`** (із групами взаємозамінних рецептів), **`+ Рыбалка`** (Кулінарія за `0з`) і **`Из запасов`**, видимі клікабельні альтернативи на кроках (`+N вар.`), перетягуваний розділювач колонок, 4-колірний чеклист матеріалів, прокачка 1–450 для Травництва/Зняття шкур/Рибальства, жили в розривах Гірництва та підказки подрібнення/просіювання й альтів.
- **Невивчені рецепти, карта світу й торговці:** 3 493 рецепти з перевіркою спеціалізації, `questDone`, репутації NPC та свят; автономні мітки на 72 зовнішніх картах (ховаються на підземних поверхах і після купівлі сувою); плашки й значки на `MerchantFrame` / `ClassTrainerFrame` / тултипі NPC; зв'язок `[DJ]` із `DungeonJourney`.
- **Спеціалізації й КД:** 5 професій / 16 гілок / 34 квести з деревом Ковальства й правилами зміни; трекер КД (`/pf cd`, 39 трансмутацій в одному таймері, індикатор на рейці).
- **Синхронізація між акаунтами:** миттєвий обмін змінами сумок, поштою, професіями й цінами аукціону всередині гри через `SendAddonMessage` із прямим записом сканів у **TSM 4** на інших акаунтах (список за акаунтами з усіма персонажами, вбудований пікер друзів/гільдії, пауза в бою, ретрансляція ланцюжком).

Детальна інструкція з роботи без TSM і з TSM — у **[docs/USER_GUIDE.md](docs/USER_GUIDE.md)** та **[docs/TSM_GUIDE.md](docs/TSM_GUIDE.md)**.

---

## Локалізація та безпека на Warmane

- **Мови:** `enUS` / `enGB` і `ruRU`, перемикання наживо без `/reload`. На англійському клієнті `ruRU*.lua` не завантажуються.
- **Безпека клієнта:** шари `Core → Locales → Data → Engine → Game → UI` (54 файли), єдиний `OnUpdate` у `Core/Timer.lua`, єдиний тротлений `SetHyperlink` (`>= 0,35 с`) у `Core/ItemQuery.lua`, `xpcall`-ізоляція в грі, пауза `Sync` і `Storage` у бою.
- **Перевірка:** `node tools/check.mjs` (Lua 5.1, API/події `WoW.exe 12340`, шари, переклади, Zero-PII) + `luacheck 1.2.0` + 168 офлайн-тестів (`enUS` і `ruRU`).

Деталі: [ARCHITECTURE.md](ARCHITECTURE.md), [docs/SECURITY.md](docs/SECURITY.md), [docs/DECISIONS.md](docs/DECISIONS.md).

---

## Встановлення

1. Скопіюйте папку [`ProfessionForge/`](ProfessionForge/) у `<WoW 3.3.5a>\Interface\AddOns\ProfessionForge` (`ProfessionForge.toc` має лежати всередині неї).
2. Увімкніть **ProfessionForge (3.3.5a)** у меню модифікацій.
3. Відкрийте будь-яку професію або введіть `/pf`.

---

## Команди

| Команда | Дія |
| :--- | :--- |
| `/pf` (`/professionforge`) | Відкрити / закрити вікно |
| `/pf auto` \| `/pf en` \| `/pf ru` | Перемкнути мову без `/reload` |
| `/pf cd` | Статус КД професій |
| `/pf sync` \| `add` \| `remove` \| `now` | Керування синхронізацією акаунтів |
| `/pf forget <Ім'я>` | Прибрати видаленого персонажа |
| `/pf audit [on\|off\|clear]` | Пасивний аудит Warmane *(вимкнено за замовчуванням)* |

---

## Ліцензія

**[MIT](LICENSE)**
