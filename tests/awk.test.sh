#!/bin/bash
# The awk of a server may be one of three, and they do not take the same programs: bash tests/awk.test.sh
# Every awk program of src/ says the same under the awk of BusyBox, mawk and gawk, and complains under none. And what the night makes of an
# app that it has updated: the same under each of them, and with an awk that fails it is "not known", never a fall.
# Needs Bash 5, jq and GNU tools. An awk that is missing here is skipped, and says so; on GitHub (CI) that is a fault.
# shellcheck disable=SC2016,SC2030,SC2031,SC2034,SC2329  # words of awk; what src/tidy reads and calls, in a subshell for each question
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

# --- every program of src/, taken from its text: mawk refuses a wrong one at once, gawk only where it comes by, BusyBox hardly ever. So each
# gets lines of all the kinds that the programs read, and what comes out must be the same. The order of "for (i in …)" is free
{ printf '%s\n' $'box\tweb\truns\t0\taa@2027-01-01T01:00:00Z\tmain' $'box\tdb\truns\t1\tbb@2027-01-01T01:00:01Z\tmoves' $'box\tside\truns\t0\tcc@1\tbeside' $'health\tdb\thealthy' $'own\tromm\tyes' \
    $'left\tweb\t81\t500 No' $'page\tweb\t80\thttp\t200\t=\t=thing 1.2.3' $'web\ta/web:1\tsha256:old\ta/web:2\tsha256:new' $'aa\tran\tweb\ta\tb' $'aa\tweb\told\tran\trunning\ts1\tno\tweb-1\tsha256:old' \
    '1 2 3 /a b' '100' '1' 'MemAvailable: 12345 kB' 'btime 1700000000' 'Total transferred file size: 1,234 bytes' '1.2.4' '1.3.0' '2.0.0'; } >"$T/first"
{ printf '%s\n' $'web\tno\taa\tweb-1\tsha256:old' $'db\tno\tbb\tdb-1\tsha256:db' $'web\tweb-1' 'now' $'now' $'aa\tran\talways' 'services:' '  web:' '    image: a/web:1 # why' $'    image: "a/web:1"\r' '    image: &x a/web:1' 'image: $X' 'image:' 'a/web:1' \
    '# a word' '- a/web:1' 'a/web:1 b' '-' ':' 'secret12345' '/dev/md0 /DATA ext4 rw 0 0' '/dev/sda1 /media/x ext4 rw 0 0' '31 25 8:1 /tidyhome/www /DATA rw' 'a|b|running' 'web|1|running'; } >"$T/second"
{ printf '%s\n' $'aa\tweb\told\tran\trunning\ts1\tno\tweb-1\tsha256:old' $'cc\tweb\tnew\tran\trunning\ts2\tno\tweb-1\tsha256:new' $'bb\tdb\t-\tran\texited\ts1\tno\tdb-1\tsha256:db' $'web\taa\t2027-01-01T01:00:00Z\t0\trunning\tno' \
    $'db\tbb\t2027-01-01T01:00:05Z\t2\trunning\tno' $'box\tweb\tstopped\t3\taa@2\tmain' $'left\tweb\t82\t404 No' $'page\tweb\t80\thttp\t200\t=\t=thing 1.2.4' 'Activating recovery mode' 'finish process' '12.5MiB / 7.6GiB' '1GiB / 7.6GiB' \
    '1.5MB' '20 kB' 'Total reclaimed space: 1.2GB' 'WARN a' 'an error' ' Network a_default  Removing' 'ups.status: OL' 'battery.charge: 100' 'battery.runtime: 1200' '"a" "b" "usb" "c"' '/x/Mac.sparsebundle/bands/1f' '7 8 1 /c d'; } >"$T/third"
