#!/bin/bash
# The updates of apps with a real Docker, on machines in containers: TIDYHOME_TEST=1 bash tests/update.test.sh [GROUP]
# Without a GROUP all of them run at the same time. Needs root, Docker and the internet (once, to make the image of the machine).
# For now the bench proves itself: every version of its app is as bad as it is said to be, and a power cut is one.
# shellcheck disable=SC2016
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
GROUPS_ALL="bad good late power"
[ "${TIDYHOME_TEST:-0}" = 1 ] || { echo "It starts privileged containers. On a Linux you can throw away: TIDYHOME_TEST=1 bash tests/update.test.sh" >&2; exit 1; }
[ "$(id -u)" = 0 ] || { echo "run it as root" >&2; exit 1; }
for i in /etc/tidyhome /var/lib/casaos; do [ ! -e "$i" ] || { echo "$i is there: this is somebody's server" >&2; exit 1; }; done
[ $# = 0 ] || [[ " $GROUPS_ALL " = *" $1 "* ]] || { echo "groups: $GROUPS_ALL" >&2; exit 1; }
# A group that GitHub does not know would never run there.
grep -qF "group: [${GROUPS_ALL// /, }]" .github/workflows/ci.yml || { echo "FAIL  .github/workflows/ci.yml names other groups than $GROUPS_ALL"; exit 1; }
. tests/update/bench.sh

bad=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\", not \"$3\""; bad=1; fi; }
differs() { if [ -n "$2" ] && [ "$2" != "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\""; bad=1; fi; }
restarts() { in_it "$1" docker inspect -f '{{.State.Status}} {{.RestartCount}}' probe; }

group_good() {
  local sum again now i
  machine a || return 1
  is "Docker of ZimaOS 1.8.1" "$(in_it a docker version -f '{{.Server.Version}} {{.Client.Version}}')" "27.5.1 27.5.1"
  is "compose of ZimaOS 1.8.1" "$(in_it a docker compose version --short 2>/dev/null)" 2.32.4
  is "live-restore, overlay2" "$(in_it a docker info -f '{{.LiveRestoreEnabled}} {{.Driver}}' 2>/dev/null)" "true overlay2"
  is "/root is read-only" "$(in_it a sh -c 'touch /root/x 2>/dev/null && echo written || echo no')" no
  is "find is the one of BusyBox" "$(in_it a sh -c 'find --help 2>&1 | head -1 | cut -d" " -f1')" BusyBox
  is "the files of this worktree" "$(in_it a cat /etc/tidyhome/tidy | cksum)" "$(cksum <src/tidy)"

  in_it a app_at 1.0.0; is "1.0.0 is installed" "$(in_it a version_now)" 1.0.0
  is "with the labels compose gives" "$(in_it a docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}} {{index .Config.Labels "com.docker.compose.project.config_files"}}' probe)" \
    "/var/lib/casaos/apps/probe /var/lib/casaos/apps/probe/docker-compose.yml"
  sum="$(in_it a data_sum)"
  is "the checksum of the data is one" "${#sum} $(in_it a data_sum)" "64 $sum"
  in_it a docker restart probe >/dev/null; in_it a app_at 1.0.0
  is "a restart changes no data" "$(in_it a version_now) $(in_it a data_sum)" "1.0.0 $sum"
  again="$(in_it a sh -c 'cp -a /DATA/AppData/probe/data /DATA/copy && cd /DATA/copy/files && bash /bench/inside.sh data_sum /DATA/copy')"
  is "a whole copy has the same checksum" "$again" "$sum"
  for i in 'chmod 601 ./-rf' 'chown 1000:1002 large' 'mv nothing something' 'printf X | dd of=large bs=1 seek=2000000 conv=notrunc 2>/dev/null' 'ln -sfn /elsewhere link' 'rmdir empty'; do
    now="$(in_it a sh -c "cd /DATA/copy/files && $i && bash /bench/inside.sh data_sum /DATA/copy")"
    differs "the checksum sees: $i" "$now" "$again"; again="$now"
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

group_bad() {
  local sum at
  machine a || return 1
  in_it a app_at 1.0.0; sum="$(in_it a data_sum)"
  if in_it a app_at 1.2.0; then at=answers; else at="no answer"; fi
  is "1.2.0 ends at once" "$at $(in_it a page_code)" "no answer 000"
  is "and leaves the data alone" "$(in_it a data_sum)" "$sum"
  in_it a app_at 1.4.0; is "1.4.0 runs and answers 500" "$(in_it a page_code) $(restarts a)" "500 running 0"
  in_it a app_at 1.1.0; is "its database is good: 1.1.0 reads it" "$(in_it a version_now)" 1.1.0
  in_it a app_at 1.5.0; is "1.5.0 runs and answers 500" "$(in_it a page_code) $(restarts a)" "500 running 0"
  in_it a app_at 1.1.0; is "its database is spoilt: 1.1.0 cannot read it" "$(in_it a page_code)" 500

  machine b || return 1
  in_it b app_at 1.0.0; sum="$(in_it b data_sum)"
  # As a rehearsal: a copy of the data, a network with no way out, no published port.
  in_it b cp -a /DATA/AppData/probe/data /DATA/copy
  in_it b docker network create --internal inside >/dev/null
  in_it b docker run -d --name try --network inside -v /DATA/copy:/data 127.0.0.1:5000/probe:1.6.0 >/dev/null 2>&1
  at="$(in_it b docker inspect -f '{{.NetworkSettings.Networks.inside.IPAddress}}' try)"
  for _ in {1..50}; do [ "$(in_it b page_code "$at")" = 000 ] || break; sleep 0.2; done
  is "1.6.0 works on a copy" "$(in_it b page_code "$at")" 200
  is "the copy is not the data" "$(in_it b data_sum)" "$sum"
  in_it b app_at 1.6.0; is "1.6.0 answers 500 in place" "$(in_it b page_code) $(restarts b)" "500 running 0"
  differs "and has changed the data" "$(in_it b data_sum)" "$sum"
}

group_late() {
  local began ended
  machine a || return 1
  in_it a app_at 1.3.0; is "1.3.0 works at first" "$(in_it a version_now) $(restarts a)" "1.3.0 running 0"
  began="$(in_it a docker inspect -f '{{.State.StartedAt}}' probe)"
  for _ in {1..60}; do [[ "$(restarts a)" = *" 0" ]] || break; sleep 1; done
  ended="$(in_it a docker inspect -f '{{.State.FinishedAt}}' probe)"
  is "and ends by itself after 40 seconds" "$((($(date -d "$ended" +%s%3N) - $(date -d "$began" +%s%3N)) / 1000)) $(in_it a sh -c 'docker logs probe 2>&1 | head -1')" "40 probe 1.3.0 ends"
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
  is "it works, with its data" "$(in_it a version_now) $(in_it a data_sum)" "1.0.0 $sum"
  is "a container without a restart policy stays off" "$(in_it a docker inspect -f '{{.State.Running}}' alone)" false
  is "the registry is back" "$(in_it a docker pull -q 127.0.0.1:5000/probe:2.0.0)" 127.0.0.1:5000/probe:2.0.0
  gone a; is "a machine that is gone leaves nothing" "$(docker ps -aq --filter "name=$(box a)")" ""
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
exit $rc
