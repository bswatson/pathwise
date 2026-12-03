#!/bin/sh
# Runs every test from the addon folder. Needs LuaJIT (brew install luajit), which matches WoW's Lua 5.1.
# Set LUA to use another Lua 5.1 interpreter, e.g. LUA=lua5.1 ./tests/run.sh
cd "$(dirname "$0")/.." || exit 1
LUA=${LUA:-luajit}
if ! command -v "$LUA" >/dev/null 2>&1; then
    echo "$LUA not found. Install LuaJIT (brew install luajit, apt install luajit) or set LUA=lua5.1." >&2
    exit 1
fi
status=0
for t in tests/*_test.lua; do
    echo "== $t"
    # perf_test measures with LuaJIT's compiler off, closer to the game's plain Lua 5.1.
    flags=""
    case "$t" in */perf_test.lua) "$LUA" -v 2>&1 | grep -q LuaJIT && flags="-joff" ;; esac
    "$LUA" $flags "$t" | grep -E "FAIL|PASSED|FAILED" || status=1
    "$LUA" $flags "$t" > /dev/null || status=1
done
# Again with only Questie installed: every other data addon is optional.
echo "== tests/load_test.lua (only Questie)"
QUESTLOGROUTER_MINIMAL=1 "$LUA" tests/load_test.lua | grep -E "FAIL|PASSED|FAILED" || status=1
QUESTLOGROUTER_MINIMAL=1 "$LUA" tests/load_test.lua > /dev/null || status=1
exit $status
