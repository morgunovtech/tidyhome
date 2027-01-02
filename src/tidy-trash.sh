#!/bin/bash
# What a night of TidyHome deletes in the network trash: old files and empty folders.
# Read by src/tidy, which calls clean_trash after the steps of src/tidy-docker.sh and gives it its settings, clock and state.
# It prints "bytes<TAB>kind<TAB>name" for what it deleted (with DRY=1: would delete, and then nothing is changed) and
# returns 1 when something could not be checked. It looks for nothing in volumes, folders of apps or anywhere outside .trash/smb;
# what somebody moves out of there while it works is spoken of at "sweep".
# ROOT, and what other parts of the night use too (what is left alone, the marks of "since when", the room, the mounts)
# are of src/tidy-common.sh. HERE is of src/tidyhome. Of src/tidy: state, number, DRY, TAKEN, RESTED, the clock, TRASH_DAYS and TRASH_SKIP.
# On ZimaOS find is the one of BusyBox: no -printf, no -newermt.
# shellcheck disable=SC2154  # CLOCK, COUNTED: the clock of src/tidy

# --- the marks of the network trash, one for each file there, are packed: seen-files-NUMBER.gz. The rest of the marks: src/tidy-common.sh.
recall_packed() { # NAME -> OLD. A list that is damaged or cut short is no list, not even its good lines: gzip knows only at its end
  OLD=() NEW=()
  [ "$COUNTED" = 1 ] && [ -f "$(state "seen-$1.gz")" ] || return 0
  ENDED=""
  read_marks < <(gzip -dc <"$(state "seen-$1.gz")" 2>/dev/null; printf 'end\t%s\n' $?)
  [ "$ENDED" = 0 ] || OLD=()
}
LOST=""
remember_packed() { # NAME: the same for a list that may be long. 1: it was not written, the old one is as it was, and LOST says why
  local list size room old
  list="$(state "seen-$1.gz")" LOST="since when its files lie there could not be written down"
  type -P gzip sync >/dev/null || return 1
  # Packed once only to learn the size: the old list stays until the new one is in its place, so for a moment both are there.
  size="$(set -o pipefail; marks | gzip -c 2>/dev/null | wc -c)" || return 1
  room="$(free_room)" || { LOST="how much room is free in /etc/tidyhome/state could not be read"; return 1; }
  [ $((room - TAKEN - $(blocks "$size"))) -ge "$STATE_ROOM" ] ||
    { LOST="there is not enough free room in /etc/tidyhome/state to remember since when its files lie there"; return 1; }
  if [ "$DRY" = 1 ]; then
    old="$(stat -c %s "$list" 2>/dev/null)" || old=0
    TAKEN=$((TAKEN + $(blocks "$size") - $(blocks "$old")))
    return 0
  fi
  # Read back before it takes the place of the old one, as in packed_end of src/tidy-docker.sh.
  ( set -o pipefail; umask 077
    marks | gzip -c >"$list.new" && gzip -t <"$list.new" && [ "$(wc -c <"$list.new")" -eq "$size" ] &&
      sync "$list.new" && mv -f "$list.new" "$list" ) 2>/dev/null || { rm -f "$list.new" 2>/dev/null; return 1; }
}

