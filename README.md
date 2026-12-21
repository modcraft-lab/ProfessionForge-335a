# ProfessionForge (3.3.5a)

Аддон для професій у **WoW: Wrath of the Lich King 3.3.5a (build 12340)**: заміна стандартного вікна крафту з чергою, списком відсутніх рецептів, порадами з прокачки 1–450 і квестами спеціалізацій. Працює без інших аддонів.

**Стан:** версія 0.1.0 у розробці: є база рецептів і вікно, яке замінює стандартне: пошук, підрахунок крафтів разом із банком, створення. Є черга, список закупок і облік реагентів у банку, пошті та в інших персонажів. Для невивчених рецептів видно, де їх отримати. Прокачки ще немає. Поточний стан завжди в [docs/STATUS.md](docs/STATUS.md).

| Документ | Про що |
| :--- | :--- |
| [AGENTS.md](AGENTS.md) | Правила для людей, агентів та IDE |
| [ARCHITECTURE.md](ARCHITECTURE.md) | Будова коду й обмеження клієнта |
| [CHANGELOG.md](CHANGELOG.md) | Зміни за версіями |
| [docs/STATUS.md](docs/STATUS.md) | Що зроблено і що далі |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Етапи розробки |
| [docs/FEATURES.md](docs/FEATURES.md) | Що має вміти аддон |
| [docs/DATA.md](docs/DATA.md) | Звідки беруться дані |
| [docs/UI.md](docs/UI.md) | Вікно, вкладки, стиль |
| [docs/DECISIONS.md](docs/DECISIONS.md) | Прийняті рішення та причини |
| [docs/IDEAS.md](docs/IDEAS.md) | Ідеї |
| [docs/HANDOFF.md](docs/HANDOFF.md) | Промт для передачі роботи іншому агенту |

## Перевірка проєкту

Потрібен Node.js 22 або новіший. Пакети встановлювати не треба.

```powershell
node tools/fetch_sources.mjs
```

```powershell
node tools/check.mjs
```

```powershell
node --test "tools/test/*.test.mjs"
```

Перша команда потрібна один раз: вона завантажує `luacheck` і таблиці AzerothCore. Остання запускає тести аддона поза грою.

Скриптам, які читають клієнт, потрібен шлях до нього: скопіюйте `tools/local.example.json` у `tools/local.json` і впишіть свій.
