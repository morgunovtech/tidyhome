#!/bin/bash
# The updates of apps with a real Docker, on machines in containers: TIDYHOME_TEST=1 bash tests/update.test.sh [GROUP]
# Without a GROUP all of them run at the same time. Needs root, Docker and the internet (once, to make the image of the machine).
# The bench proves itself first: every version of its app is as bad as it is said to be, and a power cut is one.
# Then the parts of the updates are tried on it: "answers" is whether an app works, before and after.
# shellcheck disable=SC2016,SC2030,SC2031  # words of other shells; a group and a check may have a T of their own
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
GROUPS_ALL="answers bad choose copy cut dates fall good hands images latest late needed night parts person power spoil trial wall whole"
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
  is "five programs are those of BusyBox" "$(in_it a sh -c 'for i in find sed awk cmp ionice; do $i --help 2>&1 | head -1 | cut -d" " -f1; done | sort | uniq -c | xargs')" "5 BusyBox"
  is "jq is that of ZimaOS, without regular expressions" "$(in_it a bash -c 'jq --version; jq -n "\"a\" | test(\"a\")" >/dev/null 2>&1 || echo none' | tr '\n' ' ')" "jq-1.8.1 none "
  is "what ZimaOS has not is hidden, but for the words of a test" "$(in_it a bash -c 'for i in $(grep -v "^#" /bench/not-on-zimaos); do type -P $i; done; echo end'), $(in_it a sh -c 'command -v xargs')" "end, /bench/extra/xargs"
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
  # Docker up to 28.0 adds words of its own when it is ended: "context canceled".
  is "a step that hangs fails the run" "$(T="$T/files"; export STEP=1; in_it a sleep 3 2>&1 | grep -vx "context canceled"; ls "$T/hung")" "FAIL  no end in 1 seconds: a sleep 3"$'\n'"$T/files/hung"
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
asks() { # NAME SECOND-LOOK COMMAND…: a function of the night service, in the machine. "verdict" is "works" with its reason in words.
  # WAIT: so many seconds may pass until the first good answer. START: so many in which it may end as often as it likes, else as many as in a real night
  in_it "$1" env TIDYHOME_LOCK=/run/asks TIDYHOME_PATIENCE="${WAIT:-8}" TIDYHOME_STARTING="${START:-}" TIDYHOME_SECOND_LOOK="$2" bash -c '. /etc/tidyhome/tidy; . /etc/tidyhome/tidy-registry.sh; . /etc/tidyhome/tidy-apps.sh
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
needs_database() { # NAME SECONDS [SILENT]: 1.1.0 in place, which ends at once until its database is there, so many seconds from now, and then
  # says nothing for SILENT seconds. No health check
  in_place "$1" 1.1.0
  in_it "$1" sh -c 'docker rm -f probe; cd /var/lib/casaos/apps/probe && sed -i "s|^    command: .*|    command: [sh, -c, \"[ \$\$(date +%s) -ge $(($(date +%s) + $1)) ] \|\| exit 1; sleep $2; exec sh /run.sh\"]|" docker-compose.yml &&
    DOCKER_CONFIG=/run/asks-docker docker compose up -d' _ "$2" "${3:-0}" >/dev/null 2>&1
}
ill() { in_it "$1" sh -c 'docker inspect -f "{{.State.Health.Status}}" "$(docker ps -q --filter name=tidyhome-try-db)"'; }   # NAME: what Docker says of the database in the rehearsal
group_answers() {
  local page=$'health\tprobe\tnone\npage\tprobe\t8080\thttp\t200\t=\t=probe\n' i v want began
  local fell="one of its containers has stopped or was started again" differs="it does not answer as it did before" unknown="there is no way to tell whether it works"
  machine a && machine b || return 1
  for i in a b; do
    good_data "$i"; in_place "$i" 1.0.0; rehearsed "$i" 1.0.0
    asks "$i" 2 eval 'settled_answer probe try >/run/old.try; settled_answer probe here "$(cat /run/old.try)" >/run/old.here'
    is "$i: 1.0.0 on a copy, its lasting answer" "$(in_it "$i" grep -v ^box /run/old.try)" "${page%$'\n'}"
    is "$i: 1.0.0 in place" "$(in_it "$i" grep -v ^box /run/old.here)" "${page%$'\n'}"
  done
  is "each is asked in its own container" "$(in_it a sh -c 'cat /run/old.try /run/old.here | grep -c "^box.probe.runs.0"; cut -f5 /run/old.try /run/old.here | grep @ | sort -u | wc -l' | xargs)" "2 2"
  # On a machine of its own, for it takes two minutes: the database of this one never comes.
  machine c || return 1
  good_data c; in_it c sh -c 'printf "%s\n" "$1" >/run/old.here' _ "$(in_it a cat /run/old.here)"; needs_database c 1000
  { began=$SECONDS; WAIT=200 asks c 2 verdict here; echo $((SECONDS - began)); } >"$T/never" &
  # Another one ends more than five times, and then works on its data in silence until long after these two minutes.
  machine d || return 1
  good_data d; in_it d sh -c 'printf "%s\n" "$1" >/run/old.here' _ "$(in_it a cat /run/old.here)"; needs_database d 12 135
  { WAIT=200 asks d 2 verdict here; restarts d; } >"$T/silent" &
  # The database of the last one is ready when Docker has just begun its longest wait: only after 103 seconds it starts the app again.
  machine e || return 1
  good_data e; in_it e sh -c 'printf "%s\n" "$1" >/run/old.here' _ "$(in_it a cat /run/old.here)"; needs_database e 60
  { WAIT=200 asks e 2 verdict here; restarts e; } >"$T/longest" &
  # 1.3.0 ends after 40 seconds. Whoever looks once believes it; the second look must come later than that.
  rehearsed b 1.3.0; in_place b 1.3.0
  asks b 45 verdict try >"$T/late.try" & asks b 45 verdict here >"$T/late.here" &

  for i in "1.1.0 works" "1.6.0 works" "1.2.0 $fell" "1.4.0 $differs" "1.5.0 $differs"; do
    v="${i%% *}" want="${i#* }"; rehearsed a "$v"; began=$SECONDS
    is "$v on a copy" "$(asks a 2 verdict try)" "$want"
    [ "$v" != 1.2.0 ] || is "nobody waits for one that has ended" "$([ $((SECONDS - began)) -le 5 ] && echo yes)" yes
  done
  for i in "1.1.0 works" "1.6.0 $differs" "1.2.0 $fell"; do
    v="${i%% *}" want="${i#* }"; in_place a "$v"; [ "$v" != 1.2.0 ] || local WAIT=40 START=5
    is "$v in place" "$(asks a 2 verdict here)" "$want"
  done
  unset WAIT START; in_place a 1.1.0
  in_it a docker kill -s KILL "$(in_it a docker inspect -f '{{.Id}}' probe)" >/dev/null; in_it a docker start probe >/dev/null; sleep 1
  is "started by hand after a kill" "$(asks a 2 verdict here)" works
  in_it a sh -c 'kill -9 "$(docker inspect -f "{{.State.Pid}}" probe)"'; for _ in {1..50}; do [ "$(restarts a)" = "running 1" ] && break; sleep 0.1; done
  is "Docker had to start it again before it answered" "$(asks a 2 verdict here) | $(asks a 2 verdict here still)" "works | works"
  asks a 5 verdict here >"$T/killed" & i=$!; sleep 3; in_it a sh -c 'kill -9 "$(docker inspect -f "{{.State.Pid}}" probe)"'; wait "$i"
  is "and after it" "$(cat "$T/killed")" "$fell"
  # An app ends when its database is not ready yet, and Docker starts it again, more than five times in ten seconds.
  needs_database a 20; is "its database needs 20 seconds" "$(WAIT=60 asks a 2 verdict here)" works
  is "and until then it had ended more than five times" "$([[ "$(restarts a)" =~ ^running\ ([0-9]+)$ ]] && [ "${BASH_REMATCH[1]}" -gt 5 ] && echo yes)" yes
  in_place a 1.1.0
  in_it a docker pause probe >/dev/null; is "paused it does not run" "$(asks a 2 verdict here still)" "$fell"; in_it a docker unpause probe >/dev/null

  rehearsed a 1.0.0 ', "healthcheck": {"test": ["CMD", "true"], "interval": "1s"}'
  is "a health check that passes" "$(asks a 2 settled_answer probe try | grep ^health)" $'health\tprobe\thealthy'
  rehearsed a 1.0.0 ', "healthcheck": {"test": ["CMD", "false"], "interval": "1s", "retries": 1}'
  is "one that fails, with a page that is right" "$(asks a 2 verdict try) | $(asks a 2 settled_answer probe try)" "$differs | why"$'\t'"its own health check does not pass"
  rehearsed a 1.0.0 ', "command": ["sleep", "100"]'
  is "no way to tell" "$(asks a 2 settled_answer probe try)" "why"$'\t'"$unknown"
  # A sound database stands beside it: that one is no proof, and its health is compared all the same.
  local db='}, "db": {"image": "127.0.0.1:5000/probe:1.0.0", "command": ["sleep", "1000"], "healthcheck": {"test": ["CMD", "true"], "interval": "1s"}'
  rehearsed a 1.4.0 "$db"; is "an app with an error beside a sound database" "$(asks a 2 settled_answer probe try) | $(asks a 2 verdict try)" "why"$'\t'"$unknown | $differs"
  rehearsed a 1.0.0 "$db"; is "a sound one beside it" "$(asks a 2 settled_answer probe try | grep -v ^box)" $'health\tdb\thealthy\n'"${page%$'\n'}"

  # After a pause, as the copying makes one, Docker calls a container unhealthy until its next check, though the last one has passed.
  rehearsed a 1.0.0 "${db/1s/20s}"; for _ in {1..40}; do [ "$(ill a)" != healthy ] || break; sleep 1; done
  in_it a sh -c 'docker pause $1 && docker unpause $1' _ "$(in_it a docker ps -q --filter name=tidyhome-try-db)" >/dev/null
  is "a database that was paused is ill for Docker" "$(ill a)" unhealthy; is "and its next check is waited for" "$(WAIT=4 asks a 2 verdict try) $(ill a)" "works healthy"
  in_it a sh -c 'docker restart -t 0 $1' _ "$(in_it a docker ps -q --filter name=tidyhome-try-db)" >/dev/null
  is "after a start as well" "$(ill a) $(WAIT=4 asks a 2 verdict try) $(ill a)" "starting works healthy"

  # On the network of the server the registry of the machine is in the same list of ports.
  in_it a sh -c 'docker rm -f probe; cd /var/lib/casaos/apps/probe && sed -i -e "/^    networks:/,/^    restart:/{/restart:/!d}" -e "s/^    hostname: probe/    network_mode: host/" docker-compose.yml && DOCKER_CONFIG=/run/asks-docker docker compose up -d' >/dev/null 2>&1
  is "the app is on the network of the server" "$(in_it a docker inspect -f '{{.HostConfig.NetworkMode}} {{.State.Status}}' probe)" "host running"
  is "there nothing is asked without the rehearsal" "$(asks a 2 answer probe here | grep -v ^box)" $'health\tprobe\tnone'
  is "and with it the ports of the app alone" "$(asks a 2 eval 'settled_answer probe here "$(cat /run/old.try)"' | grep -v ^box)" "${page%$'\n'}"
  wait
  { read -r v; read -r i; } <"$T/never"; is "a database that never comes" "$v" "$fell"
  is "that is known soon after two minutes ($i s)" "$([ "$i" -ge 118 ] && [ "$i" -le 160 ] && echo yes)" yes
  { read -r v; read -r i; } <"$T/silent"; is "one that is silent for 135 seconds after its starts" "$v" works
  is "it had ended five times at least ($i)" "$([[ "$i" =~ ^running\ ([0-9]+)$ ]] && [ "${BASH_REMATCH[1]}" -ge 5 ] && echo yes)" yes
  { read -r v; read -r i; } <"$T/longest"; is "one that Docker lets wait longest ($i)" "$v" works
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

night() { # NAME COMMAND…: Bash in the machine with all of the night service; its answer in words is "yes" or WHY. A second look comes after 2 s
  in_it "$1" env TIDYHOME_PATIENCE=12 TIDYHOME_SECOND_LOOK="${LATER:-2}" bash -c 'for i in tidy tidy-registry.sh tidy-apps.sh tidy-update.sh tidy-choose.sh; do . /etc/tidyhome/$i; done
    COPIES=${COPIES:-/DATA/.tidyhome}; before() { eval "$(declare -f "$1" | sed "1s/.*/real_$1 ()/")"; }   # so that a test can do something just before
    said() { if "$@"; then echo yes; else echo "$?: $WHY"; fi; }; T=$COPIES/try; new() { next_images probe "$IMAGE:$1"; }; IMAGE=127.0.0.1:5000/probe
    '"$2"
}
on_screen() { in_it "$1" bash -c '. /etc/tidyhome/tidyhome; last_night; grep -o "\"moving\":[^,]*" <<<"$night" || echo nothing'; }   # NAME: which app the screen calls updated now
nothing_left() { # NAME: no rehearsal, no wall, no copy, no password, nothing paused
  in_it "$1" sh -c 'docker ps -aq --filter label=com.docker.compose.project=tidyhome-try; docker network ls -q --filter name=tidyhome-try; docker ps -q --filter status=paused
    docker volume ls -q; iptables -S | grep tidyhome; ip6tables -S | grep tidyhome; ls -d /DATA/.tidyhome/* /run/tidyhome-tidy.lock-apps/.try.json /etc/tidyhome/state/frozen 2>/dev/null; true' | grep . || echo nothing
}
all_get() { # NAME SIGNAL: every process of a night there, as systemd does it
  in_it "$1" sh -c 'for i in /proc/[0-9]*; do ! tr "\0" "\n" <$i/environ 2>/dev/null | grep -q ^TIDYHOME_SECOND_LOOK= || echo ${i#/proc/}; done | xargs kill -'"$2" 2>/dev/null
}
same_app() { in_it "$1" docker inspect -f '{{.Id}} {{.State.StartedAt}} {{.RestartCount}} {{.State.Status}}' probe; }   # NAME
watched() { # NAME: asks the app every half a second until /run/enough is there -> the longest time without an answer, in ms
  in_it "$1" python3 -c 'import os, time, urllib.request
last = time.time(); worst = 0
while not os.path.exists("/run/enough"):
    try: urllib.request.urlopen("http://127.0.0.1:8080/", timeout=30).read()
    except Exception: pass
    else: now = time.time(); worst = max(worst, now - last); last = now
    time.sleep(0.5)
print(int(max(worst, time.time() - last) * 1000))'
}

# --- the copy of the data
group_copy() {
  local sum app i
  machine c || return 1
  in_it c app_at 1.0.0; sum="$(in_it c data_sum)" app="$(same_app c)"
  # What the common checksum cannot see: times to the nanosecond, and a file with a hole. An ACL is written down as an attribute.
  in_it c python3 -c 'import os, struct
os.chdir("/DATA/AppData/probe/data/files"); f = open("hole", "wb"); f.seek(200000000); f.write(b"x"); f.close()
e = lambda t, p, i: struct.pack("<HHI", t, p, i); n = 0xffffffff
os.setxattr("nothing", "system.posix_acl_access", struct.pack("<I", 2) + e(1, 6, n) + e(2, 4, 1234) + e(4, 4, n) + e(16, 4, n) + e(32, 0, n))'
  sum="$(in_it c data_sum)"
  is "a copy" "$(night c 'said take probe $T; echo "$FOLDERS"; ls $T')" $'yes\n1\tcopy\t/DATA/AppData/probe/data\ndata\nfolders\nwhole'
  is "the same bytes, names, owners, rights, attributes" "$(in_it c data_sum /DATA/.tidyhome/try/data/1)" "$sum"
  is "the same times to the nanosecond, files under two names" "$(in_it c sh -c 'cd /DATA/.tidyhome/try/data/1 && busybox find . | sort | tr "\n" "\0" | xargs -0 stat -c "%n %y %h %i" | awk "{ \$NF = \"\"; print }"' 2>/dev/null | md5sum)" \
    "$(in_it c sh -c 'cd /DATA/AppData/probe/data && busybox find . | sort | tr "\n" "\0" | xargs -0 stat -c "%n %y %h %i" | awk "{ \$NF = \"\"; print }"' 2>/dev/null | md5sum)"
  is "the hole takes no room" "$(in_it c sh -c '[ $(du -k /DATA/.tidyhome/try/data/1/files/hole | cut -f1) -lt 1000 ] && echo none')" none
  is "the app was neither stopped nor left paused" "$(same_app c)" "$app"
  is "the folder is of root alone" "$(in_it c stat -c '%u %a' /DATA/.tidyhome)" "0 700"
  # Somebody wrote to the copy and gave the file its old size and time: the fresh pass finds it all the same.
  is "a copy that was written to is made whole again" "$(night c 'f=$T/data/1/files/large; touch -r $f /run/t; printf y | dd of=$f conv=notrunc 2>/dev/null; touch -r /run/t $f; echo more >$T/data/1/more; mkdir $T/data/9; rm $T/whole; said take probe $T; ls $T/data')" $'yes\n1'
  is "to the byte" "$(in_it c data_sum /DATA/.tidyhome/try/data/1)" "$sum"
  is "a change of the same length in the same second" "$(night c 'f=/DATA/AppData/probe/data/x; echo 1 >$f; touch -d "2026-01-01 00:00:00.1" $f; take probe $T; echo 2 >$f; touch -d "2026-01-01 00:00:00.2" $f; said take probe $T; cat $T/data/1/x')" $'yes\n2'
  in_it c sh -c 'cd /DATA/AppData/probe/data; rm x; touch -r files .'; sum="$(in_it c data_sum)"

  is "less room than needed: not begun" "$(night c 'wipe $T; SPARE=$((1 << 40)); said take probe $T; ls -A $COPIES')" "1: there is not enough free room for a copy of its data"
  # A disk that is full in the middle: rsync is held back until somebody else has filled it.
  in_it c sh -c 'mkdir -p /small /opt/bin; mount -t tmpfs -o size=30m none /small; printf "%s\n" "#!/bin/sh" "[ \"\$1\" = --version ] || dd if=/dev/zero of=/small/other bs=1M count=28 2>/dev/null" "exec /usr/bin/rsync \"\$@\"" >/opt/bin/rsync; chmod 755 /opt/bin/rsync'
  is "the disk is full in the middle" "$(night c 'PATH=/opt/bin:$PATH COPIES=/small/.tidyhome SPARE=0; said take probe $COPIES/try; ls -A $COPIES; ls /small')" $'1: there is not enough free room for a copy of its data\nother'
  is "the app works on" "$(same_app c) $(in_it c version_now)" "$app 1.0.0"

  in_it c sh -c 'mkdir -m 700 /DATA/elsewhere; echo mine >/DATA/elsewhere/try; rmdir /DATA/.tidyhome; ln -s /DATA/elsewhere /DATA/.tidyhome'
  i="1: the folder for the copies is not as it was made"
  is "a link in place of the folder" "$(night c 'said take probe $T; said wipe $T; said finish_rest; cat /DATA/elsewhere/try')" "$i"$'\n1: '"${i#1: }"$'\n'"$i"$'\nmine'
  in_it c sh -c 'rm /DATA/.tidyhome /DATA/elsewhere/try; mkdir -m 755 /DATA/.tidyhome'
  is "a folder that others can open" "$(night c 'said copies_ready')" "$i"
  in_it c sh -c 'chmod 700 /DATA/.tidyhome; ln -s /DATA/elsewhere /DATA/.tidyhome/try'
  is "a link in it" "$(night c 'said take probe $T; said copies_ready $COPIES/try/../..'; in_it c ls -A /DATA/elsewhere)" "$i"$'\n'"$i"
  in_it c sh -c 'rm /DATA/.tidyhome/try; mkdir /DATA/.tidyhome/try; mount -t tmpfs none /DATA/.tidyhome/try; echo mine >/DATA/.tidyhome/try/x'
  is "another disk in it" "$(night c 'said finish_rest'; in_it c cat /DATA/.tidyhome/try/x)" "$i"$'\nmine'
  in_it c umount /DATA/.tidyhome/try

  # The program ends while the app is paused. rsync waits as soon as it is. ALL: systemd kills everything of the night at once, and
  # calls finish_rest itself.
  in_it c sh -c 'printf "%s\n" "#!/bin/sh" "[ -z \"\$(docker ps -q --filter status=paused)\" ] || { : >/run/paused; sleep 30; }" "exec /usr/bin/rsync \"\$@\"" >/opt/bin/rsync'
  for i in TERM KILL ALL; do
    in_it c rm -f /run/paused
    night c 'PATH=/opt/bin:$PATH; echo $$ >/run/night; take probe $T' >/dev/null 2>&1 &
    for _ in {1..100}; do in_it c test -e /run/paused && break; sleep 0.1; done
    is "$i: it is paused just now, and the screen knows" "$(in_it c docker inspect -f '{{.State.Status}}' probe) $(on_screen c)" 'paused "moving":"probe"'
    if [ "$i" = ALL ]; then
      all_get c KILL; is "ALL: it stays paused" "$(in_it c docker inspect -f '{{.State.Status}}' probe)" paused
      is "until the next start" "$(night c 'said finish_rest 60')" yes
    else in_it c sh -c "kill -$i \$(cat /run/night)"; for _ in {1..80}; do [ "$(nothing_left c)" != nothing ] || break; sleep 0.1; done; fi
    is "$i: the app goes on, half a copy is gone" "$(same_app c) $(in_it c version_now) $(nothing_left c)" "$app 1.0.0 nothing"
    is "$i: and the screen names it no more" "$(on_screen c | grep -c probe) $(in_it c cat /etc/tidyhome/state/status.json 2>/dev/null | grep -c '"moving":"')" "0 0"
  done
  # A mark of the pause that is damaged: cut in the middle of a number, zeros, nothing at all. It must not go while something is paused.
  for i in 'head -c 30 /run/mark' 'head -c 80 /dev/zero' true 'cat /run/mark; head -c 30 /run/mark'; do
    in_it c sh -c 'docker pause probe >/dev/null; docker inspect -f "{{.Id}}" probe >/run/mark'
    in_it c sh -c "{ $i; } >/etc/tidyhome/state/frozen"
    case "$i" in *';'*) was="yes, and the note is gone" ;; *) was="1: an app may still be paused, but which one cannot be told any more" ;; esac
    is "a damaged note of what is paused: $i" "$(night c 'said finish_rest | cut -d. -f1; [ -e "$(state frozen)" ] || echo ", and the note is gone"' | paste -sd '' -)" "$was"
    in_it c docker unpause probe >/dev/null 2>&1
    is "and once nothing is paused it goes, and the journal says so" "$(night c 'said finish_rest; ls $STATE/frozen 2>/dev/null; echo x >"$(state frozen)"; journal() { echo "$1"; }; finish_rest')" "yes"$'\n'"What was paused for a copy could not be read any more, but nothing on this server is paused now"
  done
  # A shared folder can have a hundred thousand folders: this copy ends too when somebody says so, and when it does not listen.
  in_it c sh -c 'printf "%s\n" "#!/bin/sh" "trap \"\" TERM" "sleep 30" >/opt/bin/rsync; chmod +x /opt/bin/rsync; mkdir -p /run/films /run/lines'
  is "the outline can be broken off" "$(night c 'PATH=/opt/bin:$PATH LOOK=20; desk; a=$SECONDS; ( sleep 1; kill -KILL "$(cat "$DESK/.busy")" ) & outline /run/films /run/lines; [ $((SECONDS - a)) -lt 5 ] && echo yes')" yes
  is "and ends in time" "$(night c 'PATH=/opt/bin:$PATH LOOK=1; desk; a=$SECONDS; outline /run/films /run/lines; [ $((SECONDS - a)) -lt 12 ] && echo yes')" yes
  in_it c rm /opt/bin/rsync
  is "a container that is gone holds nobody up" "$(night c 'keep frozen "$(printf %064d 7)"; said finish_rest; ls $STATE/frozen 2>/dev/null')" yes
  is "a stopped app is not copied" "$(in_it c docker stop -t 0 probe >/dev/null; night c 'said take probe $T')" "1: it is switched off"
  is "its data are as they were" "$(in_it c data_sum)" "$sum"
  gone c
}

# --- the rehearsal
tried() { # NAME "VERSION:WHAT IT MUST SAY"…: each one through all of it, while somebody asks the app every half a second
  local sum app v gap
  in_it "$1" app_at 1.0.0; sum="$(in_it "$1" data_sum)" app="$(same_app "$1")"
  watched "$1" >"$T/gap.$1" &
  for v in "${@:2}"; do
    in_it "$1" docker pull -q "127.0.0.1:5000/probe:${v%%:*}" >/dev/null
    is "${v%%:*} on a copy" "$(night "$1" "said passes probe \"\$(new ${v%%:*})\"")" "${v#*:}"
    [ "${v#*:}" != yes ] || is "the copy has seen the new version" "$(in_it "$1" data_says /DATA/.tidyhome/try/data/1) $(in_it "$1" ls /DATA/.tidyhome/try | tr '\n' ' ')" "whole, step 2 data folders "
  done
  in_it "$1" touch /run/enough; wait; gap="$(cat "$T/gap.$1")"
  echo "      the longest time without an answer: $gap ms"
  is "nobody waited for long" "$([ "$gap" -gt 0 ] && [ "$gap" -lt 5000 ] && echo so)" so
  is "nothing is left" "$(nothing_left "$1")" nothing
  is "the app is the same, and its data" "$(same_app "$1") $(in_it "$1" data_sum) $(in_it "$1" data_says)" "$app $sum whole, step 1"
}
group_trial() {
  machine t || return 1
  tried t 1.1.0:yes "1.2.0:1: one of its containers has stopped or was started again"
  is "what is not here is not tried" "$(night t 'said passes probe "$(new 1.6.0)"')" "2: the new version is not on this server"
  gone t
}
group_spoil() {
  machine s || return 1
  tried s "1.4.0:1: it does not answer as it did before" "1.5.0:1: it does not answer as it did before"
  gone s
}
group_person() { # tidyhome tidy try
  local first=$'Copying its data. It is paused for a moment at the end of that.\nTrying its present version on the copy, to know what to compare with. This takes two minutes at least, and ten or more if it is slow.'
  machine p || return 1
  in_it p app_at 1.0.0
  is "a new version" "$(night p 'try_app probe $IMAGE:1.4.0; echo $?')" "Fetching 127.0.0.1:5000/probe:1.4.0.
$first
Trying the new version on a fresh copy. That can take ten minutes too.
This version does not pass: it does not answer as it did before.
The app itself stays as it is.
1"
  is "the present one" "$(night p 'try_app probe; echo $?')" "$first"$'\nIts present version works on a copy of its data.\nThe app itself stays as it is.\n0'
  is "a tag that moves and is nowhere" "$(night p 'try_app probe $IMAGE:9; echo $?')" $'It could not be tried: its registry does not know it.\nThe app itself stays as it is.\n2'
  is "one that is nowhere" "$(night p 'try_app probe $IMAGE:9.9.9; echo $?')" $'Fetching 127.0.0.1:5000/probe:9.9.9.\nIt could not be tried: its image could not be fetched.\nThe app itself stays as it is.\n2'
  # In the registry "latest" is a broken version by now; the server still has the old one by that name.
  in_it p sh -c 'docker pull -q 127.0.0.1:5000/probe:latest' >/dev/null; in_it p latest_is 1.4.0
  is "a tag that moves" "$(night p 'try_app probe $IMAGE:latest; echo $?; docker image inspect -f "{{.RepoTags}}" $IMAGE:latest' | grep -v '^Fetching\|^Copying\|^Trying')" \
    $'This version does not pass: it does not answer as it did before.\nThe app itself stays as it is.\n1\n[127.0.0.1:5000/probe:1.0.0 127.0.0.1:5000/probe:latest]'
  is "no app" "$(night p 'try_app "../x"; echo $?')" $'It could not be tried: its docker-compose.yml cannot be read.\nThe app itself stays as it is.\n2'
  is "nothing is left" "$(nothing_left p)" nothing
  gone p
}
group_parts() { # an app of two services with much that a rehearsal must not have
  local one=tidyhome-try-app-1
  machine m || return 1
  # As on a server whose router gives it a domain: each container gets these lines too.
  in_it m sh -c 'sed "/^search/d; /^options/d" /etc/resolv.conf >/run/r; printf "search lan\noptions ndots:1\n" >>/run/r; cat /run/r >/etc/resolv.conf'
  in_it m bash -c 'mkdir -p /var/lib/casaos/apps/pair /DATA/AppData/pair/{app,db} /DATA/Films; echo film >/DATA/Films/one; cd /DATA/Films; mkdir -p new/deep .own; echo mark | tee .mark new/.mark new/deep/.mark .own/file >new/two; head -c 2000 /dev/zero >new/.large; ln -s one .link; chown 1000:1001 new new/.mark; echo UTC >/etc/zone; cat >/var/lib/casaos/apps/pair/docker-compose.yml <<"X"
name: pair
services:
  app:
    image: 127.0.0.1:5000/probe:1.0.0
    container_name: pair-app
    environment: { WORD: "a$$b c", VIRTUAL_HOST: films.example }
    ports: ["8081:8080"]
    cap_add: [NET_ADMIN]
    devices: ["/dev/null:/dev/other"]
    volumes: [/DATA/AppData/pair/app:/data, /DATA/Films:/films, /etc/zone:/etc/zone:ro, /var/run/docker.sock:/var/run/docker.sock]
  db:
    image: 127.0.0.1:5000/probe:2.0.0
    container_name: pair-db
    privileged: true
    healthcheck: { test: ["CMD", "sleep", "2"], interval: 1s, timeout: 5s }
    volumes: [/DATA/AppData/pair/db:/data]
X
    cd /var/lib/casaos/apps/pair && DOCKER_CONFIG=/run/x docker compose up -d --quiet-pull 2>/dev/null; sleep 4'
  is "which images" "$(night m 'next_images pair $IMAGE:1.1.0; next_images pair "a b"')" $'app\t127.0.0.1:5000/probe:1.1.0\nwhy\tthis is not the name of an image'
  LATER=12 night m 'LARGE=1; finish_rest; said take pair $T; cut -f2- $T/folders; said rehearse pair "" $T; finish_rest' >"$T/m" &
  for _ in {1..300}; do grep -q '"Running": true' < <(in_it m docker inspect "$one" 2>/dev/null) && break; sleep 0.1; done
  is "the other service was ready first" "$(in_it m docker inspect -f '{{.State.Health.Status}}' tidyhome-try-db-1)" healthy
  is "no rights, devices, ports" "$(in_it m sh -c "docker inspect -f '{{.HostConfig.Privileged}} {{.HostConfig.CapAdd}} {{len .HostConfig.Devices}} {{.HostConfig.PortBindings}}' $one tidyhome-try-db-1 | uniq")" "false [] 0 map[]"
  is "its folders" "$(in_it m sh -c "docker inspect -f '{{range .Mounts}}{{.Source}} {{.Destination}} {{.RW}}{{println}}{{end}}' $one | grep . | sort")" \
    $'/DATA/.tidyhome/try/data/1 /data true\n/DATA/.tidyhome/try/empty/2 /films true\n/etc/zone /etc/zone false'
  # By small hidden files in its folders an app like Immich knows that they are its own, and without them it does not start.
  is "of the films only the outline is seen" "$(in_it m docker exec "$one" sh -c 'cd /films && find . | sort | xargs; cat new/.mark; stat -c "%u %g" new new/.mark | xargs')" $'. ./.mark ./.own ./new ./new/.mark ./new/deep\nmark\n1000 1001 1000 1001'
  is "a word with a dollar, and the old name of the other service" "$(in_it m docker exec "$one" sh -c 'echo "$WORD$VIRTUAL_HOST"; getent hosts pair-db >/dev/null && echo found; nslookup pair-db >/dev/null 2>&1 && echo "found again"')" $'a$b c\nfound\nfound again'
  wait   # for the last word of the night there: only then is all of it taken away
  is "it works" "$(cat "$T/m")" $'yes\ncopy\t/DATA/AppData/pair/app\nout\t/DATA/Films\ncopy\t/DATA/AppData/pair/db\nyes'
  is "nothing is left" "$(nothing_left m)" nothing
  is "the film is there" "$(in_it m cat /DATA/Films/one)" film
  gone m
}
group_wall() { # what the rehearsal can reach, and when there is none
  local app reach='for i in "$@"; do if nc -z -w 2 ${i%/*} ${i#*/} 2>/dev/null; then echo yes; else echo no; fi; done' at real pid six
  machine w || return 1
  in_it w app_at 1.0.0; app="$(same_app w)"
  in_it w python3 -m http.server --bind :: -d /tmp 22 >/dev/null 2>&1 &
  LATER=15 night w 'said passes probe' >"$T/w" &
  for _ in {1..200}; do grep -q '"Running": true' < <(in_it w docker inspect tidyhome-try-probe-1 2>/dev/null) && break; sleep 0.1; done
  at="$(in_it w docker network inspect -f '{{(index .IPAM.Config 0).Gateway}}' tidyhome-try_default)"
  real="$(in_it w docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' probe)"
  is "from an app like any other: the internet, the server, a port of everybody, another app" "$(in_it w docker exec probe sh -c "$reach" _ 1.1.1.1/443 "${real%.*}.1/22" "${real%.*}.1/8080" "$real/8080" | xargs)" "yes yes yes yes"
  is "from the rehearsal: the internet, the server, a port of everybody, the real app" \
    "$(in_it w docker exec tidyhome-try-probe-1 sh -c "$reach" _ 1.1.1.1/443 "$at/22" "$at/8080" "${real%.*}.1/22" "$real/8080" | xargs)" "no no no no no"
  is "but it answers the server" "$(in_it w sh -c 'curl -s -o /dev/null -w "%{http_code}" http://$(docker inspect -f "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}" tidyhome-try-probe-1):8080/')" 200
  # IPv6: Docker gives no address, so both ends get the one every network card can have.
  pid="$(in_it w docker inspect -f '{{.State.Pid}}' tidyhome-try-probe-1)"
  in_it w sh -c "echo 0 >/proc/sys/net/ipv6/conf/tidyhome-try0/disable_ipv6; /bench/extra/nsenter -t $pid -n sh -c 'echo 0 >/proc/sys/net/ipv6/conf/eth0/disable_ipv6'"
  six='import socket, sys
mac = open("/sys/class/net/tidyhome-try0/address").read().strip().split(":"); mac[0] = "%02x" % (int(mac[0], 16) ^ 2)
print("fe80::%s%s:%sff:fe%s:%s%s" % tuple(mac))'
  six="$(in_it w python3 -c "$six")"; sleep 2
  ask6() { in_it w /bench/extra/nsenter -t "$pid" -n python3 -c 'import socket, sys
s = socket.socket(socket.AF_INET6); s.settimeout(3)
try: s.connect((sys.argv[1], 22, 0, socket.if_nametoindex("eth0"))); print("yes")
except OSError: print("no")' "$six"; }
  is "nor over IPv6" "$(ask6)" no
  in_it w ip6tables -I INPUT -i tidyhome-try0 -j ACCEPT; is "where only the wall is in the way" "$(ask6)" yes; in_it w ip6tables -D INPUT -i tidyhome-try0 -j ACCEPT
  is "it is the first to go when memory runs out" "$(in_it w docker inspect -f '{{.HostConfig.OomScoreAdj}} {{.HostConfig.RestartPolicy.Name}} {{.HostConfig.PortBindings}}' tidyhome-try-probe-1)" "1000 no map[]"
  is "its passwords are for root alone" "$(in_it w stat -c '%u %a' /run/tidyhome-tidy.lock-apps/.try.json)" "0 600"
  for _ in {1..900}; do [ ! -s "$T/w" ] || break; sleep 0.1; done
  is "the present version works on a copy" "$(cat "$T/w")" yes; is "nothing is left" "$(nothing_left w)" nothing

  is "too little memory" "$(night w 'mkdir /run/proc; echo "MemAvailable: 520000 kB" >/run/proc/meminfo; PROC=/run/proc; said enough_memory probe')" "1: there is not enough free memory to try it"
  is "no wall, no rehearsal" "$(night w 'timeout() { [[ "$*" != *ip6tables* ]] && command timeout "$@"; }; said take probe $T; said rehearse probe "" $T')" $'yes\n2: its rehearsal cannot be cut off from the network'
  is "a copy that was written to is not used" "$(night w 'finish_rest; take probe $T; rm $T/whole; said rehearse probe "" $T; finish_rest')" "2: its data could not be copied"
  # A person has a project of that name: it is not ours to take away.
  in_it w docker run -d --name mine --label com.docker.compose.project=tidyhome-try 127.0.0.1:5000/probe:1.0.0 >/dev/null
  is "a project of a person with that name" "$(night w 'said finish_rest; said passes probe'; in_it w docker inspect -f '{{.State.Running}}' mine)" $'yes\n2: something else on this server has the name of the rehearsal\ntrue'
  in_it w docker rm -f -v mine >/dev/null; in_it w docker network create tidyhome-try-out >/dev/null
  is "a network that only begins so" "$(night w 'said nobody_else'; in_it w docker network rm tidyhome-try-out)" $'yes\ntidyhome-try-out'
  is "a present version that does not work on a copy" "$(night w 'settled_answer() { cannot "$FELL"; }; said passes probe')" \
    "2: its present version does not work on a copy, so there is nothing to compare with"
  is "the app is the same" "$(same_app w) $(nothing_left w)" "$app nothing"
  gone w
}
group_whole() { # a copy is whole, or there is none
  local i sum
  machine h || return 1
  in_it h app_at 1.0.0
  # A program of the app counts in a file through its memory. The time of the file stays as it was for as long as the page is not
  # written to the disk. "closed": it lets go of the file just before the app is paused; "between":
  # after the first of two passes; "later": after a copy that is there already, and is brought up to date. "sync" of the night
  # itself does nothing here, as if the state lay on another disk: else it would write out this page too, and hide the fault.
  # "back": as "closed", and the clock was 4 seconds ahead until then; "behind": as "later", and the clock was set back in the first of
  # the two nights. There the copies do lie on another disk. "little": the same with a step of 2.9 seconds, of which the server shows 2, and
  # at the moment of a second where such a step does the most harm.
  local clock='date() { if [ "$*" = +%s ] && [ ! -e /run/back ]; then echo $(($(command date +%s) + 4)); else command date "$@"; fi; }; back() { : >/run/back; echo "btime 1796" >/run/stat; };'
  local little='date() { local t; if [ "$*" = +%s ] && [ ! -e /run/back ]; then
    command sync -f /DATA/AppData/probe   # so that the flush after it takes no second
    while t=$(command date +%s%3N); [ $((t % 1000)) -lt 100 ] || [ $((t % 1000)) -gt 150 ]; do sleep 0.01; done; echo $(((t + 2900) / 1000)); else command date "$@"; fi; }
    back() { : >/run/back; echo "btime 1798" >/run/stat; };'
  in_it h sh -c 'echo "btime 1800" >/run/stat; mount --bind /run/stat /proc/stat; mkdir /else; mount -t tmpfs none /else'
  for i in open closed between later back behind little; do
    in_it h sh -c 'rm -f /run/back; echo "btime 1800" >/run/stat'
    in_it h sh -c 'rm -rf /run/close /run/at /DATA/.tidyhome/try /DATA/AppData/probe/data/count; sync'
    in_it h python3 -c 'import mmap, os, struct, subprocess, time
i = subprocess.check_output(["docker", "inspect", "-f", "{{.Id}}", "probe"], text=True).strip(); p = "/DATA/AppData/probe/data/count"
group = subprocess.check_output("grep -rlx $(docker inspect -f {{.State.Pid}} probe) /sys/fs/cgroup --include=cgroup.procs | head -1", shell=True, text=True).strip()
open(p, "wb").write(bytes(4096)); f = open(p, "r+b"); m = mmap.mmap(f.fileno(), 4096); n = 0
open(group, "w").write(str(os.getpid()))
while not os.path.exists("/run/close"): n += 1; m[:8] = struct.pack("<Q", n); time.sleep(0.01)
m.close(); f.close(); open("/run/closed", "w").close()' >/dev/null 2>"$T/count" &
    for _ in {1..50}; do in_it h test -s /DATA/AppData/probe/data/count && break; sleep 0.1; done
    [ "$i" != closed ] || sleep 3   # its time is then older than the copying, though the page still waits to be written to the disk
    case $i in
      between) sum='before copied; copied() { [ -e /run/close ] && { real_copied "$@"; return; }
        real_copied "$@"; sleep 0.2; : >/run/close; sleep 6; }' ;;
      later) sum='before thaw; thaw() { real_thaw; sleep 0.2; : >/run/close; sleep 0.3; }; take probe $T; sleep 3; thaw() { real_thaw; }' ;;
      back) sum="$clock"' before keep; keep() { : >/run/close; back; sleep 4; real_keep "$@"; }' ;;
      behind|little) sum="$clock"; [ "$i" = behind ] || sum="$little"
        sum+=' COPIES=/else/.tidyhome T=/else/.tidyhome/try; before keep; keep() { back; real_keep "$@"; }; before thaw; thaw() { real_thaw; sleep 0.2; : >/run/close; sleep 0.3; }
        take probe $T; sleep 5; thaw() { real_thaw; }; keep() { real_keep "$@"; }' ;;
      *) sum='before keep; keep() { [ '$i' = open ] || { : >/run/close; sleep 0.3; }; real_keep "$@"; }; before thaw; thaw() { [ -e /run/at ] || cat /DATA/AppData/probe/data/count >/run/at; real_thaw; }' ;;
    esac
    is "written through the memory, $i" "$(night h 'sync() { :; }; before flushed; flushed() { real_flushed "$@"; sleep 0.1; }; '"$sum"'
      said take probe $T; [ -e /run/at ] || cat /DATA/AppData/probe/data/count >/run/at; cmp /run/at $T/data/1/count && echo equal
      [ '"$i"' = open ] || rsync -nciaHAXS --delete /DATA/AppData/probe/data/ $T/data/1/')" $'yes\nequal'
    in_it h touch /run/close; for _ in {1..50}; do in_it h test -e /run/closed && break; sleep 0.1; done
    in_it h rm -f /run/closed
  done
  cat "$T/count"; in_it h umount /proc/stat
  is "odd names in the list of those" "$(night h 'cd /DATA/AppData/probe/data; find ./files -type f -exec touch {} +; said take probe $T; [ -s $DESK/.recent ] && comm -z -23 <(find ./files -type f -print0 | sort -z) <(sort -z $DESK/.recent) | wc -c'
    in_it h data_sum /DATA/.tidyhome/try/data/1)" "yes
