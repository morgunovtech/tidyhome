#!/bin/bash
# How an app is updated: a copy of its data, a try of the new version on that copy, the change itself, and the way back.
# Read by src/tidy after src/tidy-registry.sh (which version there is) and src/tidy-apps.sh (what an app is made of).
# Functions only. What became of an app is told by app_done, app_failed, app_skipped, app_down, app_up and app_moving of src/tidy.
#
# Whoever calls them holds the lock, and calls finish_rest before anything else. All of them set WHY as those of
# src/tidy-apps.sh do, so none may run in a subshell.
#   finish_rest [SECONDS]            puts right what a night that was killed has left: paused containers, a rehearsal, its copy. It
#                                    needs no network. SECONDS: it gives up then, for Docker may hang
#   take APP FOLDER [FOLDERS]        FOLDER, a place in $COPIES, becomes a copy of the data of APP as they are at one moment
#   rehearse APP IMAGES FOLDER [OLD] runs APP on that copy, cut off from everything, and takes the rehearsal away again
#   passes APP [IMAGES]              both of them, for the present version and then for the new one
#   try_app APP [IMAGE]              the same for a person: "tidyhome tidy try"
# IMAGES are lines "service<TAB>image" for the services that get another one; next_images makes them. The images must be here already.
# rehearse and passes return 0: it works; 1: it ran and does not work; 2: it could not be tried, which says nothing about the version.
#
# A copy is a folder with
#   data/NUMBER   a folder or a file of the app, by its number in data_of
#   folders       the lines of data_of it was made by
#   whole         an empty file: the copy is complete, and nobody has written to it since. A rehearsal takes this mark away, and only
#                 "take" gives it back, after it has compared every byte
# shellcheck disable=SC2016  # $ in single quotes: variables of jq and of another shell
COPIES="${TIDYHOME_COPIES:-$ROOT/DATA/.tidyhome}"   # beside the data, for /etc has no room. Both: other values only for a test
SPARE="${TIDYHOME_SPARE:-$((3000000000 / 1024))}"   # KB that stay free on that disk for everybody else
SPARE_FILES="${TIDYHOME_SPARE_FILES:-50000}"        # the same for the number of files, where a disk has a limit for it
COPYING=3600 STILL=120                              # seconds: for all of a copy, and for the part of it while the app is paused
MEMORY=$((512 * 1024))                              # KB that stay free beside a second copy of the app
OURS=tidyhome.rehearsal                             # the label by which a rehearsal is found again
BRIDGE=tidyhome-try0                                # the name of its network card on the server, which the wall is built around
NO_ROOM="there is not enough free room for a copy of its data" NO_MEMORY="there is not enough free memory to try it"
NOTHING_TO_COMPARE="its present version does not work on a copy, so there is nothing to compare with"
BUSY="" HALF="" LOW="" LOW_ON="" WATCHER="" TRYING="" GUARDED="" GIVE_UP="" FOLDERS="" ANSWER="" ALOUD=0 UNTRIED=""
declare -A REVIVED=()                               # how often a container of the rehearsal was started again

# Our own files in $DESK begin with a dot, for there each app has files with its name.
aloud() { [ "$ALOUD" = 0 ] || echo "$1"; }   # SENTENCE: for the person who waits

