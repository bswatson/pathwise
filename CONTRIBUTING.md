# Contributing to Quest Log Router

Thanks for helping. Quest Log Router is a small project run by one maintainer, so a short, focused change with
a test is the fastest to get merged.

## Ways to help

- **Report a bug.** In game, `/qlr bug` builds a report you paste into a
  [bug report](https://github.com/bswatson/quest-log-router/issues/new?template=bug_report.yml). Include what
  you expected, what Quest Log Router did, and the quest names involved.
- **Suggest an idea.** Open an [idea or request](https://github.com/bswatson/quest-log-router/issues/new?template=feature_request.yml).
- **Fix a bug or add a feature.** For anything bigger than a small fix, open an issue first so we can
  agree on the approach before you spend time on it.

## Set up

Follow [docs/development.md](docs/development.md). In short: install LuaJIT and luacheck, clone into
(or symlink into) your `Interface/AddOns` folder, run `make hooks` once, then `make check`.

## Making a change

1. Fork the repository and create a branch from `main`.
2. Make the change. Keep to the rules in [AGENTS.md](AGENTS.md): `Core/` stays free of WoW API calls,
   every optional addon may be missing, errors go to the error log, and nothing personal goes into a
   report unless the player opts in.
3. Add or update a scenario in `tests/` that fails without your change.
4. Run `make check`. CI runs the same checks on your pull request.
5. Try it in game on WoW Forever when it changes anything you can see or anything the game API returns.
6. Add a line to `CHANGELOG.md` under the next version if players will notice the change.
7. Open a pull request and fill in the template.

### Style

- Lua 5.1, 4-space indents, LF line endings (`.editorconfig` sets this up in most editors).
- Match the code around you: short functions, local names that say what they hold, and comments that
  explain *why*.
- Player-facing text is plain and short: say what Quest Log Router does, not how it works inside.
- New WoW API globals go in `.luacheckrc`.
- New files go in `QuestLogRouter.toc`, in load order.

### Data from other projects

Quest Log Router is GPL-3.0 and can use data from other GPL-3.0 projects (Questie, QuestieDB, Shortest Path
Forever). Say where any copied data or formula came from in the pull request and add it to
`CREDITS.md`. Don't copy code or data under a license that doesn't allow it.

## License of contributions

By submitting a pull request you agree that your contribution is licensed under the
[GPL-3.0](LICENSE), the same as the rest of Quest Log Router.

## Reviews and releases

The maintainer reviews pull requests as time allows and may ask for changes. Merged changes ship in
the next release; see [docs/release-guide.md](docs/release-guide.md) for how releases are made.
