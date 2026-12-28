#!/usr/bin/env bash
# Builds both editions from this one source tree.
#
#   tools/build.sh             dist/comfort.{tar,zip} and dist/comfort-typographer.{tar,zip}
#   tools/build.sh v0.0.3      the same, with that version in the plugin's menu
#
# A .tar unpacks into the koreader folder; a .zip holds the plugin folder alone. Both editions use the same folder name,
# so installing one over the other is all it takes to switch. Settings live elsewhere and are never in a build.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=${1:-$(git -C "$ROOT" describe --tags --always --dirty 2>/dev/null || echo development)}
DIST=$ROOT/dist

# What only the Typographer edition has. A new file for it goes in this list; everything else is in both.
TYPOGRAPHER=(
    comfort_type.lua comfort_controls.lua comfort_looks.lua comfort_lessons.lua comfort_measure.lua comfort_rows.lua
    icons/check.svg icons/info.svg lessons
)
for file in "${TYPOGRAPHER[@]}"; do
    [ -e "$ROOT/$file" ] || { echo "tools/build.sh lists $file, which doesn't exist" >&2; exit 1; }
done

stage=$(mktemp -d)
mkdir -p "$DIST"

build() { # edition, file name, title
    local plugin=$stage/$1/plugins/comfort.koplugin strays="" file skip=()
    mkdir -p "$plugin"
    if [ "$1" = comfort ]; then
        for file in "${TYPOGRAPHER[@]}"; do
            skip+=("--exclude=$file")
            strays+="\"$file\", "
        done
    fi
    (cd "$ROOT" && COPYFILE_DISABLE=1 tar cf - ${skip[@]+"${skip[@]}"} ./*.lua icons lessons LICENSE) | tar xf - -C "$plugin"
    sed "s/fullname = _(\"Comfort\")/fullname = _(\"$3\")/" "$ROOT/_meta.lua" > "$plugin/_meta.lua"
    cat > "$plugin/comfort_edition.lua" <<LUA
-- Written by tools/build.sh.
return { id = "$1", version = "$VERSION", strays = { $strays} }
LUA
    COPYFILE_DISABLE=1 tar cf "$DIST/$2.tar" -C "$stage/$1" plugins
    (cd "$stage/$1/plugins" && zip -qrX "$stage/$2.zip" comfort.koplugin)
    mv "$stage/$2.zip" "$DIST/$2.zip"
    echo "$2: $(find "$plugin" -type f | wc -l | tr -d ' ') files, $(du -h "$DIST/$2.zip" | cut -f1 | tr -d ' ') zipped"
}
build comfort comfort "Comfort"
build typographer comfort-typographer "Comfort, Typographer edition"