# --- the place for the copies
copies_ready() { # [PATH in it]: it is a folder of root alone, on the disk it should be on, and no link leads out of it on the way to
  # PATH. Asked before every write and every delete there: /DATA, where it lies, is open to apps.
  local top="${COPIES%/*}" at="${1:-$COPIES}" real place
  WHY="the folder for the copies is not as it was made"
  [[ "$at/" = "$COPIES/"* && "$at/" != */../* && "$at/" != */./* && "$at" != *//* ]] && real="$(realpath -e -- "$top" 2>/dev/null)" && [ -d "$real" ] || return 1
  [ -e "$COPIES" ] || [ -L "$COPIES" ] || mkdir -m 700 -- "$COPIES" 2>/dev/null || return 1
  [ "$(realpath -m -- "$at" 2>/dev/null)" = "$real${at#"$top"}" ] || return 1
  # The first of four figures is only the group that a folder may hand down to those made in it.
  [[ "$(LC_ALL=C stat -c '%u %a %F' -- "$COPIES" 2>/dev/null)" =~ ^0\ [0-7]?700\ directory$ ]] && [ "$(stat -c %d -- "$COPIES")" = "$(stat -c %d -- "$real")" ] && mounts || return 1
  for place in ${PLACES[@]+"${PLACES[@]}"}; do ! inside "$ROOT$place" "$real/${COPIES##*/}" || return 1; done
  WHY=""
}
wipe() { # PATH in $COPIES goes, with all that is in it. WHY stays as it is
  local WHY
  [ "$1" != "$COPIES" ] && copies_ready "$1" && timeout "$(left 3600)" rm -rf --one-file-system -- "$1" 2>/dev/null && [ ! -e "$1" ] && [ ! -L "$1" ]
}
free_at() { # PATH -> how many KB are free on its disk
  local said
  said="$(timeout 10 df -P -k -- "$1" 2>/dev/null)" && [[ "$said" =~ \ ([0-9]{1,15})\ +[0-9]+%\ +/[^$'\n']*$ ]] && echo $((10#${BASH_REMATCH[1]}))
}
files_at() { # PATH -> how many files its disk has room for; nothing where there is no such limit
  timeout 10 stat -f -c '%c %d' -- "$1" 2>/dev/null | awk '$1 > 0 { print $2 }'
}
# $SECONDS of Bash moves with the clock: a limit would come an hour late when somebody sets it back. So each "end" here is one of these
ticks() { local up; read -r up _ <"$PROC/uptime"; echo "${up%%.*}"; }   # -> seconds since the server was started
booted() { awk '$1 == "btime" { print $2 }' "$PROC/stat" 2>/dev/null; }   # -> when the server was started, by its clock of now
clock_moved() { # BOOTED before: the clock was set since then. By a second that number moves by itself. Not known is moved
  local now
  now="$(booted)"
  [[ "$1" =~ ^[0-9]+$ && "$now" =~ ^[0-9]+$ ]] && [ $((now - $1)) -le 2 ] && [ $(($1 - now)) -le 2 ] && return 1
  return 0
}
measured() { # PATH END -> "KB<TAB>files<TAB>KB of the largest file". The app works meanwhile, and a file that goes away just then is an error for du: so three times
  local size files big left _
  for _ in 1 2 3; do
    left=$(($2 - $(ticks))); [ "$left" -gt 0 ] || return 1
    size="$(set -o pipefail; timeout "$left" du -sk -- "$1" 2>/dev/null | cut -f1)" && files="$(set -o pipefail; timeout "$left" du -s --inodes -- "$1" 2>/dev/null | cut -f1)" &&
      big="$(timeout "$left" find "$1" -type f -exec stat -c %b {} + 2>/dev/null | awk '$1 + 0 > max { max = $1 + 0 } END { printf "%.0f\n", max / 2 + 1 }')" &&
      [[ "$size $files $big" =~ ^[0-9]{1,15}\ [0-9]{1,15}\ [0-9]{1,15}$ ]] && { printf '%s\t%s\t%s\n' "$size" "$files" "$big"; return; }
    sleep 1
  done
  return 1
}

# --- whatever happens, the app goes on
on_guard() { # from here on nothing stays behind when this program ends or is told to end. Who has a trap for EXIT of its own calls
  # let_go in it, and sets GUARDED=$BASHPID to keep it
  [ "$GUARDED" != "$BASHPID" ] || return 0
  trap let_go EXIT; trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
  GUARDED=$BASHPID
}
HUSHED=0   # 1: "finish_rest" had a limit, and what it began is not done
let_go() {
  local WHY _ GIVE_UP="" tries="1 2 3"
  # Docker was given its time before, and a person waits: once more, and that is all. What is paused stays written down for the next start or night.
  [ "$HUSHED" = 0 ] || GIVE_UP=$(($(ticks) + 20)) tries=1
  trap : HUP INT TERM   # systemd may ask twice. Not '': the programs started here would then not hear it either
  [ -z "$BUSY" ] || kill "$BUSY" 2>/dev/null
  for _ in $tries; do thaw && break; done
  # A second signal may end the very "docker rm" that takes the rehearsal away.
  for _ in $tries; do [ -n "$TRYING" ] || break; try_down; done
  [ -z "$BUSY" ] || wait   # until nothing writes to the copy any more
  [ -z "$HALF" ] || wipe "$HALF"
  BUSY="" HALF=""
  # Nobody changes the app any more. Not in a shell beside the program: that one goes on.
  [ -z "$CHANGING" ] || [ "$BASHPID" != $$ ] || app_moving
  # Who still has something to do goes on doing it without us, see "watch".
  [ -n "$TRYING" ] || [ -e "$(state frozen)" ] || unwatch
}
left() { # SECONDS -> as many, or fewer if finish_rest was given less time. Never 0, for that is "no limit" to timeout
  local most="$1"
  [ -z "$GIVE_UP" ] || [ $((GIVE_UP - $(ticks))) -ge "$most" ] || most=$((GIVE_UP - $(ticks)))
  [ "$most" -gt 0 ] || most=1
  echo "$most"
}
late() { [ -n "$GIVE_UP" ] && [ "$(ticks)" -ge "$GIVE_UP" ]; }
BAD_MARK="an app may still be paused, but which one cannot be told any more. This shows it: sudo docker ps --filter status=paused. This wakes it: sudo docker unpause NAME"
read_mark() { # the file "frozen", the numbers of what we have paused and then the name of the app -> PAUSED, PAUSED_APP. 1: it cannot be read, or not all of it is there
  local line text whole=0
  PAUSED=() PAUSED_APP=""
  text="$(tr -d '\0' 2>/dev/null <"$(state frozen)")" || whole=1
  while read -r line; do
    if [[ "$line" =~ ^[0-9a-f]{64}$ ]]; then PAUSED+=("$line")
    elif [ -n "$PAUSED_APP" ] || { [[ "$line" =~ ^[0-9a-f]+$ ]] && [ ! -d "$APPS/$line" ]; }; then whole=1   # a number that was cut
    else PAUSED_APP="$line"; fi
  done <<<"$text"
  [ $whole = 0 ] && [ "${#PAUSED[@]}" != 0 ]
}
thaw() { # what we have paused goes on. The file "frozen" in the state names it, so this works in the next night too. 1: something is still paused
  local whole=0 PAUSED PAUSED_APP
  [ -e "$(state frozen)" ] || return 0
  read_mark || whole=1
  if named "$PAUSED_APP"; then while_moving "$PAUSED_APP" woken_up; else woken_up; fi
}
woken_up() { # the work of "thaw", with what that has read
  local id ids=() all i rest app=""
  ids=(${PAUSED[@]+"${PAUSED[@]}"}) app="$PAUSED_APP"
  for i in 1 2 3 4 5; do
    [ "${#ids[@]}" != 0 ] && ! late || break
    dock "$(left 30)" unpause "${ids[@]}" >/dev/null   # all at once: one that hangs must not keep the others waiting
    rest=()
    for id in "${ids[@]}"; do
      [ "$(dock "$(left 20)" inspect -f '{{.State.Paused}}' "$id")" != false ] || continue
      # One that somebody has removed meanwhile is not paused. No answer from Docker is not the same as none there.
      all="$(dock "$(left 20)" ps -aq --no-trunc)" && [[ $'\n'"$all"$'\n' != *$'\n'"$id"$'\n'* ]] || rest+=("$id")
    done
    ids=(${rest[@]+"${rest[@]}"})
    [ "${#ids[@]}" = 0 ] || sleep "$(left "$i")"
  done
  if [ "$whole" = 1 ]; then   # only Docker can still tell whether something is paused. The mark stays as it is until nothing is
    all="$(dock "$(left 20)" ps -q --no-trunc --filter status=paused)" && [ -z "$all" ] || { WHY="$BAD_MARK"; return 1; }
    journal "What was paused for a copy could not be read any more, but nothing on this server is paused now"
    ids=()
  fi
  [ "${#ids[@]}" != 0 ] || { rm -f "$(state frozen)"; return 0; }
  keep frozen "$(printf '%s\n' "${ids[@]}" ${app:+"$app"})"
  WHY="it is paused, and Docker does not let it go on"; return 1
}
still_paused() { # -> which app may be, and how to wake it: Docker did not say that it goes on
  local id numbers="" app="An app" PAUSED PAUSED_APP
  read_mark || { echo "A${BAD_MARK#a}."; return; }
  for id in "${PAUSED[@]}"; do numbers+=" ${id:0:12}"; done
  ! named "$PAUSED_APP" || app="$PAUSED_APP"
  echo "$app may still be paused. When Docker answers again, this wakes it: sudo docker unpause$numbers. The next start of the server does it too."
}
# shellcheck disable=SC2120 # the unit of the night gives it a limit, after a night that was killed
finish_rest() { # [SECONDS]
  local GIVE_UP="${1:+$(($(ticks) + ${1:-0}))}"
  [ -z "$GIVE_UP" ] || HUSHED=1
  thaw || return 1
  try_down || return 1
  [ ! -e "$COPIES/try" ] && [ ! -L "$COPIES/try" ] || wipe "$COPIES/try" || { WHY="the folder for the copies is not as it was made"; return 1; }
  HUSHED=0
}
watch() { # as long as we fetch, copy or rehearse somebody else looks after two things.
  # The room: a new version may write its database a second time. Before the disk of all apps is full the copying ends, and whatever
  # there is of the rehearsal goes, as often as something of it comes back.
  # Ourselves: when this program was killed the app may be paused, and the rehearsal goes on with nobody to end it. The descriptor of the
  # lock stays open for that, so no other night begins before it is done; but not in "sleep", which outlives us by a second.
  unwatch
  rm -f "$DESK/.full"
  local of="$BASHPID"
  ( trap - EXIT HUP INT TERM
    while :; do
      read -r _ _ _ parent _ </proc/self/stat
      [ "$parent" = "$of" ] || break
      if short_of_room; then
        : >"$DESK/.full"; end_copying; [ -z "$TRYING" ] || trial_away
      fi
      sleep 1 9>&-
    done
    end_copying
    WATCHER="" BUSY=""
    # shellcheck disable=SC2119
    finish_rest
    [ -z "$HALF" ] || wipe "$HALF" ) </dev/null >/dev/null 2>&1 &
  WATCHER=$!; disown "$WATCHER"
}
unwatch() { [ -z "$WATCHER" ] || kill "$WATCHER" 2>/dev/null; WATCHER=""; }
short_of_room() { # LOW and LOW_ON: another limit, and the disk it is for. Not known is not short: then the disk has other troubles
  local free
  free="$(free_at "${LOW_ON:-$COPIES}")" && [ "$free" -lt "${LOW:-$((SPARE / 3))}" ] && return
  free="$(files_at "$COPIES")" && [ -n "$free" ] && [ "$free" -lt $((SPARE_FILES / 3)) ]
}
end_copying() { # the program that "heard" has started, by its number in the file, and only if it is still that one
  local pid _
  pid="$(cat "$DESK/.busy" 2>/dev/null)" && [[ "$pid" =~ ^[0-9]+$ ]] || return 0
  for _ in {1..50}; do
    grep -qF "$DESK/.rc" < <(tr '\0' ' ' 2>/dev/null <"/proc/$pid/cmdline") 2>/dev/null || return 0
    kill "$pid" 2>/dev/null; sleep 0.2 9>&-
  done
}

# --- the copy
heard() { # SECONDS PROGRAM…: runs it so that a signal is heard at once, and not only when it has ended: the app may be paused just now.
  # How it ended lies in a file: to ask with "wait" is unsure, see "steps" in src/tidy. No file: it ran out of time, or was ended.
  rm -f "$DESK/.rc"
  [ "$1" -gt 0 ] || return 124
  LC_ALL=C timeout -k 5 "$1" bash -c 'echo $PPID >"$1"; "${@:2}"; echo $? >"$0"' "$DESK/.rc" "$DESK/.busy" "${@:2}" </dev/null >/dev/null 2>"$DESK/.copy.said" &
  BUSY=$!
  wait
  BUSY=""; rm -f "$DESK/.busy"
  return "$(cat "$DESK/.rc" 2>/dev/null || echo 124)"
}
flushed() { # LIST END: what is in memory is written to the disks of the data
  local n kind from
  while IFS=$'\t' read -r -u 3 n kind from; do [ "$kind" != copy ] || heard $(($2 - $(ticks))) sync -f -- "$from" || return 1; done 3<<<"$1"
}
# The files whose content may have changed though size and time say no, as a list for rsync: FOLDER SECOND MAPPED LIST. The kernel gives a
# file that a program writes to through its memory a new time only at the first write to a clean page. So the time of the last
# writing says nothing for those that somebody has mapped just now, nor for those written to since shortly before the disks were
# flushed. The time of the last change of any kind tells more: no program can set that one back.
# So each pass compares by content what has a time since the flush before the pass before it, and the first one of a later night what
# has one since the flush that belongs to the copy that is there: its second stands in the file "whole".
# A name may have a line in it, so the lines and the ends of the names change places for awk. A name with \001 is then not found: no copy.
RECENT='set -o pipefail; cd "$1" && find . -type f -exec stat --printf "%Y %Z %i %n\0" {} + | tr "\n\0" "\001\n" |
  awk -v since="$2" "FNR == NR { mapped[\$1]; next } \$1 >= since || \$2 >= since || \$3 in mapped { sub(/^[^ ]+ [^ ]+ [^ ]+ /, \"\"); print }" "$3" - |
  tr "\001\n" "\n\0" >"$4"'
copied() { # LIST FOLDER END SINCE [still|OPTION]: one pass over all of it, up to END, see "ticks". 23 or 24: some files could not be copied, or
  # went away meanwhile. SINCE: the files of RECENT are compared by content; empty for a new copy. "still": the app is paused
  local n kind from to rc=0 one how=() first=() still=""
  [ "${5:-}" != still ] || still=1
  # The app stands still for it, so this pass does not wait behind everybody else at the disk, as the night does.
  [ -z "$still" ] || ! type -P ionice >/dev/null || first=(ionice -c 2 -n 0)
  while IFS=$'\t' read -r -u 3 n kind from; do
    [ "$kind" = copy ] || continue
    to="$2/data/$n" one=0 how=()
    [ ! -d "$from" ] || { from+=/ to+=/; }
    [ -n "$still" ] || [ -z "${5:-}" ] || how=("$5")
    # The times of other file systems may be coarse, or come from somebody else's clock.
    [ -z "$still" ] || case "$(stat -f -c %T -- "$from" 2>/dev/null)" in ext2/ext3|ext4|btrfs|xfs) ;; *) how=(--checksum) ;; esac
    [ -z "$4" ] || { [ -d "$from" ] && [ "$(date +%s)" -ge "$4" ]; } || how=(--checksum)
    # -A -X -H -S: rights, attributes, files under two names and files with holes stay what they are. Times are compared to the
    # nanosecond: a database writes twice in a second to a file whose size does not change. What is gone goes first, for the room.
    heard $(($3 - $(ticks))) ${first[@]+"${first[@]}"} rsync -aHAXS --numeric-ids --delete-before --modify-window=-1 ${how[@]+"${how[@]}"} -- "$from" "$to" || one=$?
    case $one in 0) ;; 23) rc=23 ;; 24) [ $rc = 23 ] || rc=24 ;; *) return $one ;; esac
    # Only after that the files of RECENT: an app may have replaced all of its files, and there is no room for the old and the new ones.
    [ -n "$4" ] && [ "${#how[@]}" = 0 ] || continue
    one=0
    heard $(($3 - $(ticks))) ${first[@]+"${first[@]}"} bash -c "$RECENT" _ "$from" "$4" "$DESK/.mapped" "$DESK/.recent" || one=$?
    # While the app runs a file may go away between the look and the list, or between the list and the copying.
    if [ $one != 0 ]; then [ -z "$still" ] && [ $one != 124 ] || return $one; rc=23; continue; fi
    [ -s "$DESK/.recent" ] || continue
    heard $(($3 - $(ticks))) ${first[@]+"${first[@]}"} rsync -aHAXS --numeric-ids --checksum --from0 --files-from="$DESK/.recent" -- "$from" "$to" || one=$?
    case $one in 0) ;; 23|24) rc=23 ;; *) return $one ;; esac
  done 3<<<"$1"
  return $rc
}
how_they_are() { dock 30 inspect -f '{{.Id}} {{.State.Status}} {{.State.StartedAt}}' "$@"; }   # CONTAINERS
take() { # the app is paused in the middle of it: as "taken", and the screen knows
  local was="$CHANGING" rc=0
  taken "$@" || rc=$?
  [ "$was" = "$CHANGING" ] || app_moving "$was"
  return $rc
}
taken() { # APP FOLDER [FOLDERS]: FOLDERS are the lines of data_of, if they were asked for just now. 1: there is no copy, and the app runs as before
  local list ids=() were n kind from size files big need=0 count=0 large=0 have=0 room began now booted how since="" rc again=() copy=0 end=$(($(ticks) + COPYING))
  runs "$1" && copies_ready "$2" || return 1
  WHY="its data cannot be copied whole here"
  [ "$2" != "$COPIES" ] && list="$(rsync --version 2>/dev/null)" && [[ "$list" = *ACLs* && "$list" != *"no ACLs"* && "$list" = *xattrs* && "$list" != *"no xattrs"* ]] || return 1
  if [ $# -gt 2 ]; then list="$3"; else list="$(data_of "$1")" || { WHY="${list#*$'\t'}"; return 1; }; fi
  WHY="one of its folders cannot be measured"
  while IFS=$'\t' read -r n kind from; do
    [ "$kind" = copy ] || continue
    copy=1; size="$(measured "$from" "$end")" || return 1
    IFS=$'\t' read -r size files big <<<"$size"
    need=$((need + size)) count=$((count + files))
    [ "$big" -le "$large" ] || large=$big
  done <<<"$list"
  [ ! -e "$2" ] || size="$(measured "$2" "$end")" || return 1
  [ ! -e "$2" ] || IFS=$'\t' read -r have files big <<<"$size"
  # What lies there already is written over. But rsync writes a changed file whole beside the old one, so the largest counts twice.
  WHY="$NO_ROOM"
  room="$(free_at "$COPIES")" && [ $((room + have)) -gt $((need + large + SPARE)) ] || return 1
  room="$(files_at "$COPIES")"; [ -z "$room" ] || [ "$room" -gt $((count + SPARE_FILES)) ] || return 1

  on_guard
  copies_ready "$2" && desk || return 1
  local TMPDIR="$DESK"   # Bash keeps a long <<< in a file: not on a disk, for it may hold passwords
  WHY="its data could not be copied"
  # A copy somebody has written to is compared byte by byte: a file may have been changed there and still have its old size and time.
  [ ! -e "$2" ] || { since="$(cat "$2/whole" 2>/dev/null)" && [[ "$since" =~ ^[0-9]{1,12}$ ]]; } || { again=(--checksum) since=""; }
  HALF="$2"; watch
  ( umask 077; mkdir -p -- "$2/data" && rm -f -- "$2/whole" "$DESK/.copy.said" && printf '%s\n' "$list" >"$2/folders" ) 2>/dev/null || { torn "$2"; return 1; }
  for from in "$2/data"/*; do   # what an older copy had and this one has not, or had as a file where there is a folder now
    [ -e "$from" ] || [ -L "$from" ] || continue
    n="$(awk -F '\t' -v n="${from##*/}" '$1 == n && $2 == "copy" { print $3; exit }' <<<"$list")"
    [ -n "$n" ] && { { [ -d "$n" ] && [ -d "$from" ]; } || { [ -f "$n" ] && [ -f "$from" ]; }; } && [ ! -L "$from" ] || wipe "$from" || { torn "$2"; return 1; }
  done
  booted="$(booted)"   # before the first look at the clock
  # While the app runs: until little is left to do, three times at most. Files may come and go meanwhile.
  for _ in 1 2 3; do
    [ $copy = 1 ] || break
    # In this order: the time, the flush, the pass. A page that is clean after the flush gives its file a new time when it is written to.
    # 4 seconds early: a step of the clock of nearly 3 is not seen by clock_moved.
    began=$(ticks) now=$(($(date +%s) - 4)) rc=0
    echo 0 >"$DESK/.mapped"
    flushed "$list" "$end" || { torn "$2"; return 1; }
    copied "$list" "$2" "$end" "$since" ${again[@]+"${again[@]}"} || rc=$?
    # After 23 it is not known what was compared, so the next pass begins where this one did.
    case $rc in 0|24) again=() since=$now ;; 23) since="${since:-$now}" ;; *) torn "$2"; return 1 ;; esac
    [ $rc = 23 ] || [ $(($(ticks) - began)) -gt 5 ] || break
  done
  [ ${#again[@]} = 0 ] || [ $copy = 0 ] || { torn "$2"; return 1; }   # not every byte was compared
  if [ $copy = 1 ]; then
    [ "$CHANGING" = "$1" ] || app_moving "$1"   # before the pause, for it takes a moment
    # Paused and not stopped: a stopped container stays off after a power cut. The copy is then one of a single moment, as after such a cut.
    runs "$1" && now="$(own_boxes "$1" | jq -r '.[].Id' 2>/dev/null)" && [ -n "$now" ] && mapfile -t ids <<<"$now" && were="$(how_they_are "${ids[@]}")" || { torn "$2"; return 1; }
    WHY="it could not be written down which containers are paused"
    keep frozen "$(printf '%s\n' "${ids[@]}" "$1")" || { torn "$2"; return 1; }   # before the first of them is
    WHY="it could not be paused for the copy" rc=0
    for n in "${ids[@]}"; do dock 30 pause "$n" >/dev/null || { rc=1; break; }; done
    if [ $rc = 0 ]; then
      # The numbers of all files that somebody on the server has mapped to write to them: more than those of the app, and that does no harm.
      # The names there are those inside the containers. 0 is no file.
      { echo 0; LC_ALL=C grep -hsE '^[^ ]+ .w.s ' "$PROC"/[0-9]*/maps | awk '{ print $5 }'; how="${PIPESTATUS[*]}"; } >"$DESK/.mapped"
      # A list that is not whole would hide a change. 1 and 2 of grep: nobody has one, or a program has ended meanwhile.
      [[ "$how" = [012]" 0" ]] || since=0
      # The times of the files and S are then not of the same clock, so S is 0: everything is compared by content, now and in the next night.
      ! clock_moved "$booted" || since=0
      copied "$list" "$2" $(($(ticks) + STILL)) "$since" still || rc=$?   # nothing may go away now, so 23 and 24 are errors
      WHY="its data could not be copied"; [ $rc != 124 ] || WHY="its data change too much to be copied while it is paused"
      # A person, or a program that watches over apps, may have started it again meanwhile.
      [ $rc != 0 ] || [ "$(how_they_are "${ids[@]}")" = "${were// running / paused }" ] || { rc=1; WHY="it was started again while its data were copied"; }
    fi
    thaw || { torn "$2"; WHY="it is paused, and Docker does not let it go on"; return 1; }
    [ $rc = 0 ] || { torn "$2"; return 1; }
    WHY="its data could not be copied"
  fi
  ! clock_moved "$booted" || since=0
  # On the disk before it is called whole: a power cut, or an error of the disk that is told late.
  rc=$((end - $(ticks))); heard $((rc > 0 ? rc + STILL : STILL)) sync -f -- "$2" && [ ! -e "$DESK/.full" ] && echo "${since:-0}" 2>/dev/null >"$2/whole" && sync "$2/whole" "$2" 2>/dev/null || { torn "$2"; return 1; }
  unwatch
  HALF="" FOLDERS="$list" WHY=""
}
torn() { # FOLDER: half a copy is none
  [ ! -e "$DESK/.full" ] && ! grep -qs 'No space left' "$DESK/.copy.said" || WHY="$NO_ROOM"
  wipe "$1"; HALF=""
  [ -e "$(state frozen)" ] || unwatch
}

# --- the rehearsal
wall() { # up|there|down. The network of the rehearsal has no way out, but the server itself is on it, with all that listens there. The server may
  # ask the rehearsal; the rehearsal may ask nobody. Always put first anew: a rule after one that lets everything in is none.
  local with rule line _
  for with in iptables ip6tables; do
    [ $with = iptables ] || [ -e "$PROC/net/if_inet6" ] || continue   # a server without IPv6
    for rule in "INPUT -i $BRIDGE -m conntrack ! --ctstate ESTABLISHED,RELATED" "FORWARD -i $BRIDGE ! -o $BRIDGE" "FORWARD -o $BRIDGE ! -i $BRIDGE"; do
      read -ra line <<<"$rule -j DROP"
      WHY="its rehearsal cannot be cut off from the network"
      if [ "$1" = there ]; then timeout 20 $with -w 10 -C "${line[@]}" 2>/dev/null || return 1; continue; fi
      for _ in {1..9}; do timeout "$(left 20)" $with -w 10 -D "${line[@]}" 2>/dev/null || break; done
      [ "$1" = down ] || timeout 20 $with -w 10 -I "${line[@]}" 2>/dev/null || return 1
    done
  done
  WHY=""
}
nobody_else() { # a person may call a project by the name of the rehearsal. Nothing of theirs is touched, and there is no rehearsal
  local a b
  WHY="$SILENT"
  a="$(dock 60 ps -aq --filter "label=com.docker.compose.project=$TRIAL")" && b="$(dock 60 network ls -q --filter "name=^${TRIAL}_default\$")" || return 1
  WHY="something else on this server has the name of the rehearsal"
  [ -z "$a$b" ] && WHY=""
}
trial_away() { # its containers with the volumes that Docker made for them alone. By our own label: nothing else has it
  local ids list
  ids="$(dock "$(left 60)" ps -aq --no-trunc --filter "label=$OURS")" || return 1
  [ -z "$ids" ] || { mapfile -t list <<<"$ids"; dock "$(left 120)" rm -f -v "${list[@]}" >/dev/null; }
}
try_down() { # 1: something of it is still there; then no other one begins, and the wall stays
  local ids nets list
  rm -f "${LOCK:?}-apps/.try.json"   # the passwords of the app are in it
  trial_away
  ids="$(dock "$(left 60)" network ls -q --no-trunc --filter "label=$OURS")" && [ -n "$ids" ] && { mapfile -t list <<<"$ids"; dock "$(left 60)" network rm "${list[@]}" >/dev/null; }
  WHY="what is left of a rehearsal could not be taken away"
  ids="$(dock "$(left 60)" ps -aq --filter "label=$OURS")" && nets="$(dock "$(left 60)" network ls -q --filter "label=$OURS")" && [ -z "$ids$nets" ] || return 1
  wall down
  TRYING="" WHY=""; unwatch
}
enough_memory() { # APP: a second one of it fits in, and leaves something free
  local ids list used free
  read_spec "$1" && ids="$(own_boxes "$1" | jq -r '.[].Id' 2>/dev/null)" && [ -n "$ids" ] && mapfile -t list <<<"$ids" || { WHY="${WHY:-$SILENT}"; return 1; }
  WHY="$NO_MEMORY"
  used="$(dock 60 stats --no-stream --format '{{.MemUsage}}' "${list[@]}" | LC_ALL=C awk -v n="${#list[@]}" '
    { size = $1 + 0; unit = $1; sub(/^[0-9.]+/, "", unit); p = index("BKMGT", substr(unit, 1, 1))
      if (!p || size <= 0) exit; for (size /= 1024; p > 1; p--) size *= 1024; kb += size; seen++ }   # no "^": BusyBox may lack it
    END { if (seen == n && n > 0) printf "%.0f\n", kb }')"
  free="$(awk '$1 == "MemAvailable:" { print $2 }' "$PROC/meminfo" 2>/dev/null)"
  [[ "$used" =~ ^[0-9]{1,12}$ && "$free" =~ ^[0-9]{1,12}$ ]] && [ "$free" -gt $((used + MEMORY)) ] && WHY=""
}
next_images() { # APP IMAGE -> IMAGES: IMAGE for the main service and those with the same one, for the others that move along their own with its tag
  local moving list
  moving="$(movers "$1")" || { printf '%s\n' "$moving"; return 1; }
  [[ "$2" =~ ^[A-Za-z0-9][A-Za-z0-9._/:@-]{0,300}$ ]] && read_spec "$1" || { cannot "this is not the name of an image"; return; }
  list="$(jq -r --arg new "$2" --arg moving "$moving" "$WORDS"' ($moving | split("\n")) as $m | .services as $s | ($new | image) as $to
    | ($s[$m[0]].image | said | image | .repo) as $repo
    | $m[] | . as $n | ($s[$n].image | said) as $own
    | if ($own | image | .repo) == $repo then "\($n)\t\($new)"
      elif $to.tag == "" then error("no tag") else ($own | split("@")[0] | split("/")) as $p | "\($n)\t\($p[:-1] + [($p[-1] | split(":")[0]) + ":" + $to.tag] | join("/"))" end' "$SPEC" 2>/dev/null)" &&
    [ -n "$list" ] || { cannot "its images cannot be told"; return; }
  printf '%s\n' "$list"
}
image_id() { dock 60 image inspect -f '{{.Id}}' -- "$1"; }   # NAME -> the image it stands for here
cast_images() { # APP IMAGES -> $DESK/.try.images, "service<TAB>image<TAB>id" for each service: that of IMAGES, else the very one that runs now
  local list service image id new of name
  list="$(own_boxes "$1" | jq -r "$WORDS"'.[] | [labelled("service"), .Config.Image, .Image] | @tsv' 2>/dev/null)" && [ -n "$list" ] || { WHY="$SILENT"; return 1; }
  while IFS=$'\t' read -r -u 3 service image id; do
    new=""; while IFS=$'\t' read -r of name; do [ "$of" != "$service" ] || new="$name"; done <<<"$2"
    if [ -n "$new" ]; then
      image="$new"; id="$(image_id "$new")" && [ -n "$id" ] || { WHY="the new version is not on this server"; return 1; }
    # Its name may stand for a newer image by now. The checks of some apps read the name, so the bare number is the last choice.
    elif [ "$(image_id "$image")" != "$id" ]; then
      image="$(dock 60 image inspect -f '{{if .RepoDigests}}{{index .RepoDigests 0}}{{end}}' "$id")"; [ -n "$image" ] || image="$id"
    fi
    printf '%s\t%s\t%s\n' "$service" "$image" "$id"
  done 3<<<"$list" >"$DESK/.try.images"
}
staying() { # IMAGES LINES COLUMN: of the services in LINES that are not in IMAGES the image each one runs with, by its number. It is part of what was tried
  awk -F '\t' -v c="$3" 'FILENAME == ARGV[1] { moves[$1]; next } !($1 in moves) { print $1 "\t-\t" $c }' "$1" "$2"
}
tried_of() { # LINES "service<TAB>image<TAB>id", after read_spec -> what was tried, or is going to be put in place: all its files say, and these images
  jq -Sc . "$SPEC" 2>/dev/null && sort -u <<<"$1"
}
outline() { # FOLDER NEW: the folders in it down to the second level, and of files only the small hidden ones in it and in those of the first.
  # By such files some apps know that a folder is their own: Immich ends at once where it does not find its ".immich". What cannot be
  # read in time is missing there: at worst the present version does not work on the copy, and the app stays as it is
  heard "$LOOK" rsync -rptgoAXx --numeric-ids --max-size=1k --include='/*/' --include='/*/*/' --include='/.*' --include='/*/.*' --exclude='*' -- "$1/" "$2/" || :
}
cast_folders() { # FOLDER, after read_spec -> $DESK/.try.folders, "number<TAB>source<TAB>ro|rw" for each folder of the app that the rehearsal gets
  local list n mode from real at number kind path seen=" "
  WHY="its folders cannot be told"
  list="$(jq -r "$WORDS"'[.services[].volumes[]? | select(.type == "bind")] | to_entries[]
    | "\(.key + 1)\t\(if .value.read_only == true then "ro" else "rw" end)\t\(.value.source | said | clean)"' "$SPEC" 2>/dev/null)" && wipe "$1/empty" || return 1
  : >"$DESK/.try.folders" || return 1
  while IFS=$'\t' read -r -u 3 n mode from; do
    [ -n "$n" ] || continue
    real="$(realpath -e -- "$from" 2>/dev/null)" || { WHY="one of its folders is missing"; return 1; }
    # Of the running system it gets nothing: the socket of Docker would open the whole server to it.
    for at in /dev /proc /sys /run /var/run; do ! inside "$from" "$ROOT$at" && ! inside "$real" "$ROOT$at" || continue 2; done
    [ -d "$real" ] || [ -f "$real" ] || continue
    at=""
    while IFS=$'\t' read -r number kind path; do
      [ "$kind" = copy ] && inside "$real" "$path" || continue
      at="$1/data/$number${real#"$path"}" seen+="$number "
      [ -e "$at" ] && copies_ready "$at" || { WHY="its data could not be copied"; return 1; }
    done <"$1/folders"
    if [ -n "$at" ]; then :
    elif [ -d "$real" ]; then   # it finds an empty folder there, with the same rights; of one of its own that was left out the outline
      at="$1/empty/$n"; ( umask 077; mkdir -p -- "$at" ) && chown --reference="$real" -- "$at" && chmod --reference="$real" -- "$at" || return 1
      ! awk -F '\t' -v real="$real" '$2 == "out" && $3 == real { found = 1 } END { exit !found }' "$1/folders" || outline "$real" "$at"
    else   # a file of the system it reads, as the time zone. Nothing of the disks: what is not copied stays unseen
      ! inside "$from" "$ROOT/DATA" && ! inside "$real" "$ROOT/DATA" && ! inside "$from" "$ROOT/media" && ! inside "$real" "$ROOT/media" || continue
      case "$mode ${from#"$ROOT"}" in ro\ *|*\ /etc/localtime|*\ /etc/timezone|*\ /etc/TZ) ;; *) continue ;; esac
      at="$from" mode=ro
    fi
    printf '%s\t%s\t%s\n' "$n" "$at" "$mode" >>"$DESK/.try.folders" || return 1
  done 3<<<"$list"
  # On empty folders every version works: each folder of the copy must be in use.
  WHY="its folders cannot be told"
  while IFS=$'\t' read -r number kind path; do [ "$kind" != copy ] || [[ "$seen" = *" $number "* ]] || return 1; done <"$1/folders"
  WHY=""
}
# What the rehearsal is made of: only what is named here comes over from the app. So no ports, devices, rights, sockets, networks or names of it.
STAGE='def twice: split("$") | join("$$");
  ([$images | split("\n")[] | split("\t") | select(length == 3) | {key: .[0], value: .[1]}] | from_entries) as $image
  | ([$folders | split("\n")[] | split("\t") | select(length == 3) | {key: .[0], value: {source: .[1], ro: (.[2] == "ro")}}] | from_entries) as $folder
  | ([.services | to_entries[] | .key as $n | .value.volumes[]? | select(.type == "bind") | {of: $n, target}] | to_entries) as $binds
  | {name: $trial, networks: {default: {driver: "bridge", internal: true, labels: {($ours): "1"}, driver_opts: {"com.docker.network.bridge.name": $bridge}}},
    services: (.services | with_entries(.key as $n | .value |= (. as $v
      | with_entries(select(.value != null and (.key | IN("command", "entrypoint", "environment", "user", "group_add", "working_dir", "hostname", "depends_on", "links",
          "healthcheck", "init", "tty", "stdin_open", "stop_signal", "shm_size", "tmpfs", "ulimits", "sysctls", "read_only", "cap_drop",
          "mem_limit", "memswap_limit", "mem_reservation", "cpus", "cpuset", "cpu_shares", "cpu_quota", "cpu_period", "pids_limit"))))
      # By these names a proxy finds the apps it sends the requests of people to.
      | (if (.environment | type) == "object" then .environment |= with_entries(select(.key | (startswith("VIRTUAL_") or startswith("LETSENCRYPT_")) | not)) else . end)
      | . + (if $v.deploy.resources.limits then {deploy: {resources: {limits: $v.deploy.resources.limits}}} else {} end)
      # No domain of the server is tried behind a name: cut off, Docker answers "pair-db.lan" with an error and not with a no, and where the
      # server asks for it first (ndots) an app on Alpine then gives up, and does not find its own database.
      + {image: ($image[$n] | twice), pull_policy: "never", restart: "no", oom_score_adj: 1000, labels: {($ours): "1"}, dns_search: ["."],
        networks: {default: {aliases: ([$v.container_name, ($v.networks // {} | .[] | .aliases? // [] | .[])] | map(select(. != null)) | unique)}},
        volumes: ([$binds[] | select(.value.of == $n) | .value.target as $to | $folder["\(.key + 1)"] | select(. != null)
            | {type: "bind", source: (.source | twice), target: $to, read_only: .ro, bind: {create_host_path: false}}]
          + [$v.volumes[]? | select(.type == "tmpfs")])}
      # Cut off it may not make a network card of its own. With its keys it still starts, and that is the question.
      + (if $n == $tail then {entrypoint: ["tailscaled", "--tun=userspace-networking", "--state=/var/lib/tailscale/tailscaled.state"], command: null} else {} end))))}'
# The same once more, asked of Docker after the containers were made and before the first one starts: what was meant is what is there.
HARMLESS='[$images | split("\n")[] | split("\t") | select(length == 3)] as $want | ([$folders | split("\n")[] | split("\t") | .[1] // empty]) as $given
  | [.[] | select(labelled("project") == $trial)] as $mine | ($trial + "_default") as $net
  | ($mine | length) == ($want | length) and all($want[]; . as $w | any($mine[]; labelled("service") == $w[0] and .Image == $w[2])) and all($mine[]; .HostConfig as $h
    | .Config.Labels[$ours] == "1" and $h.Privileged != true and $h.PublishAllPorts != true and $h.OomScoreAdj == 1000
      and all($h.CapAdd, $h.Devices, $h.DeviceRequests, $h.DeviceCgroupRules, $h.VolumesFrom, $h.ExtraHosts; . == null or . == []) and ($h.PortBindings // {}) == {}
      and $h.NetworkMode == $net and (.NetworkSettings.Networks // {} | keys) == [$net] and all($h.PidMode, $h.UTSMode, $h.UsernsMode; . == null or . == "")
      and ($h.IpcMode // "" | . != "host" and (startswith("container:") | not)) and ($h.RestartPolicy.Name // "no" | . == "no" or . == "")
      and all(.Mounts[]?; if .Type == "bind" then (.Source | startswith($copy + "/")) or (.RW == false and (.Source as $f | any($given[]; . == $f)))
        elif .Type == "volume" then (.Name | length) == 64 else .Type == "tmpfs" end))'
trial() { # SECONDS ARGUMENTS…: Compose for the rehearsal, as "compose" of src/tidy-apps.sh does it for an app. 2: it ran out of time
  local docker rc=0
  docker="$(type -P docker)" || return 1
  ( cd "$DESK" && exec timeout "$1" env -i DOCKER_CONFIG="$DESK/docker" "$docker" compose -p "$TRIAL" -f "$DESK/.try.json" "${@:2}" </dev/null >/dev/null 2>"$DESK/.try.said" ) || rc=$?
  [ $rc != 0 ] || return 0
  journal "a rehearsal: $(cleaned "$DESK/.try.json" "$DESK/.try.said")"
  [ $rc != 124 ] || { WHY="Docker took too long to start it"; return 2; }
  return 1
}
full() { [ -e "$DESK/.full" ] && WHY="there is not enough free room to try it"; }
revive() { # what has ended is started again, each one five times at most: many an app ends until its database is up. We do that and not
  # Docker, which would do it also after a power cut, when the wall is gone. 1: one has ended too often; 2: it could not be tried
  local ids id
  ids="$(dock 60 ps -aq --no-trunc --filter "label=$OURS" --filter status=exited --filter status=dead)" || { WHY="$SILENT"; return 2; }
  for id in $ids; do
    ! full || return 2
    [ "$(dock 60 inspect -f '{{.State.OOMKilled}}' "$id")" != true ] || { WHY="$NO_MEMORY"; return 2; }
    REVIVED[$id]=$((${REVIVED[$id]:-0} + 1))
    [ "${REVIVED[$id]}" -le 5 ] || { WHY="$FELL"; return 1; }
    dock 60 start "$id" >/dev/null
  done
}
try_start() { # [SERVICE…]: 0, or the return codes of rehearse. It may fail because one of them ended while another waited for it
  local rc _
  for _ in 1 2 3 4 5 6; do
    ! full || return 2
    WHY="it does not start" rc=0
    trial 300 up -d --no-recreate --pull never --no-build "$@" || rc=$?
    [ $rc = 1 ] || return $rc
    revive || return $?
    nap_short
  done
  WHY="it does not start"; return 1
}
try_up() { # APP IMAGES FOLDER: the return codes of rehearse
  local all net tail="" moving list others=() end rc=0
  REVIVED=()
  read_spec "$1" && cast_images "$1" "$2" && cast_folders "$3" || return 2
  # "move" compares it: a person may change the app, or a tag, while a rehearsal goes on.
  WHY="its images cannot be told"
  [ -z "$2" ] || ( umask 077; tried_of "$(awk -F '\t' 'FILENAME == ARGV[1] { new[$1]; next } $1 in new' <(cat <<<"$2") "$DESK/.try.images"; staying <(cat <<<"$2") "$DESK/.try.images" 3)" >"$DESK/.tried" ) || return 2
  moving="$(movers "$1")" || { WHY="${moving#*$'\t'}"; return 2; }
  [ "$(own_kind "$1")" != tailscale ] || tail="${moving%%$'\n'*}"
  wall up || return 2
  WHY="its rehearsal could not be made"
  ( umask 077; jq --rawfile images "$DESK/.try.images" --rawfile folders "$DESK/.try.folders" --arg trial "$TRIAL" --arg ours "$OURS" --arg bridge "$BRIDGE" --arg tail "$tail" \
      "$STAGE" "$SPEC" >"$DESK/.try.json" 2>/dev/null ) || return 2
  trial 120 create --pull never --no-build || return 2
  all="$(described container)" && net="$(dock 60 network inspect "${TRIAL}_default")" || { WHY="$SILENT"; return 2; }
  is_true --rawfile images "$DESK/.try.images" --rawfile folders "$DESK/.try.folders" --arg trial "$TRIAL" --arg ours "$OURS" --arg copy "$3" "$WORDS$HARMLESS" <<<"$all" &&
    is_true --arg b "$BRIDGE" 'length == 1 and .[0].Internal and .[0].Options["com.docker.network.bridge.name"] == $b' <<<"$net" || return 2
  wall there || return 2
  # First what stays as it is, a database for instance, until it is ready: many files do not say that the app needs it.
  mapfile -t list < <(cut -f1 "$DESK/.try.images")
  for net in "${list[@]}"; do [[ $'\n'"$moving"$'\n' = *$'\n'"$net"$'\n'* ]] || others+=("$net"); done
  if [ "${#others[@]}" != 0 ]; then
    try_start "${others[@]}" || return $?
    end=$(($(ticks) + 120))
    while [ "$(ticks)" -lt "$end" ]; do
      ! full || return 2
      revive || return $?
      all="$(described container)" && is_true --arg trial "$TRIAL" "$WORDS"'any(.[]; labelled("project") == $trial and .State.Health.Status == "starting")' <<<"$all" || break
      nap_short
    done
  fi
  try_start || return $?
  WHY=""
}
tried_boxes() { described container | jq -c --arg trial "$TRIAL" "$WORDS"'[.[] | select(labelled("project") == $trial)]' 2>/dev/null; }   # the containers of the rehearsal in JSON
first_word() { # APP [OLD]: waits for the first good answer, and starts again what has ended. "works" and "settled_answer" bear only what
  # Docker itself starts again, and in a rehearsal it does not: for them one that has ended has fallen. The return codes of rehearse
  # shellcheck disable=SC2034  # "more_time" reads and sets "due", "usual" and "later"
  local now rc end=$(($(ticks) + PATIENCE)) due="" usual later why DUE SOUND
  while :; do
    ! full || return 2
    revive || return $?
    rc=0; now="$(answer "$1" try ${2+"$2" only})" || rc=$?
    if [ $rc != 0 ]; then WHY="${now#*$'\t'}"
    elif [ $# = 1 ]; then
      ! in_order "$now" || return 0
      why="$WHY"
      check_ahead "$now"
      if [ "$DUE" != 0 ] && in_order "$SOUND"; then more_time "$why"; else no_more_time; WHY="$why"; fi
    else
      ! same_answer "$2" "$now" || return 0
      WHY="$FELL"; ! all_run "$now" || WHY="$DIFFERS"
      check_ahead "$now"
      if [ "$DUE" != 0 ] && same_answer "$2" "$SOUND"; then more_time "$WHY"; else no_more_time; fi
    fi
    [ "$(ticks)" -lt "$end" ] || { [ $rc != 2 ] && [ "$WHY" != "$UNCHECKED" ] || return 2; return 1; }
    nap_short
  done
}
last_words() { # -> $DESK/.try.log: what its containers said last, for the person who asked. Nobody else gets it: an app may write anything there
  local ids id
  ids="$(dock 60 ps -aq --filter "label=$OURS")" || return
  ( umask 077; for id in $ids; do timeout 30 docker logs --tail 10 "$id" </dev/null 2>&1; done | LC_ALL=C tr -c '\n -~' '?' | cut -c1-200 >"$DESK/.try.log" )
}
rehearse() { # APP IMAGES FOLDER [OLD]: without OLD its lasting answer goes to ANSWER; with OLD it must answer as well as that
  local rc=0 said ids began patience="$PATIENCE"
  began="$(ticks)"
  ANSWER=""
  desk && copies_ready "$3" && nobody_else || return 2
  local TMPDIR="$DESK"   # as in "take"
  WHY="its data could not be copied"; [ -e "$3/whole" ] && rm -f -- "$3/whole" "$DESK/.try.log" || return 2
  on_guard
  TRYING=1; watch
  # The images may have another check than the containers that run: so it is asked here too.
  try_up "$1" "$2" "$3" && { ! late_check "$(tried_boxes)" || false; } && first_word "$1" ${4+"$4"} || rc=$?
  [ $rc != 1 ] || [ "$WHY" != "$UNCHECKED" ] || rc=2
  if [ $rc = 0 ]; then
    # Both have one time limit together, but for the second look.
    patience=$((patience - ($(ticks) - began))); [ $patience -ge $((3 * SECOND_LOOK)) ] || patience=$((3 * SECOND_LOOK))
    local PATIENCE="$patience"
    if [ $# -gt 3 ]; then works "$1" try "$4" || rc=$?
    else ANSWER="$(settled_answer "$1" try)" || { rc=$?; WHY="${ANSWER#*$'\t'}" ANSWER=""; }; fi
  fi
  if [ $rc = 1 ]; then
    # The kernel ends a rehearsal before anything else: that says nothing about the version.
    ids="$(dock 60 ps -aq --filter "label=$OURS")"
    # shellcheck disable=SC2086 # one number per word
    [[ "$(dock 60 inspect -f '{{.State.OOMKilled}}' $ids)" != *true* ]] || { WHY="$NO_MEMORY" rc=2; }
    last_words
  fi
  ! full || { ANSWER="" rc=2; }
  said="$WHY"
  try_down || { ANSWER=""; return 2; }
  WHY="$said"
  return $rc
}
late_check() { # CONTAINERS in JSON: a new container of one of these says so late whether it is healthy that nobody waits for it, and WHY says so
  WHY=""; [ "$(first_check "$1")" -gt "$CHECK_WAIT" ] && WHY="$UNCHECKED"
}
no_copy() { [ "$WHY" = "$SILENT" ] || UNTRIED=1; }   # after "take": Docker that is silent says nothing about the app
passes() { # APP [IMAGES]: without IMAGES only the present version is tried. If the new one works, its copy stays in $COPIES/try, without "whole",
  # and ANSWER is what the present version said in its rehearsal. UNTRIED becomes 1 if there was no whole copy, the present version could
  # not be proved on it, or a health check never spoke, and 0 if it was: src/tidy does not try the first kind each night
  local at="$COPIES/try" rc=0 old
  ANSWER="" UNTRIED=""
  # shellcheck disable=SC2119
  finish_rest && nobody_else && enough_memory "$1" && desk && rm -f "$DESK/.tried" || return 2
  local TMPDIR="$DESK"   # as in "take"
  if old="$(read_spec "$1" && own_boxes "$1")" && late_check "$old"; then UNTRIED=1; return 2; fi   # before anything is copied or paused
  aloud "Copying its data. It is paused for a moment at the end of that."
  take "$1" "$at" || { no_copy; return 2; }
  aloud "Trying its present version on the copy, to know what to compare with. This takes two minutes at least, and ten or more if it is slow."
  rehearse "$1" "" "$at" || rc=$?
  if [ $rc != 0 ]; then
    journal "$1: a rehearsal of its present version: $WHY"   # what the night says of it is shorter
    [ $rc = 2 ] || [ "$WHY" = "$NO_PROOF" ] || WHY="$NOTHING_TO_COMPARE"
    [[ "$WHY" != "$NO_PROOF" && "$WHY" != "$NOTHING_TO_COMPARE" && "$WHY" != "$UNCHECKED" ]] || UNTRIED=1
    wipe "$at"; return 2
  fi
  # shellcheck disable=SC2034  # src/tidy reads it
  UNTRIED=0
  [ -n "${2:-}" ] || { wipe "$at"; return 0; }
  old="$ANSWER"
  # The present version has written to the copy.
  take "$1" "$at" "$FOLDERS" || { no_copy; wipe "$at"; return 2; }
  enough_memory "$1" || { wipe "$at"; return 2; }
  aloud "Trying the new version on a fresh copy. That can take ten minutes too."
  rehearse "$1" "$2" "$at" "$old" || rc=$?
  ANSWER="$old"
  # shellcheck disable=SC2034  # src/tidy reads it
  [ $rc = 0 ] || [ "$WHY" != "$UNCHECKED" ] || UNTRIED=1
  [ $rc = 0 ] || wipe "$at"
  return $rc
}
try_app() { # APP [IMAGE]: the rehearsal alone. 0: it works; 1: it does not; 2: it could not be tried
  local images="" new="" what="Its present version" service name digest free rc=0 ALOUD=1
  clear_desk
  FOLDERS=""
  # shellcheck disable=SC2119
  finish_rest && runs "$1" && faithful "$1" || rc=2
  if [ $rc = 0 ] && [ -n "${2:-}" ]; then
    what="This version"
    images="$(next_images "$1" "$2")" || { WHY="${images#*$'\t'}"; rc=2; }
    [ $rc != 0 ] || while IFS=$'\t' read -r service name; do
      # A tag that moves may stand for an older image here. By its digest the right one comes, and no tag moves on this server.
      digest=latest; [[ "${name##*/}" != *:* ]] || digest="${name##*:}"
      if [[ "$name" != *@* ]] && floating "$digest"; then
        desk && digest_of "$name" >"$DESK/.digest" || { rc=2; break; }
        digest="$(cat "$DESK/.digest")"
        [[ "${name##*/}" != *:* ]] || name="${name%:*}"
        name+="@$digest"
      fi
      new+="${new:+$'\n'}$service"$'\t'"$name"
      [ -z "$(image_id "$name")" ] || continue
      free="$(free_at "$ROOT/DATA")" && [ "$free" -gt "$SPARE" ] || { WHY="there is not enough free room to fetch its image"; rc=2; break; }
      aloud "Fetching $name."
      dock 1200 pull -q "$name" >/dev/null || { WHY="its image could not be fetched"; rc=2; break; }
    done <<<"$images"
    images="$new"
  fi
  [ $rc != 0 ] || passes "$1" "$images" || rc=$?
  case $rc in
    0) echo "$what works on a copy of its data." ;;
    1) echo "$what does not pass: $WHY."
      [ ! -s "$DESK/.try.log" ] || { echo "The last it said:"; sed 's/^/  /' "$DESK/.try.log"; } ;;
    *) echo "It could not be tried: $WHY." ;;
  esac
  [ $rc = 2 ] || ! grep -q $'\tout\t' <<<"$FOLDERS" || echo "One of its folders was left out, for it is large or another app uses it too: the rehearsal saw no more of it than its first folders."
  if [ -e "$(state frozen)" ]; then still_paused
  else echo "The app itself stays as it is."; fi
  wipe "$COPIES/try"; clear_desk
  return $rc
}