0
$(in_it h data_sum)"
  is "started again while it is copied" "$(night h 'wipe $T; before copied; copied() { [ "${5:-}" != still ] || { docker unpause probe; docker restart -t 0 probe; } >/dev/null; real_copied "$@"; }; said take probe $T; ls $COPIES')" "1: it was started again while its data were copied"
  is "the limit holds when the clock is set back" "$(night h 'touch /DATA/AppData/probe/data/count; STILL=3; before heard; heard() { [ ! -e "$(state frozen)" ] || { sleep 1.6; SECONDS=$((SECONDS - 1000)); }; real_heard "$@"; }
    said take probe $T')" "1: its data change too much to be copied while it is paused"
  is "too many files" "$(night h 'SPARE_FILES=999999999999; said take probe $T')" "1: there is not enough free room for a copy of its data"

  # A small disk, with a second copy of everything that is changed. What counts is how much was free at the worst moment.
  in_it h sh -c 'rm -rf /DATA/.tidyhome/try; mkdir -p /small /opt/bin; mount -t tmpfs -o size=140m none /small; head -c 60000000 /dev/urandom >/DATA/AppData/probe/data/base
    printf "%s\n" "#!/bin/sh" "exec /usr/bin/rsync --bwlimit=\${SLOW:-20000} \"\$@\"" >/opt/bin/rsync; chmod 755 /opt/bin/rsync'
  sum='COPIES=/small/.tidyhome T=/small/.tidyhome/try SPARE=3000 SPARE_FILES=10;'
  least() { # COMMAND [KB]: runs it, and then says whether the free room was ever less than KB, else 1000
    in_it h rm -f /run/enough
    in_it h python3 -c 'import os, sys, time
least = 1 << 60
while not os.path.exists("/run/enough"): v = os.statvfs("/small"); least = min(least, v.f_bavail * v.f_bsize // 1024); time.sleep(0.005)
print("room" if least >= int(sys.argv[1]) else "%d KB" % least)' "${2:-1000}" >"$T/least" &
    i=$!; night h "$sum $1"; in_it h touch /run/enough; wait "$i"; cat "$T/least"
  }
  is "the first copy" "$(least 'said take probe $T')" $'yes\nroom'
  in_it h sh -c 'head -c 60000000 /dev/zero >/small/other; rm /small/.tidyhome/try/whole; printf x >>/DATA/AppData/probe/data/base'
  is "no room for a second one beside it" "$(least 'said take probe $T; ls /small/.tidyhome')" $'1: there is not enough free room for a copy of its data\ntry\nroom'
  in_it h rm -rf /small/.tidyhome/try /small/other
  in_it h sh -c 'head -c 35000000 /dev/zero >/small/other'
  is "a byte more in the last pass" "$(least 'export SLOW=100000 PATH=/opt/bin:$PATH; before keep; keep() { printf x >>/DATA/AppData/probe/data/base; real_keep "$@"; }; said take probe $T; ls /small/.tidyhome')" $'1: there is not enough free room for a copy of its data\nroom'
  is "when the reckoning is wrong, somebody watches" "$(least 'SPARE=90000; measured() { printf -- "-1000000\t1\t1\n"; }; PATH=/opt/bin:$PATH; head -c 45000000 /dev/zero >/small/more; said take probe $T; ls /small/.tidyhome')" $'1: there is not enough free room for a copy of its data\nroom'
  # An app that has replaced all its files since the last copy: what is gone must go before the new ones come.
  in_it h sh -c 'rm -rf /small/other /small/more /small/.tidyhome /DATA/AppData/probe/data/base; cd /DATA/AppData/probe/data; for i in 0 1 2 3 4 5 6 7 8 9; do head -c 8000000 /dev/urandom >old$i; done'
  # The rsync that was broken off holds its file, gone as it is, for another moment.
  in_it h sh -c 'for i in $(seq 100); do [ "$(df -Pk /small | tail -1 | tr -s " " | cut -d" " -f3)" -gt 1000 ] || break; sleep 0.1; done'
  is "ten files" "$(least 'SPARE=20000; said take probe $T')" $'yes\nroom'
  in_it h sh -c 'cd /DATA/AppData/probe/data; for i in 0 1 2 3 4 5 6 7 8 9; do rm old$i; head -c 8000000 /dev/urandom >new$i; done'
  is "and ten others" "$(least 'export SLOW=50000 PATH=/opt/bin:$PATH; SPARE=20000; said take probe $T; rsync -nciaHAXS --delete /DATA/AppData/probe/data/ $T/data/1/' 20000)" $'yes\nroom'
  is "nobody is left who watches" "$(in_it h sh -c 'sleep 1; ps ax -o args | grep -c "[/]etc/tidyhome/tidy"')" 0
  gone h
}
group_cut() { # a rehearsal that ends before its time
  local app i run="docker inspect -f '{{.State.Running}}' tidyhome-try-probe-1"
  machine k || return 1
  in_it k app_at 1.0.0; app="$(same_app k)"
  up() { for _ in {1..200}; do [ "$(in_it k sh -c "$run" 2>/dev/null)" != true ] || break; sleep 0.1; done; is "$1: it runs" "$(in_it k sh -c "$run")" true; }
  LATER=30 night k 'echo $$ >/run/night; passes probe' >/dev/null 2>&1 & up KILL
  in_it k sh -c 'kill -KILL $(cat /run/night)'; for _ in {1..150}; do [ "$(nothing_left k)" != nothing ] || break; sleep 0.1; done
  is "KILL: it goes away without another night" "$(same_app k) $(nothing_left k)" "$app nothing"

  # TERM to all of them just while Docker takes the rehearsal away.
  in_it k sh -c 'mkdir -p /opt/bin; printf "%s\n" "#!/bin/sh" "if [ \"\$1\" = rm ] && [ ! -e /run/removing ]; then : >/run/removing; sleep 3; fi" "exec /usr/local/bin/docker \"\$@\"" >/opt/bin/docker; chmod 755 /opt/bin/docker'
  night k 'PATH=/opt/bin:$PATH; take probe $T; rehearse probe "" $T' >/dev/null 2>&1 &
  for _ in {1..300}; do in_it k test -e /run/removing && break; sleep 0.1; done
  all_get k TERM; for _ in {1..150}; do [ "$(nothing_left k)" != /DATA/.tidyhome/try ] || break; sleep 0.1; done
  is "TERM while it goes" "$(nothing_left k)" /DATA/.tidyhome/try; night k finish_rest

  LATER=30 night k 'passes probe' >/dev/null 2>&1 & up "power cut"
  power_cut k; sleep 3
  is "after a power cut nothing of it runs" "$(in_it k sh -c "$run")" false
  is "but the app does" "$(in_it k docker inspect -f '{{.State.Running}}' probe)" true
  is "and the next night clears up" "$(night k 'said finish_rest 60'; nothing_left k)" $'yes\nnothing'

  # The disk gets full while it is being started: whatever comes back goes again.
  is "the disk gets full" "$(night k 'take probe $T; before trial; trial() { [ "$2" != up ] || { : >/run/low; sleep 3; }; real_trial "$@"; }; before short_of_room; short_of_room() { [ -e /run/low ]; }
    said rehearse probe "" $T; docker ps -aq --filter label=$OURS; finish_rest')" "2: there is not enough free room to try it"
  # It ends until something is there, as an app does whose database is not up yet: twice is borne, for ever is not.
  in_it k sh -c 'cp /var/lib/casaos/apps/probe/docker-compose.yml /run/old.yml'
  for i in 2 9; do
    is "it ends $i times first" "$(night k 'finish_rest; before cast_images; cast_images() { STAGE="$STAGE | .services.probe.entrypoint = [\"sh\", \"-c\", \"echo >>/data/tries; [ \$\$(wc -l </data/tries) -gt '"$i"' ] || exit 1; exec sh /run.sh\"]"; real_cast_images "$@"; }
      take probe $T; said rehearse probe "" $T; wc -l <$T/data/1/tries; finish_rest')" "$([ "$i" = 2 ] && printf 'yes\n3' || printf '1: one of its containers has stopped or was started again\n6')"
  done
  is "for want of memory" "$(night k 'take probe $T; before revive; revive() { docker() { case "$*" in *OOMKilled*) echo true ;; *) command docker "$@" ;; esac; }; real_revive; }; dock() { shift; docker "$@" </dev/null 2>/dev/null; }
    before cast_images; cast_images() { STAGE="$STAGE | .services.probe.entrypoint = [\"false\"]"; real_cast_images "$@"; }; said rehearse probe "" $T; finish_rest')" "2: there is not enough free memory to try it"
  is "Docker hangs: it ends in time" "$(night k 'keep frozen "$(printf %064d 7)"; docker() { sleep 100; }; dock() { timeout "$1" sleep 100; }; a=$SECONDS; said finish_rest 5; [ $((SECONDS - a)) -lt 12 ] && echo soon')" $'1: it is paused, and Docker does not let it go on\nsoon'
  is "and so does what is done on the way out: once more, and the mark stays, with the name of the app" \
    "$(night k 'keep frozen "$(printf "%064d\n" 7)"$'"'\n'"'probe; dock() { timeout "$1" sleep 100; }; a=$SECONDS; said finish_rest 5; let_go; [ $((SECONDS - a)) -lt 45 ] && echo soon; still_paused | cut -d. -f1; tail -n 1 "$(state frozen)"')" $'1: it is paused, and Docker does not let it go on\nsoon\nprobe may still be paused\nprobe'
  is "nothing is left" "$(night k 'said finish_rest'; nothing_left k)" $'yes\nnothing'
  gone k
}
group_fall() { # 1.3.0 ends after 40 seconds: only a late second look sees it
  machine f || return 1
  in_it f app_at 1.0.0; in_it f docker pull -q 127.0.0.1:5000/probe:1.3.0 >/dev/null
  is "1.3.0 on a copy" "$(night f 'finish_rest; take probe $T; rehearse probe "" $T; old="$ANSWER"; take probe $T "$FOLDERS"; SECOND_LOOK=45; said rehearse probe "$(new 1.3.0)" $T "$old"; finish_rest')" "1: one of its containers has stopped or was started again"
  is "nothing is left" "$(nothing_left f)" nothing
  gone f
}

