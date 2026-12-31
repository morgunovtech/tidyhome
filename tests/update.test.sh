#!/bin/bash
# The updates of apps with a real Docker, on machines in containers: TIDYHOME_TEST=1 bash tests/update.test.sh [GROUP]
# Without a GROUP all of them run at the same time. Needs root, Docker and the internet (once, to make the image of the machine).
# The bench proves itself first: every version of its app is as bad as it is said to be, and a power cut is one.
# Then the parts of the updates are tried on it: "answers" is whether an app works, before and after.
# shellcheck disable=SC2016,SC2030,SC2031  # words of other shells; a group and a check may have a T of their own
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
GROUPS_ALL="answers bad good late power"
[ "${TIDYHOME_TEST:-0}" = 1 ] || { echo "It starts privileged containers. On a Linux you can throw away: TIDYHOME_TEST=1 bash tests/update.test.sh" >&2; exit 1; }
[ "$(id -u)" = 0 ] || { echo "run it as root" >&2; exit 1; }
for i in /etc/tidyhome /var/lib/casaos; do [ ! -e "$i" ] || { echo "$i is there: this is somebody's server" >&2; exit 1; }; done
[ $# = 0 ] || [[ " $GROUPS_ALL " = *" $1 "* ]] || { echo "groups: $GROUPS_ALL" >&2; exit 1; }
# A group that GitHub does not know would never run there.
grep -qF "group: [${GROUPS_ALL// /, }]" .github/workflows/ci.yml || { echo "FAIL  .github/workflows/ci.yml names other groups than $GROUPS_ALL"; exit 1; }
. tests/update/bench.sh

bad=0
# Nothing is never an answer: a machine that is gone or a folder with a wrong name would be equal to the next one.
is() { if [ -n "$3" ] && [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\", not \"$3\""; bad=1; fi; }
differs() { if [ -n "$2" ] && [ -n "$3" ] && [ "$2" != "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\" and before \"$3\""; bad=1; fi; }
restarts() { in_it "$1" docker inspect -f '{{.State.Status}} {{.RestartCount}}' probe; }

group_good() {
  local sum again now i
  cp -R tests/update "$T/files"; again="$(image_tag "$T/files")"
  is "the same files are the same image" "tidyhome-bench:$(cp -R "$T/files" "$T/more" && image_tag "$T/more")" "tidyhome-bench:$again"
  for i in 'echo "#" >>probe/index.cgi' 'mv daemon.json other.json' 'chmod 711 systemctl' ': >new'; do
    now="$(cd "$T/files" && eval "$i" && image_tag .)"; differs "another image after: $i" "$now" "$again"; again="$now"
  done
  differs "another image for another processor" "$(uname() { echo other; }; image_tag "$T/files")" "$again"
  machine a || return 1
  is "Docker of ZimaOS 1.8.1" "$(in_it a docker version -f '{{.Server.Version}} {{.Client.Version}}')" "27.5.1 27.5.1"
  is "compose of ZimaOS 1.8.1" "$(in_it a docker compose version --short 2>/dev/null)" 2.32.4
  is "live-restore, overlay2" "$(in_it a docker info -f '{{.LiveRestoreEnabled}} {{.Driver}}' 2>/dev/null)" "true overlay2"
  is "/root is read-only" "$(in_it a sh -c 'touch /root/x 2>/dev/null && echo written || echo no')" no
  is "find, sed and awk are those of BusyBox" "$(in_it a sh -c 'for i in find sed awk; do $i --help 2>&1 | head -1 | cut -d" " -f1; done | xargs')" "BusyBox BusyBox BusyBox"
  is "the data of Docker lie below /DATA" "$(in_it a sh -c '[ /DATA/.docker/overlay2 -ef /var/lib/docker/overlay2 ] && echo yes')" yes
  is "the files of this worktree" "$(in_it a cat /etc/tidyhome/tidy | cksum)" "$(cksum <src/tidy)"

  in_it a app_at 1.0.0; is "1.0.0 is installed" "$(in_it a version_now)" 1.0.0
  is "with the labels compose gives" "$(in_it a docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}} {{index .Config.Labels "com.docker.compose.project.config_files"}}' probe)" \
    "/var/lib/casaos/apps/probe /var/lib/casaos/apps/probe/docker-compose.yml"
  sum="$(in_it a data_sum)"
  is "the checksum of the data is one" "$(in_it a data_sum)" "$sum"
  is "no folder, no checksum" "$(in_it a data_sum /DATA/nowhere 2>/dev/null || echo "none, $?")" "none, 1"
  is "no machine, no checksum" "$(in_it nobody data_sum 2>/dev/null || echo "none, $?")" "none, 1"
  is "two empty answers are not equal" "$(is x "" "" | cut -c1-4) $(differs x 1 "" | cut -c1-4) $(differs x "" 1 | cut -c1-4)" "FAIL FAIL FAIL"
  is "a limit of the step itself is no hang" "$(in_it a timeout 1 sleep 9 2>&1; echo "$?") $(ls "$T/hung" 2>/dev/null)" "124 "
  is "a step that hangs fails the run" "$(T="$T/files" STEP=1; in_it a sleep 3 2>&1; ls "$T/hung")" "FAIL  no end in 1 seconds: a sleep 3"$'\n'"$T/files/hung"
  in_it a docker restart probe >/dev/null; in_it a app_at 1.0.0
  is "after a restart it works" "$(in_it a version_now)" 1.0.0
  is "a restart changes no data" "$(in_it a data_sum)" "$sum"
  is "a whole copy has the same checksum" "$(in_it a sh -c 'cp -a /DATA/AppData/probe/data /DATA/copy && bash /bench/inside.sh data_sum /DATA/copy')" "$sum"
  # One time for all files after each change, or the time alone would tell of it. The last one is about the time.
  local even='find . -exec touch -h -d @1700000000 {} +'
  again="$(in_it a sh -c "cd /DATA/copy/files && $even && bash /bench/inside.sh data_sum /DATA/copy")"
  for i in 'true' 'chmod 601 ./-rf' 'chown 1000:1002 large' 'chown -h 1000:1003 link' 'mv nothing something' 'mv broken* "$(printf "broken \\376 letter")"' \
    'printf X | dd of=large bs=1 seek=2000000 conv=notrunc 2>/dev/null' 'ln -sfn /elsewhere link' 'rmdir empty' 'cp -p twin t && mv t twin' \
    'python3 -c "import os; os.setxattr(\"something\", \"user.note\", b\"lost\")"' "$even && touch -d @1700000001 large; true"; do
    now="$(in_it a sh -c "cd /DATA/copy/files && $i && { [ '${i%% *}' = find ] || $even; } && bash /bench/inside.sh data_sum /DATA/copy")"
    if [ "$i" = true ]; then is "the checksum is the same when nothing changed" "$now" "$again"; else differs "the checksum sees: ${i#"$even && "}" "$now" "$again"; fi
    again="$now"
  done

  in_it a app_at 1.1.0; is "1.1.0 works" "$(in_it a version_now)" 1.1.0
  differs "and has changed the data" "$(in_it a data_sum)" "$sum"
  is "a column and a row" "$(in_it a sqlite3 /DATA/AppData/probe/data/probe.db "SELECT count(*), max(since) FROM things")" "1002|1.1.0"
  in_it a app_at 1.0.0; is "1.0.0 does not work with those data" "$(in_it a page_code)" 500
  in_it a app_at 2.0.0; is "2.0.0 works" "$(in_it a version_now)" 2.0.0

  machine b || return 1
  in_it b app_at latest; is "latest is 1.0.0 at first" "$(in_it b version_now)" 1.0.0
  now="$(in_it b docker image inspect -f '{{index .RepoDigests 0}}' 127.0.0.1:5000/probe:latest)"
  in_it b latest_is 1.1.0
  is "latest moves in the registry only" "$(in_it b docker image inspect -f '{{index .RepoDigests 0}}' 127.0.0.1:5000/probe:latest)" "$now"
  differs "the registry names another digest" "$(in_it b sh -c 'curl -fsSI -H "Accept: application/vnd.docker.distribution.manifest.v2+json" http://127.0.0.1:5000/v2/probe/manifests/latest | tr -d "\r" | sed -n "s/^Docker-Content-Digest: //Ip"')" "${now#*@}"
  in_it b docker pull -q 127.0.0.1:5000/probe:latest >/dev/null; in_it b app_at latest
  is "fetched anew it is 1.1.0" "$(in_it b version_now)" 1.1.0
}

# A version in place on good data of 1.0.0, and on a copy of them as in a rehearsal: a network with no way out, no published port.
good_data() { # NAME: 1.0.0 with its data, and these set aside in /DATA/good
  in_it "$1" app_at 1.0.0; in_it "$1" docker rm -f probe >/dev/null
  in_it "$1" cp -a /DATA/AppData/probe/data /DATA/good; in_it "$1" docker network create --internal inside >/dev/null
}
in_place() { # NAME VERSION
  in_it "$1" sh -c 'docker rm -f probe 2>/dev/null; rm -rf /DATA/AppData/probe/data && cp -a /DATA/good /DATA/AppData/probe/data' >/dev/null
  in_it "$1" app_at "$2"
}
on_copy() { # NAME VERSION: returns when it answers or has ended
  in_it "$1" sh -c 'docker rm -f try 2>/dev/null; rm -rf /DATA/copy && cp -a /DATA/good /DATA/copy' >/dev/null
  in_it "$1" docker run -d --name try --network inside -v /DATA/copy:/data "127.0.0.1:5000/probe:$2" >/dev/null 2>&1
  for _ in {1..50}; do [ "$(copy_code "$1")" = 000 ] && [ "$(state "$1" try)" = "running 0 0" ] || return 0; sleep 0.2; done
}
copy_code() { # NAME
  local at; at="$(in_it "$1" docker inspect -f '{{.NetworkSettings.Networks.inside.IPAddress}}' try)"
  if [ -n "$at" ]; then in_it "$1" page_code "$at"; else echo 000; fi
}
state() { in_it "$1" docker inspect -f '{{.State.Status}} {{.State.ExitCode}} {{.RestartCount}}' "$2"; }   # NAME CONTAINER
last_word() { in_it "$1" sh -c "docker logs $2 2>&1 | tail -1"; }

group_bad() {
  local sum at i v copy place says
  machine a || return 1
  good_data a; sum="$(in_it a data_sum /DATA/good)"
  is "the good data" "$(in_it a data_says /DATA/good)" "whole, step 1"

  on_copy a 1.2.0; is "1.2.0 on a copy ends at once with an error" "$(state a try), $(last_word a try)" "exited 1 0, probe 1.2.0 cannot start"
  is "and leaves the copy as it was" "$(in_it a data_sum /DATA/copy)" "$sum"
  if in_place a 1.2.0; then at=answers; else at="no answer"; fi
  is "1.2.0 in place gives no answer" "$at $(in_it a page_code)" "no answer 000"
  is "because it ends, and Docker starts it again and again" "$([ "$(in_it a docker inspect -f '{{.RestartCount}}' probe)" -gt 0 ] && last_word a probe)" "probe 1.2.0 cannot start"
  is "and leaves the data as they were" "$(in_it a data_sum)" "$sum"

  for i in "1.4.0 500 500 whole, step 2" "1.5.0 500 500 spoilt" "1.6.0 200 500 whole, step 2"; do
    read -r v copy place says <<<"$i"
    on_copy a "$v"; is "$v on a copy runs and answers $copy" "$(copy_code a) $(state a try)" "$copy running 0 0"
    is "$v on a copy: its database" "$(in_it a data_says /DATA/copy)" "$says"
    in_place a "$v"; is "$v in place runs and answers $place" "$(in_it a page_code) $(state a probe)" "$place running 0 0"
    is "$v in place: its database" "$(in_it a data_says)" "$says"
    in_it a app_at 1.1.0; at=200; [ "$says" != spoilt ] || at=500
    is "1.1.0 after $v answers $at" "$(in_it a page_code)" "$at"
  done
  is "none of them has touched the data set aside" "$(in_it a data_sum /DATA/good)" "$sum"
}

group_late() {
  local i ran began
  machine a || return 1
  good_data a
  on_copy a 1.3.0; is "1.3.0 on a copy works at first" "$(copy_code a) $(state a try)" "200 running 0 0"
  in_place a 1.3.0; is "1.3.0 in place works at first" "$(in_it a version_now) $(state a probe)" "1.3.0 running 0 0"
  began="$(in_it a docker inspect -f '{{.State.StartedAt}}' probe)"
  for _ in {1..60}; do [[ "$(restarts a)" = *" 0" ]] || break; sleep 1; done
  is "in place Docker has started it again" "$(restarts a | cut -d' ' -f2)" 1
  is "the copy has ended with an error" "$(state a try), $(last_word a try)" "exited 1 0, probe 1.3.0 ends"
  for i in "try $(in_it a docker inspect -f '{{.State.StartedAt}}' try)" "probe $began"; do
    ran=$((($(date -d "$(in_it a docker inspect -f '{{.State.FinishedAt}}' "${i%% *}")" +%s%3N) - $(date -d "${i#* }" +%s%3N)) / 1000))
    is "after 40 seconds ($ran): ${i%% *}" "$([ "$ran" -ge 40 ] && [ "$ran" -le 44 ] && echo yes)" yes
  done
  is "its database is good" "$(in_it a data_says) | $(in_it a data_says /DATA/copy)" "whole, step 2 | whole, step 2"
}

# What src/tidy-apps.sh says of the app of the bench, in place and in a rehearsal, against the real Docker of ZimaOS.
asks() { # NAME SECOND-LOOK COMMAND…: a function of the night service, in the machine. "verdict" is "works" with its reason in words
  in_it "$1" env TIDYHOME_LOCK=/run/asks TIDYHOME_PATIENCE=8 TIDYHOME_SECOND_LOOK="$2" bash -c '. /etc/tidyhome/tidy; . /etc/tidyhome/tidy-registry.sh; . /etc/tidyhome/tidy-apps.sh
    verdict() { if works probe "$1" "$(cat "/run/old.$1")" ${2+"$2"}; then echo works; else echo "$WHY"; fi; }
    "$@"' _ "${@:3}"
}
rehearsed() { # NAME VERSION [MORE]: this version on a fresh copy of the good data, as a rehearsal has it. MORE: something else for its service
  in_it "$1" sh -c 'export DOCKER_CONFIG=/run/asks-docker; cat >/run/try.json <<X
{"name": "tidyhome-try", "networks": {"default": {"internal": true}}, "services": {"probe": {"image": "127.0.0.1:5000/probe:$1", "restart": "no",
 "volumes": [{"type": "bind", "source": "/DATA/copy", "target": "/data"}] $2}}}
X
    docker compose -f /run/try.json down -v -t 0; rm -rf /DATA/copy; cp -a /DATA/good /DATA/copy; docker compose -f /run/try.json up -d --quiet-pull' _ "$2" "${3:-}" >/dev/null 2>&1
}
group_answers() {
  local page=$'health\tprobe\tnone\npage\tprobe\t8080\thttp\t200\t=\t=probe\n' i v want began
  local fell="one of its containers has stopped or was started again" differs="it does not answer as it did before"
  machine a && machine b || return 1
  for i in a b; do
    good_data "$i"; in_place "$i" 1.0.0; rehearsed "$i" 1.0.0
    asks "$i" 2 eval 'settled_answer probe try >/run/old.try; settled_answer probe here "$(cat /run/old.try)" >/run/old.here'
    is "$i: 1.0.0 on a copy, its lasting answer" "$(in_it "$i" grep -v ^box /run/old.try)" "${page%$'\n'}"
    is "$i: 1.0.0 in place" "$(in_it "$i" grep -v ^box /run/old.here)" "${page%$'\n'}"
  done
  is "each is asked in its own container" "$(in_it a sh -c 'cat /run/old.try /run/old.here | grep -c "^box.probe.runs.0"; cut -f5 /run/old.try /run/old.here | grep @ | sort -u | wc -l' | xargs)" "2 2"
  # 1.3.0 ends after 40 seconds. Whoever looks once believes it; the second look must come later than that.
  rehearsed b 1.3.0; in_place b 1.3.0
  asks b 45 verdict try >"$T/late.try" & asks b 45 verdict here >"$T/late.here" &

  for i in "1.1.0 works" "1.6.0 works" "1.2.0 $fell" "1.4.0 $differs" "1.5.0 $differs"; do
    v="${i%% *}" want="${i#* }"; rehearsed a "$v"; began=$SECONDS
    is "$v on a copy" "$(asks a 2 verdict try)" "$want"
    [ "$v" != 1.2.0 ] || is "nobody waits for one that has ended" "$([ $((SECONDS - began)) -le 5 ] && echo yes)" yes
  done
  for i in "1.1.0 works" "1.6.0 $differs" "1.2.0 $fell"; do
    v="${i%% *}" want="${i#* }"; in_place a "$v"; is "$v in place" "$(asks a 2 verdict here)" "$want"
  done
  in_place a 1.1.0
  in_it a docker kill -s KILL "$(in_it a docker inspect -f '{{.Id}}' probe)" >/dev/null; in_it a docker start probe >/dev/null; sleep 1
  is "started by hand after a kill" "$(asks a 2 verdict here)" works
  in_it a sh -c 'kill -9 "$(docker inspect -f "{{.State.Pid}}" probe)"'; for _ in {1..50}; do [ "$(restarts a)" = "running 1" ] && break; sleep 0.1; done
  is "Docker had to start it again" "$(asks a 2 verdict here) | $(asks a 2 verdict here still)" "$fell | works"
  in_it a docker pause probe >/dev/null; is "paused it does not run" "$(asks a 2 verdict here still)" "$fell"; in_it a docker unpause probe >/dev/null

  rehearsed a 1.0.0 ', "healthcheck": {"test": ["CMD", "true"], "interval": "1s"}'
  is "a health check that passes" "$(asks a 2 settled_answer probe try | grep ^health)" $'health\tprobe\thealthy'
  rehearsed a 1.0.0 ', "healthcheck": {"test": ["CMD", "false"], "interval": "1s", "retries": 1}'
  is "one that fails, with a page that is right" "$(asks a 2 verdict try) | $(asks a 2 settled_answer probe try)" "$differs | why"$'\t'"its own health check does not pass"
  rehearsed a 1.0.0 ', "command": ["sleep", "100"]'
  is "nothing to check it by" "$(asks a 2 settled_answer probe try)" "why"$'\t'"there is nothing to check it by"

  # On the network of the server the registry of the machine is in the same list of ports.
  in_it a sh -c 'docker rm -f probe; cd /var/lib/casaos/apps/probe && sed -i -e "/^    networks:/,/^    restart:/{/restart:/!d}" -e "s/^    hostname: probe/    network_mode: host/" docker-compose.yml && DOCKER_CONFIG=/run/asks-docker docker compose up -d' >/dev/null 2>&1
  is "the app is on the network of the server" "$(in_it a docker inspect -f '{{.HostConfig.NetworkMode}} {{.State.Status}}' probe)" "host running"
  is "there nothing is asked without the rehearsal" "$(asks a 2 answer probe here | grep -v ^box)" $'health\tprobe\tnone'
  is "and with it the ports of the app alone" "$(asks a 2 eval 'settled_answer probe here "$(cat /run/old.try)"' | grep -v ^box)" "${page%$'\n'}"
  wait
  is "1.3.0 on a copy" "$(cat "$T/late.try")" "$fell"; is "1.3.0 in place" "$(cat "$T/late.here")" "$fell"
}

group_power() {
  local sum id began cut
  machine a || return 1
  in_it a app_at 1.0.0; sum="$(in_it a data_sum)"
  id="$(in_it a docker inspect -f '{{.Id}}' probe)" began="$(in_it a docker inspect -f '{{.State.StartedAt}}' probe)"
  in_it a docker run -d --name alone 127.0.0.1:5000/probe:1.0.0 >/dev/null 2>&1   # nobody asked Docker to start it again
  # A command in the middle of its work, with something to tidy up at the end.
  in_it a bash -c 'trap "echo tidy >/DATA/end" EXIT; echo here >/DATA/middle; sync; sleep 60 & wait; echo done >/DATA/done' & cut=$!
  for _ in {1..50}; do in_it a test -e /DATA/middle && break; sleep 0.1; done
  power_cut a || return 1
  wait "$cut"; is "what was running is cut off" "$?" 137
  is "it could neither go on nor tidy up" "$(in_it a sh -c 'cd /DATA; ls -d middle end done 2>/dev/null')" middle
  is "the app comes back by itself, the same container" "$(in_it a docker inspect -f '{{.Id}} {{.State.Running}}' probe)" "$id true"
  differs "started anew" "$(in_it a docker inspect -f '{{.State.StartedAt}}' probe)" "$began"
  for _ in {1..50}; do [ "$(in_it a page_code)" = 000 ] || break; sleep 0.2; done
  is "it works" "$(in_it a version_now)" 1.0.0
  is "with its data" "$(in_it a data_sum)" "$sum"
  is "a container without a restart policy stays off" "$(in_it a docker inspect -f '{{.State.Running}}' alone)" false
  is "the registry is back" "$(in_it a docker pull -q 127.0.0.1:5000/probe:2.0.0)" 127.0.0.1:5000/probe:2.0.0
  gone a; is "a machine that is gone leaves nothing" "$(docker ps -aq --filter "name=$(box a)" | wc -l)" 0
}

T="$(mktemp -d)" || exit 1
trap 'jobs -p | xargs -r kill 2>/dev/null; wait; bench_close; rm -rf "$T"' EXIT
trap 'exit 130' INT TERM
bench_open || { echo "FAIL  the image of the machine could not be made"; exit 1; }
echo "      the machine is ready after $SECONDS s"
one() { # GROUP
  local GROUP="$1" from=$SECONDS
  "group_$1" || { echo "FAIL  $1: a machine did not start"; bad=1; }
  echo "      $1: $((SECONDS - from)) s"
  return $bad
}
rc=0
# shellcheck disable=SC2086 # one name per word
for i in ${1:-$GROUPS_ALL}; do
  while [ "$(jobs -rp | wc -l)" -ge "$(nproc)" ]; do wait -n; done
  { one "$i"; echo $? >"$T/$i.rc"; } >"$T/$i" 2>&1 &
done
wait
# shellcheck disable=SC2086
for i in ${1:-$GROUPS_ALL}; do cat "$T/$i"; [ "$(cat "$T/$i.rc")" = 0 ] || rc=1; done
[ ! -e "$T/hung" ] || { echo "FAIL  a step did not end, see above"; rc=1; }
exit $rc
