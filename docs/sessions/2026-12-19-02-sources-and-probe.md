# 2026-12-19, сесія 02: дані AzerothCore і тестовий аддон

Хто працював: Claude, Claude Code.

## Мета

Завантажити дозволені файли та підготувати перевірку в грі (M0).

## Зроблено

- Власниця підтвердила назву `ProfessionForge` і дозволила завантаження.
- `tools/fetch_sources.mjs` і `tools/sources.json`: 15 таблиць AzerothCore та `luacheck.exe` 1.2.0.
- `tools/check.mjs` запускає `luacheck` разом із власними правилами.
- `tools/probe/ProfessionForgeProbe`: тестовий аддон для п'яти питань M0.

## Перевірено

- `node tools/fetch_sources.mjs`: SHA-256 усіх 16 файлів збігаються з `sources.json`. Хеші взято з цього ж завантаження, бо на сторінці релізу `luacheck` їх немає.
- `node tools/check.mjs`: 0 помилок разом із `luacheck`.
- Логіку тестового аддона запущено поза грою з підставним API (разовий скрипт, не збережено): обидва варіанти, із забороною та без неї, записуються правильно.
- У грі аддон ще не запускали.

## Відкриті питання

- Результати M0 з гри.
- Ліцензія та джерело цін (`docs/DECISIONS.md`).

## Наступний крок

Прочитати `ProfessionForgeProbe.lua` з папки SavedVariables і записати відповіді M0 у `docs/DECISIONS.md`.