# --- which version an app gets, and when. The rehearsal and the change itself are stand-ins here that say what they were given: PASSES and MOVES are
# their answers, SAID their WHY.
CHOICE='passes() { echo "try $(cut -f2 <<<"$2" | paste -sd " " -)"; WHY="${SAID:-}"; return "${PASSES:-0}"; }
  move() { echo "move $(cut -f2 <<<"$2" | paste -sd " " -)"; WHY="${SAID:-}"; [ "${MOVES:-0}" != 1 ] || refuse "$1" "$(version_of "$2")"; return "${MOVES:-0}"; }
  version_of() { local i; i="$(cut -f2 <<<"$1")"; if [[ "$i" = *@* ]]; then echo "${i#*@}"; else echo "${i##*:}"; fi; }
  unfinished() { [ -e "$COPIES/kept/$1/started" ] && [ ! -e "$COPIES/kept/$1/good" ]; }
  refused() { awk -F "\t" -v t="$2" -v now="$CLOCK" "\$2 == t && (\$1 == \"always\" || now - \$1 < 604800) { hit = 1 } END { exit !hit }" "$(state "refused-$1")" 2>/dev/null; }
  refusals() { local i; while IFS= read -r i; do ! refused "$1" "$i" || echo "$i"; done < <(cut -f2 "$(state "refused-$1")" 2>/dev/null | sort -u); }
  refuse() { local at="$CLOCK"; [ "${3:-}" != always ] || at=always; [ -d "$STATE" ] || mkdir "$STATE"; printf "%s\t%s\n" "$at" "$2" >>"$(state "refused-$1")"; }
  pull_log() { grep -c "^pull" /run/pulls 2>/dev/null; }; before heard; heard() { [ "$2 $3" != "docker pull" ] || echo "pull ${*: -1}" >>/run/pulls; real_heard "$@"; }
  COUNTED=1;'
