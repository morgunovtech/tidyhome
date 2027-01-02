#!/bin/bash
# What several parts of the night use: what is left alone and why, since when something is so, the room where the state lies, Docker, the
# disks that are mounted and those that sleep, an app as Compose reads it and as it runs, the folder for the copies, and the time of limits.
# Read by src/tidy right after src/tidyhome, before every other file of the night. Of src/tidyhome it uses PROC, plain and members; of
# src/tidy: keep, state, STATE, LOCK, DRY and the clock. The limit GIVE_UP is set by src/tidy-update.sh and src/tidy-move.sh.
#
# What an app is made of holds passwords. It is kept in $DESK, a folder in memory only root can open, and is printed by "spec"
# of src/tidy-apps.sh alone: never put that into a journal or into the arguments of a program. clear_desk takes the folder away; it is
# for the beginning of a night, so that nothing old is believed, and for its end.
# "runs" and "read_spec" return 1 and set WHY, a sentence without names: not to be called in a subshell, or WHY is lost there.
# On ZimaOS find is the one of BusyBox: no -printf, no -newermt. Its jq may be built without regular expressions.
# shellcheck disable=SC2016  # $ in single quotes: variables of jq
# shellcheck disable=SC2034  # what is set here is for the files that are read after this one
ROOT="${TIDYHOME_ROOT:-}"   # another place only for a test
APPS="$ROOT/var/lib/casaos/apps"
WEEK=$((7 * 86400))         # how long nobody must need an image; the build cache has the same week

note() { echo "$1" >&2; }
leave() { # images|logs|trash SENTENCE: what this night leaves alone, and why. It is repeated in public issues: no names, no full stop
  note "$2."
  [ "$DRY" = 0 ] || return 0
  local text=""
  [ ! -e "$(state left-alone)" ] || text="$(cat "$(state left-alone)" 2>/dev/null)" || return 1
  [[ $'\n'"$text"$'\n' = *$'\n'"$1"$'\t'"$2"$'\n'* ]] || keep left-alone "${text:+$text$'\n'}$1"$'\t'"$2"
}
dock() { timeout "$1" docker "${@:2}" </dev/null 2>/dev/null; }   # SECONDS ARGUMENTS…: Docker that hangs must not hold the night

# --- since when something is so. Files seen-NAME, a line "second<TAB>key" for each thing.
# The seconds are those of CLOCK, which leaves out the days the clock of the server jumped over: a jump makes nothing old.
declare -gA OLD=() NEW=()
SEEN=0
# How a program ended whose output is read in a loop: what it prints is followed by "end" and its code. Nothing else begins so:
# a mark and a size begin with a digit, a path with "/", and a name cannot begin a new entry. Empty: it was cut off.
# Why not by waiting for it: "steps" in src/tidy.
ENDED=""
read_marks() { # from stdin -> OLD. A mark that cannot be right is no mark: the thing is new again, and that only delays
  local at key
  while IFS=$'\t' read -r at key; do
    [ "$at" != end ] || ENDED="$key"
    [[ "$at" =~ ^[1-9][0-9]{0,15}$ ]] && [ -n "$key" ] && [ "$at" -ge "$RELEASED" ] && [ "$at" -le "$CLOCK" ] || continue
    [ "${OLD[$key]:-0}" -ge "$at" ] || OLD[$key]=$at
  done
}
recall() { # NAME -> OLD
  OLD=() NEW=()
  [ "$COUNTED" = 1 ] && [ -f "$(state "seen-$1")" ] || return 0
  read_marks <"$(state "seen-$1")"
}
seen() { SEEN="${OLD[$1]:-$CLOCK}"; NEW[$1]=$SEEN; }   # KEY -> SEEN, the second it was first seen. A variable: a subshell could not remember
marks() { local key; for key in "${!NEW[@]}"; do printf '%s\t%s\n' "${NEW[$key]}" "$key"; done; }
remember() { # NAME: what was seen this time takes the place of the marks before; always before anything is deleted
  [ "$DRY" = 0 ] || return 0
  local text
  text="$(marks)" && keep "seen-$1" "$text"
}
blocks() { echo $((($1 + 4095) / 4096 * 4096)); }   # BYTES -> what a file of this size takes on the disk

