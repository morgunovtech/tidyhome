#!/bin/bash
# The change to a new version and the way back, on the bench of tests/update.test.sh: TIDYHOME_TEST=1 bash tests/move.test.sh [GROUP]
# Without a GROUP all of them run at the same time. Needs root, Docker and the internet (once, to make the image of the machine).
# The plug is pulled after every step, and a second time while the next night puts it right: the app must work after that, with
# data that are all old or all new.
# shellcheck disable=SC2016,SC2030,SC2031  # words of other shells; a group and a check may have a T of their own
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
GROUPS_ALL="ages back begin file finish hand move parts person tag together"
[ "${TIDYHOME_TEST:-0}" = 1 ] || { echo "It starts privileged containers. On a Linux you can throw away: TIDYHOME_TEST=1 bash tests/move.test.sh" >&2; exit 1; }
[ "$(id -u)" = 0 ] || { echo "run it as root" >&2; exit 1; }
for i in /etc/tidyhome /var/lib/casaos; do [ ! -e "$i" ] || { echo "$i is there: this is somebody's server" >&2; exit 1; }; done
[ $# = 0 ] || [[ " $GROUPS_ALL " = *" $1 "* ]] || { echo "groups: $GROUPS_ALL" >&2; exit 1; }
# A group that GitHub does not know would never run there.
grep -qF "group: [${GROUPS_ALL// /, }]" .github/workflows/ci.yml || { echo "FAIL  .github/workflows/ci.yml names other groups than $GROUPS_ALL"; exit 1; }
. tests/update/bench.sh

bad=0
is() { if [ -n "$3" ] && [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\", not \"$3\""; bad=1; fi; }
like() { if [ -n "$3" ] && [[ "$2" = *"$3"* ]]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\", without \"$3\""; bad=1; fi; }
night() { in_it "$1" bash /bench/moves.sh "${@:2}"; }   # NAME COMMAND [ARGUMENTS…]
installed() { # NAME [VERSION]: a machine with the app, which Docker starts again whatever happened: the hardest case for a way back
  machine "$1" && in_it "$1" app_at "${2:-1.0.0}" || return 1
  in_it "$1" sh -c 'cd /var/lib/casaos/apps/probe && sed -i "s/restart: .*/restart: always/" docker-compose.yml && DOCKER_CONFIG=/run/bench-docker docker compose up -d' >/dev/null 2>&1
  answers "$1"
}
answers() { local _; for _ in {1..80}; do [ "$(in_it "$1" page_code)" != 200 ] || return 0; sleep 0.2; done; echo "FAIL  $1: the app does not answer"; bad=1; }   # NAME
has() { in_it "$1" docker pull -q "127.0.0.1:5000/probe:$2" >/dev/null; }   # NAME VERSION: it is on the server
how_it_is() { in_it "$1" sh -c 'docker inspect -f "{{.Id}} {{.State.StartedAt}} {{.HostConfig.RestartPolicy.Name}}" $(docker ps -aq --no-trunc | sort); cksum /var/lib/casaos/apps/*/docker-compose.yml; ls -R /DATA/.tidyhome | cksum'; }   # NAME
policy() { in_it "$1" docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' "${2:-probe}"; }
side_by_side() { # FUNCTION CASE…: each case in a machine of its own
  local i n=0 fun="$1"; shift
  for i; do
    # Two at a time in one group: the other groups want the processors too.
    while [ "$(jobs -rp | wc -l)" -ge "${SIDE:-2}" ]; do wait -n; done
    n=$((n + 1))
    # shellcheck disable=SC2086 # a case is some words
    { bad=0; "$fun" $i; echo "$bad" >"$T/$GROUP.$n.bad"; } >"$T/$GROUP.$n" 2>&1 &
  done
  wait
  for ((i = 1; i <= n; i++)); do cat "$T/$GROUP.$i"; [ "$(cat "$T/$GROUP.$i.bad")" = 0 ] || bad=1; done
}
stop_at() { # NAME STEP COMMAND…: the plug is pulled when this step is reached. PULL=TERM: systemd ends the night there, and the machine runs on
  local job _
  in_it "$1" rm -f /run/cut
  in_it "$1" env TIDYHOME_CUT="$2" bash /bench/moves.sh "${@:3}" >"$T/$GROUP.$1.out" 2>&1 & job=$!
  for _ in {1..400}; do in_it "$1" test -e /run/cut && break; kill -0 "$job" 2>/dev/null || break; sleep 0.2; done
  is "$1: it was cut at $2" "$(in_it "$1" cat /run/cut 2>/dev/null || tail -n 3 "$T/$GROUP.$1.out")" "$2"
  if [ "${PULL:-}" = TERM ]; then in_it "$1" pkill -TERM -f 'moves[.]sh|sleep 300'; wait "$job"; else power_cut "$1"; kill "$job" 2>/dev/null; fi
}
cut_case() { # STEP VERSION OUTCOME [SECOND STEP]: OUTCOME is old or new
  local n="$1" old was state
  installed "$n" || { is "$n: a machine" no yes; return; }
  has "$n" "$2"; old="$(in_it "$n" data_sum)"
  stop_at "$n" "$1" move_to "$2"
  case "$n" in halted|half-back|copied-back) is "$n: after the power cut nothing of it runs" "$(in_it "$n" docker inspect -f '{{.State.Running}}' probe)" false ;; esac
  [ -z "${4:-}" ] || stop_at "$n" "$4" night
  is "$n: the night ends it" "$(night "$n" night)" yes
  if [ "$3" = old ]; then
    is "$n: the old version works" "$(in_it "$n" version_now)" 1.0.0
    is "$n: with its data to the last byte" "$(in_it "$n" data_sum)" "$old"
    is "$n: nothing is left of the change" "$(night "$n" marks_left)" none
    like "$n: its file names the old one" "$(in_it "$n" cat /var/lib/casaos/apps/probe/docker-compose.yml)" "image: 127.0.0.1:5000/probe:1.0.0"
    was=no; [ "$2" != 1.6.0 ] || was=yes
    is "$n: is the new version refused?" "$(night "$n" 'refused probe '"$2"' && echo yes || echo no')" "$was"
  else
    is "$n: the new version works" "$(in_it "$n" version_now)" "$2"
    is "$n: with its data" "$(in_it "$n" data_says), $(in_it "$n" cat /DATA/AppData/probe/data/files/new)" "whole, step 2, new"
    is "$n: the copy is kept" "$(night "$n" marks_left)" "probe:good,started"
  fi
  is "$n: Docker starts it as before" "$(policy "$n") $(in_it "$n" docker ps -aq | wc -l)" "always 1"
  state="$(how_it_is "$n")"
  is "$n: a second night finds nothing to do" "$(night "$n" night)" yes
  is "$n: and changes nothing" "$(how_it_is "$n")" "$state"
  gone "$n"
}
group_begin() { side_by_side cut_case "half 1.1.0 old" "copied 1.1.0 old" "started 1.1.0 old tags-back" "filed 1.1.0 old file-back" "changed 1.1.0 old woken"; }
group_finish() { side_by_side cut_case "created 1.1.0 old tags-back" "torn 1.1.0 old file-back" "bare 1.1.0 old tags-back" "up 1.1.0 new good" "good 1.1.0 new"; }
group_back() {
  side_by_side cut_case "back 1.6.0 old half-back" "halted 1.6.0 old copied-back" "half-back 1.6.0 old halted" "copied-back 1.6.0 old half-back" \
    "data-back 1.6.0 old file-back" "file-back 1.6.0 old tags-back" "tags-back 1.6.0 old woken" "woken 1.6.0 old file-back" "buried 1.6.0 old" "up 1.6.0 old buried"
}

group_move() {
  side_by_side move_case good bad impossible unmoved unknown
}
move_case() {
  local n="$1" old was
  installed "$n" || return 1
  old="$(in_it "$n" data_sum)"
  case "$n" in
    good)
      has "$n" 1.1.0
      is "nothing new: nothing is done" "$(night "$n" 'said move probe ""')" "4: there is no new version for it"
      is "an app that is switched off is left alone" "$(in_it "$n" docker stop -t 1 probe >/dev/null; night "$n" move_to 1.1.0; in_it "$n" docker start probe >/dev/null; sleep 1)" "4: it is switched off"
      is "a version that is not here" "$(night "$n" move_to 2.0.0)" "4: the new version is not on this server"
      is "and nothing was changed" "$(night "$n" marks_left) $(in_it "$n" ls -A /DATA/.tidyhome | xargs) $(in_it "$n" version_now)" "none  1.0.0"
      is "1.0.0 to 1.1.0, the whole way" "$(night "$n" update_to 1.1.0)" yes
      is "it works, with its data" "$(in_it "$n" version_now), $(in_it "$n" data_says)" "1.1.0, whole, step 2"
      is "the copy is as the data were" "$(in_it "$n" data_sum /DATA/.tidyhome/kept/probe/data/1)" "$old"
      is "and is marked as good" "$(night "$n" marks_left)" "probe:good,started"
      is "the mark was there before the file changed" "$(in_it "$n" sh -c 'grep -xn "started\|filed" /run/steps | tail -n 2 | cut -d: -f2 | xargs')" "started filed"
      is "nobody else can look into it" "$(in_it "$n" stat -c '%a %u' /DATA/.tidyhome /DATA/.tidyhome/kept /DATA/.tidyhome/kept/probe | xargs)" "700 0 700 0 700 0"
      is "the next update takes the place of the copy" "$(has "$n" 2.0.0; night "$n" move_to 2.0.0) $(in_it "$n" cut -f2 /DATA/.tidyhome/kept/probe/images) $(in_it "$n" ls /DATA/.tidyhome)" "yes 127.0.0.1:5000/probe:1.1.0 kept" ;;
    bad)
      has "$n" 1.6.0; night "$n" 'other_app files -v /DATA:/all'   # a file manager is no reason not to go back
      is "1.6.0 is good on a copy only" "$(night "$n" update_to 1.6.0)" "1: it does not answer as it did before"
      is "the old one is back" "$(in_it "$n" version_now) $(policy "$n")" "1.0.0 always"
      is "with its data to the last byte" "$(in_it "$n" data_sum)" "$old"
      is "what the new one wrote is set aside" "$(in_it "$n" sh -c 'cd /DATA/.tidyhome/aside/probe/*/data/1 && cat files/new "files/of a person/with a space" && bash /bench/inside.sh data_says "$PWD"' | xargs)" "new changed whole, step 2"
      is "it is refused for seven days" "$(night "$n" 'for i in 0 6 8; do days $i refused probe 1.6.0 && echo $i; done' | xargs)" "0 6"
      is "refused for good is for good" "$(night "$n" 'refuse probe 1.6.0 always; refuse probe 1.7.0; days 400 refusals probe')" 1.6.0
      is "and so is its image, whatever it is called" "$(night "$n" 'refused probe "$(image_id "$IMAGE:1.6.0")" && echo yes')" yes ;;
    unmoved) # it does not come to a start of the new version
      has "$n" 1.1.0; was="$(in_it "$n" docker inspect -f '{{.Id}} {{.State.StartedAt}}' probe)"
      is "the file cannot be written" "$(night "$n" 'before put; put() { [ "$2" != "$KEPT/new.yml" ] || return 1; real_put "$@"; }; move_to 1.1.0')" "4: its docker-compose.yml could not be changed"
      is "nobody was stopped for that" "$(in_it "$n" docker inspect -f '{{.Id}} {{.State.StartedAt}}' probe) $(night "$n" marks_left)" "$was none"
      is "it cannot be started" "$(night "$n" 'before up; up() { [ -e /run/once ] || { : >/run/once; return 1; }; real_up "$@"; }; move_to 1.1.0')" "1: the new version could not be started"
      is "its data were not touched for that" "$(in_it "$n" version_now) $(in_it "$n" sh -c 'cat /DATA/AppData/probe/data/files/new; ls -A /DATA/.tidyhome') $(night "$n" 'refusals probe | grep -v sha256')" $'1.0.0 new\nkept 1.1.0' ;;
    unknown) # whether it works cannot be told
      has "$n" 1.1.0
      is "not known" "$(night "$n" 'works() { WHY="its page did not come in time"; return 2; }; move_to 1.1.0')" "2: its page did not come in time"
      is "it runs on, and the copy stays" "$(in_it "$n" version_now) $(night "$n" marks_left)" "1.1.0 probe:started"
      is "nor in the next night" "$(night "$n" 'works() { WHY="its page did not come in time"; return 2; }; night') $(in_it "$n" version_now) $(night "$n" marks_left)" "1: its page did not come in time 1.1.0 probe:started"
      like "the status says so" "$(in_it "$n" cat /etc/tidyhome/state/apps)" "its last update is not finished: its page did not come in time"
      is "no other update before that" "$(has "$n" 2.0.0; night "$n" move_to 2.0.0)" "4: its last update is not finished"
      is "then it is known" "$(night "$n" night) $(night "$n" marks_left)" "yes probe:good,started" ;;
    impossible) # the image of the version before goes while the new one is looked at
      has "$n" 1.6.0
      like "there is no way back" "$(night "$n" 'before works; works() { docker inspect -f "{{.Id}}" probe >/dev/null; real_works "$@"; local rc=$?; docker rmi -f 127.0.0.1:5000/probe:1.0.0 >/dev/null; return $rc; }; move_to 1.6.0')" "3: the image of the version before is not on this server any more"
      is "the copy is there" "$(in_it "$n" data_sum /DATA/.tidyhome/kept/probe/data/1)" "$old"
      like "and the journal names it" "$(in_it "$n" cat /DATA/journal)" "Its data from before are in /DATA/.tidyhome/kept/probe"
      is "nothing was brought back halfway" "$(in_it "$n" data_says) $(night "$n" marks_left)" "whole, step 2 probe:started"
      like "the next night cannot either" "$(night "$n" night)" "1: "
      like "and says that it is down" "$(in_it "$n" cat /etc/tidyhome/state/status.json)" '"down":["probe"]'
      has "$n" 1.0.0
      is "with the image there again it can" "$(night "$n" night) $(in_it "$n" version_now)" "yes 1.0.0"
      is "with the old data" "$(in_it "$n" data_sum)" "$old"
      like "and it is not down any more" "$(in_it "$n" sh -c 'cat /etc/tidyhome/state/status.json 2>/dev/null; echo "; is down: "; cut -f1,2 /etc/tidyhome/state/apps')" $'is down: \nprobe\tfailed' ;;
  esac
  gone "$n"
}

