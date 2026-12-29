#!/bin/bash
# Makes the two files of a release in dist/: tidyhome.tar.gz (the folder src) and install.sh with its version and SHA-256 filled in.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(bash src/tidyhome version)"
[ -z "${1:-}" ] || [ "$1" = "v$version" ] || { echo "the tag is $1, the code says $version" >&2; exit 1; }
grep -q "^## $version — 20" CHANGELOG.md || { echo "CHANGELOG.md has no dated entry for $version" >&2; exit 1; }
rm -rf dist; mkdir dist
tar -czf dist/tidyhome.tar.gz -C src .
sum="$(sha256sum dist/tidyhome.tar.gz | cut -d' ' -f1)"
sed -e "s/^VERSION=\"\"$/VERSION=\"$version\"/" -e "s/^SHA256=\"\"$/SHA256=\"$sum\"/" install.sh >dist/install.sh
grep -q "^VERSION=\"$version\"$" dist/install.sh && grep -q "^SHA256=\"$sum\"$" dist/install.sh && bash -n dist/install.sh
awk -v v="## $version " 'index($0, v) == 1 { on = 1; next } /^## / { on = 0 } on' CHANGELOG.md >dist/notes.md
echo "dist/ is ready: $version"