# What must stay free where the state lies, after a copy of a log, the marks of the trash and an update (install.sh):
# the settings of the whole system are written to the same place.
STATE_ROOM=50000000
free_room() { # bytes that are free where the state lies, or will lie; 1: not known. "df -P -k" is the form that BusyBox has too
  local where="$STATE" said
  [ -d "$where" ] || where="${where%/*}"
  said="$(timeout 10 df -P -k "$where" 2>/dev/null)" && [[ "$said" =~ \ ([0-9]{1,15})\ +[0-9]+%\ +/[^$'\n']*$ ]] && echo $((10#${BASH_REMATCH[1]} * 1024))
}
raised() { # DAYS -> how many more to ask for where an age is told by dates and not by marks: after a jump dates look older than they are
  if [ "$JUMPED" -gt 0 ] && [ $((NOW - JUMPED)) -lt $(($1 * 86400)) ]; then echo $(((SKIPPED + 86399) / 86400)); else echo 0; fi
}

# --- Docker
described() { # container|image -> all of them in JSON. One may go away between the two questions: then both are asked once more
  local ids out list _
  for _ in 1 2; do
    if [ "$1" = image ]; then ids="$(dock 60 image ls -aq --no-trunc)"; else ids="$(dock 60 ps -aq --no-trunc)"; fi || return 1
    [ -n "$ids" ] || { echo '[]'; return 0; }
    mapfile -t list < <(sort -u <<<"$ids")
    out="$(dock 120 "$1" inspect "${list[@]}")" && [ "$(jq --argjson n "${#list[@]}" 'length == $n' <<<"$out" 2>/dev/null)" = true ] &&
      { printf '%s\n' "$out"; return 0; }
  done
  return 1
}
# A date of Docker in seconds: "2026-05-02T00:00:00.5+05:00", "2026-12-30 10:42:33.4 +0000 UTC". No zone: an error, not a guess.
# shellcheck disable=SC2016  # $t is a variable of jq
MOMENT='def moment: (.[0:10] + "T" + .[11:19] + "Z" | fromdateiso8601) as $t | .[19:]
  | (index("+") // index("-")) as $i
  | if $i then .[$i:] | split(":") | join("") | (.[1:3] | tonumber) * 3600 + (.[3:5] | tonumber) * 60
      | if . == 0 then $t else . as $o | $t - $o end
    elif endswith("Z") or endswith("UTC") then $t else error("no zone") end;'

words() { # everything in the files of the apps that may be the name of an image, a word a line; 1: they cannot be read
  local f kept="${COPIES:-$ROOT/DATA/.tidyhome}/kept"
  shopt -s nullglob dotglob
  for f in "$APPS" "$APPS"/*/; do ls -A "$f" >/dev/null 2>&1 || return 1; done
  # The copies beside docker-compose.yml count too: they are what an app goes back to.
  # So do the images of the copies that are kept from before an update (src/tidy-move.sh): each by its name and by its number.
  [ ! -e "$kept" ] || ls -A "$kept" >/dev/null 2>&1 || return 1
  for f in "$APPS"/*/docker-compose.yml* "$kept"/*/images; do cat "$f" 2>/dev/null || return 1; echo; done | LC_ALL=C tr -cs 'A-Za-z0-9._/:@$-' '\n'
}

# --- what is mounted where, and which disk sleeps
asleep() { # DEVICE: it sleeps, and the night must not wake it. The question itself wakes no disk
  local d out rc
  command -v smartctl >/dev/null || return 1
  while read -r d; do
    out="$(timeout 20 smartctl -n standby -H -A -j "/dev/$d" </dev/null 2>/dev/null)"; rc=$?
    [ "$rc" != 124 ] && [[ "$out" != *STANDBY* && "$out" != *SLEEP* ]] || return 0
  done < <(members "${1#/dev/}")
  return 1
}
uuid() { # DEVICE -> the number of what is on it: another disk in the same place is another disk
  local l
  for l in "$ROOT"/dev/disk/by-uuid/*; do
    [ "$(readlink -f "$l")" != "$1" ] || { l="${l##*/}"; [[ ! "$l" =~ ^[A-Za-z0-9-]+$ ]] || echo "$l"; return; }
  done
}
declare -gA DEVICE=() READONLY=()
PLACES=()
mounts() { # what is mounted where -> PLACES and by place DEVICE and READONLY. Of two in one place the later one is seen
  local dev at options _
  DEVICE=() READONLY=() PLACES=()
  [ -r "$PROC/mounts" ] || return 1
  while read -r dev at _ options _; do
    at="$(plain "$at")"
    [ -n "$at" ] || continue
    [ -n "${DEVICE[$at]:-}" ] || if [ "$at" = /DATA ]; then PLACES=("$at" ${PLACES[@]+"${PLACES[@]}"}); else PLACES+=("$at"); fi
    [[ "$dev" != /dev/* ]] || dev="$(readlink -f "$dev")"
    DEVICE[$at]="${dev:-none}" READONLY[$at]=0
    [[ ",$options," != *,ro,* ]] || READONLY[$at]=1
  done <"$PROC/mounts"
}

# --- the app as Compose reads it
DESK="" SPEC=""
cannot() { printf 'why\t%s\n' "$1"; return 1; }   # SENTENCE: the no of a function that prints
desk() { # DESK: where the specs of this night lie. One fixed name: whoever works here holds the lock, so nobody else does
  DESK="${LOCK:?}-apps"
  [ -d "$DESK" ] || mkdir -m 700 "$DESK" 2>/dev/null || return 1
  [ ! -L "$DESK" ] && [ -O "$DESK" ] && { [ -d "$DESK/docker" ] || mkdir -m 700 "$DESK/docker" 2>/dev/null; }
}
clear_desk() { rm -rf "${LOCK:?}-apps"; }
# In the file of an app from its store ZimaOS leaves names, $PUID, $PGID, $TZ, and fills them in when it makes the containers. Read without
# them the file says something else than what runs, and an app made anew with an empty PUID loses the rights to its own data. So
# Compose gets the same values each time it is called for an app, to judge, to try, to change and to go back. They lie in $DESK/APP.values,
# and in the copy an app goes back to. ZimaOS 1.8.1 gives everyone these; whether they are right for an app says "faithful".
GIVEN=(PUID=1000 PGID=1000 DefaultUserName=admin DefaultPassword=casaos)
is_zone() { local LC_ALL=C; [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_+/-]{0,63}$ ]]; }   # WORD: it can be the name of a time zone
server_zone() { # -> the time zone of the server. ZimaOS reads it from this link too; /etc/timezone says another one there
  local at
  at="$(readlink -- "$ROOT/etc/localtime" 2>/dev/null)" && [[ "$at" = */zoneinfo/* ]] && is_zone "${at##*/zoneinfo/}" && echo "${at##*/zoneinfo/}"
}
give() { # APP [ZONE]: from now on these are its values. Without a time zone Compose says of a file that names it that it is not set, and that is a no
  ( umask 077; printf '%s\n' "${GIVEN[@]}" ${2:+"TZ=$2"} >"$DESK/$1.values" ) 2>/dev/null
}
by_compose() { # SECONDS APP ARGUMENTS…: the one way Compose is called for an app, to read it and to start it. What it says on stderr is the caller's
  # Nothing of our own environment gets in, or a $HOME in the file would become ours. DOCKER_CONFIG: the home folder of root is read-only on ZimaOS.
  local docker values
  docker="$(type -P docker)" && desk || return 1
  [ -s "$DESK/$2.values" ] || give "$2" "$(server_zone)" || return 1
  mapfile -t values <"$DESK/$2.values" && [ "${#values[@]}" != 0 ] || return 1
  ( cd "$APPS/$2" 2>/dev/null && exec timeout "$1" env -i "${values[@]}" AppID="$2" DOCKER_CONFIG="$DESK/docker" "$docker" compose "${@:3}" </dev/null )
}
compose() { by_compose "$1" "$2" -f "$APPS/$2/docker-compose.yml" "${@:3}"; }   # the same for its own file. "-f": no compose.yaml or docker-compose.override.yml beside it is read
named() { local LC_ALL=C; [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; }
read_spec() { # APP -> SPEC, the file with its compose as JSON. Read once, and again only when a file of the app or its values have changed
  local dir="$APPS/$1" is
  SPEC="" WHY="its docker-compose.yml cannot be read"
  named "$1" && [ -d "$dir" ] && [ ! -L "$dir" ] && [ -f "$dir/docker-compose.yml" ] && [ ! -L "$dir/docker-compose.yml" ] && desk || return 1
  is="$(stat -c '%i %s %y %z' "$dir/docker-compose.yml")" && is+=" and $(stat -c '%i %s %y %z' "$dir/.env" 2>/dev/null)"
  [ -s "$DESK/$1.values" ] || give "$1" "$(server_zone)" || return 1
  is+=" with $(cat "$DESK/$1.values")"
  # What the files were is written last, so half an answer never counts as one.
  [ "$(cat "$DESK/$1.is" 2>/dev/null)" = "$is" ] || (
    umask 077
    : >"$DESK/$1.is" && compose 60 "$1" config --format json >"$DESK/$1.json" 2>"$DESK/$1.said" &&
      is_true '(.name | type) == "string" and (.services | type) == "object" and (.services | length) > 0' "$DESK/$1.json" &&
      printf '%s\n' "$is" >"$DESK/$1.is"
  ) || return 1
  SPEC="$DESK/$1.json" WHY=""
}

# Words of jq for what follows. "image": an address in its parts, so that two ways to write the same one are equal.
# The images Docker Hub calls its own come from many hands: there each name is a publisher ("by") of its own.
WORDS='def said: split("$$") | join("$");
  def clean: "/" + (split("/") | map(select(. != "" and . != ".")) | join("/"));
  def labelled(n): (.Config.Labels // {})["com.docker.compose." + n];
  def image: split("@") as $a | ($a[0] | split("/")) as $p
    | (if ($p | length) > 1 and ($p[0] | (contains(".") or contains(":") or . == "localhost")) then $p else ["docker.io"] + $p end)
    | (if .[0] == "index.docker.io" or .[0] == "registry-1.docker.io" or .[0] == "registry.hub.docker.com" then .[0] = "docker.io" else . end)
    | (if .[0] == "docker.io" and length == 2 then [.[0], "library", .[1]] else . end)
    | (.[-1] | split(":")) as $l
    | {repo: (.[:-1] + [$l[0]] | join("/")), tag: ($l[1] // (if $a[1] then "" else "latest" end)), digest: ($a[1] // "")}
    | .by = (.repo | split("/") | if .[0] == "docker.io" and .[1] == "library" then join("/") else .[:2] | join("/") end);'

# --- the app as it runs
own_boxes() { # APP, after read_spec -> its containers in JSON, those too that only bear its name
  local all
  all="$(described container)" && jq -c --arg dir "$APPS/$1" --slurpfile s "$SPEC" "$WORDS"'
    [.[] | select(labelled("project.working_dir") == $dir or labelled("project") == $s[0].name)]' <<<"$all" 2>/dev/null
}
holds() { # SENTENCE PROGRAM CONTAINERS APP: is it so of the containers ($mine), with the spec in $s? 1: no, and WHY is the sentence, or
  # that it cannot be told
  is_true --arg dir "$APPS/$4" --slurpfile s "$SPEC" "$WORDS"' $s[0] as $s | . as $mine | '"$2" <<<"$3" && return
  [ $? = 1 ] && WHY="$1" || WHY="$UNCLEAR"
  return 1
}
runs() { # APP: every container of it is there and runs. An update must not start what a person stopped
  local mine
  read_spec "$1" || return 1
  mine="$(own_boxes "$1")" || { WHY="Docker does not answer"; return 1; }
  holds "it is switched off" 'all($s.services | keys[]; . as $n | any($mine[]; labelled("service") == $n)) and all($mine[]; .State.Status == "running")' "$mine" "$1"
}

# --- small questions and answers that more than one part has
inside() { [[ "$1/" = "${2%/}/"* ]]; }   # PATH FOLDER: is it the folder itself or something in it
registry_tag() { local LC_ALL=C; [ ${#1} -le 128 ] && [[ "$1" == [A-Za-z0-9_]* && "$1" != *[!A-Za-z0-9._-]* ]]; }   # no =~: that takes 3 s for 30000
# A tag that is no whole version (29, 16.2, latest) is fetched anew. Here, for what finishes an update asks it too, and needs no registry.
floating() { local LC_ALL=C; registry_tag "$1" && ! [[ "$1" =~ [0-9]+\.[0-9]+\.[0-9]+ ]]; }
SILENT="Docker does not answer"
UNCLEAR="what is there cannot be told"         # a program that was asked has failed: that decides nothing about an app
is_true() { # [OPTION…] QUESTION, JSON on stdin. 1: no; 2: jq has said neither. "jq -e" is no judge: for an empty answer version 1.6 says yes
  case "$(jq "$@" 2>/dev/null)" in true) ;; false) return 1 ;; *) return 2 ;; esac
}

# --- the place for the copies
COPIES="${TIDYHOME_COPIES:-$ROOT/DATA/.tidyhome}"   # beside the data, for /etc has no room. Another place only for a test
GIVE_UP=""   # until when, in "ticks", what "left" gives may take; empty: no limit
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
# The signs of an update that was cut off. They stand here, for who has lost the files that would finish it must not go over them: see "left_open" in src/tidy.
unfinished() { [ -e "$COPIES/kept/$1/started" ] && { [ ! -e "$COPIES/kept/$1/good" ] || [ -e "$COPIES/kept/$1/back" ]; }; }
cut_off() { # 0: an update was, and something of it is still to be done
  local dir
  [ ! -e "$(state frozen)" ] || return 0
  for dir in "$COPIES"/kept/*; do ! unfinished "${dir##*/}" || return 0; done
  return 1
}
data_there() { WHY="the folder /DATA is not there, or nothing is in it"; [ -n "$(ls -A "$ROOT/DATA" 2>/dev/null)" ] && WHY=""; }
wipe() { # PATH in $COPIES goes, with all that is in it. WHY stays as it is
  local WHY
  [ "$1" != "$COPIES" ] && copies_ready "$1" && timeout "$(left 3600)" rm -rf --one-file-system -- "$1" 2>/dev/null && [ ! -e "$1" ] && [ ! -L "$1" ]
}
free_at() { # PATH -> how many KB are free on its disk
  local said
  said="$(timeout 10 df -P -k -- "$1" 2>/dev/null)" && [[ "$said" =~ \ ([0-9]{1,15})\ +[0-9]+%\ +/[^$'\n']*$ ]] && echo $((10#${BASH_REMATCH[1]}))
}

# $SECONDS of Bash moves with the clock: a limit would come an hour late when somebody sets it back. So each "end" of a limit is one of these
ticks() { local up; read -r up _ <"$PROC/uptime"; echo "${up%%.*}"; }   # -> seconds since the server was started
left() { # SECONDS -> as many, or fewer if finish_rest was given less time. Never 0, for that is "no limit" to timeout
  local most="$1"
  [ -z "$GIVE_UP" ] || [ $((GIVE_UP - $(ticks))) -ge "$most" ] || most=$((GIVE_UP - $(ticks)))
  [ "$most" -gt 0 ] || most=1
  echo "$most"
}

# The programs that the way back of an app leans on. The copy of the settings asks for them too, see src/tidy-copy.sh.
WAY_BACK=(cat cmp cp cut df du find grep head jq mkdir mv readlink realpath rm rmdir rsync sed sort stat sync tail timeout tr awk)   # for the version before no other is needed

: "${READ_TO_END:=1}"   # the last line: by it src/tidy knows that nothing of this file is missing
