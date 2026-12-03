# Releasing Quest Log Router

Releases are built by the [BigWigs packager](https://github.com/BigWigsMods/packager) from a git tag.
Nothing in the source needs a version bump: the TOC and `Core/Version.lua` say `@project-version@`,
and the packager fills in the tag.

## Release

1. Make sure `main` is green in GitHub Actions.
2. Move the notes in `CHANGELOG.md` under a heading for the new version (`## 1.0.1`) and commit.
3. Tag and push:

   ```sh
   git tag v1.0.1
   git push origin v1.0.1
   ```

   A tag with `alpha` or `beta` in it (`v1.1.0-beta1`) is published as a beta.

The **Release** workflow then runs the CI checks, builds `QuestLogRouter-v1.0.1-forever.zip`, creates the GitHub
release with `CHANGELOG.md` as its notes, and uploads it to CurseForge.

To preview a release locally, run `make package`; the ZIP lands in `.release/`.

## CurseForge

Releases upload to the [CurseForge project](https://www.curseforge.com/projects/1848327) (ID 1848327)
through two pieces of setup:

- `## X-Curse-Project-ID: 1848327` in `QuestLogRouter.toc`, which tells the packager where to upload.
- The `CF_API_TOKEN` Actions secret (Settings > Secrets and variables > Actions), which the Release
  workflow passes to the packager. Tokens are made at <https://authors.curseforge.com/#/settings/api-tokens>;
  if uploads start failing with an authorization error, make a new one and replace the secret.

If either is missing, the packager skips CurseForge and still makes the GitHub release.

Each upload also lists Quest Log Router's dependencies on CurseForge, from `required-dependencies`
(Questie) and `optional-dependencies` in `.pkgmeta`. Those take CurseForge slugs, the last part of an
addon's CurseForge URL, which often differ from its folder name (ForeverDungeonJournal is
`dungeonjournal`, ShortestPathForever is `shortest-path-forever`). When the addon starts or stops using
another addon, update `.pkgmeta` and `## Dependencies` / `## OptionalDeps` in the TOC together.

The game version is taken from `## Interface:` in the TOC (16001 is WoW Forever).

## If something goes wrong

- A failed release leaves the tag in place. Fix the problem, delete the tag
  (`git push origin :refs/tags/v1.0.1` and `git tag -d v1.0.1`), and tag again.
- Re-releasing a tag updates its existing GitHub release: the packager replaces the notes with
  `CHANGELOG.md` and the ZIP with the new build, so edit notes in `CHANGELOG.md`, not on GitHub.
