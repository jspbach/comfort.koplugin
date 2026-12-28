#!/usr/bin/env bash
# Runs Comfort in a real desktop KOReader with no screen: real taps on a real book, then a score.
#
#   tests/run.sh                    every scenario
#   tests/run.sh scrub list         some of them (or a path to your own .lua)
#   KR=/path/to/koreader tests/run.sh      another KOReader (the folder that holds lib/koreader)
#
# Needs Linux x86_64, curl, git, zip. The first run downloads KOReader and Moby-Dick (Standard Ebooks)
# into $WORK (default /tmp/comfort_test); screenshots and logs end up there too.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
PLUGIN=${PLUGIN:-$(dirname "$HERE")} # or a build: PLUGIN=/path/to/comfort.koplugin
VERSION=${VERSION:-v2026.07.1}
WORK=${WORK:-/tmp/comfort_test}
KR=${KR:-$WORK/koreader-$VERSION}
BOOK=$WORK/moby-dick.epub
mkdir -p "$WORK"

if [ ! -x "$KR/lib/koreader/luajit" ]; then
    echo "Downloading KOReader $VERSION"
    mkdir -p "$KR"
    curl -sSfL "https://github.com/koreader/koreader/releases/download/$VERSION/koreader-linux-x86_64-$VERSION.tar.xz" | tar -xJ -C "$KR"
fi
FONTS=$KR/lib/koreader/fonts/user
mkdir -p "$FONTS"
[ -s "$FONTS/EBGaramond.ttf" ] || curl -sSfL -o "$FONTS/EBGaramond.ttf" \
    "https://raw.githubusercontent.com/google/fonts/main/ofl/ebgaramond/EBGaramond%5Bwght%5D.ttf"
if [ ! -s "$BOOK" ]; then # the scenarios rely on this edition's pages and notes
    echo "Downloading Moby-Dick"
    git clone -q --depth 1 https://github.com/standardebooks/herman-melville_moby-dick "$WORK/book"
    (cd "$WORK/book/src" && zip -qX0 "$BOOK" mimetype && zip -qXr9 "$BOOK" META-INF epub)
fi

if [ $# -eq 0 ]; then
    set -- parts list scrub toc bar dict faults missing
    [ ! -e "$PLUGIN/src/modules/typographer" ] || set -- "$@" type # the Typographer edition
fi
failed=0
for scenario in "$@"; do
    file=$HERE/$scenario.lua
    [ -f "$file" ] || file=$(realpath "$scenario")
    name=$(basename "$file" .lua)
    run=$WORK/${RUN:-$name}
    [ -n "${KEEP:-}" ] || rm -rf "${run:?}" # KEEP=1 goes on with the settings of the last run, as an update does
    mkdir -p "$run/home/patches" "$run/home/plugins/comfort.koplugin" "$run/out"
    cp "$HERE/driver.lua" "$run/home/patches/2-comfort-driver.lua"
    : > "$run/out/log.txt"
    for part in "$PLUGIN"/*.lua "$PLUGIN/src" "$PLUGIN/icons" "$PLUGIN/lessons"; do # icons: before 1.0.0
        [ ! -e "$part" ] || cp -r "$part" "$run/home/plugins/comfort.koplugin/"
    done
    [ -e "$run/test.epub" ] || cp "$BOOK" "$run/test.epub"
    # a scenario may ask for settings or for KOReader functions to be missing, in comment lines
    extra=$(sed -n 's/^-- settings: //p' "$file")
    remove=$(sed -n 's/^-- remove: //p' "$file")
    [ -e "$run/home/settings.reader.lua" ] || cat > "$run/home/settings.reader.lua" <<LUA
return { ["color_rendering"]=true, ["quickstart_shown_version"]=99999999999999, ["last_migration_date"]=99999999,
["cre_font"]="EB Garamond", ["copt_font_size"]=18, ["copt_h_page_margins"]={36,36}, ["copt_t_page_margin"]=45, ["copt_b_page_margin"]=13,
["screen_dpi"]=300, ["custom_screen_dpi"]=300, ["show_battery_warning"]=false, ["reader_footer_mode"]=0, $extra }
LUA
    # HOME: uninstalling goes through every book in it, and yours aren't for testing
    (cd "$KR/lib/koreader" && HOME=$run KO_HOME=$run/home OUTD=$run/out SCNF=$file REMOVE=$remove XDG_RUNTIME_DIR=$run \
        EMULATE_READER_W=1264 EMULATE_READER_H=1680 SDL_VIDEO_DRIVER=dummy SDL_VIDEODRIVER=dummy \
        timeout 170 ./luajit reader.lua "$run/test.epub" > "$run/koreader.log" 2>&1) || true
    echo "== $name"
    grep -E "FAIL|PASS|ERR| ms" "$run/out/log.txt" || tail -5 "$run/koreader.log"
    grep -q "FAIL 0$" "$run/out/log.txt" || failed=1
    # parts that broke when nobody asked them to
    if [ "$name" != faults ] && [ "$name" != missing ] && grep "Comfort:" "$run/koreader.log"; then failed=1; fi
done
exit $failed
