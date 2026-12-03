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
release with `CHANGELOG.md` as its notes, and uploads to CurseForge once that's set up.

To preview a release locally, run `make package`; the ZIP lands in `.release/`.

## Setting up CurseForge (once)

Until both of these exist, releases go to GitHub only.

1. Create the project on CurseForge and note its **Project ID** (shown on the project page). Add it to
   `QuestLogRouter.toc`:

   ```
   ## X-Curse-Project-ID: 123456
   ```

2. Create an API token at <https://authors.curseforge.com/#/settings/api-tokens> and add it to the
   repository as an Actions secret named `CF_API_TOKEN` (Settings > Secrets and variables > Actions).

The game version is taken from `## Interface:` in the TOC (16001 is WoW Forever).

## If something goes wrong

- A failed release leaves the tag in place. Fix the problem, delete the tag
  (`git push origin :refs/tags/v1.0.1` and `git tag -d v1.0.1`), and tag again.
- Re-releasing a tag updates its existing GitHub release: the packager replaces the notes with
  `CHANGELOG.md` and the ZIP with the new build, so edit notes in `CHANGELOG.md`, not on GitHub.
