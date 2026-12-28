#!/usr/bin/env bash
# Builds both editions and tests them as people install them. This is what GitHub runs.
#
#   tools/test.sh                    everything: 10 to 15 minutes for one KOReader
#   tools/test.sh quiet              the normal edition, every scenario
#   tools/test.sh typographer        the Typographer edition, every scenario
#   tools/test.sh leave              uninstall each edition, and bring it back from its export
#   tools/test.sh update             put this version over every old release
#   tools/test.sh switch             back and forth between the editions, on one set of settings
#   KR=/path/to/koreader …           another KOReader, as in tests/run.sh
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
"$ROOT/tools/build.sh"
out=$(mktemp -d)
for name in comfort comfort-typographer; do
    mkdir "$out/$name"
    tar xf "$ROOT/dist/$name.tar" -C "$out/$name"
done
quiet=$out/comfort/plugins/comfort.koplugin
typographer=$out/comfort-typographer/plugins/comfort.koplugin
part=${1:-all}
wants() { [ "$part" = all ] || [ "$part" = "$1" ]; }

if wants quiet; then
    echo "=== Comfort"
    PLUGIN=$quiet "$ROOT/tests/run.sh"
    "$ROOT/tests/unit.sh" # after a run, which has downloaded KOReader
fi
if wants typographer; then
    echo "=== Typographer edition"
    PLUGIN=$typographer "$ROOT/tests/run.sh"
fi
if wants leave; then
    for edition in "$quiet" "$typographer"; do
        echo "=== Uninstalling, and coming back"
        RUN=goodbye PLUGIN=$edition "$ROOT/tests/run.sh" uninstall
        RUN=goodbye KEEP=1 PLUGIN=$edition "$ROOT/tests/run.sh" comeback
    done
fi
if wants update; then
    for old in v0.0.1 v0.0.2 v0.0.3-beta; do # add every release here: any of them updates straight to this one
        echo "=== Updating from $old"
        if ! git -C "$ROOT" rev-parse -q --verify "$old^{commit}" > /dev/null; then
            echo "skipped: no $old here (git fetch --tags)"
            continue
        fi
        mkdir "$out/$old"
        git -C "$ROOT" archive "$old" | tar x -C "$out/$old"
        RUN=update PLUGIN=$out/$old "$ROOT/tests/run.sh" "$ROOT/tests/update/1-old.lua"
        RUN=update KEEP=1 PLUGIN=$typographer "$ROOT/tests/run.sh" "$ROOT/tests/update/2-new.lua"
    done
fi
if wants switch; then
    echo "=== Switching"
    export RUN=switch
    PLUGIN=$quiet "$ROOT/tests/run.sh" "$ROOT/tests/switch/1-comfort.lua"
    export KEEP=1
    PLUGIN=$typographer "$ROOT/tests/run.sh" "$ROOT/tests/switch/2-typographer.lua"
    PLUGIN=$quiet "$ROOT/tests/run.sh" "$ROOT/tests/switch/3-back.lua"
    PLUGIN=$typographer "$ROOT/tests/run.sh" "$ROOT/tests/switch/4-again.lua"
    PLUGIN=$quiet "$ROOT/tests/run.sh" "$ROOT/tests/switch/5-nothing-to-do.lua"
fi
