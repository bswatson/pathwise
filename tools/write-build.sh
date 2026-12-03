#!/bin/sh
# Writes Core/DevBuild.lua with the commit the working copy is at (run by the git hooks).
cd "$(git rev-parse --show-toplevel)" || exit 0
hash=$(git rev-parse --short HEAD 2>/dev/null) || exit 0
when=$(git log -1 --format=%cd --date=format:'%Y-%m-%d %H:%M' 2>/dev/null)
cat > Core/DevBuild.lua <<LUA
-- Quest Log Router: which commit a development copy was built from. Rewritten by the git hooks in tools/
-- (install them with tools/install-hooks.sh); git is told to ignore the local changes. Releases
-- don't use it: the packager stamps the version into Core/Version.lua instead.
local _, ns = ...
ns.DEV_BUILD = {hash = "$hash", date = "$when"}
LUA
