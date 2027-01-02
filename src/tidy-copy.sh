#!/bin/bash
# A copy of the settings on another disk, for src/tidy, which reads this file: functions only. Off unless settings.conf names a place,
# SETTINGS_COPY=/media/DISK. With it a server whose system disk is gone can be set up again. What is copied, each night anew:
#   etc       what this server has changed in /etc: network, users, shares, UPS, the settings of TidyHome. Not the passwords of its users (shadow)
#   casaos    the folder of ZimaOS: the compose files of all apps, its databases, users, connected clouds
#   system.txt  the version, the disks and arrays, the addresses, the containers: to read, not to put back
#   SHA256SUMS  the sum of every file, to prove that a copy of this copy is whole: sha256sum -c SHA256SUMS
#   copied    when, in seconds since 1970
# There are passwords and keys in it. So it lies in DISK/.tidyhome/settings, a folder of root alone, and a disk that keeps no rights of files (exFAT,
# NTFS, a cloud) is refused. Nothing of what is in it is ever printed. The one before goes only when the new one is whole.
declare -g COPY_FILES=0
SETTINGS_ETC="$ROOT/mnt/overlay/upper_etc" SETTINGS_OWN="$ROOT/var/lib/casaos"
COPY_OLD=$((7 * 86400))

copy_settings() { # for a night. 1: it was not made, and WHY says why. The file "copy": MADE TRIED WHY PLACE, parted by tabs; MADE 0: never
  local COPIES made=0 tried place rc=0
  # shellcheck disable=SC2034  # "mounts" fills them
  local -A DEVICE=() READONLY=()
  # shellcheck disable=SC2034
  local PLACES=()
  WHY=""
  [ -n "$SETTINGS_COPY" ] || [ "$COPY_WRONG" = 1 ] || { [ ! -e "$STATE/copy" ] || [ -n "$DOUBT" ] || rm -f "${STATE:?}/copy"; return 0; }
  IFS=$'\t' read -r made tried _ place <<<"$(copy_told)"
  [ "$place" = "$SETTINGS_COPY" ] || made=0
  COPIES="$ROOT$SETTINGS_COPY/.tidyhome"
  if [ "$COPY_WRONG" = 1 ]; then rc=1 WHY="SETTINGS_COPY in settings.conf is not a folder on a disk, as /media/DISK"
  elif copy_place && copy_remembered && copy_made && copy_put; then made="$(now)" WHY=""
  else
    rc=1 WHY="${WHY:-it did not come to its end}"; journal "The settings were not copied: $WHY"   # without a reason it would pass for a good one
    # Half a copy is of use to nobody, and there are passwords in it.
    [ ! -e "$COPIES/settings.new" ] || wipe "$COPIES/settings.new" || journal "Half a copy of the settings could not be taken away"
  fi
  # shellcheck disable=SC2153  # STATE is of src/tidy
  keep copy "${made:-0}"$'\t'"$(now)"$'\t'"${WHY:--}"$'\t'"${SETTINGS_COPY:--}" || journal "When the settings were copied could not be written down"
  return $rc
}
copy_told() { # the line of the file "copy", if it can be believed
  local line=""
  { IFS= read -r line <"$STATE/copy"; } 2>/dev/null
  if [[ "$line" =~ ^(0|[1-9][0-9]{0,15})$'\t'[1-9][0-9]{0,15}$'\t'[^$'\t']+$'\t'/media/[^$'\t']+$ || "$line" =~ ^0$'\t'[1-9][0-9]{0,15}$'\t'[^$'\t']+$'\t'-$ ]]; then printf '%s\n' "$line"; fi
}
copy_place() { # is there a disk that can have it? Else WHY
  local real place d mine fresh=0
  able "${WAY_BACK[@]}" sha256sum sqlite3 wc || return 1
  WHY="$SETTINGS_COPY is not there"; real="$(timeout 10 realpath -e -- "$ROOT$SETTINGS_COPY" 2>/dev/null)" && [ -d "$real" ] || return 1
  WHY="which disks are in use could not be seen"; mounts || return 1
  # Without its disk the folder is one on the system disk, or none.
  place="$(place_of "${real#"$ROOT"}")"
  WHY="$SETTINGS_COPY is on no disk that is open now"; [[ "$place" = /media/* && "${DEVICE[$place]:-}" = /dev/* ]] || return 1
  WHY="nothing can be written to $SETTINGS_COPY"; [ "${READONLY[$place]:-1}" = 0 ] || return 1
  WHY="$SETTINGS_COPY is on the same disk as /DATA"; d="${DEVICE[/DATA]:-none}"; mine=" $(members "${d##*/}" | tr '\n' ' ')"
  for d in $(members "${DEVICE[$place]##*/}"); do [[ "$mine" != *" $d "* ]] || return 1; done
  [ -e "$COPIES" ] || [ -L "$COPIES" ] || fresh=1
  copies_ready && return 0
  # A disk without rights of files shows a folder that was just made for root alone as open to everybody.
  if [ $fresh = 0 ]; then WHY="$SETTINGS_COPY/.tidyhome is not a folder of root alone"
  else WHY="the disk of $SETTINGS_COPY keeps no rights of files: everybody could read the passwords in it"; rmdir -- "$COPIES" 2>/dev/null; fi
  return 1
}
copy_remembered() { # the file "copy-places", a line for each folder that was ever to get a copy: so "status" and "uninstall" can name one that settings.conf
  # does not name any more. It stays when the copy is switched off. 1: not written, and WHY
  ! grep -qxF -- "$SETTINGS_COPY" "$STATE/copy-places" 2>/dev/null || return 0
  WHY="where it lies could not be written down"; keep copy-places "$(cat "$STATE/copy-places" 2>/dev/null; printf '%s\n' "$SETTINGS_COPY")"
}
copies_at() { # where a copy may still lie, a line "here" or "away" and the folder for each. Away: its disk is not open now, so nobody can see
  # shellcheck disable=SC2034  # "mounts" fills them
  local -A DEVICE=() READONLY=()
  # shellcheck disable=SC2034
  local PLACES=() place at
  mounts || DEVICE=()
  while IFS= read -r place; do
    [[ "$place" = /media/?* && "$place/" != */../* ]] || continue
    at="$place/.tidyhome"
    # Half a copy, or the one before, may lie beside a whole one when a night was cut off: then it is the folder above that has to go.
    if [ -e "$ROOT$at/settings.new" ] || [ -e "$ROOT$at/settings.old" ]; then printf 'here\t%s\n' "$at"
    elif [ -e "$ROOT$at/settings" ]; then printf 'here\t%s\n' "$at/settings"
    else
      place="$(place_of "$place")"
      [[ "$place" = /media/* && "${DEVICE[$place]:-}" = /dev/* ]] || printf 'away\t%s\n' "$at/settings"   # else the disk is there, and somebody has deleted it
    fi
  done 2>/dev/null <"$STATE/copy-places"
}
copy_made() { # fills COPIES/settings.new. 1: not, and WHY
  local to="$COPIES/settings.new" need free f at n
  # The night was cut off between the two names: the one before is still a good copy.
  [ -e "$COPIES/settings" ] || [ ! -d "$COPIES/settings.old" ] || { copies_ready "$COPIES/settings.old" && mv -- "$COPIES/settings.old" "$COPIES/settings" 2>/dev/null; }
  WHY="what an earlier copy has left could not be taken away"; wipe "$to" && wipe "$COPIES/settings.old" || return 1
  WHY="the settings of ZimaOS are not where they were in ZimaOS 1.8"; [ -d "$SETTINGS_ETC" ] && [ -d "$SETTINGS_OWN/db" ] || return 1
  # A server without an app may have no such folder. One that had it and has it no more: the copy before is worth more than a new one.
  WHY="the folder of the apps is gone, and the copy before has it"; [ -d "$SETTINGS_OWN/apps" ] || [ ! -d "$COPIES/settings/casaos/apps" ] || return 1
  WHY="how large the settings are could not be seen"
  need="$(set -o pipefail; timeout 120 du -skc --exclude=appstore --exclude=spacer --exclude=user-spacer -- "$SETTINGS_ETC" "$SETTINGS_OWN" 2>/dev/null | tail -n 1 | cut -f1)" && whole_numbers "$need" 0 || return 1
  WHY="how much room is free there could not be seen"; free="$(free_at "$COPIES")" && [ -n "$free" ] || return 1
  WHY="there is not enough free room there"; [ "$free" -ge $((2 * need + 262144)) ] || return 1
  copies_ready "$to" || return 1
  WHY="the folder for it could not be made"; mkdir -m 700 -- "$to" 2>/dev/null || return 1
  WHY="/etc could not be copied as a whole"
  # The files with the passwords of the users of this server are left out: they are of use to nobody but a thief.
  timeout 900 rsync -a --exclude='/shadow*' --exclude='/gshadow*' --exclude='/tidyhome.new/' --exclude='/tidyhome.old/' --exclude='/tidyhome/state/seen-files-*' \
    -- "$SETTINGS_ETC/" "$to/etc/" </dev/null >/dev/null 2>&1 || return 1
  WHY="the folder of ZimaOS could not be copied as a whole"
  timeout 900 rsync -a --exclude=/appstore/ --exclude=/spacer --exclude=/user-spacer --exclude=/.spacer --exclude='*.db' --exclude='*.db-wal' --exclude='*.db-shm' \
    -- "$SETTINGS_OWN/" "$to/casaos/" </dev/null >/dev/null 2>&1 || return 1
  # A database that is being written to would be torn: SQLite itself makes a copy that is whole.
  WHY="the databases of ZimaOS could not be found"; n="$(set -o pipefail; timeout 120 find "$SETTINGS_OWN" -name '*.db' -type f 2>/dev/null | sort)" || return 1
  while IFS= read -r f; do
    at="${f#"$SETTINGS_OWN"/}"
    [ -n "$f" ] && [[ "$at" != @(appstore|spacer|user-spacer|.spacer)/* ]] || continue
    WHY="a database of ZimaOS could not be copied: $(quote "$at" "its name is odd")"
    [[ "$at" != *\'* ]] || return 1   # SQLite is told the name between two of them. So it is called where the copy lies: the folder above may have one in its name
    if [ "$(head -c 15 -- "$f" 2>/dev/null)" = "SQLite format 3" ]; then
      ( cd -- "$to/casaos" && timeout 120 sqlite3 -readonly -cmd ".timeout 20000" "$f" ".backup './$at'" ) </dev/null >/dev/null 2>&1 && [ -s "$to/casaos/$at" ] &&
        chown --reference="$f" -- "$to/casaos/$at" 2>/dev/null && chmod --reference="$f" -- "$to/casaos/$at" 2>/dev/null || return 1
    else timeout 120 cp -p -- "$f" "$to/casaos/$at" 2>/dev/null || return 1; fi
  done <<<"$n"
  # Every app has to be in it, or the copy is not what it is for.
  for f in "$SETTINGS_OWN"/apps/*/docker-compose.yml; do
    WHY="the compose file of an app is missing in it"; [ ! -e "$f" ] || [ -s "$to/casaos/${f#"$SETTINGS_OWN"/}" ] || [ ! -s "$f" ] || return 1
  done
  WHY="it could not be written as a whole"
  system_told >"$to/system.txt" 2>/dev/null && now >"$to/copied" || return 1
  COPY_FILES="$(cd -- "$to" 2>/dev/null && find . -type f | wc -l)"
  ( set -o pipefail; cd -- "$to" && timeout 900 find . -type f ! -path ./SHA256SUMS -exec sha256sum -- {} + | sort -k 2 >SHA256SUMS ) 2>/dev/null &&
    [ "$(wc -l <"$to/SHA256SUMS")" = "$((COPY_FILES))" ] && [ "$((COPY_FILES))" -gt 2 ] && timeout 300 sync -f "$to" 2>/dev/null
}
copy_put() { # the new one takes the place of the one before
  copies_ready "$COPIES/settings" || return 1
  WHY="the new copy could not take the place of the one before"   # only now: "copies_ready" leaves it empty
  [ ! -e "$COPIES/settings" ] || mv -- "$COPIES/settings" "$COPIES/settings.old" 2>/dev/null || return 1
  mv -- "$COPIES/settings.new" "$COPIES/settings" 2>/dev/null || { mv -- "$COPIES/settings.old" "$COPIES/settings" 2>/dev/null; return 1; }
  timeout 300 sync -f "$COPIES" 2>/dev/null || return 1
  wipe "$COPIES/settings.old" || journal "The copy of the settings before the new one could not be taken away"
  WHY=""
}
system_told() { # what a person who sets the server up again wants to read. What does not answer is left out
  echo "TidyHome $VERSION, $(date -d "@$(now)" '+%F %H:%M %z')"
  echo; grep -E '^(NAME|VERSION|VERSION_ID)=' "$ROOT/etc/os-release"
  echo; echo "# mdadm --detail --scan"; timeout 20 mdadm --detail --scan </dev/null
  echo; echo "# lsblk"; timeout 20 lsblk -o NAME,SIZE,FSTYPE,LABEL,UUID,MOUNTPOINT,MODEL </dev/null
  echo; echo "# ip -br addr"; timeout 20 ip -br addr </dev/null
  echo; echo "# docker ps -a"; timeout 30 docker ps -a --format '{{.Names}}	{{.Image}}	{{.Status}}' </dev/null
  return 0
}
look_at_copy() { # for "health_look"
  local made=0 why="" place word=ok figure=never name="The copy of the settings" tried _
  [ -n "$SETTINGS_COPY" ] || [ "$COPY_WRONG" = 1 ] || return 0
  IFS=$'\t' read -r made tried why place <<<"$(copy_told)"
  [ "$place" = "${SETTINGS_COPY:--}" ] || made=0 why="" tried=""
  [ "${made:-0}" = 0 ] || figure=$((($(now) - made) / 86400))
  if [ -z "$tried" ]; then word=unknown; [ "$COPY_WRONG" = 0 ] || word=uncopied
  elif [ "${made:-0}" != 0 ] && [ $(($(now) - made)) -gt $COPY_OLD ]; then word=outdated
  elif [ "$why" != - ]; then word=uncopied; fi
  found copy settings "$word" "$figure" "$name"
  item copy settings "$name" "$(level "$word" "")" "$([[ "$word" = @(ok|unknown) ]] || echo "$word")" ",\"last\":${made:-0}"
}
copy_line() { # for "status"
  local made="" why="" place tried at
  IFS=$'\t' read -r made tried why place <<<"$(copy_told)"
  if [ "$COPY_WRONG" = 1 ]; then echo "SETTINGS_COPY in settings.conf is not a folder on a disk, as /media/DISK: the settings are not copied."
  elif [ -z "$SETTINGS_COPY" ]; then :
  elif [ "$place" != "$SETTINGS_COPY" ]; then echo "The settings of this server: no copy yet, the next night makes one. Now: $AGAIN copy"
  else
    [ "$made" = 0 ] || echo "The settings of this server were copied $(ago $(($(now) - made))) to $SETTINGS_COPY/.tidyhome/settings"
    [ "$why" = - ] || echo "The last copy of the settings could not be made: $why"
  fi
  [ -z "$SETTINGS_COPY" ] || [ "$HEALTH" = 1 ] || echo "If a copy of the settings cannot be made, no message says so: settings.conf says HEALTH=0."
  while IFS=$'\t' read -r place at; do
    [ "$place" = here ] && [[ "$at/" != "${SETTINGS_COPY:-none}/.tidyhome/"* ]] || continue
    echo "An earlier copy of the settings is still in $at, with passwords and keys in it. When you do not need it any more, delete it yourself."
  done < <(copies_at)
}
tidy_copy() { # by hand
  local WHY=""
  [ -n "$SETTINGS_COPY" ] || [ "$COPY_WRONG" = 1 ] || { echo "Nothing to do: settings.conf names no disk for it. One line there: SETTINGS_COPY=/media/DISK"; return 1; }
  take_lock "${TIDYHOME_WAIT:-60}" || { echo "A night or an installation is at work. Try again later: nothing was copied." >&2; return 1; }
  copy_settings || { echo "Not copied: $WHY." >&2; return 1; }
  echo "$COPY_FILES files with the settings of this server were copied to $SETTINGS_COPY/.tidyhome/settings"
  echo "Passwords and keys are among them: that folder is open to root only. To see whether it is whole: cd there as root, then sha256sum -c --quiet SHA256SUMS"
}

: "${READ_TO_END:=1}"   # the last line: by it src/tidy knows that nothing of this file is missing