# Its docker-compose.yml, written in every way that Compose can read and a person may use
ODD='name: probe\r
services:\r
  # image: 127.0.0.1:5000/probe:1.0.0\r
  "probe":   # the main one\r
      image:   "127.0.0.1:5000/probe:1.0.0"   # image: 127.0.0.1:5000/probe:1.0.0\r
      container_name: probe\r
      restart: always\r
      labels:\r
          image: 127.0.0.1:5000/probe:1.0.0\r
          note: "image: 127.0.0.1:5000/probe:1.0.0"\r
      ports: ["8080:8080"]\r
\r
      volumes: [/DATA/AppData/probe/data:/data]\r
  second:\r
      image: 127.0.0.1:5000/probe:1.0.0\r
      container_name: second\r
      command: ["sleep", "100000"]\r
      entrypoint: []\r
      environment:\r
          image: 127.0.0.1:5000/probe:1.0.0\r
x-casaos: {main: probe, image: "127.0.0.1:5000/probe:1.0.0"}\r
# the end, without a line end'
group_file() {
  local want i
  machine f && in_it f app_at 1.0.0 || return 1
  has f 1.1.0; has f 1.6.0
  # shellcheck disable=SC2059 # it is a format
  printf "$ODD" >"$T/f.yml"; docker exec -i "$(box f)" sh -c 'cat >/run/odd.yml' <"$T/f.yml"
  want="$(sed -e '5s/probe:1.0.0"/probe:1.1.0"/' -e '15s/1\.0\.0/1.1.0/' "$T/f.yml" | cksum)"
  is "only the two lines change" "$(night f 'swapped /run/odd.yml "$(printf "probe\t$IMAGE:1.0.0\t$IMAGE:1.1.0\nsecond\t$IMAGE:1.0.0\t$IMAGE:1.1.0")"' | cksum)" "$want"
  is "of one service only: the other stays" "$(night f 'swapped /run/odd.yml "$(printf "second\t$IMAGE:1.0.0\t$IMAGE:1.1.0")"' | cksum)" "$(sed '15s/1\.0\.0/1.1.0/' "$T/f.yml" | cksum)"
  for i in 'services: {probe: {image: "127.0.0.1:5000/probe:1.0.0"}}' $'x-base: &base\n  image: 127.0.0.1:5000/probe:1.0.0\nservices:\n  probe:\n    <<: *base' \
    $'services:\n  probe:\n    image: >-\n      127.0.0.1:5000/probe:1.0.0' $'services:\n  probe: &p\n    image: 127.0.0.1:5000/probe:1.0.0\n  other:\n    <<: *p'; do
    in_it f sh -c 'mkdir -p /var/lib/casaos/apps/odd; printf "%s\n" "$1" >/var/lib/casaos/apps/odd/docker-compose.yml' _ "$i"
    is "left alone: $(head -c 40 <<<"${i//$'\n'/ }")…" "$(night f 'finish_rest; read_spec odd; said new_file odd "$(printf "probe\t$IMAGE:1.0.0\t$IMAGE:1.1.0")" /run/new.yml')" "1: its image is not written out in docker-compose.yml"
  done
  in_it f rm -rf /var/lib/casaos/apps/odd

  # The whole way with this file, and with owner and rights of its own.
  in_it f sh -c 'cd /var/lib/casaos/apps/probe && docker rm -f probe >/dev/null && cat /run/odd.yml >docker-compose.yml && chown 1000:1001 docker-compose.yml && chmod 640 docker-compose.yml && DOCKER_CONFIG=/run/x docker compose up -d' >/dev/null 2>&1
  # What ZimaOS has noted beside it, and its panel
  in_it f bash -c 'cd /var/lib/casaos/apps/probe && mkdir -p .zimaapp/package .zimaapp/relocated /run/casaos && printf "services:\n  probe:\n    image: 127.0.0.1:5000/probe:1.0.0\n" | tee .zimaapp/package/docker-compose.override.yml >.zimaapp/relocated/docker-compose.yml
    echo http://127.0.0.1:18099/ >/run/casaos/app-management.url
    cat >/run/panel.py <<"X"
import http.server
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        open("/run/asked", "a").write(self.path + " " + self.rfile.read(int(self.headers["Content-Length"])).decode() + "\n")
        self.send_response(200); self.end_headers()
http.server.HTTPServer(("127.0.0.1", 18099), H).serve_forever()
X
 '; answers f
  is "such a file is moved" "$(night f move_to 1.1.0)" yes
  is "and is the same but for that" "$(in_it f cat /var/lib/casaos/apps/probe/docker-compose.yml | cksum)" "$want"
  is "its owner and rights too" "$(in_it f stat -c '%u:%g %a' /var/lib/casaos/apps/probe/docker-compose.yml)" "1000:1001 640"
  is "both services are new" "$(in_it f docker inspect -f '{{.Config.Image}}' probe second | xargs)" "127.0.0.1:5000/probe:1.1.0 127.0.0.1:5000/probe:1.1.0"
  is "the notes of ZimaOS too" "$(in_it f sh -c 'cd /var/lib/casaos/apps/probe/.zimaapp && grep -h image: package/* relocated/* | sort -u | xargs')" "image: 127.0.0.1:5000/probe:1.1.0"
  is "its panel did not answer: that is not forgotten" "$(in_it f cat /etc/tidyhome/state/panel-stale)" 1
  docker exec -d "$(box f)" python3 /run/panel.py; sleep 1
  is "the next night asks it" "$(night f night) $(in_it f cat /run/asked) $(in_it f ls /etc/tidyhome/state | grep -c panel)" "yes /v2/app_management/zimaapp/v2app/images/drift/list {} 0"
  is "and then no more" "$(night f night) $(in_it f grep -c . /run/asked)" "yes 1"
  # What a person writes into the file meanwhile stays, also when the old version comes back.
  stop_at f up move_to 1.6.0
  in_it f sh -c 'cd /var/lib/casaos/apps/probe && sed -i "s/^      restart: always/      cpu_shares: 77\r\n&/" docker-compose.yml'
  is "it goes back" "$(night f night)" yes
  is "with what a person has written" "$(in_it f cat /var/lib/casaos/apps/probe/docker-compose.yml | cksum)" "$(sed -e '5s/probe:1.0.0"/probe:1.1.0"/' -e '15s/1\.0\.0/1.1.0/' -e '7s/^/      cpu_shares: 77\r\n/' "$T/f.yml" | cksum)"
  is "and the notes of ZimaOS" "$(in_it f sh -c 'cd /var/lib/casaos/apps/probe/.zimaapp && grep -h image: package/* relocated/* | sort -u | xargs')" "image: 127.0.0.1:5000/probe:1.1.0"
}

group_tag() { # the tag stays the same in the file, and another image comes to stand behind it
  local old was digest
  machine t && in_it t app_at latest || return 1
  old="$(in_it t data_sum)" was="$(in_it t docker image inspect -f '{{.Id}}' 127.0.0.1:5000/probe:latest)"
  behind() { in_it t latest_is "$1"; in_it t docker pull -q "127.0.0.1:5000/probe@$(in_it t sh -c 'sha256sum </run/manifest | cut -d" " -f1 | sed s/^/sha256:/')"; }
  digest="$(behind 1.6.0)"
  is "the bad one" "$(night t 'ANSWER=""; finish_rest; said move probe "$(printf "probe\t%s" '"$digest"')"')" "1: it does not answer as it did before"
  is "the tag stands for the old one again" "$(in_it t docker image inspect -f '{{.Id}}' 127.0.0.1:5000/probe:latest)" "$was"
  is "which runs, with its data" "$(in_it t version_now) $(in_it t data_sum)" "1.0.0 $old"
  is "refused by its digest" "$(night t 'refusals probe | head -n 1')" "${digest#*@}"
  digest="$(behind 1.1.0)"
  was="$(in_it t cksum /var/lib/casaos/apps/probe/docker-compose.yml)"
  stop_at t changed 'ANSWER=""; finish_rest; said move probe "$(printf "probe\t%s" '"$digest"')"'
  is "cut off after the tag" "$(night t night) $(in_it t version_now) $(in_it t data_sum)" "yes 1.0.0 $old"
  is "the good one" "$(night t 'ANSWER=""; finish_rest; said move probe "$(printf "probe\t%s" '"$digest"')"') $(in_it t version_now)" "yes 1.1.0"
  is "the file is as it was" "$(in_it t cksum /var/lib/casaos/apps/probe/docker-compose.yml)" "$was"
  is "and the tag has moved" "$(in_it t docker image inspect -f '{{.Id}}' 127.0.0.1:5000/probe:latest)" "$(in_it t docker image inspect -f '{{.Id}}' "$digest")"
}

group_parts() { # a database beside it, with something in its layer and in a volume without a name; data in another folder; a network that others are in
  local db old sum
  installed p || return 1
  in_it p bash -c 'mkdir -p /DATA/Small && printf "FROM 127.0.0.1:5000/probe:1.0.0\nVOLUME /nameless\n" | DOCKER_BUILDKIT=0 DOCKER_CONFIG=/run/x docker build -q -t 127.0.0.1:5000/friend:1 - && docker rm -f probe
    echo mine >/DATA/Small/one; cat >/var/lib/casaos/apps/probe/docker-compose.yml <<"X"
name: probe
services:
  probe:
    image: 127.0.0.1:5000/probe:1.0.0
    container_name: probe
    restart: always
    depends_on: [db]
    ports: ["8080:8080"]
    volumes: [/DATA/AppData/probe/data:/data, /DATA/Small:/small]
  db:
    image: 127.0.0.1:5000/friend:1
    container_name: db
    restart: on-failure:5
    healthcheck: { test: ["CMD", "sleep", "1"], interval: 1s, timeout: 5s }
    volumes: [/DATA/AppData/probe/db:/data]
x-casaos: {main: probe}
X
    cd /var/lib/casaos/apps/probe && DOCKER_CONFIG=/run/x docker compose up -d
    docker exec db sh -c "echo layer >/in-the-layer; echo volume >/nameless/dump.rdb"' >/dev/null 2>&1
  answers p; has p 1.1.0; has p 1.6.0
  db="$(in_it p docker inspect -f '{{.Id}} {{.State.StartedAt}}' db)" old="$(in_it p data_sum)"
  beside() { in_it p docker exec db cat /in-the-layer /nameless/dump.rdb | xargs; }
  is "a bad one" "$(night p 'before works; works() { [ -e /run/once ] || { echo theirs | tee /run/once >/DATA/Small/one; echo more >/DATA/Small/two; }; real_works "$@"; }; move_to 1.6.0')" "1: it does not answer as it did before"
  is "all its folders are back" "$(in_it p data_sum) $(in_it p sh -c 'cat /DATA/Small/*')" "$old mine"
  is "the database is the same one, and has all it had" "$(in_it p docker inspect -f '{{.Id}}' db) $(beside)" "${db% *} layer volume"
  is "and starts as before" "$(in_it p docker inspect -f '{{.State.Running}} {{.HostConfig.RestartPolicy}}' db)" "true {on-failure 5}"
  is "it was ready before the app started" "$(in_it p bash -c '[ "$(date -d "$(docker inspect -f "{{.State.StartedAt}}" probe)" +%s)" -gt "$(date -d "$(docker inspect -f "{{.State.StartedAt}}" db)" +%s)" ] && docker inspect -f "{{.State.Health.Status}}" db')" healthy
  db="$(in_it p docker inspect -f '{{.Id}} {{.State.StartedAt}}' db)"
  is "a good one" "$(night p move_to 1.1.0) $(in_it p version_now)" "yes 1.1.0"
  is "the database beside it is not touched" "$(in_it p docker inspect -f '{{.Id}}' db) $(beside)" "${db% *} layer volume"

  # The network was made by another program, so Compose would take it away and make it anew. Others are in it.
  in_it p sh -c 'n=probe_default l=com.docker.compose; docker stop probe; for i in probe db; do docker network disconnect $n $i; done; docker network rm $n
    docker network create --label $l.project=probe --label $l.network=default --label $l.config-hash=other $n; for i in db probe; do docker network connect --alias $i $n $i; done; docker start probe' >/dev/null 2>&1; answers p
  has p 2.0.0; sum="$(in_it p docker inspect -f '{{.Id}} {{.State.StartedAt}}' probe db)"
  is "a network with others in it is not taken away" "$(night p move_to 2.0.0)" "4: its network would have to be made anew, and it is not alone in it"
  is "and nobody was stopped for it" "$(in_it p docker inspect -f '{{.Id}} {{.State.StartedAt}}' probe db)" "$sum"
}

group_hand() { side_by_side hand_case ended spoilt image folder removed format whole shared link started room; }
hand_case() { # what a person, or anything else, has changed while an update was not finished
  local n="$1" old was state real=/DATA/AppData/probe/data file=/var/lib/casaos/apps/probe/docker-compose.yml
  installed "$n" || { is "$n: a machine" no yes; return; }
  has "$n" 1.6.0; has "$n" 2.0.0; old="$(in_it "$n" data_sum)"
  case "$n" in
    ended) PULL=TERM stop_at "$n" half-back move_to 1.6.0 ;;
    spoilt) stop_at "$n" data-back move_to 1.6.0 ;;
    *) stop_at "$n" up move_to 1.6.0 ;;
  esac
  case "$n" in
    spoilt) in_it "$n" docker start probe >/dev/null; sleep 2 ;;
    image) in_it "$n" sh -c 'cd /var/lib/casaos/apps/probe && sed -i s/probe:1.6.0/probe:2.0.0/ docker-compose.yml && DOCKER_CONFIG=/run/x docker compose up -d' >/dev/null 2>&1; sleep 2 ;;
    folder) in_it "$n" sed -i 's|source: /DATA/AppData/probe/data|source: /DATA/AppData/probe|' "$file" ;;
    removed) in_it "$n" sh -c 'docker rm -f probe; rm -r /var/lib/casaos/apps/probe' >/dev/null ;;
    format) in_it "$n" sh -c 'echo 2 >/DATA/.tidyhome/kept/probe/format' ;;
    whole) in_it "$n" rm /DATA/.tidyhome/kept/probe/whole ;;
    shared) night "$n" 'other_app foreign -v /media/ZimaOS-HD/AppData/probe:/data' ;;
    link) in_it "$n" sh -c 'cd /DATA/AppData/probe && mv data elsewhere && ln -s elsewhere data'; real=/DATA/AppData/probe/elsewhere ;;
  esac
  was="$(in_it "$n" data_sum "$real")" state="$(in_it "$n" docker ps -aq --no-trunc) $(in_it "$n" cksum "$file" 2>/dev/null)"
  case "$n" in
    image|folder|removed)
      is "$n: the night is done with it" "$(night "$n" night) $(night "$n" marks_left)" "yes none"
      is "$n: the app is left as it is" "$(in_it "$n" docker ps -aq --no-trunc) $(in_it "$n" cksum "$file" 2>/dev/null)" "$state"
      is "$n: its data too" "$(in_it "$n" data_sum)" "$was"
      is "$n: the old data are set aside" "$(in_it "$n" data_sum "$(in_it "$n" sh -c 'ls -d /DATA/.tidyhome/aside/probe/*/data/1')")" "$old"
      like "$n: and the journal says where" "$(in_it "$n" cat /DATA/journal)" "Its data from before are in /DATA/.tidyhome/aside/probe/2" ;;
    format|whole|shared|link)
      like "$n: that is no copy to go back with, or no place to go back to" "$(night "$n" night)" 1
      is "$n: nothing is changed" "$(in_it "$n" docker ps -aq --no-trunc | head -n 9) $(in_it "$n" cksum "$file")" "$state"
      is "$n: not in its folder either" "$(in_it "$n" data_sum "$real")" "$was"
      is "$n: the copy stays" "$(night "$n" marks_left) $(in_it "$n" data_sum /DATA/.tidyhome/kept/probe/data/1)" "probe:started $old"
      like "$n: and the journal names it" "$(in_it "$n" cat /DATA/journal)" "in /DATA/.tidyhome/kept/probe" ;;
    ended)
      is "$n: nothing of it runs on such data" "$(in_it "$n" docker inspect -f '{{.State.Running}} {{.HostConfig.RestartPolicy.Name}}' probe) $(night "$n" marks_left)" "false no probe:back,started"
      is "$n: the night ends it" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old" ;;
    spoilt)
      is "$n: the new version has run on the old data" "$(in_it "$n" data_says)" "whole, step 2"
      is "$n: they come back once more" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old" ;;
    started) # somebody starts it each time while the data come back, then only once
      is "$n: it is not left like that" "$(night "$n" 'before data_back; data_back() { real_data_back "$@"; docker start probe >/dev/null; sleep 1; }; night')" "1: somebody starts it again and again while its data come back"
      is "$n: and stands still" "$(in_it "$n" docker inspect -f '{{.State.Running}} {{.HostConfig.RestartPolicy.Name}}' probe) $(night "$n" marks_left)" "false no probe:back,started"
      is "$n: once is made good" "$(night "$n" 'before data_back; data_back() { real_data_back "$@"; [ -e /run/once ] || { : >/run/once; docker start probe >/dev/null; sleep 1; }; }; night') $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old" ;;
    room)
      is "$n: Docker says that it has stopped, and it has not" "$(night "$n" 'before dock; dock() { [ "$2" != stop ] || return 0; real_dock "$@"; }; night')" "1: it cannot be stopped"
      is "$n: nothing is copied under it" "$(in_it "$n" data_sum)" "$was"
      is "$n: too little for the way back" "$(night "$n" 'free_at() { echo 40000; }; night')" "1: there is not enough free room to bring its data back"
      is "$n: nothing was stopped or changed" "$(in_it "$n" docker inspect -f '{{.State.Running}}' probe) $(in_it "$n" data_sum)" "true $was"
      is "$n: with room it goes" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old" ;;
  esac
  gone "$n"
}

