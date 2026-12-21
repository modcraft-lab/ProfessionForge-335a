# 2026-12-21, сесія 19: аудит достовірності, резервування черги, пасивний аудитор Warmane і репозиторій GitHub

Хто працював: власник проєкту, Gemini (Antigravity).

## Мета

Провести критичний аудит коду, генераторів і бази даних проти клієнта 3.3.5a, AzerothCore і локального кешу Warmane; виправити знайдені помилки (А), додати пасивний аудит розбіжностей Warmane у грі (Б), додати резервування спільних реагентів у черзі (як у Skillet), підключити GitHub-репозиторій `ProfessionForge-335a` та оновити документацію до рівня `DungeonJourney`.

## Зроблено

- **GitHub і документація (стиль `DungeonJourney`):**
  - Підключено `origin` → `http<localPath>` (`credential.usehttppath=true`).
  - Написано двомовні `README.md` і `README.en.md` із бейджами, таблицею джерел, точними числами бази, описом безпеки Warmane, командами й структурою.
  - Детально оновлено `CHANGELOG.md`, `ARCHITECTURE.md`, `docs/DATA.md`, `docs/DECISIONS.md` (Р-31, Р-32, Р-33), `docs/ROADMAP.md`, `docs/STATUS.md`, `docs/HANDOFF.md`.
