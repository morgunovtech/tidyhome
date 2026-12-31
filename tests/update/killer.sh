#!/bin/bash
# Kills the change to a new version at random moments, and looks what the next nights make of it. By hand, not on GitHub, for it takes long:
#   TIDYHOME_TEST=1 bash tests/update/killer.sh [RUNS, 100] [MACHINES, 4] [SEED]
# As tests/move.test.sh, on a Linux to throw away. A run: a move to a bad or a good version, or a way back by hand, killed once to three times,
# the second and third time in the night that puts it right. Four ways to kill: the plug; "kill -9" of all of it; "kill -9" of the
# program alone, while its rsync or its Compose goes on; "kill -9" of Docker alone, which starts again some seconds later, while the program goes
# on. The app has a part that stays beside the one that moves, and that must run in the end too.
# After that at most three nights, and then either the old version works with its data to the last byte and no copy is left, or the new one
# works with all of its data and the copy of the old ones is whole.
# One end needs a hand: Docker may hold the port for good when a start is cut off. Then the server is restarted once, and the line says so.
# A line for each run. The end: how often which way, at which steps, and "bad: 0". The same SEED makes the same choices, but not the same moments.
# shellcheck disable=SC2016  # words of another shell
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1
[ "${TIDYHOME_TEST:-0}" = 1 ] && [ "$(id -u)" = 0 ] || { echo "It starts privileged containers. On a Linux you can throw away, as root: TIDYHOME_TEST=1 bash tests/update/killer.sh" >&2; exit 1; }
for i in /etc/tidyhome /var/lib/casaos; do [ ! -e "$i" ] || { echo "$i is there: this is somebody's server" >&2; exit 1; }; done
. tests/update/bench.sh
# shellcheck disable=SC2034  # GROUP is read by bench.sh
RUNS="${1:-100}" MACHINES="${2:-4}" SEED="${3:-$RANDOM}" GROUP=killer
ON="older copied started filed changed begun up" BACK="back halted halted one-back copied-back data-back file-back tags-back woken judged"
night() { in_it "$1" bash /bench/moves.sh "${@:2}"; }
answers() { local _; for _ in {1..150}; do [ "$(in_it "$1" page_code)" != 200 ] || return 0; sleep 0.2; done; return 1; }
fresh() { # NAME: a machine with the app, with enough files that copying them takes a moment
  machine "$1" && in_it "$1" app_at 1.0.0 || return 1
  in_it "$1" bash -c 'for i in 1.1.0 1.6.0; do docker pull -q "127.0.0.1:5000/probe:$i"; done; docker tag 127.0.0.1:5000/probe:1.1.0 side:1
    cd /var/lib/casaos/apps/probe && sed -i "s/restart: .*/restart: always/" docker-compose.yml &&
      sed -i "s|^networks:|  side:\n    image: side:1\n    container_name: side\n    restart: unless-stopped\n    entrypoint: [sleep]\n    command: [\"100000\"]\n    stop_signal: SIGKILL\n&|" docker-compose.yml && DOCKER_CONFIG=/run/bench-docker docker compose up -d
    cd /DATA/AppData/probe/data && mkdir many && for i in $(seq 400); do head -c 150000 /dev/urandom >"many/$i"; done' >/dev/null 2>&1
  answers "$1"
}
kill_it() { # NAME HOW
  case "$2" in
    plug) power_cut "$1" ;;
    all) docker exec "$(box "$1")" sh -c 'pkill -9 -f "moves[.]sh"; pkill -9 rsync; pkill -9 -x timeout; pkill -9 -x docker; pkill -9 -x docker-compose; true' ;;
    one) docker exec "$(box "$1")" sh -c 'pkill -9 -o -f "bash /bench/moves[.]sh"; true' ;;
    dockerd) docker exec "$(box "$1")" pkill -9 -x dockerd; sleep "$((RANDOM % 4))"
      docker exec -d "$(box "$1")" sh -c 'exec dockerd >>/var/log/dockerd.log 2>&1'; in_it "$1" ready
      docker exec "$(box "$1")" timeout 200 sh -c 'while pgrep -f "moves[.]sh" >/dev/null; do sleep 0.3; done' ;;
  esac
}
state_of() { in_it "$1" sh -c 'docker inspect -f "{{.Id}} {{.State.StartedAt}}" probe side; ls -R /DATA/.tidyhome | cksum'; }
machine_of() { # NUMBER: its share of the runs, one after the other in one machine
  local n="m$1" r run old="" what how want at log said steps ver sum bad was hows=(plug all one dockerd)
  RANDOM=$((SEED + $1))
  for ((r = $1; r <= RUNS; r += MACHINES)); do
    if [ -z "$old" ]; then fresh "$n" && old="$(in_it "$n" data_sum)" || { echo "BAD   $r: no machine"; return; }; fi
    log="" bad="" what="move_to 1.6.0"
    case $((RANDOM % 5)) in
      0|1) what="move_to 1.1.0" ;;
      2) what="back_app probe --yes"; [ "$(night "$n" move_to 1.1.0)" = yes ] || bad+=" [no update to begin with]" ;;
    esac
    run="$what"
    for _ in 1 2 3; do
      in_it "$n" rm -f /run/steps
      docker exec -d "$(box "$n")" bash -c "setsid bash /bench/moves.sh '$run' >/run/out 2>&1"
      # A night may not come to the step that is drawn. Then it is killed when it has ended, and that is a moment too.
      # shellcheck disable=SC2206  # words
      case "$run" in "move_to 1.1.0") steps=($ON good) ;; "move_to 1.6.0") steps=($ON $BACK) ;; *) steps=($BACK) ;; esac
      want="${steps[RANDOM % ${#steps[@]}]}" how="${hows[RANDOM % 4]}"
      docker exec "$(box "$n")" timeout 40 sh -c 'until grep -qx "$1" /run/steps 2>/dev/null; do sleep 0.02; pgrep -f "moves[.]sh" >/dev/null || exit 0; done' _ "$want"
      sleep "$(printf '0.%03d' $((RANDOM % 900)))"
      at="$(in_it "$n" tail -n 1 /run/steps 2>/dev/null)"
      kill_it "$n" "$how" >/dev/null 2>&1
      log+=" $how@${at:-before}"
      run=night
      [ $((RANDOM % 2)) = 0 ] || break
    done
    for _ in 1 2 3; do said="$(night "$n" night 2>&1 | tail -n 1)"; [ "$said" != yes ] || break; done
    # Docker itself may hold the port of a container whose start was cut off. Only its own new start helps, and that is what the night says.
    if [[ "$said" = *"its port is taken"* ]]; then log+=" [port: server restarted]"; power_cut "$n"; said="$(night "$n" night 2>&1 | tail -n 1)"; fi
    [ "$said" = yes ] || bad+=" [the nights: $said]"
    answers "$n" || bad+=" [no answer]"
    ver="$(in_it "$n" version_now)" sum="$(in_it "$n" data_sum)" was="$(night "$n" marks_left)"
    case "$ver" in
      1.0.0) [ "$sum" = "$old" ] || bad+=" [other data]"; [ "$was" = none ] || bad+=" [a copy is left: $was]" ;;
      1.1.0) [ "$(in_it "$n" data_says)" = "whole, step 2" ] || bad+=" [its data are not whole]"
        [ "$(in_it "$n" data_sum /DATA/.tidyhome/kept/probe/data/1)" = "$old" ] && [ "$was" = "probe:good,started" ] || bad+=" [no whole copy: $was]" ;;
      *) bad+=" [version $ver]" ;;
    esac
    was="$(in_it "$n" sh -c 'sed -n "s/.*image: .*probe://p" /var/lib/casaos/apps/probe/docker-compose.yml; docker ps -a --format "{{.Names}}" | sort; docker inspect -f "{{.HostConfig.RestartPolicy.Name}} {{.State.Running}}" probe side; ls -A /var/lib/casaos/apps/probe; ls -A /DATA/AppData/probe' | xargs)"
    [ "$was" = "$ver probe side always true unless-stopped true docker-compose.yml data" ] || bad+=" [it is: $was]"
    [ "$(in_it "$n" sh -c 'ls -A /DATA/.tidyhome/kept' | grep -c '^\.')" = 0 ] || bad+=" [an older copy is left]"
    was="$(state_of "$n")"; night "$n" night >/dev/null; [ "$(state_of "$n")" = "$was" ] || bad+=" [one more night changes something]"
    if [ -z "$bad" ] && [ "$ver" = 1.1.0 ]; then
      night "$n" 'back_app probe --yes' >/dev/null; [ "$(in_it "$n" version_now) $(in_it "$n" data_sum)" = "1.0.0 $old" ] || bad+=" [the way back by hand afterwards]"
    fi
    if [ -z "$bad" ]; then echo "ok    $r: $what,$log: $ver"; in_it "$n" sh -c 'rm -rf /DATA/.tidyhome/aside /etc/tidyhome/state/refused* /DATA/journal'
    else echo "BAD   $r: $what,$log:$bad"; in_it "$n" sh -c 'tail -n 8 /DATA/journal; docker ps -a; ls -A /DATA/.tidyhome/kept/probe' 2>&1 | sed 's/^/      /'; gone "$n"; old=""; fi
  done
  [ -z "$old" ] || gone "$n"
}
T="$(mktemp -d)" || exit 1
trap 'jobs -p | xargs -r kill 2>/dev/null; wait; bench_close; rm -rf "$T"' EXIT
trap 'exit 130' INT TERM
bench_open || { echo "the image of the machine could not be made"; exit 1; }
echo "$RUNS runs in $MACHINES machines, seed $SEED"
for ((i = 1; i <= MACHINES; i++)); do machine_of "$i" >"$T/$i.runs" 2>&1 & done
wait
cat "$T"/*.runs
grep -hE '^(ok|BAD) ' "$T"/*.runs | grep -oE '(plug|all|one|dockerd)@[a-z-]+' | sort | uniq -c | awk '{ split($2, w, "@"); way[w[1]] += $1; step[w[2]] += $1 } END { for (i in way) printf "%s: %d  ", i, way[i]; print ""; for (i in step) printf "%s %d  ", i, step[i]; print "" }'
bad="$(grep -hc '^BAD' "$T"/*.runs | awk '{ n += $1 } END { print n + 0 }')" ok="$(cat "$T"/*.runs | grep -c '^ok ')"
echo "runs: $((bad + ok))  bad: $bad"
[ "$bad" = 0 ] && [ "$ok" = "$RUNS" ] && [ ! -e "$T/hung" ]