# --- the network trash: .trash/smb on /DATA and on the disks in /media, where Samba puts what was deleted over the network
declare -gA SKIP=()
WRONG="" BAD=""
skips() { # TRASH_SKIP -> SKIP by device; a folder stands for its whole disk. 1: one of the paths is a mistake, and WRONG says which
  local s top at best list part found
  SKIP=() WRONG=""
  IFS=, read -ra list <<<"$TRASH_SKIP"
  for s in ${list[@]+"${list[@]}"}; do
    s="${s#"${s%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"
    [ -n "$s" ] || continue
    BAD="$s"
    [[ "$s" = /* && "$s/" != */../* && "$s/" != */./* && "$s" != *//* ]] || {
      WRONG="something in TRASH_SKIP is not a whole path. Write whole paths, without quotes, separated by commas"; return 1; }
    s="${s%/}" best="" found=0
    if [[ "$s" =~ ^/media/[^/]+ ]]; then   # /media/ZimaOS-HD is a link to /DATA
      top="${BASH_REMATCH[0]}"
      [ ! -L "$ROOT$top" ] || { at="$(readlink -f "$ROOT$top")"; s="${at#"$ROOT"}${s#"$top"}"; }
    fi
    for at in ${PLACES[@]+"${PLACES[@]}"}; do
      # Only the places where a trash is emptied: "/" is mounted too, and a name with a typo would be found on it.
      [[ "${DEVICE[$at]}" = /dev/* ]] && [[ "$at" = /DATA || "$at" = /DATA/* || "$at" = /media || "$at" = /media/* ]] || continue
      [[ "$at/" != "$s/"* ]] || SKIP[${DEVICE[$at]}]=1 found=1
      [[ "$s/" != "$at/"* ]] || [ "${#at}" -le "${#best}" ] || best="$at"
    done
    [ "$found" = 0 ] || continue
    # ZimaOS shows /DATA as /media as well: what is found only there is the name of a disk that is not plugged in.
    [ -n "$best" ] && [ "$best" != /media ] || {
      WRONG="a path in TRASH_SKIP is on no disk that is plugged in now. Correct it, plug the disk in, or take the path out"; return 1; }
    SKIP[${DEVICE[$best]}]=1
    ! asleep "${DEVICE[$best]}" || continue   # to look for the folder would wake it
    # Step by step, and not through a link: it may lead to another disk, and then that one was meant.
    at="$ROOT$best"
    IFS=/ read -ra part <<<"${s#"$best/"}"
    for top in ${part[@]+"${part[@]}"}; do
      at+="/$top"
      [ ! -L "$at" ] && [ -d "$at" ] || {
        WRONG="a folder in TRASH_SKIP does not exist or is a link. Correct it, or name only its disk"; return 1; }
    done
  done
}

mounted_in() { # PLACE: is something mounted in its trash? Then it is told, and that trash is left alone. 2: it could not be told
  local i
  for i in "${PLACES[@]}"; do
    [[ "$i/" = "$1/.trash/"* ]] || continue
    note "Something is mounted in the trash on ${1//[[:cntrl:]]/?}."
    leave trash "The network trash of a disk is left alone: something is mounted in it" || return 2
    return 0
  done
  return 1
}
only_read() { # PLACE: can its disk only be read now? Linux does that to a disk with errors. Then it is told. The answers of mounted_in
  [ "${READONLY[$1]:-0}" != 0 ] || return 1
  note "The disk at ${1//[[:cntrl:]]/?} can only be read now."
  leave trash "The network trash of a disk is left alone: the disk can only be read now" || return 2
}
changed() { # PLACE DEVICE ID NUMBER: is this no longer the disk that was looked at, or not its trash? The answers of mounted_in
  local rc=0
  mounts || return 2
  if [ "${DEVICE[$1]:-}" != "$2" ] || [ "$(uuid "$2")" != "$3" ] || [ "$(stat -c %d "$ROOT$1" 2>/dev/null)" != "$4" ]; then
    note "Another disk is at ${1//[[:cntrl:]]/?} now, or none."
    leave trash "The network trash of a disk is left alone: it is not the same disk any more" || return 2
    return 0
  fi
  only_read "$1" || rc=$?
  [ "$rc" = 1 ] || return "$rc"
  rc=0
  mounted_in "$1" || rc=$?
  return "$rc"
}
here() { # FOLDER NUMBER: does one stand in this folder now, on the disk of this number? The kernel is asked, and not by the name of the folder:
  # Bash only remembers where it went, and "cd" or "-ef" would follow a link that has the name by now.
  [ "$(stat -c %d .; readlink -n /proc/self/cwd; echo .)" = "$2"$'\n'"$1." ]
}
absent() { # NAME...: is none of them there? 1: one is, or the disk does not say
  local line said
  said="$(LC_ALL=C "$stat" -- "$@" 2>&1 >/dev/null)"
  [ "$(grep -c . <<<"$said")" = $# ] || return 1
  while IFS= read -r line; do [[ "$line" = *": No such file or directory" || "$line" = *": Not a directory" ]] || return 1; done <<<"$said"
}
vanished() { # NAME...: find failed on them. Is it only because some are gone by now? 1: no, or it is not known
  local name gone=1
  for name; do
    if absent "$name"; then gone=0; else "$stat" -- "$name" >/dev/null 2>&1 || return 1; fi
  done
  return "$gone"
}
# Everybody in the house may write to the trash. While it is looked through, a folder may become a link that leads elsewhere, or be taken out
# of the trash, and who stands in it goes with it. So nothing is deleted by its path: first into the folder, then a look at the bare names, and
# before every single rm the question where that is. If the folder has moved away, it is somebody's again: the night leaves it and goes on with the others.
# That it was left is said, without its name.
# What stays open: if a folder is moved at the very moment of an rm, the names given to this one rm may still go, so it gets few of them.
sweep() { # f|d HOME NUMBER PATH...: the files or empty folders with these paths below HOME go -> sum and number of what is gone. Runs in a subshell
  # Returns 1 if something could not be looked at, 2 if something is still there, 3 if both
  local kind="$1" home="$2" number="$3" key file i k all mine names lost found sizes tests remove batch=100 sum=0 n=0 blind=0 stuck=0 away=0 failed
  local -A in=()
  shift 3; all=("$@")
  # Not a folder made within the hour: a file may be on its way into it.
  if [ "$kind" = f ]; then tests=(-type f -ctime "$limit") remove=(rm -f); else tests=(-type d -empty -cmin +60) remove=(rmdir); fi
  for i in "${!all[@]}"; do key="$home${all[i]%/*}"; in[$key]+=" $i"; done
  for key in "${!in[@]}"; do
    if cd -P "$key" 2>/dev/null; then [ "$PWD" = "$key" ] || { away=1; continue; }
    elif absent "$key" || { { [ -e "$key" ] || [ -L "$key" ]; } && [ ! -d "$key" ]; }; then away=1; continue
    else blind=1; continue; fi
    read -ra mine <<<"${in[$key]}"
    for ((k = 0; k < ${#mine[@]}; k += batch)); do
      names=() lost=() found=() sizes=()
      for i in "${mine[@]:k:batch}"; do file="./${all[i]##*/}"; if [ -e "$file" ] || [ -L "$file" ]; then names+=("$file"); else lost+=("$file"); fi; done
      # What somebody took away meanwhile is no trouble. What a disk that does not answer hides looks the same to Bash.
      [ "${#lost[@]}" = 0 ] || absent "${lost[@]}" || blind=1
      [ "${#names[@]}" != 0 ] || continue
      ENDED=""
      while IFS= read -r -d '' file; do
        case "$file" in "end "*) ENDED="${file#end }" ;; *) sizes+=("${file%% *}") found+=("${file#* }") ;; esac
      done < <(find "${names[@]}" -maxdepth 0 "${tests[@]}" -exec "$stat" --printf '%s %n\0' {} +; printf 'end %s\0' $?)
      [ -n "$ENDED" ] || found=()   # the last one may be half a name
      [ "$ENDED" = 0 ] || vanished "${names[@]}" || blind=1
      [ "${#found[@]}" != 0 ] || continue
      here "$key" "$number" || { if stat -c %d . >/dev/null 2>&1; then away=1; else blind=1; fi; break; }
      failed=0; [ "$DRY" = 1 ] || "${remove[@]}" -- "${found[@]}" 2>/dev/null || failed=1
      for i in "${!found[@]}"; do   # freed is only what is gone, and only what is still there is a failure
        if [ "$DRY" != 1 ] && { [ -e "${found[i]}" ] || [ -L "${found[i]}" ]; }; then stuck=2
        elif [ "$failed" = 1 ] && ! absent "${found[i]}"; then blind=1   # the disk may have died: then Bash sees no file either
        else sum=$((sum + sizes[i])) n=$((n + 1)); fi
      done
    done
  done
  [ "$away" = 0 ] || note "Something in the trash on ${at//[[:cntrl:]]/?} is left alone: its folder is no longer where it was."
  echo "$sum $n"
  return $((blind + stuck))
}
swept() { # CODE WHAT: tells what "sweep" could not do in the trash that clean_trash is at
  [ $(($1 & 1)) = 0 ] || { rc=1; note "Not all $2 in the trash on ${at//[[:cntrl:]]/?} could be looked at."; }
  [ $(($1 & 2)) = 0 ] || { stuck=1; note "Not all $2 in the trash on ${at//[[:cntrl:]]/?} could be deleted."; }
  look_anew
}
look_anew() { # Often it is the clean-up itself that meets the error for which Linux makes the disk read-only. This looks only for the words, and once.
  [ "${READONLY[$at]:-1}" != 0 ] || { mounts && [ "${DEVICE[$at]:-}" = "${devs[i]}" ] && only_read "$at"; }
}