group_together() { side_by_side together_case versions digests; }
together_case() { # what chooses the version, tries it and moves the app, one after the other as in a night
  local n="$1" old bad="1: it does not answer as it did before | failed it does not answer as it did before"
  if [ "$n" = versions ]; then
    installed "$n" || return 1
    is "$n: a good one, chosen, tried and put in place" "$(night "$n" 'for i in 1.6.0 1.5.0 1.4.0 1.3.0 1.2.0 2.0.0; do refuse probe $i; done; tonight 0')" "0: it has a new version | ok"
    is "$n: it works, with its data, and a copy is kept" "$(in_it "$n" version_now), $(in_it "$n" data_says), $(night "$n" marks_left)" "1.1.0, whole, step 2, probe:good,started"
    is "$n: a week of rest" "$(night "$n" tonight 3) $(in_it "$n" version_now)" "0: it was updated less than a week ago | ok 1.1.0"
    in_it "$n" sh -c 'cd /DATA/AppData/probe/data/files && rm new && echo mine >nothing'   # what the next version is going to write, and to delete
    old="$(in_it "$n" data_sum)"
    is "$n: 1.6.0 is good on a copy, and bad in its place" "$(night "$n" tonight 8)" "$bad"
    is "$n: the one before is back with its data" "$(in_it "$n" version_now) $(in_it "$n" data_sum) $(policy "$n")" "1.1.0 $old always"
    is "$n: the bad one is refused, by its image too" "$(night "$n" 'refusals probe | cut -c1-7 | sort -u | xargs')" "1.6.0 sha256:"
    is "$n: its image is not kept" "$(in_it "$n" docker image ls -q "127.0.0.1:5000/probe:1.6.0" | wc -l)" 0
  else
    machine "$n" && in_it "$n" app_at latest && answers "$n" || return 1
    in_it "$n" latest_is 1.1.0
    is "$n: the tag has moved" "$(night "$n" tonight 0) $(in_it "$n" version_now)" "0: it has a new version | ok 1.1.0"
    like "$n: a person sends it back" "$(night "$n" 'back_app probe --yes')" "probe works again with"
    # The same image under another digest: the manifest is written in another way.
    in_it "$n" python3 -c 'import urllib.request as u
at = "http://127.0.0.1:5000/v2/probe/manifests/"; kind = "application/vnd.docker.distribution.manifest.v2+json"
m = u.urlopen(u.Request(at + "1.1.0", headers={"Accept": kind})).read(); u.urlopen(u.Request(at + "latest", m + b"\n", {"Content-Type": kind}, method="PUT"))'
    old="$(in_it "$n" data_sum)"
    night "$n" tonight 9 >"$T/$GROUP.$n.said"
    is "$n: it does not return under another digest" "$(in_it "$n" version_now) $(in_it "$n" data_sum)" "1.0.0 $old"
    is "$n: that was looked at" "$(cut -d: -f1 "$T/$GROUP.$n.said") $(night "$n" 'days 9 refusals probe | grep -c "^sha256:"')" "1 3"
    in_it "$n" latest_is 1.1.0
    night "$n" tonight 400 >/dev/null
    is "$n: nor ever" "$(in_it "$n" version_now) $(in_it "$n" data_sum)" "1.0.0 $old"
  fi
  gone "$n"
}
group_person() {
  local old said
  installed u || return 1
  has u 1.1.0; old="$(in_it u data_sum)"
  is "nothing to go back to" "$(night u 'back_app probe --yes; echo $?')" $'There is no version of probe to go back to: a copy is kept for seven days after an update.\n2'
  is "an update" "$(night u move_to 1.1.0)" yes
  in_it u sh -c 'echo later >/DATA/AppData/probe/data/files/later'
  said="$(night u 'back_app probe; echo $?' </dev/null)"
  like "it says what it will do" "$said" "probe goes back from 1.1.0 to 1.0.0, with its data as they were before that update"
  like "what becomes of what was written since" "$said" "set aside in /DATA/.tidyhome/aside/probe for 30 days"
  like "and asks first" "$said" $'Nothing was changed. To go back without this question: --yes\n2'
  is "nothing was" "$(in_it u version_now) $(night u marks_left) $(night u 'refusals probe')" "1.1.0 probe:good,started "
  is "no is no" "$(docker exec -i "$(box u)" script -qec "bash /bench/moves.sh 'back_app probe'" /dev/null <<<n | tr -d '\r' | tail -n 1 | sed 's/.*N\] //') $(in_it u version_now)" "Nothing was changed. 1.1.0"
  stop_at u copied-back 'back_app probe --yes'
  is "cut off in the middle: the night ends it" "$(night u night) $(in_it u version_now) $(in_it u data_sum)" "yes 1.0.0 $old"
  is "never offered again, but the next one is" "$(night u 'days 400 refusals probe | grep -v sha256') $(night u 'refused probe 2.0.0 && echo yes || echo no')" "1.1.0 no"
  is "again" "$(night u move_to 1.1.0)" yes
  in_it u sh -c 'echo later >/DATA/AppData/probe/data/files/later'
  said="$(night u 'back_app probe --yes; echo $?')"
  like "a person goes back" "$said" "probe works again with 1.0.0. What was written since is in /DATA/.tidyhome/aside/probe/"
  is "it is so" "$(in_it u version_now) $(in_it u data_sum) $(night u marks_left)" "1.0.0 $old none"
  is "and what was written since is there" "$(in_it u bash -c "cat $(sed -n 's/.*What was written since is in \(.*\)\.$/\1/p' <<<"$said")/data/1/files/later")" later
}

