#!/bin/bash
# The awk of a server may be one of three, and they do not take the same programs: bash tests/awk.test.sh
# Every awk program of src/ says the same under the awk of BusyBox, mawk and gawk, and complains under none. And what the night makes of an
# app that it has updated: the same under each of them, and with an awk that fails it is "not known", never a fall.
# Needs Bash 5, jq and GNU tools. An awk that is missing here is skipped, and says so; on GitHub (CI) that is a fault.
# shellcheck disable=SC2016,SC2034,SC2329  # words of awk; what src/tidy reads and calls
set -u
cd "$(dirname "$0")/.." || exit 1
{ [ -n "${EPOCHREALTIME:-}" ] && command -v flock jq >/dev/null; } || { echo "skip  the awk programs: they need Bash 5, flock and jq"; exit 0; }
T="$(mktemp -d)" || exit 1
trap 'rm -rf "${T:?}"' EXIT
bad=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\", not \"$3\""; bad=1; fi; }
WAS="$PATH" AWKS=()
for i in busybox mawk gawk; do
  if at="$(type -P "$i")"; then mkdir -p "$T/$i"; ln -s "$at" "$T/$i/awk"; AWKS+=("$i")
  elif [ -n "${CI:-}" ]; then echo "FAIL  $i is not here"; bad=1
  else echo "skip  $i: not here"; fi
done
mkdir -p "$T/silent" "$T/odd" "$T/root/DATA" "$T/proc" "$T/state"
printf '#!/bin/sh\nexit 2\n' >"$T/silent/awk"
printf '#!/bin/sh\necho what\n' >"$T/odd/awk"
chmod +x "$T"/{silent,odd}/awk
export TIDYHOME_ROOT="$T/root" TIDYHOME_PROC=/proc TIDYHOME_LOCK="$T/lock" TIDYHOME_STATE="$T/state"
# shellcheck source=src/tidy
. src/tidy

# --- an app after its update: has it fallen since it was called good?
KEPT="$COPIES/kept/web"; mkdir -p "$KEPT"
printf 'box\tweb\truns\t0\taa@2027-01-01T01:00:00Z\tmain\nbox\tdb\truns\t1\tbb@2027-01-01T01:00:01Z\tmoves\nbox\tside\truns\t0\tcc@2027-01-01T01:00:02Z\tbeside\n' >"$KEPT/ran"
box() { # SERVICE ID SECOND COUNT STATE [POLICY]
  jq -cn --arg s "$1" --arg i "$2" --arg t "2027-01-01T01:00:0${3}Z" --argjson n "$4" --arg is "$5" --arg p "${6:-unless-stopped}" \
    '{Id: $i, RestartCount: $n, State: {Status: $is, StartedAt: $t}, HostConfig: {RestartPolicy: {Name: $p}}, Config: {Labels: {"com.docker.compose.service": $s}}}'
}
look() { # BOX…: what still_works says of the app with these containers
  ( on_guard() { :; }; unfinished() { return 1; }; read_kept() { :; }; as_kept() { SIDE=new; }; own_boxes() { printf '%s\n' "$BOXED"; }
    judged() { :; }; settled() { :; }; mark() { :; }; unmark() { :; }; journal() { :; }
    unsure() { echo "not known: $2"; }; returns() { echo "sent back: $WHY"; return 1; }
    BOXED="$(printf '%s\n' "$@" | jq -cs .)" rc=0
    touch "$KEPT/good"
    still_works web 0 || rc=$?
    echo "$rc" ) 2>&1 | paste -sd ' ' -
}
web="$(box web aa 0 0 running)" db="$(box db bb 1 1 running)" side="$(box side cc 2 0 running)"
for i in ${AWKS[@]+"${AWKS[@]}"}; do
  PATH="$T/$i:$WAS"
  is "$i: an app that runs on has not fallen" "$(look "$web" "$db" "$side")" 0
  is "$i: nor by what stands beside it" "$(look "$web" "$db" "$(box side cc 3 4 exited)")" 0
  is "$i: a start by a person is no fall" "$(look "$(box web aa 5 0 running)" "$db")" 0
  is "$i: nor is a container made anew" "$(look "$(box web dd 5 0 running)" "$db")" 0
  is "$i: stopped by a person it stays so" "$(look "$web" "$(box db bb 1 1 exited)")" 4
  is "$i: one that Docker had to start has fallen" "$(look "$web" "$(box db bb 5 2 running)")" "sent back: $FELL 1"
  is "$i: so has one that has ended by itself" "$(look "$(box web aa 0 0 exited no)" "$db")" "sent back: $FELL 1"
done
for i in silent odd; do
  PATH="$T/$i:$WAS"
  is "an awk that is $i sends no app back" "$(look "$web" "$db" "$side")" "not known: whether it has fallen cannot be told 2"
done
PATH="$WAS"
exit $bad
