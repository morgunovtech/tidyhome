#!/bin/bash
# Installs tidyhome on ZimaOS, or updates it. https://github.com/morgunovtech/tidyhome
# What it does: checks that this is ZimaOS and whether its page is a known one; copies the files to /etc/tidyhome;
# adds the service tidyhome.service for the screen and the timer tidyhome-tidy.timer for the night; starts them. tidyhome-finish.service ends an update that a power cut has broken off.
# Two more timers do nothing until settings.conf asks for it: tidyhome-verify.timer, a full check of the disks, and tidyhome-report.timer, a report each hour.
# Nothing of ZimaOS is changed on the disk.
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
UNITS=/etc/systemd/system
UNIT=$UNITS/tidyhome.service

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
  { [ -d "$DIR" ] && [ ! -L "$DIR" ] && [ "$(stat -c %u "$DIR")" = 0 ] &&
    # Its program may be the very file that is lost: then by a name nobody else gives, or by two that only together are ours.
    { [ -f "$DIR/tidyhome" ] || [ -f "$DIR/tidyhome-tidy.service" ] || { [ -f "$DIR/tidy" ] && [ -d "$DIR/state" ]; }; }; } ||
    stop "$DIR exists and is not an earlier TidyHome. Move it away first."
fi
# What it leaves out must stay left out: without the file the night would take every app and every disk.
settings_sound() {
  { [ ! -e "$DIR/settings.conf" ] && [ ! -L "$DIR/settings.conf" ]; } || { [ -f "$DIR/settings.conf" ] && cat "$DIR/settings.conf" >/dev/null 2>&1; } ||
    stop "$DIR/settings.conf cannot be read: it is a folder, or a link to a file that is not there now, or damaged. Put it right or move it away. Nothing was changed."
}
settings_sound

# Whatever ends it before the new folder is in its place: that folder goes, and the installed version is there and runs as before.
TMP="$(mktemp -d)" NEW="" stopped=0
undo() {
  rm -rf "$TMP" || true
  [ -n "$NEW" ] || return 0
  [ -e "$DIR" ] || [ ! -d "$DIR.old" ] || mv "$DIR.old" "$DIR" || true
  rm -rf "$NEW" || true
  [ "$stopped" = 0 ] || systemctl start tidyhome.service || true
}
trap undo EXIT
if [ -n "$VERSION" ]; then
  say "Downloading tidyhome $VERSION from $REPO"
  curl -fsSL --proto '=https' -o "$TMP/tidyhome.tar.gz" "$REPO/releases/download/v$VERSION/tidyhome.tar.gz" || stop "the download failed."
  echo "$SHA256  $TMP/tidyhome.tar.gz" | sha256sum -c - >/dev/null || stop "the file is not the one that was released (its SHA-256 differs)."
  mkdir "$TMP/src" && tar -xzf "$TMP/tidyhome.tar.gz" -C "$TMP/src" --no-same-owner
  SRC="$TMP/src"
else
  SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/src"
fi
# What has to be there, the program itself knows. Without it nobody can be asked.
[ -s "$SRC/tidyhome" ] || stop "tidyhome is missing."
missing="$(bash "$SRC/tidyhome" files 2>&1 >/dev/null)" || stop "${missing//$'\n'/ }"
[ -n "$(bash "$SRC/tidyhome" version)" ] || stop "tidyhome is damaged."   # cut off before its last lines it answers nothing, and that is no error

# Would the page be laid? Asked before anything is touched.
why="$(bash "$SRC/tidyhome" why)" || true
# A page that TidyHome does not know is no reason to stop: the night service does not need it. The screen stays off, says
# why in "check" and looks again at every start.
[ "$why" != "this is not ZimaOS" ] || stop "$why. Nothing was changed."

