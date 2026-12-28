#!/usr/bin/env bash
# Unit tests: the parts that need no screen, in KOReader's own Lua. Under a second, so run it after every line.
#   tests/unit.sh            all of tests/unit/
#   tests/unit.sh plain      one
# KR = the folder that holds lib/koreader, as in tests/run.sh, which downloads one if you have none.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
KR=${KR:-${WORK:-/tmp/comfort_test}/koreader-${VERSION:-v2026.07.1}}
[ -x "$KR/lib/koreader/luajit" ] || { echo "No KOReader in $KR. Run tests/run.sh missing once, or set KR." >&2; exit 2; }
[ $# -gt 0 ] || set -- $(cd "$HERE/unit" && ls ./*.lua | sed 's|./||; s|\.lua$||')
cd "$KR/lib/koreader"
status=0
for name in "$@"; do
    PLUGIN=${PLUGIN:-$(dirname "$HERE")} TEST=$HERE/unit/$name.lua ./luajit -e '
        package.path = os.getenv("PLUGIN") .. "/?.lua;common/?.lua;frontend/?.lua;" .. package.path
        package.cpath = "common/?.so;" .. package.cpath
        local pass, fail = 0, 0
        local function is(what, got, want)
            if got == want then pass = pass + 1 return end
            fail = fail + 1
            print(("  FAIL %s\n    got  %s\n    want %s"):format(what, tostring(got), tostring(want)))
        end
        local ok, err = xpcall(function() dofile(os.getenv("TEST"))(is) end, debug.traceback)
        if not ok then fail = fail + 1 print("  ERROR " .. err) end
        print(("%s: %d passed, %d failed"):format(os.getenv("TEST"):match("([^/]*)%.lua$"), pass, fail))
        os.exit(fail == 0 and 0 or 1)' || status=1
done
exit $status
