#!/bin/sh
# Runs every test from the addon folder. Needs LuaJIT (brew install luajit), which matches WoW's Lua 5.1.
cd "$(dirname "$0")/.." || exit 1
status=0
for t in tests/*_test.lua; do
    echo "== $t"
    luajit "$t" | grep -E "FAIL|PASSED|FAILED" || status=1
    luajit "$t" > /dev/null || status=1
done
# Again with only Questie installed: every other data addon is optional.
echo "== tests/load_test.lua (only Questie)"
PATHWISE_MINIMAL=1 luajit tests/load_test.lua | grep -E "FAIL|PASSED|FAILED" || status=1
PATHWISE_MINIMAL=1 luajit tests/load_test.lua > /dev/null || status=1
exit $status