group_ages() {
  local all
  installed g || return 1
  has g 1.1.0; night g move_to 1.1.0 >/dev/null
  # Beside the copy: what was set aside, and what this program has not made.
  in_it g sh -c 'cd /DATA/.tidyhome && mkdir -p aside/probe/2026-01-02-030405/data aside/probe/mine "aside/probe/2026-01-02-030406 b" kept/broken /DATA/theirs && echo x >aside/probe/2026-01-02-030405/data/1 &&
    echo x >/DATA/theirs/file && ln -s /DATA/theirs aside/probe/2026-01-02-030407 && ln -s /DATA/theirs kept/linked && echo 1 >kept/broken/started && ln -s /DATA/theirs aside/linked'
  all="$(in_it g sh -c 'cd /DATA/.tidyhome && ls -d */* aside/*/*')"
  left() { in_it g sh -c 'cd /DATA/.tidyhome && ls -d */* aside/*/*'; }
  step() { night g "days $1 clean_copies; echo \$?" | cut -f2-; }
  is "the first night sees them" "$(step 0)" 0
  is "six days" "$(step 6) $([ "$(left)" = "$all" ] && echo all)" "0 all"
  is "seven days, only looked at" "$(night g 'DRY=1; days 7 clean_copies' | cut -f2-) $([ "$(left)" = "$all" ] && echo all)" $'copy\tkept/probe all'
  is "the images of the copy are needed" "$(night g 'words | grep -cxE "$IMAGE:1.0.0|'"$(in_it g docker image inspect -f '{{.Id}}' 127.0.0.1:5000/probe:1.0.0)"'"')" 2
  is "seven days" "$(step 7) $(left | grep -c '^kept/probe$')" $'copy\tkept/probe\n0 0'
  is "nor any more" "$(night g 'words | grep -cxF "$IMAGE:1.0.0"')" 0
  is "one that is not finished stays for ever" "$(step 20) $(left | grep -c '^kept/broken$')" "0 1"
  is "29 days" "$(step 29)" 0
  is "a place something is mounted into is not deleted" "$(in_it g sh -c 'mkdir aside; mount --bind /DATA/theirs /DATA/.tidyhome/aside/probe/2026-01-02-030405/data'; step 31 | tail -n 1; in_it g umount /DATA/.tidyhome/aside/probe/2026-01-02-030405/data; in_it g cat /DATA/theirs/file)" $'1\nx'
  is "31 days" "$(step 31)" $'copy\taside/probe/2026-01-02-030405\n0'
  is "the rest is not ours" "$(left | grep -v '^kept/broken\|^gone' | sort -u | xargs)" "aside/linked aside/linked/file aside/probe aside/probe/2026-01-02-030406 b aside/probe/2026-01-02-030407 aside/probe/mine kept/linked"
  is "and what the links lead to" "$(in_it g cat /DATA/theirs/file)" x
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
  { one "$i"; echo $? >"$T/$i.rc"; } >"$T/$i.all" 2>&1 &
done
wait
# shellcheck disable=SC2086
for i in ${1:-$GROUPS_ALL}; do cat "$T/$i.all"; [ "$(cat "$T/$i.rc")" = 0 ] || rc=1; done
[ ! -e "$T/hung" ] || { echo "FAIL  a step did not end, see above"; rc=1; }
exit $rc