tonight() { # NAME DAY [BEFORE]: the update of that night: "0: what became of it | its line in the list". Above it what the stand-ins were given
  night "$1" "$CHOICE"' CLOCK=$(($(now) + '"$2"' * 86400)); rm -f /run/pulls; '"${3:-}"'
    update_app probe; echo "$?: $WHY | $(echo $(cut -f2,5 "$(state apps)" 2>/dev/null))"'
}
forget() { in_it "$1" sh -c 'rm -rf /etc/tidyhome/state /DATA/.tidyhome'; }   # NAME: as if no night had been
images_of() { in_it "$1" sh -c 'docker image ls --format "{{.Tag}}" 127.0.0.1:5000/probe | sort | xargs'; }   # NAME -> the tags that are here
made_like() { # NAME TAG FROM DAY [VERSION|-]: TAG in the registry is the image FROM with another day of making and another label, "-" for none
  in_it "$1" python3 -c 'import hashlib, json, sys, urllib.request as u
tag, like, day, label = sys.argv[1:]; at = "http://127.0.0.1:5000/v2/probe/"; kind = "application/vnd.docker.distribution.manifest.v2+json"
def ask(how, url, data=None, **head): return u.urlopen(u.Request(url, data, {k.replace("_", "-"): v for k, v in head.items()}, method=how))
m = json.load(ask("GET", at + "manifests/" + like, Accept=kind)); c = json.load(ask("GET", at + "blobs/" + m["config"]["digest"]))
c["created"] = day + "T00:00:00Z"; c["config"]["Labels"] = {} if label == "-" else {"org.opencontainers.image.version": label}
b = json.dumps(c).encode(); d = "sha256:" + hashlib.sha256(b).hexdigest()
to = ask("POST", at + "blobs/uploads/", b"").headers["Location"]; ask("PUT", to + ("&" if "?" in to else "?") + "digest=" + d, b, Content_Type="application/octet-stream")
m["config"].update(digest=d, size=len(b)); ask("PUT", at + "manifests/" + tag, json.dumps(m).encode(), Content_Type=kind)' "$2" "$3" "$4" "${5:-$2}"
}