# The installed one may be damaged or lost, and this is the cure: what it answers counts only if it is a version.
had=""
if [ -d "$DIR" ]; then
  had="$(bash "$DIR/tidyhome" version 2>/dev/null)" || had=""
  if [[ "$had" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then had="Version $had"; else had="A damaged version"; fi
fi
new="$(bash "$SRC/tidyhome" version)"
# Who brings the next version, and what changes in that now.
if [ "$SRC" = "$MODULE/src" ]; then
  updates="from now on they come with the module: \"zpkg install --force\"."
  [ -z "$had" ] || [ -f "$DIR/from-module" ] || updates="until now they came with install.sh, $updates
   \"zpkg remove\" alone then gives the stock screen back too."
elif [ -d "$MODULE" ]; then
  updates="until now they came with the ZimaOS module, from now on with install.sh.
   The module stays, but \"zpkg remove\" alone does not take TidyHome away any more. \"zpkg install --force\" gives it back to the module."
  [ -f "$DIR/from-module" ] || updates="they come with install.sh. The ZimaOS module is there too and does not decide:
   \"zpkg remove\" alone does not take TidyHome away."
else updates="they come with a new install.sh; TidyHome does not update itself."; fi
# What a night updates and deletes, and whether it does: asked of the night service itself, with the settings that stay. So nobody reads
# here a number that is not the one in the code.
# UNABLE: a program that updates need is missing here or does not work.
{ read -r TIDY UPDATE TIDY_AT TRASH_DAYS WEEK LOG_MAX LOG_KEPT DOUBT && read -r UNABLE; } < <(
  set +e
  # shellcheck disable=SC1091  # its own file
  . "$SRC/tidy"
  # shellcheck disable=SC2034  # its functions read it
  HERE="$DIR"; tidy_settings
  sleep() { :; }; tidy_settings again   # the question of a night, whether it believes them. Without its minute of patience
  echo "$TIDY $UPDATE $TIDY_AT $TRASH_DAYS $((WEEK / 86400)) $((LOG_MAX / 1000000)) $((LOG_KEPT / 1000000)) $DOUBT"
  WHY=""; able "${NEEDED[@]}"; echo "$WHY"
) || stop "the night service does not say what it does. Nothing was changed."
# Whoever switched the night service off keeps it off: its timer is there, and not enabled.
night_off() { [ -f "$UNITS/tidyhome-tidy.timer" ] && ! systemctl is-enabled --quiet tidyhome-tidy.timer; }
say "TidyHome $new for ZimaOS (unofficial, not made by IceWhale)"
say ""
say "Before you agree: it runs as root, and every user of this ZimaOS sees its figures"
say "(disks, load, UPS, backup). More under Privacy in the README."
say ""
say "1. This server"
say "   $(bash "$SRC/tidyhome" system)"
say "   ${why:-The home screen is one that TidyHome knows}."
[ -z "$why" ] || say "   The rest is installed all the same; the home screen stays ZimaOS's own until TidyHome knows it."
say ""
say "2. What will be done"
say "   ${had:+$had is replaced, its settings stay. }The files go to $DIR"
say "   A service starts with the server: tidyhome.service"
say "   A second one updates your apps and tidies up at night, apart from the screen: tidyhome-tidy.timer"
say "   A third one ends, at a start of the server, what a power cut has broken off: tidyhome-finish.service"
say "   Two timers more do nothing until you ask for it in settings.conf: a full check of the disks twice a month, tidyhome-verify.timer, and a report each hour, tidyhome-report.timer"
[ -n "$why" ] || say "   Your home screen is shown through TidyHome. Your apps and their order stay."
say "   Updates: $updates"
say ""
say "3. What the night service will update"
if [ "$TIDY" != 1 ] || night_off; then say "   Nothing: it is off, see 4."
elif [ -n "$DOUBT" ]; then
  say "   Nothing for now: $DOUBT."
  say "   Until that is put right no app is updated."
elif [ "$UPDATE" != 1 ]; then say "   Updates of apps are off (UPDATE in settings.conf) and stay off."
elif [ -n "$UNABLE" ]; then
  say "   Nothing for now: $UNABLE."
  say "   Until that is put right no app is updated."
else
  say "   Your apps, from the second night on. A new version is tried on a copy of the data first where that can be done."
  say "   If an app does not work after its update, the version before comes back, with its data."
  say "   To switch only this off: UPDATE=0 in $DIR/settings.conf"
  say "   To leave out single apps: UPDATE_SKIP= there, or the tile Home screen on the page"
fi
say ""
say "4. What the night service will delete"
if [ "$TIDY" != 1 ]; then say "   The night service is off (TIDY in settings.conf) and stays off: it deletes nothing and updates no app."
elif night_off; then say "   The night service is off and stays off: it deletes nothing and updates no app."
elif [ -n "$DOUBT" ]; then say "   Nothing for now, for the same reason, see 3."
else
  say "   Every night, from $TIDY_AT on:"
  say "   - Docker images that nothing here has needed for $WEEK days, and build cache as old"
  say "   - container logs above $LOG_MAX MB: only the last $LOG_KEPT MB are kept"
  if [ "$TRASH_DAYS" = 0 ]; then say "   - nothing from the network trash: TRASH_DAYS in settings.conf"
  else
    say "   - files that lay $TRASH_DAYS days in the network trash (.trash/smb), and its empty folders,"
    say "     none before it has worked here for $((TRASH_DAYS > 30 ? TRASH_DAYS : 30)) days"
  fi
  say "   Once it is installed:"
  say "     what would go, without deleting: sudo $DIR/tidyhome tidy --dry-run"
  say "     to switch it off:                sudo $DIR/tidyhome tidy off"
fi
say ""
say "5. What will not be touched"
say "   ZimaOS's own files, Docker volumes, your files outside the network trash. The data of an app"
say "   are changed only by its own new version, and put back if that one does not work."
say "   No container is added for good, no port is opened."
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
broken() { trap '' HUP INT TERM; say "Not installed: it was broken off. Nothing was changed." >&2 || true; exit "$1"; }
unwritten() { stop "the new files could not be written to $NEW; perhaps the disk is full. Nothing was changed."; }
trap 'broken 129' HUP; trap 'broken 130' INT; trap 'broken 143' TERM
NEW="$DIR.new"
{ rm -rf "$NEW" "$DIR.old" && mkdir -m 755 "$NEW" &&
  cp -R "$SRC/tidyhome" "$SRC/home.js" "$SRC/home.css" "$SRC/fonts" "$SRC/modules" "$SRC/tidy" "$SRC"/tidy-*.sh "$SRC"/tidyhome-{tidy,verify,report}.{service,timer} "$SRC/tidyhome-finish.service" "$NEW/"; } 2>/dev/null || unwritten
# Installed by the module of ZimaOS (zpkg install): then the module decides, see "orphan" in src/tidyhome.
[ "$SRC" != "$MODULE/src" ] || { : >"$NEW/from-module"; } 2>/dev/null || unwritten
{ chown -R root:root "$NEW" && chmod -R u=rwX,go=rX "$NEW" && chmod 755 "$NEW/tidyhome" "$NEW/tidy"; } 2>/dev/null || unwritten
# After the line above, which opens every file: who closed the settings, for a secret address may stand in them, finds them closed, at every moment.
settings_sound   # once more, for a disk may have gone since
[ ! -f "$DIR/settings.conf" ] || { cp -p "$DIR/settings.conf" "$NEW/" && chown root:root "$NEW/settings.conf" && chmod u+rw,go-w "$NEW/settings.conf"; } 2>/dev/null || unwritten
# What the night service remembers comes along, and stays closed to everybody but root. Copied, not moved: an installation
# that breaks off here loses nothing. A night that is at work ends first, and none begins until the folders are swapped.
exec 8>/run/tidyhome-tidy.lock
left="${TIDYHOME_WAIT:-300}"
until flock -w 1 8; do   # second by second: Ctrl-C is heard in between
  left=$((left - 1)); [ "$left" -gt 0 ] || stop "the night service is still at work. Try again later."
done
# It lies in /etc twice for a moment, and /etc is small. As much must stay free as the night service itself leaves (STATE_ROOM):
# without room for all of it the marks of the network trash stay behind, that only makes its files wait longer.
anew=0
if [ -d "$DIR/state" ]; then
  read -r spare whole rest < <(
    set +e; shopt -s nullglob; to="$NEW/state"   # src/tidy has a NEW of its own
    # shellcheck disable=SC1091  # its own file
    . "$SRC/tidy"
    # shellcheck disable=SC2034  # free_room reads it
    STATE="$to"; room="$(free_room)" || exit
    whole=0 rest=0
    for f in "$DIR/state"/*; do
      size="$(stat -c %s "$f")" || exit
      size="$(blocks "$size")"; whole=$((whole + size)); [[ "$f" == */seen-files-* ]] || rest=$((rest + size))
    done
    echo "$((room - STATE_ROOM)) $whole $rest"
  ) || stop "how much room is free in /etc could not be read. Nothing was changed."
  [ "$rest" -le "$spare" ] ||
    stop "there is not enough free room in /etc for a second copy of what the night service remembers. Nothing was changed. Free some room there and try again."
  mkdir -m 700 "$NEW/state" 2>/dev/null || unwritten
  for f in "$DIR/state"/*; do
    [ -e "$f" ] || continue
    [ "$whole" -le "$spare" ] || [[ "$f" != */seen-files-* ]] || continue
    cp -a "$f" "$NEW/state/" 2>/dev/null || unwritten
  done
  { chown -R root:root "$NEW/state" && chmod -R u=rwX,go= "$NEW/state"; } 2>/dev/null || unwritten
  [ "$whole" -le "$spare" ] || anew=1
