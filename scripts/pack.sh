#!/bin/bash
# Makes the files of a release in dist/. On Linux, with squashfs-tools.
#   install.sh, tidyhome.tar.gz   the installer with its version and SHA-256 filled in, and the folder src it downloads
#   tidyhome.raw, .raw.sha256     the module of ZimaOS for "zpkg install": the same files as a systemd-sysext image
#   SHA256SUMS                    the sums of all three
#   notes.md                      this version's part of CHANGELOG.md
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(bash src/tidyhome version)"
[ -z "${1:-}" ] || [ "$1" = "v$version" ] || { echo "the tag is $1, the code says $version" >&2; exit 1; }
grep -q "^## $version — 20" CHANGELOG.md || { echo "CHANGELOG.md has no dated entry for $version" >&2; exit 1; }
# The folder src goes in whole. The installer refuses to work without one of its files: so none may be missing here, nor one in its list, which may
# stand on more than one line. Both ways: a list that is not found here would else pass for one without a fault.
files=" $(sed -n '/^for f in tidyhome /,/; do /p' install.sh | tr -d '\\\n' | sed 's/^for f in //; s/; do .*//') "
for f in $files; do [ -e "src/$f" ] || { echo "src/$f is missing" >&2; exit 1; }; done
for f in src/*; do [[ "$files" = *" ${f#src/} "* ]] || { echo "install.sh does not ask for $f" >&2; exit 1; }; done
rm -rf dist; mkdir dist
tar -czf dist/tidyhome.tar.gz -C src .
sum="$(sha256sum dist/tidyhome.tar.gz | cut -d' ' -f1)"
sed -e "s/^VERSION=\"\"$/VERSION=\"$version\"/" -e "s/^SHA256=\"\"$/SHA256=\"$sum\"/" install.sh >dist/install.sh
grep -q "^VERSION=\"$version\"$" dist/install.sh && grep -q "^SHA256=\"$sum\"$" dist/install.sh && bash -n dist/install.sh

# zpkg takes the image only as <name>.raw, with extension-release.<name> and modules/<name>.json of the same name inside.
stage="$(mktemp -d)"; trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage"/usr/share/{tidyhome,casaos/modules} "$stage"/usr/lib/{systemd/system,extension-release.d}
cp -R src install.sh "$stage/usr/share/tidyhome/"
echo "$version" >"$stage/usr/share/tidyhome/VERSION"
cp module/tidyhome-module.service "$stage/usr/lib/systemd/system/"
sed "s/@VERSION@/$version/" module/tidyhome.json >"$stage/usr/share/casaos/modules/tidyhome.json"
# ID=_any: the image stays in place across updates of ZimaOS. No architecture: there are only scripts in it.
printf 'ID=_any\nSYSEXT_VERSION_ID=%s\n' "$version" >"$stage/usr/lib/extension-release.d/extension-release.tidyhome"
chmod -R u=rwX,go=rX "$stage"
# gzip: the kernel of ZimaOS reads no xz or zstd here.
mksquashfs "$stage" dist/tidyhome.raw -all-root -comp gzip -noappend -no-progress -no-xattrs >/dev/null
(cd dist && sha256sum tidyhome.raw >tidyhome.raw.sha256 && sha256sum tidyhome.raw tidyhome.tar.gz install.sh >SHA256SUMS)

awk -v v="## $version " 'index($0, v) == 1 { on = 1; next } /^## / { on = 0 } on' CHANGELOG.md >dist/notes.md
echo "dist/ is ready: $version"