# A file goes when the clean-up has seen it in the trash for TRASH_DAYS days, and its ctime is as old. The ctime is the day of the move,
# but not every file system keeps it (docs/MEASUREMENTS.md), and what was seen may have been changed since: so both, everywhere.
# And nothing goes in the first month after the installation, or of a disk that is new here, however short TRASH_DAYS is:
# whoever installs this must have the time to look.
clean_trash() {
  local at dev trash id key days since out sum n file limit stat home number rc=0 stuck=0 i old seconds=$((TRASH_DAYS * 86400)) month=$((30 * 86400))
  local known=() devs=() ids=() numbers=() homes=() due=()
  local LC_ALL=C
  local -A had=()
  [ "$TRASH_DAYS" != 0 ] || return 0
  [ "$month" -ge "$seconds" ] || month="$seconds"
  stat="$(type -P stat)" || return 1   # with its path: by the bare name BusyBox may run a stat of its own, which has no --printf
  mounts || return 1
  # Which disk was meant to be left alone? Nobody can tell, so all are. The other steps go on, and "check" repeats it without the path.
  skips || { note "In TRASH_SKIP it is about: ${BAD//[[:cntrl:]]/?}"; leave trash "The network trash is left alone: $WRONG"; return; }
  since="$(number since)" days="$(raised "$TRASH_DAYS")"
  limit="+$((TRASH_DAYS - 1 + days))"   # find counts whole days, and + is "more than"
  recall disks
  # shellcheck disable=SC2004,SC2034  # OLD and NEW are arrays by name, of src/tidy-common.sh, which reads NEW
  for key in "${!OLD[@]}"; do NEW[$key]="${OLD[$key]}"; done   # a disk that is not here today is not forgotten
  for at in ${PLACES[@]+"${PLACES[@]}"}; do
    dev="${DEVICE[$at]}" trash="$ROOT$at/.trash/smb"
    # Only what is on a disk of this server: clouds are mounted beside them. One disk once, though it is in two places.
    [[ "$dev" = /dev/* ]] && [[ "$at" = /DATA || "$at" = /media/* ]] || continue
    [ -z "${had[$dev]:-}" ] && [ -z "${SKIP[$dev]:-}" ] && [ "${READONLY[$at]}" = 0 ] || continue
    had[$dev]=1
    ! asleep "$dev" || continue
    # Something mounted in the trash is not trash. The list of mounts tells it, and not -xdev alone:
    # a folder of the same disk mounted there no find can tell from the rest.
    mounted_in "$at" && continue
    [ $? = 1 ] || return 1
    # A link in its place, or another disk, is not the trash.
    [ -d "$ROOT$at/.trash" ] && [ ! -L "$ROOT$at/.trash" ] && [ -d "$trash" ] && [ ! -L "$trash" ] || continue
    number="$(stat -c %d "$ROOT$at")" && [ "$number" = "$(stat -c %d "$trash")" ] || continue
    home="$(cd -P "$ROOT$at" && pwd)" || { rc=1; continue; }
    home="${home%/}/.trash/smb"   # where the trash really is. Not asked of the trash itself: that may be a link by now
    id="$(uuid "$dev")"
    [ -n "$id" ] || { note "The trash on $at is left alone: the disk has no number to know it by."; rc=1; continue; }
    seen "$id $at"
    known+=("$at") devs+=("$dev") ids+=("$id") numbers+=("$number") homes+=("$home")
    if [ -n "$since" ] && [ $((CLOCK - SEEN)) -ge "$month" ] && [ $((CLOCK - since)) -ge "$month" ]; then due+=(1); else due+=(0); fi
  done
  remember disks || return 1
  for i in "${!known[@]}"; do
    at="${known[i]}" trash="$ROOT${known[i]}/.trash/smb" old=()
    changed "$at" "${devs[i]}" "${ids[i]}" "${numbers[i]}" && continue
    [ $? = 1 ] || { rc=1; break; }
    recall_packed "files-${ids[i]}"
    ENDED=""
    while IFS= read -r -d '' file; do
      case "$file" in "end "*) ENDED="${file#end }"; continue ;; esac
      seen "${file@Q}"   # size, date and path: another file under the same name is a new one
      file="${file#* }"
      [ $((CLOCK - SEEN)) -lt "$seconds" ] || old+=("${file#"$trash"}")
    done < <(find "$trash" -xdev -type f -exec "$stat" --printf '%s/%Y %n\0' {} +; printf 'end %s\0' $?)
    [ "$ENDED" = 0 ] || { rc=1; note "The trash on ${at//[[:cntrl:]]/?} could not be looked through."; look_anew; continue; }
    # Without these marks nobody would know tomorrow what is new: this trash waits for a night with room, the others do not.
    remember_packed "files-${ids[i]}" || { leave trash "The network trash of a disk is left alone: $LOST" || { rc=1; break; }; continue; }
    [ "${due[i]}" = 1 ] || continue
    # To look through a big trash takes time. So the disk is looked at anew right before something is deleted.
    changed "$at" "${devs[i]}" "${ids[i]}" "${numbers[i]}" && continue
    [ $? = 1 ] || { rc=1; break; }
    # So may a person have protected a disk meanwhile: what was read before the clean-up does not hold any more.
    [ "$DRY" = 1 ] || [ "$(stat -Lc '%i %s %Z' -- "$HERE/settings.conf" 2>/dev/null)" = "$RESTED" ] ||
      { leave trash "The network trash is left alone: settings.conf was changed meanwhile" || rc=1; break; }
    out="$(sweep f "${homes[i]}" "${numbers[i]}" ${old[@]+"${old[@]}"})" || swept $? "old files"
    read -r sum n <<<"$out"
    if [ "${n:-0}" != 0 ]; then
      [ "$n" = 1 ] && file="file" || file="files"
      printf '%s\ttrash\t%s (%s %s)\n' "$sum" "${at//[[:cntrl:]]/?}" "$n" "$file"
    fi
    [ -d "$trash" ] || continue   # somebody may have taken the whole trash away meanwhile
    old=() ENDED=""
    while IFS= read -r -d '' file; do
      case "$file" in "end "*) ENDED="${file#end }" ;; *) old+=("${file#"$trash"}") ;; esac
    done < <(find "$trash" -mindepth 1 -xdev -type d -empty -cmin +60 -print0; printf 'end %s\0' $?)
    [ -n "$ENDED" ] || old=()
    [ "$ENDED" = 0 ] || swept 1 "folders left empty"
    [ "${READONLY[$at]:-1}" = 0 ] || continue   # "swept" has looked anew: the disk can only be read now, or is gone
    out="$(sweep d "${homes[i]}" "${numbers[i]}" ${old[@]+"${old[@]}"})" || swept $? "folders left empty"
    read -r _ n <<<"$out"   # a folder has a size of its own, but that is no file of anybody: it counts as nothing
    if [ "${n:-0}" != 0 ]; then
      [ "$n" = 1 ] && file="folder" || file="folders"
      printf '0\ttrash\t%s (%s empty %s)\n' "${at//[[:cntrl:]]/?}" "$n" "$file"
    fi
  done
  case "$rc$stuck" in
    01) printf 'why\tsomething could not be deleted there\n' ;;
    11) printf 'why\tsomething could not be checked and something could not be deleted there\n' ;;
  esac
  return $((rc | stuck))
}

: "${READ_TO_END:=1}"   # the last line: by it src/tidy knows that nothing of this file is missing
