# Security

Pathwise is a World of Warcraft addon. It runs inside the game's sandbox, can't make network
requests, and only stores its settings and plan in the game's saved variables. Still, if you find
something that could harm players (for example, a way for another player or addon to make Pathwise
run code, or a bug report that leaks more than the player chose to include), please report it
privately.

## Reporting a vulnerability

Use [Report a vulnerability](https://github.com/bswatson/pathwise/security/advisories/new) on GitHub.
Don't open a public issue for it.

Include what you found, how to reproduce it, and which Pathwise version (`/pw errors` or `/pw bug`
shows it). You'll get a reply as soon as the maintainer can, and credit in the release notes if you
want it.

## Supported versions

Only the latest release gets fixes.
