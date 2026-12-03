# AGENTS.md - Quest Log Router

Quest Log Router is a World of Warcraft addon for WoW Forever (Classic-era client, `## Interface: 16001`),
written in Lua 5.1. It plans a quest route from the player's quest log and suggests quests, dungeons
and attunements. Questie is its only required dependency; every other addon it reads is optional.

## Commands

```sh
make check            # luacheck, then all tests; run before every commit
make lint             # luacheck -q .
make test             # ./tests/run.sh (LuaJIT; LUA=lua5.1 to switch)
luajit tests/recommender_test.lua   # one test file
make package          # release ZIP into .release/, no upload
```

## Layout

```
QuestLogRouter.toc     load order; every Lua file must be listed here
QuestLogRouter.lua     events, slash commands (/qlr), saved variables
Core/            planner and recommender: pure Lua, no WoW API calls
Data/            adapters for Questie/QuestieDB and optional addons (flights, market, bank, ...)
UI/              window, guide, options, error log
tests/           standalone test scripts with stubbed WoW and Questie APIs
tools/           git hooks that stamp Core/DevBuild.lua with the current commit
docs/            development and release guides
```

## Rules

- Keep `Core/` free of WoW API calls so it stays testable outside the game.
- Treat every optional addon as possibly missing; `load_test.lua` runs again with only Questie.
- New WoW globals go in `.luacheckrc` `read_globals`.
- Errors go through the error log (`ns.LogError`), never a raw `error()` that interrupts play.
- Bug reports include character names or realms only when the player opts in.
- Add a test scenario with each bug fix, and a `CHANGELOG.md` line for anything players notice.
- License is GPL-3.0; credit borrowed data or formulas in `CREDITS.md`.

See `CONTRIBUTING.md`, `docs/development.md` and `docs/release-guide.md`.
