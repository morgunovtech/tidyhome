#!/bin/bash
# Installs tidyhome on ZimaOS, or updates it. https://github.com/morgunovtech/tidyhome
# What it does: checks that this is ZimaOS and that its page is a known one; copies the files to /etc/tidyhome;
# adds the service tidyhome.service; starts it. Nothing of ZimaOS is changed on the disk.
#   sudo bash install.sh             asks before it changes anything
#   sudo bash install.sh --dry-run   says what it would do and stops
#   sudo bash install.sh --yes       does not ask
# Take it all away: sudo /etc/tidyhome/tidyhome uninstall
set -euo pipefail
# The release fills these two in. Without them the files lying beside this script are installed.
VERSION=""
SHA256=""
REPO=https://github.com/morgunovtech/tidyhome
DIR=/etc/tidyhome
MODULE=/usr/share/tidyhome   # where "zpkg install" lays the same files
UNIT=/etc/systemd/system/tidyhome.service

say() { printf '%s\n' "$*"; }
stop() { say "Not installed: $*" >&2; exit 1; }

case "${1:-}" in ""|--yes|--dry-run) ;; *) stop "unknown option $1. There are --dry-run and --yes." ;; esac
[ "$(id -u)" = 0 ] || stop "run it as root: sudo bash install.sh"
# shellcheck disable=SC1090,SC1091
( . "${TIDYHOME_OS:-/etc/os-release}"; [ "${ID:-}" = zimaos ] ) || stop "this is not ZimaOS."
# Only root can write to /etc: what root runs must not lie in /DATA, where apps and their containers write.
# An update that broke off halfway: the old version is taken back first.
[ -e "$DIR" ] || [ ! -d "$DIR.old" ] || mv "$DIR.old" "$DIR"
if [ -e "$DIR" ] || [ -L "$DIR" ]; then
  { [ -d "$DIR" ] && [ ! -L "$DIR" ] && [ "$(stat -c %u "$DIR")" = 0 ] && [ -f "$DIR/tidyhome" ]; } ||
    stop "$DIR exists and is not an earlier TidyHome. Move it away first."
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
if [ -n "$VERSION" ]; then
  say "Downloading tidyhome $VERSION from $REPO"
  curl -fsSL --proto '=https' -o "$TMP/tidyhome.tar.gz" "$REPO/releases/download/v$VERSION/tidyhome.tar.gz" || stop "the download failed."
  echo "$SHA256  $TMP/tidyhome.tar.gz" | sha256sum -c - >/dev/null || stop "the file is not the one that was released (its SHA-256 differs)."
  mkdir "$TMP/src" && tar -xzf "$TMP/tidyhome.tar.gz" -C "$TMP/src" --no-same-owner
  SRC="$TMP/src"
else
  SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/src"
fi
for f in tidyhome tidyhome.service home.js home.css fonts; do [ -e "$SRC/$f" ] || stop "$f is missing."; done

# Would the page be laid? Asked before anything is touched.
why="$(bash "$SRC/tidyhome" why)" || true
# As a module, for the first time: installed all the same, and TidyHome itself stays off, says why in "check" and looks
# again at every start. The module's own service would not: ZimaOS does not start it with the server.
if [ -n "$why" ]; then
  [ "$SRC" = "$MODULE/src" ] && [ ! -e "$DIR" ] && [ "$why" != "this is not ZimaOS" ] || stop "$why. ZimaOS is left as it is."
fi

had=""; [ ! -d "$DIR" ] || had="$(bash "$DIR/tidyhome" version)"
new="$(bash "$SRC/tidyhome" version)"
say "TidyHome $new for ZimaOS (unofficial, not made by IceWhale)"
say ""
say "Before you agree: it runs as root, and anyone who can open the address of this server can read its figures"
say "(disks, load, UPS, backup) without signing in. More under Privacy in the README."
say ""
say "1. This server"
say "   $(bash "$SRC/tidyhome" system)"
say "   ${why:-The home screen is one that TidyHome knows}."
say ""
say "2. What will be done"
say "   ${had:+Version $had is replaced, its settings stay. }The files go to $DIR"
say "   A service starts with the server: tidyhome.service"
say "   Your home screen is shown through TidyHome. Your apps and their order stay."
say ""
say "3. What will not be touched"
say "   ZimaOS's own files, your apps, your disks and your data. No container, no open port."
say ""
say "To undo it all, at any time: sudo $DIR/tidyhome uninstall"
say ""
[ "${1:-}" != --dry-run ] || { say "This was a dry run: nothing was changed."; exit 0; }
if [ "${1:-}" != --yes ]; then
  [ -t 0 ] || stop "nobody to ask. Add --yes to agree in advance."
  read -rp "Install? [y/N] " answer
  [[ "$answer" = [yY]* ]] || stop "you said no. Nothing was changed."
  say ""
fi

# The whole folder at once; the old one stays beside it until the new one is in its place.
NEW="$DIR.new"
rm -rf "$NEW" "$DIR.old"; mkdir -m 755 "$NEW"
cp -R "$SRC/tidyhome" "$SRC/home.js" "$SRC/home.css" "$SRC/fonts" "$NEW/"
[ ! -f "$DIR/settings.conf" ] || cp -p "$DIR/settings.conf" "$NEW/"
# Installed by the module of ZimaOS (zpkg install): then the module decides, see "orphan" in src/tidyhome.
[ "$SRC" != "$MODULE/src" ] || : >"$NEW/from-module"
chown -R root:root "$NEW"; chmod -R u=rwX,go=rX "$NEW"; chmod 755 "$NEW/tidyhome"
systemctl stop tidyhome.service 2>/dev/null || true
[ ! -d "$DIR" ] || mv "$DIR" "$DIR.old"
mv "$NEW" "$DIR"; rm -rf "$DIR.old"
install -m 644 "$SRC/tidyhome.service" "$UNIT"
systemctl daemon-reload
bash "$DIR/tidyhome" on || { say "The files are in place, but TidyHome is not on: see above. Try again: sudo $DIR/tidyhome on"; say "Or remove it: sudo $DIR/tidyhome uninstall"; exit 1; }
say ""
say "Done. Next:"
say "   Open your server in the browser and reload the page (Ctrl+Shift+R the first time)."
say "   Drag what you want to move. The tile Screen holds the settings."
say "   ZimaOS's own screen for a moment: add ?native to the address."
say "   Is all well: sudo $DIR/tidyhome check"
say "   Remove:      sudo $DIR/tidyhome uninstall"
[ "$SRC" = "$MODULE/src" ] || [ ! -d "$MODULE" ] || say "   The module of ZimaOS is there too, and no longer decides: \"zpkg remove\" alone does not take TidyHome away now."