# The end of a line of Windows is a blank for BusyBox alone. Only the programs that look for it read files that have it.
mkdir "$T/plain"; for i in first second third; do tr -d '\r' <"$T/$i" >"$T/plain/$i"; done
count=0
try() { # FILE PROGRAM [OPTION…]
  local i value out first="" said at="$T/plain"
  [[ "$2" != *'\r'* ]] || at="$T"
  for value in 1 web a/web:1; do
    first=""
    for i in ${AWKS[@]+"${AWKS[@]}"}; do
      # shellcheck disable=SC2090  # they are words of awk
      said="$(LC_ALL=C CURRENT=1.2.3 REFUSED=" 1.2.4" EVEN=0 timeout 20 "$T/$i/awk" "${@:3}" ${names[@]+"${names[@]/%/=$value}"} "$2" "$at/first" "$at/second" - <"$at/third" 2>"$T/err")" 2>/dev/null
      said+=$'\n'"ended with $?"
      [ ! -s "$T/err" ] || { echo "FAIL  $1: $i refuses \"${2:0:90}\": $(head -c 300 "$T/err")"; bad=1; }
      out="$(LC_ALL=C sort <<<"$said")"
      if [ -z "$first" ]; then first="$out"; elif [ "$first" != "$out" ]; then echo "FAIL  $1: $i says something else than ${AWKS[0]} in \"${2:0:90}\": $(diff <(echo "$first") <(echo "$out") | head -4)"; bad=1; fi
    done
  done
}
for f in src/tidyhome src/tidy src/tidy-*.sh; do
  text="$(grep -vE '^[[:space:]]*#' "$f")"
  while [[ "$text" = *"awk "* ]]; do
    before="${text%%"awk "*}" text="${text#*"awk "}" how=() names=()
    before="${before##*$'\n'}"
    [[ "$before" != *"# "* ]] || { text="${text#*$'\n'}"; continue; }   # a comment behind a line
    while :; do
      if [[ "$text" =~ ^-F\ ?\'([^\']*)\'\  ]]; then how+=(-F "${BASH_REMATCH[1]}")
      elif [[ "$text" =~ ^-v\ OFS=\'([^\']*)\'\  ]]; then how+=(-v "OFS=${BASH_REMATCH[1]}")
      elif [[ "$text" =~ ^-v\ ([a-z]+)=\"[^\"]*\"\  ]]; then names+=("-v${BASH_REMATCH[1]}")
      else break; fi
      text="${text#"${BASH_REMATCH[0]}"}"
    done
    if [[ "$text" = "'"* ]]; then text="${text#\'}" program="${text%%\'*}" text="${text#*\'}"
    elif [[ "$text" =~ ^\"\$([A-Z]+)\" ]]; then program="${!BASH_REMATCH[1]}"
    elif [[ "$text" =~ ^\"(([^\"\\]|\\.)+)\" ]]; then program="${BASH_REMATCH[1]//\\\$/\$}" program="${program//\\\"/\"}"
    else echo "FAIL  $f: an awk whose program this test does not find: ${text:0:80}"; bad=1; continue; fi
    count=$((count + 1))
    try "$f" "$program" ${how[@]+"${how[@]}"}
  done
done
is "all of them were found" "$([ "$count" -ge 45 ] && echo yes || echo "$count")" yes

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
    touch "$KEPT/good"; echo 7-7 >"$KEPT/started"
    still_works web 7-7 || rc=$?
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

# --- no other verdict falls because a tool has failed: with one that ends with an error, and with one that says nothing and ends well
mkdir -p "$T/mute"; printf '#!/bin/sh\nexit 1\n' >"$T/mute/awk"; chmod +x "$T/mute/awk"
MOVING=(web); SPEC="$T/spec.json" DESK="$T"
echo '{"name": "web", "services": {"web": {"image": "a/web:2"}, "db": {"image": "a/db:1"}}}' >"$SPEC"
printf 'web\ta/web:1\tsha256:old\ta/web:2\tsha256:new\n' >"$KEPT/images"
printf 'web\tno\taa\tweb-web-1\tsha256:old\ndb\tno\tbb\tweb-db-1\tsha256:db\n' >"$KEPT/boxes"
first=$'aa\tweb\told\tran\trunning\ts1\tno\tweb-web-1\tsha256:old\nbb\tdb\t-\tran\trunning\ts1\tno\tweb-db-1\tsha256:db'
now=$'cc\tweb\tnew\tran\trunning\ts2\tno\tweb-web-1\tsha256:new\nbb\tdb\t-\tran\trunning\ts1\tno\tweb-db-1\tsha256:db'
printf '%s\n' "$first" >"$KEPT/data-back"
said() { local rc=0; WHY=""; "$@" >/dev/null 2>&1 || rc=$?; echo "$rc${WHY:+ $WHY}"; }   # COMMAND: its code and the sentence
good=$'box\tweb\truns\t0\taa@1\tmain\nhealth\tweb\thealthy'
eval "true_$(declare -f stands)"
stands() { STAND="$SEEN"; }
verdicts() { # the same questions with any awk, each with an answer that is good and one that is not
  STAND="$first"; is "$1: the new version has never run" "$(said never_ran)" "$2"
  STAND="${now%%$'\n'*}"; STAND="${STAND/$'\tnew\t'/$'\told\t'}"; is "$1: the old containers are not there" "$(said never_ran)" "$3"
  STAND="$first"; is "$1: it is as it was before" "$(said as_before | cut -c1)" "${2%% *}"
  STAND="$now"; is "$1: it is not" "$(said as_before | cut -c1)" "${3%% *}"
  SEEN="$first"; is "$1: its data are not spoilt" "$(said spoilt web | cut -c1)" "${3%% *}"
  SEEN="$now"; is "$1: they are" "$(said spoilt web | cut -c1)" "${2%% *}"
  is "$1: its containers run on" "$(said unbroken "" "$good" "$good" "$good" | cut -c1)" "${2%% *}"
  is "$1: one has stopped" "$(said unbroken "" "$good" "${good/runs/stopped}" "$good" | cut -c1)" "${3%% *}"
}
for i in ${AWKS[@]+"${AWKS[@]}"}; do PATH="$T/$i:$WAS"; verdicts "$i" 0 1; done
for i in silent odd mute; do
  PATH="$T/$i:$WAS"; verdicts "$i awk" "2 $UNCLEAR" "2 $UNCLEAR"
  [ $i = odd ] || is "$i awk: an answer is not judged with it" "$(said works web here "$good" still)" "2 $UNCLEAR"
done
PATH="$WAS"
# is an image still needed? Only a sure no lets it go
use() { ( named="${1:-c/d:1}"; image_id() { echo sha256:it; }; dock() { :; }; described() { echo '[{"Image": "sha256:other"}]'; }; words() { echo "image: $named" | tr ' ' '\n'; }; use_of a/zz:9; echo $?; ) 2>&1; }
is "an image that nobody names" "$(use)" 1; is "one that may be meant" "$(use 'a/$X')" 2
for i in silent odd mute; do PATH="$T/$i:$WAS"; is "$i awk: an image stays" "$(use)" 2; done
PATH="$WAS"
# jq and grep that fail
mkdir -p "$T/no-jq" "$T/no-grep" "$T/no-sed"; for i in jq grep sed; do printf '#!/bin/sh\nexit 2\n' >"$T/no-$i/$i"; chmod +x "$T/no-$i/$i"; done
without() { ( PATH="$T/no-$1:$WAS"; said "${@:2}" ); }   # TOOL COMMAND
described() { echo '[]'; }
is "no container is left over" "$(said leftover web)" 1; is "without jq that is not known" "$(without jq leftover web)" "2 $UNCLEAR"
read_spec() { :; }; mkdir -p "$APPS/web"; : >"$APPS/web/docker-compose.yml"
is "without jq nobody has changed its file" "$(without jq as_kept web)" "1 $UNCLEAR"
WHY="$UNCLEAR"; is "and that is no word about the app" "$(silent; echo $?)" 2
is "without jq it is not known whether it takes in books" "$(own_kind() { echo calibre; }; without jq importing web)" 2
printf 'always\ta/web:3\n' >"$T/state/refused-web"
is "refused" "$(said refused web a/web:3) $(said refused web a/web:4) $(said refused web '')" "0 1 1"; is "without grep it is refused too" "$(without grep refused web a/web:3)" 0
is "and by a person" "$(said failed_here web a/web:3) $(without grep failed_here web a/web:3)" "1 1"
printf 'web\ta/web@sha256:x\n' >"$T/state/old-lines"
is "a digest of the past" "$(said of_the_past web a/web@sha256:x) $(said of_the_past web a/web@sha256:y) $(without grep of_the_past web a/web@sha256:x)" "0 1 0"
is "nobody is steady of whom nothing is known" "$(started() { :; }; TIDYHOME_SECOND_LOOK=0; said steady web)" 1
ill="$good"$'\nown\tromm\tno'; is "without grep what is ill is not in order" "$(without grep in_order "$ill")" "1 the check made for this app does not pass"
# --- a program that has failed is named as that, and never as a fault of the app
for i in cat cut tr stat date find; do mkdir -p "$T/no-$i"; printf '#!/bin/sh\nexit 2\n' >"$T/no-$i/$i"; chmod +x "$T/no-$i/$i"; done
is "what is not so is told" "$(said holds "it is switched off" false '[]' web)" "1 it is switched off"
is "without jq nobody says that it is switched off" "$(without jq holds "it is switched off" true '[]' web)" "1 $UNCLEAR"
is "without jq nobody says that it runs otherwise than its file" "$(own_boxes() { echo '[{"Image": "sha256:old"}]'; }; without jq faithful web)" "1 $UNCLEAR"
is "its disk is the same without tr" "$(without tr disk_of /; PATH="$T/no-tr:$WAS"; disk_of /)" "0"$'\n'"$(disk_of /)"
# shellcheck disable=SC2032  # disk_of calls it by its name, and not through timeout
is "its name has no blank and no line" "$(stat() { echo "ext2/ext3-1a b"; }; disk_of /)" "ext2-ext3-1a-b"
home() { # COMMAND: at_home, with this as "disk_of"
  ( mounts() { :; }; lies() { REAL="$1"; }; eval "disk_of() { $1; }"; printf '1\tcopy\t%s\n' "$T/root/DATA" >"$KEPT/folders"; printf '1\td\text4-1\n' >"$KEPT/places"; mkdir -p "$KEPT/data/1"; said at_home )
}
is "it is on its disk" "$(home 'echo ext4-1')" 0; is "on another one" "$(home 'echo ext4-2' | cut -c1-14)" "1 another disk"; is "or that is not known" "$(home 'return 1')" "1 $UNCLEAR"
stood() { # TOOL: "stands" itself, without that program
  ( in_time() { :; }; own_boxes() { jq -c --arg d "$APPS/web" '[.[] | .Config.Labels["com.docker.compose.project.working_dir"] = $d | .Config.Image = "a/web:1"]' <<<"[$web]"; }
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$(type -P "$1")" >"$T/no-$1/false"; if [ "${2:-}" = fails ]; then own_boxes "" >"$T/boxed"; own_boxes() { printf '%s\n' "$BOXED"; }; BOXED="$(cat "$T/boxed")"; without "$1" true_stands web; else said true_stands web; fi )
}
is "its containers are known" "$(stood cut)" 0
is "without cut nobody finds a new one among them" "$(stood cut fails)" "1 $UNCLEAR"
is "nor does an image count as another without cat" "$(stood cat fails)" "1 $UNCLEAR"
is "without find it is not known whether it takes in books" "$(own_kind() { echo calibre; }; echo '{"services": {"web": {"volumes": [{"type": "bind", "source": "/x", "target": "/cwa-book-ingest"}]}}}' >"$T/books"; SPEC="$T/books"; without find importing web)" 2
is "without cat what is of the past is not known" "$(without cat of_the_past web a/web@sha256:y)" 2
is "the number of its update cannot be read: an app is asked again in the next night" "$(number_of() { return 1; }; look "$web" "$db" "$side")" "not known: $UNCLEAR 2"
is "the number is that of another update: it is not looked at" "$(number_of() { echo 8-8; }; look "$web" "$db" "$side")" 4
is "what cannot be told is a failure, and one that lasts is shown" "$(app_failed() { echo "failed: $2"; }; app_skipped() { echo "skipped: $2"; }; WHY="$UNCLEAR"; stays web; WHY="it is switched off"; stays web)" "failed: $UNCLEAR"$'\n'"skipped: it is switched off"
# the choice of a version: no list of versions, no refused one and no night that failed makes "newest" of an awk that has failed
picked() { # AWK REFUSED [a night's]: what newer_tag says
  ( tags() { echo 1.2.4; }; about() { BUILT=- SAYS=-; }; old_lines() { :; }; refusals() { printf %s "${R:+$R$'\n'}"; }; failed_here() { [ -n "$NIGHTS" ]; }; far_apart() { return 1; }; too_soon() { return 0; }
    app_failed() { echo "failed: $2"; }; app_done() { echo "well: $WHY"; }; R="${2:-}" NIGHTS="${3:-}" UNREACHED=0
    [ -z "$1" ] || PATH="$T/$1:$WAS"
    newer_tag web a/web:1.2.3 sha256:old ) 2>/dev/null
}
is "a newer version is seen" "$(picked "")" "well: a big step waits for a week"
is "with an awk that fails there is no newest version" "$(picked mute)" "failed: $UNCLEAR"
is "nor with a refused one" "$(picked mute 1.2.5)" "failed: $UNCLEAR"
is "nor with one that a night has refused" "$(picked mute 1.2.5 1)" "failed: $UNCLEAR"
printf 'web\ta/web:9\n' >"$T/state/fetched"
is "an image that stays because nobody knows is told" "$(journal() { echo "$1"; }; use_of() { return 2; }; gone() { return 1; }; refused() { return 1; }; unused web)" "web: an image that was fetched for it stays, for something names it or that cannot be told: a/web:9"
# a health check that speaks too late to be waited for: known before anything is copied
boxed() { jq -nc --argjson h "$1" '[{Config: {}}, {Config: {Healthcheck: ({Test: ["CMD", "x"]} + ($h | map_values(if type == "number" then . * 1000000000 else . end)))}}]'; }
for i in '{} 65' '{"Interval":3600} 3635' '{"Interval":3600,"Timeout":10} 3615' '{"Interval":3600,"StartPeriod":60} 40' '{"Interval":3600,"StartPeriod":60,"StartInterval":20} 55' '{"Interval":3600,"StartPeriod":60,"StartInterval":90} 3635' '{"Interval":3600,"StartPeriod":3} 3635' '{"Interval":3600,"Test":["NONE"]} 0'; do
  is "the first word of a health check: ${i% *}" "$(first_check "$(boxed "${i% *}")")" "${i##* }"; done
is "no health check, and none that can be read" "$(first_check '[{"Config":{}}]') $(without jq first_check "$(boxed '{}')")" "0 0"
trial_of() { # EVERY REHEARSAL [SECOND]: "passes" with such a check, and what each rehearsal says
  ( finish_rest() { :; }; nobody_else() { :; }; enough_memory() { :; }; read_spec() { :; }; wipe() { :; }; journal() { :; }; take() { echo take; FOLDERS=x; }
    own_boxes() { boxed "{\"Interval\":$EVERY}"; }; EVERY="$1" FIRST="$2" SECOND="${3:-}"; rehearse() { WHY="$FIRST"; [ $# = 3 ] || WHY="$SECOND"; [ -z "$WHY" ] || return 2; }
    WHY=""; passes web new; echo "$? $UNTRIED $WHY" ) | paste -sd ' ' -
}
is "a check every hour: not tried, nothing copied, and that counts for a week" "$(trial_of 3600 "")" "2 1 $UNCHECKED"
is "every minute: tried" "$(trial_of 60 "")" "take take 0 0 "
is "it never spoke in the rehearsal: that counts for a week too" "$(trial_of 60 "$UNCHECKED")" "take 2 1 $UNCHECKED"
is "nor did that of the new version" "$(trial_of 60 "" "$UNCHECKED")" "take take 2 1 $UNCHECKED"
is "Docker that is silent does not count" "$(trial_of 60 "$SILENT")" "take 2  $SILENT"
# the way back needs no "date"
# shellcheck disable=SC2153  # src/tidy-move.sh sets ASIDE
is "the folder for what is set aside has a name without date" "$(folder_in() { :; }; PATH="$T/no-date:$WAS"; new_aside web; [[ "$ASIDE" =~ /web/20[0-9]{2}-[0-9]{2}-[0-9]{2}-[0-9]{6}$ ]] && echo yes)" yes
is "no mark of the way back asks it" "$(grep -c 'date +' src/tidy-move.sh)" 0
printf '%s-12345\n' 1700000000 >"$KEPT/started"; mkdir -p "$T/aside/data/1"; echo "$T/aside" >"$KEPT/set-aside"
is "nor what is said of it" "$(journal() { echo "$1"; }; keep() { :; }; PATH="$T/no-date:$WAS"; TZ=UTC tell_aside web)" "web: what was written since 2023-11-14 22:13 is in $T/aside, for 30 days"
exit $bad
