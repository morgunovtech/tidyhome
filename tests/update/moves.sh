#!/bin/bash
# A night in the machine, for tests/move.test.sh: bash /bench/moves.sh COMMAND [ARGUMENTS…]. The command is a function of the night service or of this file.
# TIDYHOME_CUT names a step of src/tidy-move.sh. There everything stops and /run/cut says so, and the test pulls the plug. Five places
# lie between two steps: half (the copy), created, torn and bare (Compose has made the new container; has stopped the old one; has taken it away), half-back.
# shellcheck disable=SC1090,SC1091,SC2034,SC2153,SC2329  # what is sourced lies in the machine; the night service calls these functions
export TIDYHOME_PATIENCE="${TIDYHOME_PATIENCE:-12}" TIDYHOME_SECOND_LOOK="${TIDYHOME_SECOND_LOOK:-2}"
. /etc/tidyhome/tidy
exec 9>"$LOCK"
flock -w 60 9 || { echo "somebody has the lock"; exit 1; }
IMAGE=127.0.0.1:5000/probe DATA=/DATA/AppData/probe/data TRY="$COPIES/try"
journal() { echo "${1:0:300}" >>/DATA/journal; }
before() { eval "$(declare -f "$1" | sed "1s/.*/real_$1 ()/")"; }   # FUNCTION: so that a test can do something just before it
cut_here() { echo "$1" >/run/cut; sync; sleep 300; }
at_step() {
  # The new version writes to more than its database, and it does so as soon as it runs.
  [ "$1" != up ] || { echo new >"$DATA/files/new"; echo changed >"$DATA/files/of a person/with a space"; rm -f "$DATA/files/nothing"
    touch -r "$DATA/files/large" /run/time; printf y | dd of="$DATA/files/large" conv=notrunc status=none; touch -r /run/time "$DATA/files/large"; }   # neither its size nor its time tells
  echo "$1" >>/run/steps
  ( . /etc/tidyhome/tidyhome; last_night; echo "$1 $(grep -o '"moving":[^,]*' <<<"${night:-}")" ) >>/run/told   # what the screen knows at this moment
  [ "${TIDYHOME_CUT:-}" != "$1" ] || cut_here "$1"
}
case "${TIDYHOME_CUT:-}" in
  half) before copied; copied() { real_copied "$@"; cut_here half; } ;;
  created|torn|bare)
    before up
    up() {
      if [ "$TIDYHOME_CUT" = created ]; then compose 60 "$1" up -d --no-start --no-deps --pull never "${MOVING[@]}" >/dev/null 2>&1
      else # as Compose does it: the new one under a name for the time being, then the old one is stopped, taken away, and the name moves
        mapfile -t labels < <(docker inspect probe | jq -r '.[0].Config.Labels | to_entries[] | "--label=\(.key)=\(.value)"')
        docker create --name 0123456789ab_probe "${labels[@]}" -v "$DATA:/data" "$(cut -f4 "$KEPT/images")" >/dev/null; docker stop -t 2 probe >/dev/null
        [ "$TIDYHOME_CUT" = torn ] || docker rm probe >/dev/null
      fi
      cut_here "$TIDYHOME_CUT"
    } ;;
  half-back) # some of the files are the old ones again, and the database is not
    before heard
    heard() { if [ "$2" = rsync ] && [ -e "$KEPT/back" ]; then rsync -a --delete "$KEPT/data/1/files/" "$DATA/files/"; cut_here half-back; fi; real_heard "$@"; } ;;
esac
other_app() { # NAME DOCKER-ARGUMENTS…: a container that is no part of the app
  docker run -d --name "$1" "${@:2}" "$IMAGE:1.0.0" >/dev/null; }
said() { "$@" && echo yes || echo "$?: $WHY"; }   # COMMAND…
new() { next_images probe "$IMAGE:$1"; }
move_to() { # VERSION: the move alone, as if the rehearsal had gone well
  ANSWER=""; rm -f "$LOCK-apps/.tried"; finish_rest; said move probe "$(new "$1")"
}
update_to() { finish_rest; runs probe && faithful probe; passes probe "$(new "$1")" || { echo "rehearsal: $WHY"; return; }; said move probe "$(new "$1")"; }   # VERSION: the whole way
night() { finish_rest; said finish_all; }
tonight() { # NUMBER: the whole night of the app so many days later, nothing in it a stand-in: "0: what became of it | its line in the list"
  finish_rest; days "$1" update_app probe; set -- "$?"
  # shellcheck disable=SC2046,SC2005  # without quotes on purpose: the tab between the two words becomes a blank, and no line is an empty word
  echo "$1: $WHY | $(echo $(cut -f2,5 "$(state apps)" 2>/dev/null))"
}
days() { export TIDYHOME_NOW=$(($(date +%s) + $1 * 86400)); mkdir -p "$STATE"; read_clock; CLOCK=$TIDYHOME_NOW NOW=$TIDYHOME_NOW COUNTED=1; "${@:2}"; }   # NUMBER COMMAND…: so many days later
marks_left() { # each copy that is kept, with its marks
  local i m said
  for i in "$COPIES"/kept/*; do
    said=""; [ -d "$i" ] || continue
    for m in back data-back good started; do [ ! -e "$i/$m" ] || said+=",$m"; done
    echo "${i##*/}:${said#,}"
  done | grep . || echo none
}
is_sourced() { [ "${BASH_SOURCE[0]}" != "$0" ]; }
is_sourced || { if [ $# = 1 ]; then eval "$1"; else "$@"; fi; }