- **Генератори й дані (`tools/sources.json`, `tools/lib/*.mjs`, `tools/build_data.mjs`, `ProfessionForge/Data/*`, `Locales/*_Names.lua`):**
  - Додано й закріплено SHA-256 7 таблиць AzerothCore (коміт `ea4963623764`): `disables.sql`, `game_event.sql`, `game_event_creature.sql`, `game_event_gameobject.sql`, `game_event_quest_condition.sql`, `gossip_menu_option.sql`, `instance_encounters.sql`.
  - `recipes.mjs`: додано ефект `156` (`SPELL_EFFECT_ENCHANT_ITEM_PRISMATIC`) — повернуто ковальські рецепти `55628` («Гнездо в наручах») і `55641` («Гнездо в перчатках»), разом 3 556 рецептів.
  - `acquire.mjs`: виправлено визначення ворожості (`enemies & 1` або `a && h` без шкали репутації — прибрано ворожого боса BWL Кріксікса з учителів Виплавки), додано перевірку `npcflag` (`& 16` / `& 128`), визначення сторони в святилищах через `FactionGroup`/`FriendGroup` (11 NPC), відстеження `npcFaction` для NPC репутаційних фракцій (Алдори/Провидці, Деревобрюхи, Маг'хари тощо — 57 фракцій), фільтр сезонних свят (прибрано 12 святкових предметів із `PF.Data.goods`, позначено 5 свят із `Holidays.dbc`/`HolidayNames.dbc`), прив'язку 11 скриптових босів до підземель/рейдів через `instance_encounters` + `DungeonEncounter.dbc`, обмежений запас по кожному торговцю окремо, виключення вимкнених квестів (`disables`).
  - `loot.mjs`: виправлено формулу для посилань із `MaxCount > 1` (`p * (1 - (1 - q)^MaxCount)`) і нульовий шанс без групи.
  - `gossip.mjs`: додано обхід підменю (`gossip_menu_option.ActionMenuID`) та позитивні умови `KNOWS`.
  - `build_data.mjs`: виправлено перевірку `VerifiedBuild > 0` (від'ємний `-12340` більше не вважається перевіреним).
- **Резервування реагентів у черзі (Р-31):**
  - `Engine/Queue.lua` (`Queue.Reserve`) і `Game/Bags.lua`: спільні реагенти рецептів у черзі резервуються з вільного залишку в сумках/банку/в інших; суміжні рецепти у списку, таблиці реагентів і кнопці `Макс.` одразу показують залишок, а підказка (`UI/Sources.lua`) пише «Зарезервировано в очереди». `Queue.Plan` і `PlanPanel` (`Bags.PhysicalAmounts`) і далі читають фізичні сумки.
- **Прокачка, ціни, сумки й гра (`Core/`, `Engine/`, `Game/`):**
  - `Core/ItemQuery.lua`: реалізовано безпечний тротлінг запитів некешованих предметів (по одному, `>= 0.35 с`, кеш спроб на сесію).
  - `Engine/Recipes.lua` + `Engine/Craftable.lua`: `Maker(..., strict)` пропускає рецепти з КД, щоб `Truesilver Bar` плавився без блокування трансмутацією.
  - `Engine/Levelling.lua` + `Game/Plan.lua` + `Game/Prices.lua`: оцінка 44 реагентів із `SellPrice = 0` за рівнем, якістю й класом предмета; штраф 500з для рецептів за особливу валюту (у ювелірці й чарах зникли жетони/Око дракона/Кристали безодні); фільтр спеціалізацій (`source.spell`), свят (`source.event`) і ворожої `npcFaction`; підтримка расових бонусів (+5/+10/+15) у рангах; узгоджено `step.cost` і `step.crafts`; ланцюжок TSM `DBMarket → DBMinBuyout → DBHistorical`, 5% комісія аукціону в `Prices.Profit`, без зеленого кольору при приблизних цінах.
  - `Engine/Sources.lua` + `Game/Character.lua`: перевірка `questDone` (`QueryQuestsCompleted`/`GetQuestsCompleted`) та `npcFaction` (`Standing >= 3`).
  - `Game/Shopping.lua`: підтримка професійних сумок (`GetItemFamily`) у `Shopping.Take`, перевірка `CursorHasItem()` у циклі, перевірка `isUsable` у `Shopping.Offers`.
  - `Game/TradeSkill.lua`, `Game/Storage.lua`, `Game/Queue.lua`: очищення застарілих `trade.known` на повному `TRADE_SKILL_SHOW`, розгортання фільтрів у `TradeSkill.Craft`, збереження сумок на `PLAYER_LOGOUT`, збереження `batch.each` проти блимання таймера, зупинка повтору при зміні/видаленні активного запису черги.
  - **Новий файл `Game/Audit.lua` (Р-33):** пасивний аудит `TRADE_OPENED`, `TRAINER_SHOW`, `MERCHANT_SHOW` і живих шансів очка навички (`/pf audit`, `/pf audit clear`), збереження в `ProfessionForgeDB.audit`.
- **Інтерфейс (`UI/`, `Locales/`):**
  - Виправлено накладання статусу крафту на «Не хватает» у `UI/QueuePanel.lua` та кнопки «Назад» на багаторядкову назву рецепта в `UI/RecipeDetails.lua` + `UI/RecipesView.lua`.
  - Зафіксовано ширину `row.origin` (`88 px`) і виправлено фільтр «Избранное» в `UI/RecipesView.lua`; у `UI/WhereToLearn.lua` додано `Shift+Клік`, сезонні події, підсвічування `questDone`/`npcFaction` і повний ключ заголовка; у `UI/PlanPanel.lua` прибрано «уровень персонажа 0»; у `UI/ShoppingWindow.lua` авто-відкриття в торговця лише за наявності потрібних товарів і пошук мовою клієнта (`Locales.ClientName`); у `UI/Window.lua` скидання `drag` на `OnHide` і команди `/pf audit`.

## Перевірено

- `node tools/build_data.mjs`: 3 556 рецептів, 5 919 предметів, 1 184 NPC, 121 місце, 57 фракцій, 5 свят; 0 пропущених російських назв (окрім 1 об'єкта); 18 без джерела, 45 невикористаних.
- Звірка з локальним кешем Warmane (`Cache/WDB/ruRU/itemcache.wdb` і `creaturecache.wdb`, лише читання): `SellPrice` і `Quality` збіглися 1 674/1 674; усі 37 розбіжностей російських назв предметів припадають на `VerifiedBuild = 0`.
- `node tools/check.mjs`: 0 помилок, 0 попереджень, `luacheck: ok` (39 Lua-файлів, 19 сесій).
- `node --test "tools/test/*.test.mjs"`: 133 зі 133 тестів зелені (`enUS`, `ruRU`, лінтер), включно з 6 новими наборами перевірок (резервування черги, дані, прокачка + расові бонуси, професійні сумки, геометрія UI без накладань, пасивний аудитор).
- `node tools/preview.mjs`: згенеровано офлайн-прев'ю сцен `recipes`, `plan`, `crafting`, `wide`.
- Скопійовано в `<wow335Dir>\Interface\AddOns\ProfessionForge` і звірено хешами (0 відмінностей).
- **У грі ще не перевірено:** потрібен **повний перезапуск WoW** (додано новий файл `Game/Audit.lua` у `.toc`), потім перевірка резервування черги, прокачки, професійних сумок і `/pf audit`.

## Відкриті питання

- Ліцензія проєкту (`docs/DECISIONS.md`): чи ставимо MIT, як у `DungeonJourney`?
- Потрібно виконати одноразовий `git push -u origin main` із термінала власника (Git Credential Manager чекає інтерактивної авторизації для нового шляху `ProfessionForge-335a.git`).

## Наступний крок

Перевірити в грі після повного перезапуску WoW (резервування черги, прокачка, професійні сумки, пасивний аудит `/pf audit` на вчителях і крафті), потім порівняти план ювелірки з Wowhead (F4) і перейти до M7 (спеціалізації).
