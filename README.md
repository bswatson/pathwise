# Pathwise

[![CI](https://github.com/bswatson/pathwise/actions/workflows/ci.yml/badge.svg)](https://github.com/bswatson/pathwise/actions/workflows/ci.yml)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue.svg)](LICENSE)

A quest route planner for **WoW Forever**. Pathwise looks at your quest log and the quests around you,
keeps only the ones you can actually finish, and orders them so you travel as little as possible and
earn the most XP an hour. It suggests quests worth picking up along the way, steers you toward the
dungeons and attunements at your level, and hands the route to Shortest Path Forever to guide you.

Only **Questie** is required. Every other addon below adds something when it's installed.

## Install

Pathwise runs on the **WoW Forever** client and needs [Questie](https://github.com/Questie/Questie).

1. Download the ZIP from the latest release on [Releases](https://github.com/bswatson/pathwise/releases).
2. Unzip it into your game's `Interface/AddOns` folder, so you have `Interface/AddOns/Pathwise/Pathwise.toc`.
3. Restart the game (or `/reload`) and type `/pw`.

Don't use GitHub's green *Code > Download ZIP* button: that's the source, without the version stamped
in. A CurseForge listing is coming.

## What it does

- **A route you can finish.** Each quest is judged before it's planned: mob levels and elites, where
  items drop (and how often), objects you can gather with your professions, vendors, crafting, the
  Auction House, and your bags, bank and mailbox. Quests you can't do yet wait under *Not now*, with
  the reason.
- **Shortest travel.** Stops are ordered with flight paths, boats and zeppelins counted, and planned
  from where a flight or zeppelin lands while you ride it.
- **More XP an hour.** Quest XP is counted at the level you'll be when you hand each quest in, and
  hand-ins are reordered around a level-up when that pays off for a little extra travel.
- **Quests worth picking up.** Suggestions near your route, ranked by XP per minute (new Forever
  content and gear upgrades count extra), as many as your quest log has room for at its fullest point
  along the route. Quests picked up and done right next to your stops are always included.
- **Quests that need other quests.** When an item comes from another quest (Bloodbelly Fish from
  Fish in a Bucket, Essence of the Exile from Bath'rah's Cauldron), that quest is planned first, as
  many times as needed, and turn-in-only quests never take a log slot.
- **Dungeons and attunements.** The dungeon to run now and its quests, every dungeon near your level,
  and your key and raid attunement chains, step by step.
- **Housekeeping.** Quests to pick up now for later, and outlevelled quests to abandon.

## Optional addons

| Addon | Adds |
| --- | --- |
| Shortest Path Forever | Real travel times, and guidance through the whole route when you click a stop |
| Forever Dungeon Journal | Dungeon levels, quests, pickup spots and quest chains |
| Attune | Key and raid attunement chains, and item counts for chain quests |
| Auctionator | Auction House prices: buy what's listed instead of farming it |
| Syndicator | Quest items in your bank and mailbox |
| Pawn | Quest rewards that are upgrades for your build |
| GearQuest Forever | Quest rewards that are leveling gear picks for your spec |
| TomTom | An arrow to your next stop |

`/pw sources` shows which ones Pathwise is using.

## Commands

| Command | |
| --- | --- |
| `/pw` | Show or hide the window |
| `/pw options` | Settings (also under Options > AddOns > Pathwise) |
| `/pw refresh` | Plan again now |
| `/pw guide` | Show or hide the guide: your next stop, on screen while you play |
| `/pw target` | Show or hide the button that targets your next stop's NPC or mobs (bind a key under Key Bindings > AddOns) |
| `/pw why <quest>` | Why a quest is or isn't in your plan |
| `/pw skip <quest>` | Leave a quest out for 30 minutes (or shift-click it in the window) |
| `/pw never <quest>` | Never plan or suggest a quest; `/pw unskip <quest\|all>` brings it back |
| `/pw debug` | Everything behind the current plan, ready to copy |
| `/pw dg` | The Dungeons tab |
| `/pw detour <yards>`, `/pw spare 0-10`, `/pw depth 0-3` | Suggestion limits |
| `/pw dungeons`, `/pw pvp`, `/pw arrow` | Toggles |
| `/pw bug` | Report a bug (also the *Report a bug* button in the window) |
| `/pw errors` | The error log, ready to copy |

## Reporting a bug

Type `/pw bug` (or click *Report a bug* at the top of the window), say what went wrong, and click
*Create report*. You choose what goes in: by default only the Pathwise version and what you wrote.
Tick *Include diagnostic data* to add your game version, level, class, race and zone, your loaded
addons, Pathwise's settings, and (each optional) recent Pathwise errors, your current route, and your
character's name and realm. Addons can't send anything, so nothing leaves your computer: copy the
report and paste it into a [new issue](https://github.com/bswatson/pathwise/issues/new?template=bug_report.yml),
or into a comment on the CurseForge page if you don't have a GitHub account.

## Help and feedback

- **Something's wrong:** `/pw bug` (above), or a [bug report](https://github.com/bswatson/pathwise/issues/new?template=bug_report.yml).
- **An idea:** an [idea or request](https://github.com/bswatson/pathwise/issues/new?template=feature_request.yml).
- **A quest Pathwise gets wrong:** `/pw why <quest>` explains its reasoning; paste that into the report.

See [SUPPORT.md](SUPPORT.md) for more, and [SECURITY.md](SECURITY.md) for anything security-related.

## Contributing

Bug fixes, new data and ideas are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) to get set up and
for what makes a pull request easy to merge. Everyone taking part follows the
[code of conduct](CODE_OF_CONDUCT.md).

## Development

The planning code is plain Lua with no game calls, tested with LuaJIT (the same Lua 5.1 as the game):

```sh
make check    # luacheck, then every test (./tests/run.sh)
```

The tests load every file against stubbed WoW and Questie APIs, run the planner and recommender
scenarios (including routes replayed from real play), check performance budgets, and run again with
only Questie installed. GitHub Actions runs the same checks on every push and leaves a test build to
download. See [docs/development.md](docs/development.md) for setup and
[docs/release-guide.md](docs/release-guide.md) for releasing.

## License

Pathwise is free software under the [GNU General Public License v3.0](LICENSE): you can use, study,
share and change it, and anything you distribute that's built on it must be GPL-3.0 too.
Contributions are accepted under the same license.

It builds on data and formulas from Questie, QuestieDB and Shortest Path Forever (all GPL-3.0); see
[CREDITS.md](CREDITS.md). World of Warcraft is a trademark of Blizzard Entertainment; Pathwise isn't
affiliated with or endorsed by Blizzard.
