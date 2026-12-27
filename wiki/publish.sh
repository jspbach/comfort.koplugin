#!/usr/bin/env bash
# Copies these pages to the repository's GitHub wiki. The pages here stay the originals.
# Once, first: on GitHub open the Wiki tab and save any first page, or there is no wiki to push to.
set -euo pipefail
cd "$(dirname "$0")"
origin=$(git remote get-url origin)
tmp=$(mktemp -d)
git clone -q "${origin%.git}.wiki.git" "$tmp"
mkdir -p "$tmp/screenshots"
cp ../screenshots/*.jpg "$tmp/screenshots/"
for page in *.md; do # wiki links have no .md, and the pictures sit beside the pages there
    sed -E 's/\]\(([A-Za-z_-]+)\.md\)/](\1)/g; s#\.\./screenshots/#screenshots/#g' "$page" > "$tmp/$page"
done
git -C "$tmp" add -A
git -C "$tmp" commit -qm "Update user guide" || { echo "Nothing to update."; exit 0; }
git -C "$tmp" push -q
echo "Wiki updated."