group_choose() { # who is left alone, the week between two updates, the week of a big step, what was refused
  local at=127.0.0.1:5000/probe app newest="0: it has the newest version | ok"
  machine a || return 1
  in_it a app_at 1.0.0
  is "far apart, and what a big step is remembered by" "$(night a 'for i in "5.3.2 20.04.1" "5.3.2 6.0.0" "5.3.2 5.9.0" "6.0.0 4.9.0" "- 7.0.0" "v1 v3"; do far_apart $i && echo "$i"; done | paste -sd " " -
    big_step x/y 28.1.0 29.0.0; echo $STEP; big_step adguard/adguardhome v1.1.0 v1.2.3; echo $STEP')" $'5.3.2 20.04.1 6.0.0 4.9.0 v1 v3\n29\n1.2'

  is "switched off" "$(in_it a docker stop -t 0 probe >/dev/null; tonight a 0; in_it a docker start probe >/dev/null)" "1: it is switched off | skipped it is switched off"
  is "paused by a person" "$(in_it a docker pause probe >/dev/null; tonight a 0; in_it a docker unpause probe >/dev/null)" "1: it is switched off | skipped it is switched off"
  app="$(same_app a)"
  is "not as its file says" "$(in_it a sed -i 's,TZ: \$TZ,TZ: Etc/GMT,' /var/lib/casaos/apps/probe/docker-compose.yml; tonight a 0; in_it a sed -i 's,TZ: Etc/GMT,TZ: $TZ,' /var/lib/casaos/apps/probe/docker-compose.yml)" \
    "1: its settings on the disk are not those it runs with | skipped its settings on the disk are not those it runs with"
  is "a person has renamed its container: that is seen before anything is fetched" "$(in_it a docker rename probe mine; tonight a 0; in_it a docker rename mine probe)" \
    "1: one of its containers has another name than its docker-compose.yml gives it | skipped one of its containers has another name than its docker-compose.yml gives it"
  is "its data are not found" "$(tonight a 0 'data_of() { cannot "one of its folders is missing"; };')" "1: one of its folders is missing | skipped one of its folders is missing"
  is "Docker says nothing: that is no word about the app" "$(tonight a 0 'described() { return 1; };')" "1: Docker does not answer | failed Docker does not answer"
  is "in the middle of a change" "$(tonight a 0 'unfinished() { :; };')" "1: its last update is not finished yet | failed its last update is not finished yet"
  is "it is down" "$(tonight a 0 'record probe down 5 0 "it did not come back"; ')" "1: it is down after an update | down it did not come back"
  forget a
  is "taking in books" "$(tonight a 0 'importing() { :; };')" "1: it is taking in books just now | failed it is taking in books just now"
  is "none of them was fetched for, and the app is the same" "$(images_of a) $(same_app a)" "1.0.0 $app"

  forget a
  is "the newest of its major version" "$(tonight a 0)" $'try '"$at:1.6.0"$'\nmove '"$at:1.6.0"$'\n0: it has a new version | ok'
  is "the next night" "$(tonight a 1)" "0: less than a week has passed since its last update was begun | ok"
  is "six days later" "$(tonight a 6)" "0: less than a week has passed since its last update was begun | ok"
  is "a week later, half an hour early" "$(tonight a 7 'CLOCK=$((CLOCK - 1800));' | sed -n 2p)" "move $at:1.6.0"
  is "a copy whose day nobody knows is a week old at most" "$(forget a; in_it a mkdir -p -m 700 /DATA/.tidyhome/kept/probe; in_it a chmod 700 /DATA/.tidyhome /DATA/.tidyhome/kept; tonight a 0; tonight a 6; tonight a 8 | sed -n 2p)" \
    $'0: less than a week has passed since its last update was begun | ok\n0: less than a week has passed since its last update was begun | ok\nmove '"$at:1.6.0"

  is "the marks of an app that is gone go, those of others stay" "$(in_it a sh -c 'mkdir /var/lib/casaos/apps/more; sed -i "s/probe/more/p; s/more/less/" /etc/tidyhome/state/seen-updated'; tonight a 16 >/dev/null; in_it a sh -c 'cut -f2 /etc/tidyhome/state/seen-updated | sort | xargs; rmdir /var/lib/casaos/apps/more')" "more probe"

  forget a
  is "it does not work on a copy" "$(tonight a 0 'PASSES=1 SAID="it does not answer as it did before";')" \
    $'try '"$at:1.6.0"$'\n1: it does not answer as it did before | failed it does not answer as it did before'
  is "its image is gone" "$(images_of a)" 1.0.0
  is "the next nights none before it is tried: it goes on failing, and nothing is fetched" "$(tonight a 1; night a 'cat /run/pulls 2>/dev/null; echo none')" \
    $'1: a newer version did not work here | failed a newer version did not work here\nnone'
  is "but one of the running line is when the next major version did not work" "$(forget a; tonight a 0 'refuse probe 2.0.0;' | sed -n 2p)" "move $at:1.6.0"
  is "or when a person has sent that one back" "$(forget a; tonight a 0 'refuse probe 2.0.0 always;' | sed -n 2p)" "move $at:1.6.0"
  is "one that lies behind what runs says nothing any more" "$(forget a; tonight a 0 'tags() { echo 1.0.0; }; refuse probe 0.9.0;')" "$newest"
  is "but a newer one is tried" "$(forget a; tonight a 0 'refuse probe 1.5.0;' | sed -n 2p)" "move $at:1.6.0"
  forget a; tonight a 0 'PASSES=1;' >/dev/null
  is "after a week it is tried again" "$(tonight a 8 | sed -n 2p)" "move $at:1.6.0"
  forget a
  local can="0: it has the newest version it can have | ok" wait="0: a big step waits for a week | ok"
  is "what a person has sent back is no failure" "$(tonight a 0 'refuse probe 1.6.0 always; refuse probe 2.0.0 always; app_failed probe "its registry was not reached" 1;')" "$can"
  is "nor is it taken weeks later" "$(tonight a 30)" "$can"
  is "nor the one before it, only one after it" "$(forget a; tonight a 0 'refuse probe 1.6.0 always;'; tonight a 9 | sed -n 2p)" "$wait"$'\n'"move $at:2.0.0"
  in_it a sh -c "docker pull -q $at:1.1.0 && docker tag $at:1.1.0 $at:1.1.5 && docker push -q $at:1.1.5 && docker rmi $at:1.1.0 $at:1.1.5" >/dev/null 2>&1
  local one='tags() { printf "%s\n" 1.0.0 1.1.0; };' both='tags() { printf "%s\n" 1.0.0 1.1.0 1.1.5; };'
  is "the same image under another tag is refused too" "$(forget a; tonight a 0 "$one PASSES=1 SAID=no;"; tonight a 1 "$both"; tonight a 2 "$both"; in_it a sh -c 'cat /run/pulls 2>/dev/null; echo none'; images_of a | grep -c 1.1)" \
    $'try '"$at:1.1.0"$'\n1: no | failed no\n1: a newer version did not work here | failed a newer version did not work here\n1: a newer version did not work here | failed a newer version did not work here\nnone\n0'
  is "and for good if a person sent it back" "$(forget a; tonight a 0 "$one PASSES=1;" >/dev/null; in_it a sed -i 's/^[0-9]*/always/' /etc/tidyhome/state/refused-probe; tonight a 1 "$both"; tonight a 60 "$both"; in_it a sh -c 'cat /run/pulls 2>/dev/null; grep 1.1.5 /etc/tidyhome/state/refused-probe')" \
    "$can"$'\n'"$can"$'\nalways\t1.1.5'
  is "but the next one is" "$(made_like a 1.6.1 1.1.0 2030-01-01; tonight a 61 | sed -n 2p)" "move $at:1.6.1"

  forget a
  local tags='tags() { printf "%s\n" 1.0.0 2.0.0 3.0.0; };'
  is "a big step waits" "$(tonight a 0 "$tags")$(tonight a 6 "$tags")" "$wait$wait"
  is "nothing was fetched for it" "$(images_of a | tr ' ' '\n' | grep -c '^2')" 0
  is "for a week" "$(tonight a 7 "$tags" | sed -n 2p)" "move $at:2.0.0"
  is "nobody can write down since when: it waits" "$(forget a; tonight a 0 "$tags"' before keep; keep() { [ "$1" != seen-steps ] && real_keep "$@"; };')" "$wait"

  forget a
  is "without a clock to trust one app does not forget what another has written this night" "$(in_it a mkdir /var/lib/casaos/apps/more; night a 'COUNTED=0 CLOCK=$(now)
    for i in updated steps; do since_when $i "probe"; since_when $i "more"; done; lately more && cut -f2 $STATE/seen-updated $STATE/seen-steps | sort | paste -sd " " -'; in_it a rmdir /var/lib/casaos/apps/more)" "more more probe probe"

  # Two images that move together.
  in_it a sh -c "docker pull -q $at:1.1.0 && docker tag $at:1.1.0 ${at%probe}part:1.1.0 && docker push -q ${at%probe}part:1.1.0 && docker rmi $at:1.1.0 ${at%probe}part:1.1.0" >/dev/null 2>&1
  local two='next_images() { printf "probe\t%s\npart\t%s\n" "$2" "${2/probe/part}"; };'
  is "a version that lacks a part is not whole: the one before it" "$(forget a; tonight a 0 "$two" | sed -n 2p)" "move $at:1.1.0 ${at%probe}part:1.1.0"
  is "there is none" "$(forget a; tonight a 0 "$two"'tags() { printf "%s\n" 1.0.0 1.6.0; };'; in_it a sh -c 'cat /run/pulls 2>/dev/null; echo none')" $'0: a newer version is not there with all its parts yet | ok\nnone'

  forget a
  is "the registry is not reached" "$(tonight a 0 'tags() { registry_gave_up 1 "its registry was not reached"; };'; in_it a sh -c 'cut -f4 /etc/tidyhome/state/apps | grep -c "^0$"')" \
    $'1: its registry was not reached | failed its registry was not reached\n0'
  is "a registry we do not ask" "$(tonight a 0 'tags() { registry_gave_up 0 "$ELSEWHERE"; };')" "1: its registry is not one TidyHome asks | skipped its registry is not one TidyHome asks"
  is "the app is the same" "$(same_app a)" "$app"
}
new() { tonight i "$1" 'tags() { printf "%s\n" 1.0.0 1.1.0; }; '"${2:-}"; }   # DAY [BEFORE]: on the machine i, where only 1.1.0 is offered
group_images() { # the download, and the answers of the rehearsal and of the change
  local at=127.0.0.1:5000/probe app i
  machine i || return 1
  in_it i app_at 1.0.0; app="$(same_app i)"
  is "no room for the download" "$(new 0 'SPARE=999999999999;')" "1: there is not enough free room to fetch its image | failed there is not enough free room to fetch its image"
  is "no memory for a second one: nothing is fetched" "$(new 0 'MEMORY=999999999999;'; images_of i)" \
    $'1: there is not enough free memory to try it | skipped there is not enough free memory to try it\n1.0.0'
  is "too slow a download" "$(new 0 'FETCHING=0; ticks() { echo 5; };')" "1: its image could not be fetched | failed its image could not be fetched"
  is "a download that fails" "$(new 0 'heard() { return 1; };')" "1: its image could not be fetched | failed its image could not be fetched"
  is "an image of that name was made here" "$(in_it i sh -c "echo 'FROM $at:1.0.0' | DOCKER_CONFIG=/run/d DOCKER_BUILDKIT=0 docker build -q -t $at:1.1.0 --label a=b - >/dev/null 2>&1"; new 0; in_it i docker rmi "$at:1.1.0" >/dev/null)" \
    "1: an image with the name of its new version was made on this server | failed an image with the name of its new version was made on this server"
  is "nothing was refused for it" "$(in_it i sh -c 'ls /etc/tidyhome/state/refused-probe 2>/dev/null; echo none')" none

  is "it could not be tried: that says nothing of the version" "$(new 0 'PASSES=2 SAID="its data cannot be copied whole here";'; in_it i sh -c 'ls /etc/tidyhome/state/refused-probe 2>/dev/null; echo none')" \
    $'try '"$at:1.1.0"$'\n1: its data cannot be copied whole here | failed its data cannot be copied whole here\nnone'
  is "its image goes" "$(images_of i) $(in_it i sh -c 'wc -c </etc/tidyhome/state/fetched')" "1.0.0 0"
  is "one that another app waits with stays" "$(new 0 'printf "more\t%s\n" "$IMAGE:1.1.0" >$STATE/fetched; mkdir $APPS/more; PASSES=2;' >/dev/null; images_of i; in_it i sh -c 'rmdir /var/lib/casaos/apps/more; cut -f1 /etc/tidyhome/state/fetched')" $'1.0.0 1.1.0\nmore'
  is "so does one that somebody else has fetched" "$(in_it i rm /etc/tidyhome/state/fetched; new 0 'PASSES=2;' >/dev/null; images_of i)" "1.0.0 1.1.0"
  is "what a night left that was cut off goes" "$(new 0 'printf "probe\t%s\n" "$IMAGE:1.1.0" >$STATE/fetched; tags() { echo 1.0.0; };'; images_of i)" $'0: it has the newest version | ok\n1.0.0'
  is "nor does a second line for it keep it" "$(new 0 'printf "probe\t%s\n" "$IMAGE:1.1.0" >$STATE/fetched; PASSES=2;' >/dev/null; images_of i)" 1.0.0
  is "a refused one stays too if somebody else has fetched it" "$(in_it i docker pull -q "$at:1.1.0" >/dev/null; new 0 'PASSES=1;' >/dev/null; images_of i; in_it i sh -c "rm /etc/tidyhome/state/refused-probe; docker rmi $at:1.1.0" >/dev/null)" "1.0.0 1.1.0"
  is "it cannot be written down: nothing is fetched" "$(new 0 'before keep; keep() { [ "$1" != fetched ] && real_keep "$@"; };'; images_of i)" $'1: what is fetched could not be written down | failed what is fetched could not be written down\n1.0.0'

  local none="1: there is not enough free room to fetch its image | failed there is not enough free room to fetch its image"
  local size
  size="$(in_it i python3 -c 'import json, urllib.request as u
kind = "application/vnd.docker.distribution.manifest.v2+json"
print("%.0f" % (sum(l["size"] for l in json.load(u.urlopen(u.Request("http://127.0.0.1:5000/v2/probe/manifests/1.1.0", headers={"Accept": kind})))["layers"]) * 3 / 1024))')"
  differs "the layers of an image are told" "$size" 0
  is "what a download takes: three times its layers, each once" "$(night i 'read_spec probe; runs_on() { :; }; to_fetch probe $IMAGE:1.1.0 $IMAGE:1.1.0; to_fetch probe $IMAGE:9.9.9' | xargs)" "$size 0"
  is "and nothing for those of the version that runs" "$(night i 'read_spec probe; to_fetch probe $IMAGE:1.1.0')" 0
  is "there must be room for that beside the reserve" "$(new 0 'to_fetch() { echo 5000; }; free_at() { echo $((SPARE + 4000)); };'; in_it i sh -c 'cat /run/pulls 2>/dev/null; echo none')" "$none"$'\nnone'
  is "the disk is short after it: the image goes" "$(new 0 'free_at() { if [ -n "$(image_id $IMAGE:1.1.0)" ]; then echo $((SPARE - 1)); else echo $((SPARE + 99000)); fi; };'; images_of i)" "$none"$'\n1.0.0'
  is "it gets short meanwhile: the download ends" "$(new 0 'heard() { local at=$SECONDS; : >/run/begun; real_heard "$1" sleep 40; echo "it ended $([ $((SECONDS - at)) -lt 20 ] && echo early)"; };
    free_at() { if [ -e /run/begun ]; then echo $((SPARE - 1)); else echo $((SPARE + 99000)); fi; };')" $'it ended early\n'"$none"
  is "no way to tell whether it works" "$(new 0 'PASSES=2 SAID="$NO_PROOF";' | tail -n 1)" "1: there is no way to tell whether it works | skipped there is no way to tell whether it works"
  is "a person changes the file during the rehearsal" "$(new 0 'before passes; passes() { real_passes "$@"; sed -i s/probe:1.0.0/probe:1.0.1/ $APPS/probe/docker-compose.yml; };'; in_it i sed -i s/probe:1.0.1/probe:1.0.0/ /var/lib/casaos/apps/probe/docker-compose.yml)" \
    $'try '"$at:1.1.0"$'\n1: it was changed while its new version was tried | failed it was changed while its new version was tried'
  for i in "UPDATE_SKIP=probe|UPDATE_SKIP in the settings leaves it out | skipped UPDATE_SKIP in the settings leaves it out" "UPDATE=0|updates were switched off in settings.conf while its new version was tried | "; do
    is "a person writes ${i%%|*} during the rehearsal: it is not moved" "$(forget i; new 0 'REST=0; before passes; passes() { real_passes "$@"; echo '"${i%%|*}"' >$HERE/settings.conf; };'; in_it i rm /etc/tidyhome/settings.conf)" $'try '"$at:1.1.0"$'\n1: '"${i#*|}"
  done
  is "the settings of the home screen cannot be read any more after the rehearsal: it is not moved" "$(forget i; new 0 'PROFILES=/run/profiles; before passes; passes() { real_passes "$@"; mkdir -p $PROFILES/1; echo "{" >$PROFILES/1/tidyhome.json; };' | cut -c1-59; in_it i rm -r /run/profiles)" \
    $'try '"$at:1.1.0"$'\n1: the saved settings of the home screen (layout, apps left'
  is "the day cannot be written down: nothing is changed" "$(new 0 'before keep; keep() { [ "$1" != seen-updated ] && real_keep "$@"; };')" \
    $'try '"$at:1.1.0"$'\n1: when it was updated could not be written down | failed when it was updated could not be written down'

  local w="0: less than a week has passed since its last update was begun | ok"
  is "nothing was changed: no week begins" "$(new 0 'MOVES=4 SAID="its data could not be copied";' | tail -n 1; new 0 'MOVES=4;' | sed -n 2p)" \
    "1: its data could not be copied | failed its data could not be copied"$'\n'"move $at:1.1.0"
  is "not known yet: the week has begun" "$(new 0 'MOVES=2;' | tail -n 1; new 1)" $'1: whether its new version works is not known yet | failed whether its new version works is not known yet\n'"$w"
  forget i
  is "neither works" "$(new 0 'MOVES=3 SAID="";' | tail -n 1; new 1)" $'1: it does not work, and the version before does not either | down it did not come back after an update\n1: it is down after an update | down it did not come back after an update'
  is "while it is moved the screen knows" "$(forget i; new 0 'before move; move() { grep -o "\"moving\":[^,]*" $STATE/status.json; real_move "$@"; };' | sed -n 2p; in_it i cat /etc/tidyhome/state/status.json 2>/dev/null || echo "no night has ever been: no status")" $'"moving":"probe"\nno night has ever been: no status'
  forget i
  is "the old one came back" "$(new 0 'MOVES=1 SAID="it does not answer as it did before";' | tail -n 1)" "1: it does not answer as it did before | failed it does not answer as it did before"
  is "its image is gone, and no week begins" "$(images_of i); $(new 1)" "1.0.0; 1: a newer version did not work here | failed a newer version did not work here"

  is "the app is the same" "$(same_app i)" "$app"
}
group_needed() { # who needs a refused image: a container, a file of another app, a kept copy
  local at=127.0.0.1:5000/probe app
  machine i || return 1
  in_it i app_at 1.0.0; app="$(same_app i)"
  # Only what TidyHome has fetched itself is ever removed, so nothing may be here before a night.
  anew_i() { forget i; in_it i docker rmi "$at:1.1.0" >/dev/null 2>&1; }
  local no='PASSES=1 SAID=no;'
  is "a container uses it, and it has a second name" "$(anew_i; in_it i sh -c "docker create --name other $at:1.1.0; docker tag $at:1.1.0 mine:1" >/dev/null 2>&1; new 0 "$no" >/dev/null; images_of i; in_it i sh -c "docker rm other; docker rmi mine:1" >/dev/null)" "1.0.0 1.1.0"
  is "the file of an app that is not there names it" "$(anew_i; in_it i sh -c "mkdir /var/lib/casaos/apps/other; echo 'services: {a: {image: \"$at:1.1.0\"}}' >/var/lib/casaos/apps/other/docker-compose.yml"; new 0 "$no" >/dev/null; images_of i; in_it i sh -c 'cut -f1,3 /etc/tidyhome/state/fetched | xargs')" $'1.0.0 1.1.0\nprobe used'
  is "a file names an image by a variable" "$(anew_i; in_it i sh -c "echo 'services: {a: {image: \"\${WHAT}\"}}' >/var/lib/casaos/apps/other/docker-compose.yml"; new 0 "$no" >/dev/null; images_of i; in_it i rm -r /var/lib/casaos/apps/other)" "1.0.0 1.1.0"
  is "a kept copy of another app names it" "$(anew_i; in_it i docker pull -q "$at:1.1.0" >/dev/null; in_it i sh -c "mkdir -p -m 700 /DATA/.tidyhome /DATA/.tidyhome/kept /DATA/.tidyhome/kept/other; docker image inspect -f '{{.Id}}' $at:1.1.0 >/DATA/.tidyhome/kept/other/images; docker rmi $at:1.1.0" >/dev/null; new 0 "$no" >/dev/null; images_of i)" "1.0.0 1.1.0"
  is "the files cannot be read" "$(anew_i; new 0 "$no"' words() { return 1; };' >/dev/null; images_of i)" "1.0.0 1.1.0"
  is "the copy from the update before, while a new one is under way, names it too" "$(anew_i; in_it i sh -c "mkdir -p -m 700 /DATA/.tidyhome /DATA/.tidyhome/kept /DATA/.tidyhome/kept/.other; echo 'image: $at:1.1.0' >/DATA/.tidyhome/kept/.other/new.yml"; new 0 "$no" >/dev/null; images_of i)" "1.0.0 1.1.0"
  is "a copy that was set aside names it" "$(anew_i; in_it i sh -c "mkdir -p -m 700 /DATA/.tidyhome /DATA/.tidyhome/aside; mkdir -p /DATA/.tidyhome/aside/other/2026-12-31; echo 'image: $at:1.1.0' >/DATA/.tidyhome/aside/other/2026-12-31/new.yml"; new 0 "$no" >/dev/null; images_of i)" "1.0.0 1.1.0"
  is "nobody needs it" "$(anew_i; new 0 "$no" >/dev/null; images_of i)" "1.0.0"

  # What cannot go tonight is asked again: its line stays until the image is gone or in use.
  local lines='cut -f1,3 /etc/tidyhome/state/fetched | xargs' other=/var/lib/casaos/apps/other/docker-compose.yml none='tags() { echo 1.0.0; };'
  is "it cannot be told tonight: the next night it goes" "$(anew_i; new 0 'PASSES=2; words() { return 1; };' >/dev/null; images_of i; new 1 "$none" >/dev/null; images_of i; in_it i sh -c "$lines")" $'1.0.0 1.1.0\n1.0.0'
  is "Docker is silent: its line stays" "$(anew_i; new 0 'PASSES=2; before image_id; image_id() { [ "${FUNCNAME[1]}" = attempt ] || [ "${FUNCNAME[1]}" = newer_tag ] || return 1; real_image_id "$@"; }; before dock; dock() { [ "$2 $3" != "image ls" ] || return 1; real_dock "$@"; };' >/dev/null; in_it i sh -c "$lines"; new 1 "$none" >/dev/null; images_of i)" $'probe\n1.0.0'
  in_it i sh -c "mkdir /var/lib/casaos/apps/other; echo 'services: {a: {image: \"somebody/app:\${TAG}\"}}' >$other"
  is "a variable behind the name of another image keeps none of ours" "$(anew_i; new 0 'PASSES=2;' >/dev/null; images_of i)" 1.0.0
  local name left=""
  for name in "${at%be}"'${X}' "$at"':$TAG' "$at"':1.${X}' "$at"'@${DIGEST}' '$X' '${REPO}:1.1.0' '${ALL:-a/b:1}'; do
    in_it i sh -c 'printf "services:\n  a:\n    image: %s\n" "$1" >$2' sh "$name" "$other"
    anew_i; new 0 'PASSES=2;' >/dev/null; left+="$(images_of i), "
  done
  is "one that may mean it keeps it" "$left" "$(printf '1.0.0 1.1.0, %.0s' 1 2 3 4 5 6 7)"
  is "so it is with the names of Docker Hub, and with a digest" "$(night i 'may_mean() { printf "image:\n%s\n" "$1" | by_variable "$2" | grep -qx yes && echo "$1"; }; may_mean "docker.io/library/ngi\$X" nginx:1.2.3; may_mean "nginx:\$X" docker.io/library/nginx:1.2.3
    may_mean "docker.\$X" a/b:1.2.3; may_mean "a/b:\$X" a/b@sha256:12; may_mean "a/c:\$X" a/b:1.2.3; may_mean "a/b:2\$X" a/b:1.2.3; may_mean "a/b:1.2.3" a/b:1.2.3; echo end' | xargs)" 'docker.io/library/ngi$X nginx:$X docker.$X a/b:$X end'
  is "an anchor before the variable, at the image itself or elsewhere, changes nothing" "$(in_it i sh -c 'printf "services:\n  a:\n    image: &i \${R}:1.1.0\n" >$1' sh "$other"; anew_i; new 0 'PASSES=2;' >/dev/null; images_of i
    in_it i sh -c 'printf "x-i: &i \${R}:1.1.0\nservices:\n  a:\n    image: *i\n" >$1' sh "$other"; anew_i; new 0 'PASSES=2;' >/dev/null; images_of i)" $'1.0.0 1.1.0\n1.0.0 1.1.0'
  is "it goes when that file is gone" "$(in_it i rm -r /var/lib/casaos/apps/other; new 1 "$none" >/dev/null; images_of i)" 1.0.0
  # One that goes by its digest: refused is "sha256:…", all of it.
  is "sent back, one without a tag goes too" "$(anew_i; new 0 "$none"' D="$(docker pull $IMAGE:1.1.0 | sed -n "s/^Digest: //p")"; docker rmi $IMAGE:1.1.0 >/dev/null; docker pull -q $IMAGE@$D >/dev/null; mkdir -p -m 700 $STATE
    printf "probe\t%s\tused\n" "$IMAGE@$D" >$STATE/fetched; refuse probe "$D" always; echo $IMAGE@$D >/run/it;' >/dev/null; in_it i sh -c 'docker image inspect "$(cat /run/it)" >/dev/null 2>&1 && echo there; '"$lines"'; echo end' | xargs)" end
  is "what was fetched for an app that is gone goes too" "$(anew_i; new 0 "$none"' docker pull -q $IMAGE:1.1.0 >/dev/null; mkdir -p -m 700 $STATE; printf "gone\t%s\n" "$IMAGE:1.1.0" >$STATE/fetched;' >/dev/null; images_of i; in_it i sh -c "$lines")" 1.0.0
  is "for two of them as well" "$(new 0 "$none"' docker pull -q $IMAGE:1.1.0 >/dev/null; mkdir -p -m 700 $STATE; printf "%s\t$IMAGE:1.1.0\n" gone lost >$STATE/fetched;' >/dev/null; images_of i; in_it i sh -c "$lines")" 1.0.0
  # In use, and later sent back by a person: a copy that is set aside holds it for a while.
  is "one in use is remembered as such" "$(anew_i; new 0 'before move; move() { docker create --name used $(cut -f2 <<<"$2") >/dev/null; real_move "$@"; };' >/dev/null; in_it i sh -c "$lines")" "probe used"
  is "and stays when it is not in use any more" "$(in_it i docker rm used >/dev/null; new 1 "$none" >/dev/null; images_of i; in_it i sh -c "$lines")" $'1.0.0 1.1.0\nprobe used'
  is "sent back, it stays while a copy holds it" "$(in_it i sh -c "mkdir -p -m 700 /DATA/.tidyhome/aside; mkdir -p /DATA/.tidyhome/aside/probe/1; docker image inspect -f '{{.Id}}' $at:1.1.0 >/DATA/.tidyhome/aside/probe/1/images"
    new 2 "$none"' refuse probe 1.1.0 always;' >/dev/null; images_of i)" "1.0.0 1.1.0"
  is "and goes with it, though the app itself is left alone that night" "$(in_it i rm -r /DATA/.tidyhome/aside; new 3 'lately() { :; };'; images_of i; in_it i sh -c "$lines")" $'0: less than a week has passed since its last update was begun | ok\n1.0.0'
  is "the app is the same" "$(same_app i)" "$app"

  # Once with the true rehearsal.
  anew_i
  is "1.2.0 with a true rehearsal" "$(tonight i 0 'unset -f passes; . /etc/tidyhome/tidy-update.sh; COPIES=/DATA/.tidyhome; tags() { printf "%s\n" 1.0.0 1.2.0; };'; images_of i)" \
    $'1: one of its containers has stopped or was started again | failed one of its containers has stopped or was started again\n1.0.0'
  is "and nothing is left of it" "$(nothing_left i)" nothing
}
group_night() { # whole nights, by the command that the unit starts: the update from 1.0.0 to 1.1.0, one that is told to stop, and a power cut in the change
  local now n run app
  now="$(date +%s)"
  # The computer under the machine may have been started a moment ago: the quarter of an hour is not waited for here.
  tidy() { in_it "$1" env TIDYHOME_WARM=0 TIDYHOME_NOW=$((now + $2 * 86400)) TIDYHOME_PATIENCE=12 TIDYHOME_SECOND_LOOK="${LATER:-2}" bash /etc/tidyhome/tidyhome tidy "${@:3}"; }   # NAME DAYS COMMAND
  word() { in_it "$1" jq -r '"\(.state) \(.moving) \(.down | length)\(.stale | length)\(.skipped | length)"' /etc/tidyhome/state/status.json; }
  rest_of() { in_it "$1" sh -c 'docker ps -aq --filter label=tidyhome.rehearsal; ls -d /DATA/.tidyhome/try /run/tidyhome-tidy.lock-apps /etc/tidyhome/state/frozen 2>/dev/null; true' | grep . || echo nothing; }
  for n in n p; do
    machine "$n" && in_it "$n" app_at 1.0.0 || return 1
  done
  app="$(in_it n docker inspect -f '{{.Id}} {{.State.StartedAt}}' probe)"
  is "the first night touches no app" "$(tidy n 0 run | grep -c 'No app is updated yet') $(word n) $(in_it n docker inspect -f '{{.Id}} {{.State.StartedAt}}' probe)" "1 ok null 000 $app"
  # Its publisher has made no other versions yet. Refused ones would hold back the older 1.1.0 too.
  in_it n sh -c 'cd /var/lib/registry/docker/registry/v2/repositories/probe/_manifests/tags && rm -r 1.[2-6].0 2.0.0'

  # As systemd stops it: all of its programs at once, here in the middle of a rehearsal.
  LATER=30 tidy n 1 run >"$T/$GROUP.stopped" 2>&1 & run=$!
  for _ in {1..300}; do [ "$(in_it n docker inspect -f '{{.State.Running}}' tidyhome-try-probe-1 2>/dev/null)" != true ] || break; sleep 0.2; done
  is "it is being tried, and the night is at work" "$(in_it n docker inspect -f '{{.State.Running}}' tidyhome-try-probe-1) $(word n)" "true busy null 000"
  in_it n sh -c 'for i in /proc/[0-9]*; do ! tr "\0" "\n" <$i/environ 2>/dev/null | grep -q ^TIDYHOME_SECOND_LOOK= || echo ${i#/proc/}; done | xargs kill -TERM 2>/dev/null'
  wait "$run"; is "told to stop: that is no good end" "$?" 143
  is "told to stop: no rehearsal runs on" "$(in_it n docker ps -aq --filter label=tidyhome.rehearsal | wc -l)" 0
  in_it n bash /etc/tidyhome/tidy rest   # as the unit does it then
  is "after that nothing of it stays, and the app has not noticed" "$(rest_of n) $(in_it n docker inspect -f '{{.Id}} {{.State.StartedAt}}' probe)" "nothing $app"
  # By this word src/tidy-tonight.sh tells who has to wait for a week before the next try.
  is "tried and proved, no whole copy, no proof, only the new one is missing, Docker is silent" "$(night n 'tried() { finish_rest; UNTRIED=; "$@" >/dev/null 2>&1; echo "${UNTRIED:-nothing}"; }
    tried passes probe; ( take() { WHY="its data could not be copied"; return 1; }; tried passes probe ); ( settled_answer() { cannot "$FELL"; }; tried passes probe )
    tried passes probe "$(new 1.0.9)"; ( take() { WHY="$SILENT"; return 1; }; tried passes probe )' | xargs)" "0 1 1 0 nothing"

  is "the night after it" "$(tidy n 2 run | grep -v 'freed\.$' | grep -c '^  probe: it has a new version$') $(word n)" "1 ok null 000"
  is "the new version works, with its data" "$(in_it n version_now), $(in_it n data_says)" "1.1.0, whole, step 2"
  is "the page is told which app it was" "$(in_it n grep -o '"updated":[^]]*]' /etc/tidyhome/state/status-more)" '"updated":["probe"]'
  is "nothing is left but the copy" "$(rest_of n) $(in_it n ls /DATA/.tidyhome/kept)" "nothing probe"
  is "the journal has a line for it" "$(in_it n grep -c 'tidyhome-tidy: probe: it has a new version$' /var/log/messages)" 1
  is "a week of rest" "$(tidy n 3 run | grep -c '^  probe: .*less than a week') $(in_it n version_now)" "1 1.1.0"
  # What "check" tells people to do when the clock was wrong. With these files the mark of the update goes too, and the app has other start times by now.
  in_it n sh -c 'cd /etc/tidyhome/state && rm clock last since; docker restart -t 1 probe' >/dev/null; app="$(in_it n data_sum)"
  is "the mark is lost, the app was restarted: it was not updated tonight and does not go back" "$(tidy n 4 run | grep -c '^  probe: ') $(in_it n version_now) $(in_it n ls /DATA/.tidyhome) $(in_it n data_sum)" "1 1.1.0 kept $app"

  # The plug is pulled when the new version has just been started. After the start of the server nobody waits for the night, whatever the settings say.
  in_it p docker pull -q 127.0.0.1:5000/probe:1.1.0 >/dev/null
  in_it p env TIDYHOME_CUT=up bash /bench/moves.sh move_to 1.1.0 >/dev/null 2>&1 &
  for _ in {1..300}; do in_it p test -e /run/cut && break; sleep 0.2; done
  is "the change was cut" "$(in_it p cat /run/cut)" up
  in_it p sh -c 'echo TIDY=0 >/etc/tidyhome/settings.conf; sync'   # not before: it would have stopped the change itself
  power_cut p
  is "at the start of the server it is finished" "$(tidy p 0 finish >/dev/null; echo $?) $(in_it p version_now) $(in_it p ls /DATA/.tidyhome/kept/probe | grep -c '^good$') $(rest_of p)" "0 1.1.0 1 nothing"
  is "and after that there is nothing to do" "$(tidy p 0 finish; echo $?)" 0

  # Between the update and the end of the night the new version falls, and Docker starts it again. The whole night, with nothing but the kill put in.
  machine f && in_it f app_at 1.0.0 || return 1
  in_it f sh -c 'cd /var/lib/registry/docker/registry/v2/repositories/probe/_manifests/tags && rm -r 1.[2-6].0 2.0.0'
  tidy f 0 run >/dev/null; app="$(in_it f data_sum)"
  is "it falls after its update: the old one is back before the night ends" "$(night f 'WARM=0; export TIDYHOME_NOW='$((now + 86400))'; before update_apps
    update_apps() { real_update_apps; echo "then $(docker inspect -f "{{.Config.Image}}" probe)" >&2; kill -9 "$(docker inspect -f "{{.State.Pid}}" probe)"; sleep 5; }; tidy_settings; tidy_run' 2>"$T/$GROUP.fell" | grep '^  probe: ')
$(grep "^then" "$T/$GROUP.fell") $(in_it f version_now) $(in_it f data_sum)" "  probe: it has a new version
  probe: one of its containers has stopped or was started again
then 127.0.0.1:5000/probe:1.1.0 1.0.0 $app"
  is "and it is refused, not down" "$(night f 'refused probe 1.1.0 && echo refused; is_down probe || echo up' | xargs)" "refused up"
  gone n; gone p; gone f
}
group_hands() { # the commands a person gives, on whole machines: try, back, off, and uninstall while an update is unfinished
  local n kept=/DATA/.tidyhome/kept/probe
  tidy() { in_it "$1" env TIDYHOME_PATIENCE=12 TIDYHOME_SECOND_LOOK=2 bash /etc/tidyhome/tidyhome "${@:2}" >"$T/$GROUP.$1" 2>&1; echo $?; }   # NAME COMMAND
  told() { grep -c -- "$2" "$T/$GROUP.$1"; }
  cut_up() { # NAME [STEP]: the plug is pulled there, or when the new version has just been started
    in_it "$1" sh -c 'docker pull -q 127.0.0.1:5000/probe:1.1.0 >/dev/null; rm -f /run/cut'
    in_it "$1" env TIDYHOME_CUT="${2:-up}" bash /bench/moves.sh move_to 1.1.0 >/dev/null 2>&1 &
    for _ in {1..300}; do in_it "$1" test -e /run/cut && break; sleep 0.2; done
    is "$1: the change was cut" "$(in_it "$1" cat /run/cut)" "${2:-up}"; power_cut "$1"
  }
  for n in h u; do
    machine "$n" && in_it "$n" app_at 1.0.0 || return 1
    in_it "$n" sh -c 'cd /var/lib/registry/docker/registry/v2/repositories/probe/_manifests/tags && rm -r 1.[2-6].0 2.0.0'
  done
  # Docker is broken, and there never was an update: TidyHome goes all the same.
  in_it u sh -c 'cp -a /etc/tidyhome /run/again; printf "#!/bin/sh\nexit 1\n" >/run/silent; chmod +x /run/silent; mount --bind /run/silent "$(command -v docker)"'
  is "uninstall: Docker is silent, and nothing of an update is there: it goes" "$(tidy u uninstall) $(told u '^TidyHome is removed') $(in_it u sh -c 'ls -d /etc/tidyhome 2>/dev/null')" "0 1 "
  in_it u sh -c 'umount "$(command -v docker)"; mv /run/again /etc/tidyhome'
  is "try: the version of the night works on a copy" "$(tidy h tidy try probe) $(told h '^  probe: from .*:1.0.0 to .*:1.1.0$')$(told h '^This version works on a copy')$(told h '^The app itself stays')" "0 111"
  is "try: the app is as it was, and nothing is left" "$(in_it h version_now), $(in_it h data_says) $(in_it h sh -c 'ls -d /DATA/.tidyhome/try /run/tidyhome-tidy.lock-apps 2>/dev/null; docker ps -aq --filter label=tidyhome.rehearsal' | wc -l)" "1.0.0, whole, step 1 0"
  is "back: there is nothing to go back to" "$(tidy h tidy back probe --yes) $(told h 'There is no version of probe to go back to')" "2 1"
  cut_up h changed
  is "off: TidyHome puts the version before back, and says just that" \
    "$(tidy h tidy off) $(told h '^  probe: its last update was cut off.*, and the version before is there$') $(told h 'by hand') $(told h aside) $(in_it h version_now)" "0 1 0 0 1.0.0"
  cut_up h
  is "off: what was cut off is finished first" "$(tidy h tidy off) $(told h 'may take many minutes') $(in_it h version_now) $(in_it h ls "$kept" | grep -c '^good$')" "0 1 1.1.0 1"
  is "back: not without a question" "$(tidy h tidy back probe) $(told h 'Nothing was changed') $(in_it h version_now)" "2 1 1.1.0"
  is "back: the version before, with its data of then" "$(tidy h tidy back probe --yes) $(in_it h version_now), $(in_it h data_says)" "0 1.0.0, whole, step 1"
  # A rehearsal that was killed, and a Docker that says nothing: with TidyHome gone nobody would take it away.
  in_it h sh -c 'docker network create --label tidyhome.rehearsal=1 left; mkdir -m 700 /DATA/.tidyhome/try; printf "#!/bin/sh\nexit 1\n" >/run/silent; chmod +x /run/silent; mount --bind /run/silent "$(command -v docker)"' >/dev/null
  is "uninstall: what a trial has left cannot be cleared away: nothing is removed" "$(tidy h uninstall) $(told h '^  Docker does not answer') $(told h 'nothing was removed') $(in_it h ls -d /etc/tidyhome/tidy /DATA/.tidyhome/try | wc -l)" "1 1 1 2"
  in_it h sh -c 'umount "$(command -v docker)"'
  is "uninstall: everything goes but the data that were set aside, and it names them" \
    "$(tidy h uninstall) $(told h 'stay in /DATA/.tidyhome')$(told h 'stay in Docker.*docker images$') $(in_it h sh -c 'docker network ls -q --filter label=tidyhome.rehearsal; ls -d /etc/tidyhome /DATA/.tidyhome/try 2>/dev/null; ls /DATA/.tidyhome/aside') $(in_it h version_now)" "0 11 probe 1.0.0"
  cut_up u; in_it u sh -c "echo 99 >$kept/format"
  is "uninstall: it cannot be finished: nothing is removed, and the folder is named" "$(tidy u uninstall) $(told u 'nothing was removed') $(told u "$kept") $(in_it u ls -d /etc/tidyhome/tidy "$kept" | wc -l)" "1 1 1 2"
  in_it u sh -c "echo 1 >$kept/format"
  is "uninstall: what was cut off is finished first" "$(tidy u uninstall) $(told u 'may take many minutes') $(in_it u version_now) $(in_it u sh -c 'ls -d /etc/tidyhome 2>/dev/null; ls /DATA/.tidyhome')" "0 1 1.1.0 kept"
  gone h; gone u
}
group_dates() { # versions of an older line, told by the day they were made
  local at=127.0.0.1:5000/probe newest="0: it has the newest version | ok" i
  machine d || return 1
  for i in "3.0.0 2030-01-01" "14.3.8 2021-04-01" "14.3.9 2021-05-01" "20.4.1 2020-04-01" "21.0.0 2019-01-01" "22.0.0 2019-01-01" "23.0.0 1970-01-01"; do made_like d "${i% *}" 1.1.0 "${i#* }" || return 1; done
  # The week of the big step is over in all of these but the last.
  old() { tonight d "$1" 'too_soon() { return 1; }; tags() { printf "%s\n" 1.0.0 '"$2"'; }; '"${3:-}"; }
  in_it d app_at 1.0.0
  is "two old lines, and then a good one" "$(old 0 '14.3.8 14.3.9 20.4.1 30.0.0' 'before fetch; fetch() { [[ "$2" != *30.0.0 ]] || { WHY="asked for 30"; return 1; }; real_fetch "$@"; };')" "1: asked for 30 | failed asked for 30"
  is "both are written down, for good" "$(in_it d cat /etc/tidyhome/state/old-lines)" $'probe\t'"$at:14.3.9"$'\nprobe\t'"$at:20.4.1"
  is "their images are gone" "$(images_of d)" 1.0.0
  is "up to date, and nothing is fetched again" "$(old 40 '14.3.8 14.3.9 20.4.1'; in_it d sh -c 'cat /run/pulls 2>/dev/null; echo none')" "$newest"$'\nnone'
  is "another app is not meant" "$(night d 'printf "other\t%s\n" "$IMAGE:3.0.0" >>/etc/tidyhome/state/old-lines; old_lines probe $IMAGE; old_lines probe $IMAGE/more; old_lines other $IMAGE')" "<=$at:14.3.9"$'\n'"<=$at:20.4.1"$'\n'"<=$at:3.0.0"
  forget d
  is "three downloads a night" "$(old 0 '14.3.9 20.4.1 21.0.0 22.0.0'; in_it d sh -c 'wc -l </run/pulls')" "0: its registry has versions of older lines, the rest is looked at tomorrow | ok"$'\n3'
  is "the rest the next night" "$(old 1 '14.3.9 20.4.1 21.0.0 22.0.0'; in_it d cat /run/pulls)" "$newest"$'\npull '"$at:22.0.0"
  forget d
  is "it cannot be written down: not taken, and not for well" "$(old 0 14.3.9 'before keep; keep() { [ "$1" != old-lines ] && real_keep "$@"; };')" \
    "1: which versions are of an older line could not be written down | failed which versions are of an older line could not be written down"
  forget d
  is "no true day, and far ahead" "$(old 0 23.0.0)" "$newest"
  is "no true day, and the next one" "$(made_like d 2.1.0 1.1.0 1970-01-01; old 0 2.1.0 | sed -n 2p)" "move $at:2.1.0"
  is "a newer day, and far ahead" "$(forget d; old 0 3.0.0 | sed -n 2p)" "move $at:3.0.0"
  # Lines that are built side by side. The day before or the weeks before say nothing; years do.
  is "older by half a year is another line" "$(night d 'for i in 179 180; do of_old_line 1700000000 1.0.0 $((1700000000 - i * 86400)) 2.0.0 && echo $i; done')" 180
  made_like d 6.2.24 1.0.0 2026-12-19; made_like d 6.2.25 1.1.0 2026-12-10; made_like d 7.4.12 1.1.0 2026-11-28; made_like d 8.12.2 1.1.0 2026-12-21; in_it d app_at 6.2.24
  local lines='tags() { printf "%s\n" 6.2.24 7.4.12 8.12.2; };'
  is "a patch of now newer than the next major version by weeks: that one, after its wait" "$(forget d; tonight d 0 "$lines"; tonight d 7 "$lines" | sed -n 2p)" "0: a big step waits for a week | ok"$'\n'"move $at:7.4.12"
  is "a patch that was made before a new build of the one of now" "$(forget d; tonight d 0 'tags() { printf "%s\n" 6.2.24 6.2.25; };' | sed -n 2p)" "move $at:6.2.25"
  # And the present one is without a day.
  made_like d 1.0.1 1.0.0 1970-01-01; in_it d app_at 1.0.1; forget d
  is "the present one has no day, and the new one is far ahead" "$(old 0 3.0.0; in_it d sh -c 'cat /run/pulls 2>/dev/null; echo none')" $'0: the next version there is lies too far ahead | ok\nnone'
  is "the present one has no day, and it is the next one" "$(old 0 2.0.0 | sed -n 2p)" "move $at:2.0.0"
}
group_latest() { # a tag that moves
  local at=127.0.0.1:5000/probe app one two newest="0: it has the newest version | ok" wait="0: a big step waits for a week | ok"
  local can="0: it has the newest version it can have | ok" not="0: what its tag points at now is not its next version | ok" shared="another app or container uses the same tag of its image" no=$'1: a newer version did not work here | failed a newer version did not work here'
  machine l || return 1
  digest() { in_it l sh -c 'curl -fsSI -H "Accept: application/vnd.docker.distribution.manifest.v2+json" http://127.0.0.1:5000/v2/probe/manifests/'"$1"' | tr -d "\r" | sed -n "s/^Docker-Content-Digest: //Ip"'; }
  # One image under two digests: the manifest is written in another way.
  anew() { in_it l python3 -c 'import sys, urllib.request as u
at = "http://127.0.0.1:5000/v2/probe/manifests/"; kind = "application/vnd.docker.distribution.manifest.v2+json"
m = u.urlopen(u.Request(at + sys.argv[1], headers={"Accept": kind})).read(); u.urlopen(u.Request(at + "latest", m + b"\n", {"Content-Type": kind}, method="PUT"))' "$1"; }
  in_it l app_at latest; app="$(same_app l)"
  is "it has not moved" "$(tonight l 0; in_it l sh -c 'cat /run/pulls 2>/dev/null; echo none')" "$newest"$'\nnone'
  in_it l latest_is 1.1.0; one="$(digest 1.1.0)"
  # Two apps with this tag: an update would move it under the other one as well.
  in_it l docker create --name second --label com.docker.compose.project=second --label com.docker.compose.project.working_dir=/var/lib/casaos/apps/second "$at" >/dev/null
  two="$(in_it l docker inspect -f '{{.Id}} {{.Image}}' second)"
  is "another app uses the same tag, be it a stopped one: left alone, and nothing is fetched" "$(tonight l 0; in_it l sh -c 'cat /run/pulls 2>/dev/null; echo none')" "1: $shared | skipped $shared"$'\nnone'
  is "and neither is touched" "$(same_app l) $(in_it l docker inspect -f '{{.Id}} {{.Image}}' second)" "$app $two"
  in_it l docker rm second >/dev/null; forget l
  is "it has moved" "$(tonight l 0)" $'try '"$at@$one"$'\nmove '"$at@$one"$'\n0: it has a new version | ok'
  is "the tag on this server has not" "$(in_it l docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.version"}}' "$at:latest")" 1.0.0
  forget l
  is "it does not work here" "$(tonight l 0 'PASSES=1 SAID=no;' | tail -n 1)" "1: no | failed no"
  is "its image is gone, that of now is not" "$(in_it l sh -c 'docker image ls -q --no-trunc | wc -l')" 1
  is "refused, and not fetched every night" "$(tonight l 1; in_it l sh -c 'cat /run/pulls 2>/dev/null; echo none')" $'1: a newer version did not work here | failed a newer version did not work here\nnone'
  is "nor another one that week: whether it is newer nobody can tell" "$(in_it l latest_is 1.3.0; tonight l 2; in_it l sh -c 'cat /run/pulls 2>/dev/null; echo none'; tonight l 8 | sed -n 2p)" "$no"$'\nnone\n'"move $at@$(digest 1.3.0)"
  in_it l latest_is 1.1.0
  is "a person has sent it back" "$(forget l; tonight l 1 'refuse probe '"$one"' always; app_failed probe "its registry was not reached" 1;')" "$can"
  is "the next one is taken" "$(in_it l latest_is 1.3.0; tonight l 2 | sed -n 2p)" "move $at@$(digest 1.3.0)"
  is "a week later again" "$(in_it l latest_is 1.1.0; forget l; tonight l 0 'PASSES=1;' >/dev/null; tonight l 8 | sed -n 2p)" "move $at@$one"

  in_it l latest_is 2.0.0; two="$(digest 2.0.0)"; forget l
  is "a big step by its label waits" "$(tonight l 0; tonight l 6)" "$wait"$'\n'"$wait"
  is "it is fetched once" "$(in_it l sh -c 'cat /run/pulls 2>/dev/null; echo none')" none
  is "for a week" "$(tonight l 7 | sed -n 2p)" "move $at@$two"
  images() { in_it l docker image ls --digests --format '{{.Digest}}' "$at" | sort -u | grep -c sha256; }
  forget l; made_like l latest 2.0.0 2030-01-01 2.0.1; tonight l 0 >/dev/null; made_like l latest 2.0.0 2030-01-02 2.0.2
  is "another one while it waits: only its image stays" "$(images; tonight l 1; images; tonight l 2; in_it l sh -c 'cat /run/pulls 2>/dev/null; echo none')" $'2\n'"$wait"$'\n2\n'"$wait"$'\nnone'
  is "it stays while the registry is not reached" "$(tonight l 3 'digest_of() { registry_gave_up 1 "its registry was not reached"; };' >/dev/null; images)" 2
  made_like l latest 2.0.0 2030-01-03 2.0.0+ds1
  is "a label that is no tag, for it has a plus" "$(forget l; tonight l 0)" "$wait"
  made_like l latest 1.1.0 2030-01-01 -; forget l
  is "without a label it does not wait" "$(tonight l 0 | sed -n 2p)" "move $at@$(digest latest)"
  made_like l latest 1.1.0 2021-01-01 1.1.0; forget l
  is "it points back, and is fetched once" "$(tonight l 0; tonight l 1; in_it l sh -c 'cat /run/pulls 2>/dev/null; echo none')" "$not"$'\n'"$not"$'\nnone'
  made_like l latest 1.1.0 "$(date -d yesterday +%F)" 0.9.0; forget l
  is "it points back by a day" "$(tonight l 0)" "$not"
  forget l
  in_it l latest_is 1.1.0; tonight l 0 'PASSES=1 SAID=no;' >/dev/null; anew 1.1.0
  is "a refused image under another digest" "$(tonight l 1 'refusals() { :; };'; in_it l sh -c 'sed "s/^pull //" /run/pulls | xargs docker image inspect 2>/dev/null'; tonight l 2; in_it l sh -c 'cat /run/pulls 2>/dev/null; echo none')" "$no"$'\n[]\n'"$no"$'\nnone'
  in_it l latest_is 1.1.0; forget l; tonight l 0 'PASSES=1;' >/dev/null; in_it l sed -i 's/^[0-9]*/always/' /etc/tidyhome/state/refused-probe; anew 1.1.0
  is "one that a person has sent back, too: for good, and no failure" "$(tonight l 9; in_it l sh -c 'cat /etc/tidyhome/state/refused-probe' | grep -c "^always.$(digest latest)"; tonight l 60; in_it l sh -c 'cat /run/pulls 2>/dev/null; echo none')" "$can"$'\n1\n'"$can"$'\nnone'
  anew 1.0.0; forget l
  differs "another digest" "$(digest latest)" "$(digest 1.0.0)"
  is "of the same image is nothing new" "$(tonight l 0)" "$newest"
  is "the registry does not know it" "$(tonight l 0 'digest_of() { registry_gave_up 0 "$UNKNOWN"; };')" "1: its registry does not know it | skipped its registry does not know it"
  is "the app is the same" "$(same_app l)" "$app"
}

T="$(mktemp -d)" || exit 1
trap 'jobs -p | xargs -r kill 2>/dev/null; wait; bench_close; rm -rf "$T"' EXIT
trap 'exit 130' INT TERM
bench_open || { echo "FAIL  the image of the machine could not be made"; exit 1; }
echo "      the machine is ready after $SECONDS s"
one() { # GROUP
  # shellcheck disable=SC2034 # GROUP is for bench.sh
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
