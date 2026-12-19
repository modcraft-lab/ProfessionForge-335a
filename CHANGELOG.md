# Changelog

Notable changes to **ProfessionForge (3.3.5a)**. Follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

### Added
- Project documentation, session journal and roadmap.
- `tools/check.mjs`: checks Lua 5.1 syntax, 3.3.5a names, layer rules, the `.toc`, translations and the documentation.
- `tools/build_wow_api.mjs`: builds the lists of 3.3.5a functions, frames, strings and events from the game client.
- `tools/fetch_sources.mjs`: downloads the pinned AzerothCore tables and luacheck, and verifies their SHA-256.
- `tools/probe/ProfessionForgeProbe`: temporary in-game test addon for stage M0.
- `tools/probe_recipes.mjs`: counts the recipes in the client tables.