fi
timeout 60 sync -f "$NEW" 2>/dev/null || true   # after a power cut the names of files may be there and what is in them not
# The swap is short and is not broken off in the middle.
trap '' HUP INT TERM
! systemctl is-active --quiet tidyhome.service || stopped=1
systemctl stop tidyhome.service 2>/dev/null || true
[ ! -d "$DIR" ] || mv "$DIR" "$DIR.old" 2>/dev/null || stop "the installed version could not be moved aside. Nothing was changed."
mv "$NEW" "$DIR" 2>/dev/null || stop "the new files could not be put in their place. Nothing was changed."
timeout 60 sync "${DIR%/*}" 2>/dev/null || true   # before the old ones go
NEW=""; rm -rf "$DIR.old"
[ "$anew" = 0 ] || say "   There is little free room in /etc: the waiting time of the files in the network trash starts anew."
trap - HUP INT TERM
exec 8>&-
install -m 644 "$SRC/tidyhome.service" "$UNIT"
night=on; ! night_off || night=off   # asked before the new timer is laid
install -m 644 "$SRC/tidyhome-tidy.service" "$SRC/tidyhome-finish.service" "$UNITS/"
systemctl daemon-reload
# Also when the night service stays off: an app that stands still in the middle of an update must not stay so.
systemctl enable --quiet tidyhome-finish.service || say "   An update that a power cut breaks off will wait for the next night: tidyhome-finish.service could not be switched on."
if [ "$night" = off ]; then say "   The night service stays off, as you left it. To switch it on: sudo $DIR/tidyhome tidy on"
else bash "$DIR/tidyhome" tidy on || say "   The screen does not need it, the installation goes on. Try again: sudo $DIR/tidyhome tidy on"; fi
# Its marks and copies have come along as they were.
# shellcheck disable=SC1091  # its own file
! ( set +e; . "$DIR/tidy"; cut_off ) || say "   An update of an app was cut off before. The next $([ "$night" = off ] || echo "night or the next ")start of the server finishes it, or now: sudo $DIR/tidyhome tidy finish"
screen=0; bash "$DIR/tidyhome" on || screen=$?
if [ "$screen" = 2 ]; then
  say ""
  say "Installed, but the home screen stays ZimaOS's own: ${why:-see above}."
  say "   TidyHome looks again at every start of the server. The night service works without the screen."
  say "   How it is: sudo $DIR/tidyhome check"
  say "   Remove:    sudo $DIR/tidyhome uninstall"
  exit 0
fi
[ "$screen" = 0 ] || { say "The files are in place, but TidyHome is not on: see above. Try again: sudo $DIR/tidyhome on"; say "Or remove it: sudo $DIR/tidyhome uninstall"; exit 1; }
say ""
say "Done. Next:"
say "   Open your server in the browser and reload the page (Ctrl+Shift+R the first time)."
say "   Drag what you want to move. The tile Home screen holds the settings."
say "   ZimaOS's own screen for a moment: add ?native to the address."
say "   Is all well: sudo $DIR/tidyhome check"
say "   Remove:      sudo $DIR/tidyhome uninstall"
