#!/bin/bash
# The change to a new version and the way back, on the bench of tests/update.test.sh: TIDYHOME_TEST=1 bash tests/move.test.sh [GROUP]
# Without a GROUP all of them run at the same time. Needs root, Docker and the internet (once, to make the image of the machine).
# The plug is pulled after every step, and a second time while the next night puts it right: the app must work after that, with
# data that are all old or all new.
# shellcheck disable=SC2016,SC2030,SC2031  # words of other shells; a group and a check may have a T of their own
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
GROUPS_ALL="ages back begin file finish hand meanwhile move parts person proof tag together words"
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
given_to() { in_it "$1" docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' probe | grep -E "^(PUID|PGID|TZ)=" | sort | paste -sd " " -; }   # NAME
has() { in_it "$1" docker pull -q "127.0.0.1:5000/probe:$2" >/dev/null; }   # NAME VERSION: it is on the server
how_it_is() { in_it "$1" sh -c 'docker inspect -f "{{.Id}} {{.State.StartedAt}} {{.HostConfig.RestartPolicy.Name}}" $(docker ps -aq --no-trunc | sort); cksum /var/lib/casaos/apps/*/docker-compose.yml; ls -R /DATA/.tidyhome | cksum'; }   # NAME
knew() { # NAME: what the screen knew since it was asked last: "yes" if it named the app at every step, else those at which it did not. And that it names none now
  in_it "$1" sh -c 'if [ -e /run/told ]; then grep -v " \"moving\":\"probe\"$" /run/told || echo yes; else echo "no step"; fi | xargs; rm -f /run/told
    ! grep -qs "\"moving\":\"" /etc/tidyhome/state/status.json || echo "and still does"' | xargs
}
policy() { in_it "$1" docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' "${2:-probe}"; }
with_side() { # NAME: a part that stays, beside the one that moves. Its image has a name of its own
  in_it "$1" bash -c 'docker pull -q 127.0.0.1:5000/probe:1.1.0 && docker tag 127.0.0.1:5000/probe:1.1.0 side:1 && cd /var/lib/casaos/apps/probe &&
    sed -i "s|^networks:|  side:\n    image: side:1\n    container_name: side\n    restart: unless-stopped\n    entrypoint: [sleep]\n    command: [\"100000\"]\n    stop_signal: SIGKILL\n&|" docker-compose.yml && DOCKER_CONFIG=/run/x docker compose up -d' >/dev/null 2>&1
  answers "$1"
}
side_by_side() { # FUNCTION CASE…: each case in a machine of its own
  local i n=0 fun="$1"; shift
  for i; do
    # Two at a time in one group: the other groups want the processors too.
    while [ "$(jobs -rp | wc -l)" -ge "${SIDE:-2}" ]; do wait -n; done
    n=$((n + 1))
    # shellcheck disable=SC2086 # a case is some words
    { bad=0; "$fun" $i || { echo "FAIL  $i: it ended before its last line"; bad=1; }; echo "$bad" >"$T/$GROUP.$n.bad"; } >"$T/$GROUP.$n" 2>&1 &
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
  # Before a night has ever been: there is no status yet, as after a power cut it may be an old one. At the others nothing of the app is changed any more.
  case "${4:-$n}" in half|copied|good|buried) ;; *) is "$n: meanwhile the screen knew, and now it is over" "$(knew "$n")" yes ;; esac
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
group_finish() { side_by_side cut_case "created 1.1.0 old tags-back" "torn 1.1.0 old file-back" "bare 1.1.0 old tags-back" "up 1.1.0 new good" "good 1.1.0 new"
  side_by_side lame_case lame; }
# shellcheck disable=SC2329  # "side_by_side" calls it
lame_case() { # the files that only find a new version are lost: the real files finish an update without them, from a cut before and one after the data have moved
  local n="$1" old
  installed "$n" || { is "$n: a machine" no yes; return; }
  has "$n" 1.1.0; old="$(in_it "$n" data_sum)"
  stop_at "$n" torn move_to 1.1.0
  in_it "$n" sh -c 'cd /etc/tidyhome && cp tidy-choose.sh tidy-registry.sh /DATA/ && : >tidy-choose.sh && : >tidy-registry.sh'
  is "$n: the night ends it" "$(night "$n" night 2>&1)" yes
  is "$n: the old version works, with its data" "$(in_it "$n" version_now) $(in_it "$n" data_sum) $(night "$n" marks_left)" "1.0.0 $old none"
  is "$n: and no new one is put in place" "$(night "$n" 'problem; echo "$WHY"')" "TidyHome is not whole, it has to be installed again"
  in_it "$n" sh -c 'cp /DATA/tidy-choose.sh /DATA/tidy-registry.sh /etc/tidyhome/'; stop_at "$n" up move_to 1.1.0
  in_it "$n" sh -c 'cd /etc/tidyhome && : >tidy-choose.sh && : >tidy-registry.sh'
  is "$n: the plug is pulled after the change: the command of a person ends that" "$(in_it "$n" bash /etc/tidyhome/tidy finish 2>&1 | grep -cE 'unbound|not found') $(in_it "$n" version_now) $(night "$n" marks_left)" "0 1.1.0 probe:good,started"
  gone "$n"
}
group_back() {
  side_by_side cut_case "back 1.6.0 old half-back" "halted 1.6.0 old copied-back" "half-back 1.6.0 old halted" "copied-back 1.6.0 old half-back" \
    "data-back 1.6.0 old file-back" "file-back 1.6.0 old tags-back" "tags-back 1.6.0 old woken" "woken 1.6.0 old file-back" "buried 1.6.0 old" "up 1.6.0 old buried"
}

group_move() {
  side_by_side move_case good bad impossible unmoved unknown zone chance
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
    zone) # the time zone of the server is another one since ZimaOS has started the app, and then once more
      has "$n" 1.1.0; was="PGID=1000 PUID=1000 TZ=Europe/London"
      is "zone: what ZimaOS has given it" "$(given_to "$n")" "$was"
      in_it "$n" ln -sfn ../usr/share/zoneinfo/Asia/Tokyo /etc/localtime
      is "zone: it is updated" "$(night "$n" update_to 1.1.0) $(in_it "$n" version_now)" "yes 1.1.0"
      is "zone: with what it had" "$(given_to "$n")" "$was"
      is "zone: its file still has the names" "$(in_it "$n" grep -cE '(PUID: \$PUID|PGID: \$PGID|TZ: \$TZ|APP: \$AppID)$' /var/lib/casaos/apps/probe/docker-compose.yml)" 4
      in_it "$n" ln -sfn ../usr/share/zoneinfo/America/New_York /etc/localtime
      like "zone: it goes back" "$(night "$n" 'back_app probe --yes; echo $?' | xargs)" "probe works again with 1.0.0. "
      is "zone: with what it had, and its data" "$(given_to "$n") $(in_it "$n" data_sum)" "$was $old"
      in_it "$n" sh -c 'sed -i "s/APP: .*/APP: \$NOBODY_KNOWS/" /var/lib/casaos/apps/probe/docker-compose.yml'
      is "zone: a name nobody knows" "$(night "$n" move_to 1.1.0) $(given_to "$n")" "4: its docker-compose.yml names a value that is not known $was" ;;
    chance) # like Immich it has a second page, on a port that Linux chooses: another one at each start
      has "$n" 1.1.0; in_it "$n" sh -c 'touch /DATA/AppData/probe/data/chance; docker restart -t 1 probe >/dev/null'; sleep 1
      old="$(in_it "$n" data_sum)"
      is "chance: there is such a port" "$(night "$n" 'answer probe here' | awk -F '\t' '$1 == "page" && $3 >= 32768 { print $5 }')" 404
      is "chance: it is updated all the same" "$(night "$n" update_to 1.1.0) $(in_it "$n" version_now)" "yes 1.1.0"
      like "chance: and goes back" "$(night "$n" 'back_app probe --yes; echo $?' | xargs)" "probe works again with 1.0.0. "
      is "chance: with its data" "$(in_it "$n" version_now) $(in_it "$n" data_sum)" "1.0.0 $old" ;;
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

  is "a file with a second name is left alone" "$(in_it f sh -c 'cd /var/lib/casaos/apps/probe && ln docker-compose.yml twin'; night f move_to 1.1.0; in_it f rm /var/lib/casaos/apps/probe/twin)" "4: its docker-compose.yml has a second name"

  # The whole way with this file, and with owner and rights of its own.
  in_it f sh -c 'cd /var/lib/casaos/apps/probe && docker rm -f probe >/dev/null && cat /run/odd.yml >docker-compose.yml && chown 1000:1001 docker-compose.yml && chmod 640 docker-compose.yml && python3 -c "import os; os.setxattr(\"docker-compose.yml\", \"user.note\", b\"kept\")" && DOCKER_CONFIG=/run/x docker compose up -d' >/dev/null 2>&1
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
  is "its owner and rights too" "$(in_it f stat -c '%u:%g %a' /var/lib/casaos/apps/probe/docker-compose.yml) $(in_it f python3 -c 'import os; print(os.getxattr("/var/lib/casaos/apps/probe/docker-compose.yml", "user.note").decode())')" "1000:1001 640 kept"
  is "both services are new" "$(in_it f docker inspect -f '{{.Config.Image}}' probe second | xargs)" "127.0.0.1:5000/probe:1.1.0 127.0.0.1:5000/probe:1.1.0"
  is "the notes of ZimaOS too" "$(in_it f sh -c 'cd /var/lib/casaos/apps/probe/.zimaapp && grep -h image: package/* relocated/* | sort -u | xargs')" "image: 127.0.0.1:5000/probe:1.1.0"
  said="$(in_it f tail -n 1 /DATA/journal)"
  is "what the panel writes into them meanwhile stays, and the rest is corrected all the same" "$(night f 'desk; finish_rest; read_kept probe; ask_panel() { :; }; before swapped
    swapped() { real_swapped "$@"; [ -e /run/once ] || { : >/run/once; echo "# mine" >>"$APPS/probe/.zimaapp/package/docker-compose.override.yml"; }; }; panel probe back') $(in_it f sh -c 'cd /var/lib/casaos/apps/probe/.zimaapp && grep -hE "image:|mine" package/* relocated/* | xargs; sed -i "/mine/d" package/*; tail -n 1 /DATA/journal')" \
    " image: 127.0.0.1:5000/probe:1.0.0 # mine image: 127.0.0.1:5000/probe:1.0.0"$'\n'"$said"
  is "if it goes on writing, that is for another time" "$(night f 'desk; finish_rest; read_kept probe; ask_panel() { :; }; before swapped
    swapped() { real_swapped "$@"; echo "# mine" >>"$APPS/probe/.zimaapp/package/docker-compose.override.yml"; }; panel probe') $(in_it f sh -c 'cd /var/lib/casaos/apps/probe/.zimaapp && grep -hE "image:|mine" package/* relocated/* | xargs; sed -i "/mine/d" package/*; tail -n 1 /DATA/journal')" \
    " image: 127.0.0.1:5000/probe:1.0.0 # mine # mine # mine image: 127.0.0.1:5000/probe:1.1.0"$'\n'"probe: the note of ZimaOS about its version could not be corrected"
  is "and is corrected the next time" "$(night f 'desk; finish_rest; read_kept probe; ask_panel() { :; }; panel probe') $(in_it f sh -c 'cd /var/lib/casaos/apps/probe/.zimaapp && grep -h image: package/* relocated/* | sort -u | xargs')" " image: 127.0.0.1:5000/probe:1.1.0"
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
  local old was digest mind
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
  in_it t docker create --name second 127.0.0.1:5000/probe >/dev/null
  is "another container has got the same tag since the night began" "$(night t 'ANSWER=""; finish_rest; said move probe "$(printf "probe\t%s" '"$digest"')"') $(in_it t version_now)" "4: another app or container uses the same tag of its image 1.0.0"
  in_it t docker rm second >/dev/null
  is "the good one" "$(night t 'ANSWER=""; finish_rest; said move probe "$(printf "probe\t%s" '"$digest"')"') $(in_it t version_now)" "yes 1.1.0"
  is "the file is as it was" "$(in_it t cksum /var/lib/casaos/apps/probe/docker-compose.yml)" "$was"
  is "and the tag has moved" "$(in_it t docker image inspect -f '{{.Id}}' 127.0.0.1:5000/probe:latest)" "$(in_it t docker image inspect -f '{{.Id}}' "$digest")"
  # Whether another one has it cannot be seen: that is no "nobody has". Once it is there and cannot be read, it is named; once Docker does not say.
  in_it t sh -c 'mkdir /var/lib/casaos/apps/diary; echo "services: [" >/var/lib/casaos/apps/diary/docker-compose.yml'
  mind="whether another app uses the same tag of its image cannot be told: the docker-compose.yml of diary cannot be read. Such an app may get the older version too when it is made anew"
  like "back: whether another one has the name cannot be told: it says so, and whose file it is, and asks" "$(night t 'back_app probe; echo $?' </dev/null)" "Mind: $mind."$'\nThis version will not be offered again, only the one after it.\nNothing was changed. To go back without this question: --yes\n2'
  is "and for another reason" "$(night t 'desk; read_kept probe; WHY=mine; before described; described() { return 1; }; also_of_others probe; echo "$WHY"')" $'whether another app uses the same tag of its image cannot be told: Docker does not answer. Such an app may get the older version too when it is made anew\nmine'
  in_it t sh -c ': >/DATA/journal'
  is "on the way back the journal says the same" "$(night t 'before at_step; at_step() { [ "$1" != tags-back ] || exit 0; }; back_app probe --yes' >/dev/null; in_it t grep -c "^probe: goes back to the version before; $mind" /DATA/journal)" 1
  in_it t rm -r /var/lib/casaos/apps/diary
  is "and the night ends it" "$(night t night) $(in_it t version_now)" "yes 1.0.0"
  is "the good one again" "$(night t 'rm -f "$(state refused-probe)"; ANSWER=""; finish_rest; said move probe "$(printf "probe\t%s" '"$digest"')"') $(in_it t version_now)" "yes 1.1.0"
  # It was installed in the week after the update. The way back is not refused for it, but a person is told before.
  in_it t docker create --name second 127.0.0.1:5000/probe >/dev/null
  mind="another app or container uses the same image name, and may get the older version too when it is made anew"
  like "back: it says that another one has the name, and asks" "$(night t 'back_app probe; echo $?' </dev/null)" "Mind: $mind."$'\nThis version will not be offered again, only the one after it.\nNothing was changed. To go back without this question: --yes\n2'
  in_it t sh -c ': >/DATA/journal'
  like "with --yes too, and it goes" "$(night t 'back_app probe --yes')" "Mind: $mind."
  is "it is back, and the journal says the same" "$(in_it t version_now) $(in_it t grep -c "^probe: goes back to the version before; $mind" /DATA/journal)" "1.0.0 1"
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
    removed) in_it "$n" sh -c 'mkdir -p /var/lib/casaos/apps/another && echo "services: {}" >/var/lib/casaos/apps/another/docker-compose.yml; docker rm -f probe; rm -r /var/lib/casaos/apps/probe' >/dev/null ;;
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
      is "$n: too little for the way back" "$(night "$n" 'free_at() { echo 40000; }; night' | sed 's|[0-9]* MB|N MB|')" "1: there is not enough free room to bring its data back, N MB more are needed"
      is "$n: what does not work stands still till then, and nothing is changed" "$(in_it "$n" docker inspect -f '{{.State.Running}} {{.HostConfig.RestartPolicy.Name}}' probe) $(in_it "$n" data_sum)" "false no $was"
      like "$n: the status names it" "$(in_it "$n" cat /etc/tidyhome/state/apps)" "it did not come back after an update: there is not enough free room to bring its data back, "
      is "$n: with room it goes" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old" ;;
  esac
  gone "$n"
}

# Is the version before really back? Only then its copy may go.
group_proof() { side_by_side proof_case door gone down side anchor disk lost elsewhere names silence half amount image-gone; }
proof_case() {
  local n="$1" old was file=/var/lib/casaos/apps/probe/docker-compose.yml kept=/DATA/.tidyhome/kept/probe
  installed "$n" || { is "$n: a machine" no yes; return; }
  has "$n" 1.1.0; has "$n" 1.6.0; old="$(in_it "$n" data_sum)"
  case "$n" in
    door) # all is back, but what runs under the name of the old version is another image
      stop_at "$n" woken move_to 1.6.0
      in_it "$n" sh -c 'i=127.0.0.1:5000/probe; was=$(docker image inspect -f "{{.Id}}" $i:1.0.0); docker rm -f probe; docker tag $i:1.1.0 $i:1.0.0; cd /var/lib/casaos/apps/probe && DOCKER_CONFIG=/run/x docker compose up -d --pull never; docker tag $was $i:1.0.0' >/dev/null 2>&1; answers "$n"
      is "$n: it bears the name, and is another one" "$(in_it "$n" docker inspect -f '{{.Config.Image}}' probe) $(in_it "$n" version_now)" "127.0.0.1:5000/probe:1.0.0 1.1.0"
      is "$n: the copy does not go" "$(night "$n" 'finish_rest; copies_ready; read_kept probe; judged() { return 0; }; said let_out probe still') $(night "$n" marks_left)" "1: what runs is not the version before, as it was probe:back,data-back,started"
      for was in 'rm -f $KEPT/data-back|it is not known whether its data are the old ones' 'at_home() { WHY=nowhere; return 1; }|nowhere' 'spoilt() { WHY=unknown; return 2; }|unknown'; do
        is "$n: nor with: ${was%|*}" "$(night "$n" "finish_rest; copies_ready; read_kept probe; judged() { return 0; }; as_before() { return 0; }; cp -a \$KEPT/data-back /run/mark; ${was%|*}; said let_out probe still; cp -a /run/mark \$KEPT/data-back" | cut -d' ' -f2-) $(night "$n" marks_left)" "${was#*|} probe:back,data-back,started"
      done ;;
    gone|down) # the new version has run, and its container is not there any more
      if [ "$n" = gone ]; then stop_at "$n" up move_to 1.1.0; in_it "$n" docker rm -f probe >/dev/null
      else night "$n" 'works() { WHY="?"; return 2; }; move_to 1.1.0' >/dev/null; in_it "$n" sh -c 'cd /var/lib/casaos/apps/probe && DOCKER_CONFIG=/run/x docker compose down' >/dev/null 2>&1; fi
      is "$n: the old version comes back with its data" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old"
      like "$n: the journal says where the rest is" "$(in_it "$n" cat /DATA/journal)" "is in /DATA/.tidyhome/aside/probe/2"
      is "$n: and the state" "$(in_it "$n" sh -c 'IFS="	" read -r app at path </etc/tidyhome/state/set-aside; [ "$at" -gt 1700000000 ] && echo "$app" && cat "$path/data/1/files/new"' | xargs)" "probe new" ;;
    side) # "compose down" has taken away a part that stays as well
      with_side "$n"
      night "$n" 'works() { WHY="?"; return 2; }; move_to 1.1.0' >/dev/null; in_it "$n" sh -c 'cd /var/lib/casaos/apps/probe && DOCKER_CONFIG=/run/x docker compose down; docker rmi side:1' >/dev/null 2>&1
      is "$n: without its image the night says what is missing" "$(night "$n" night) $(night "$n" marks_left)" "1: one of its containers is missing, and the image it was made from is not on this server any more probe:back,data-back,started"
      like "$n: and so does the list" "$(in_it "$n" cat /etc/tidyhome/state/apps)" "it did not come back after an update: one of its containers is missing"
      in_it "$n" docker tag 127.0.0.1:5000/probe:1.1.0 side:1
      is "$n: with it all of the app is there again" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum) $(in_it "$n" docker inspect -f '{{.State.Running}}' side) $(policy "$n" side)" "yes 1.0.0 $old true unless-stopped" ;;
    lost) # another disk is in the place of the one its data were on
      stop_at "$n" halted move_to 1.6.0
      in_it "$n" sed -i 's/[^\t]*$/ext4-0123/' "$kept/places"
      was="another disk than before the update is at /DATA: connect the one from before, or if that is gone for good, remove the app in ZimaOS and install it anew"
      is "$n: the night names it, and the ways out" "$(night "$n" night) $(in_it "$n" docker inspect -f '{{.State.Running}}' probe)" "1: $was false"
      like "$n: so does the list" "$(in_it "$n" cat /etc/tidyhome/state/apps)" "$was"
      like "$n: and the journal" "$(in_it "$n" cat /DATA/journal)" "$was"
      in_it "$n" sh -c 'mkdir -p /var/lib/casaos/apps/another && echo "services: {}" >/var/lib/casaos/apps/another/docker-compose.yml; docker rm -f probe; rm -r /var/lib/casaos/apps/probe' >/dev/null
      is "$n: the second way is one" "$(night "$n" night) $(night "$n" marks_left) $(in_it "$n" sh -c 'bash /bench/inside.sh data_sum /DATA/.tidyhome/aside/probe/*/data/1')" "yes none $old" ;;
    anchor) # the image is written in a way that Compose reads and this program does not
      is "$n: an update" "$(night "$n" move_to 1.1.0)" yes
      for was in 's/image: /image: \&img /' 's/image: &img /"image": /'; do
        in_it "$n" sed -i "$was" "$file"
        like "$n: no way back is begun" "$(night "$n" 'back_app probe --yes; echo $?' | xargs)" "It is not possible to go back: the image in its docker-compose.yml is written in a way that cannot be changed back. Nothing was changed."
        is "$n: and nothing is lost" "$(in_it "$n" version_now) $(night "$n" marks_left) $(in_it "$n" data_sum "$kept/data/1")" "1.1.0 probe:good,started $old"
      done
      in_it "$n" sed -i 's/"image": /image: /' "$file"
      # The other guard: whatever the reason, if the new version is what runs in the end, the copy stays.
      like "$n: the new version is not taken for the old one" "$(night "$n" 'up() { compose 60 "$1" up -d --no-deps --pull never "${MOVING[@]}" >/dev/null 2>&1; }; put() { :; }; first_ones() { return 1; }; back_app probe --yes')" "Its data from before are in $kept"
      is "$n: and its copy stays" "$(in_it "$n" data_sum "$kept/data/1")" "$old"
      is "$n: the night puts it right" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old" ;;
    disk) # one of its folders lies on a disk that is not there after the power cut
      in_it "$n" bash -c 'mkdir -p /DATA/second/films /media/Two && echo film >/DATA/second/films/one && mount --bind /DATA/second /media/Two && cd /var/lib/casaos/apps/probe &&
        sed -i "s|^    volumes:|&\n      - {type: bind, source: /media/Two/films, target: /films}|" docker-compose.yml && DOCKER_CONFIG=/run/x docker compose up -d' >/dev/null 2>&1; answers "$n"
      stop_at "$n" data-back move_to 1.6.0
      is "$n: nothing is started on an empty folder" "$(night "$n" night) $(in_it "$n" docker inspect -f '{{.State.Running}}' probe)" "1: the disk /media/Two is not there: connect the one from before, or if that is gone for good, remove the app in ZimaOS and install it anew false"
      is "$n: the copy stays" "$(in_it "$n" data_sum "$kept/data/$(in_it "$n" awk '/AppData/ { print $1 }' "$kept/folders")")" "$old"
      is "$n: nor if only the folder is there" "$(in_it "$n" mkdir -p /media/Two/films; night "$n" night) $(in_it "$n" docker inspect -f '{{.State.Running}}' probe)" "1: the disk /media/Two is not there: connect the one from before, or if that is gone for good, remove the app in ZimaOS and install it anew false"
      is "$n: with the disk it goes on" "$(in_it "$n" mount --bind /DATA/second /media/Two; night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum) $(in_it "$n" docker exec probe cat /films/one)" "yes 1.0.0 $old film" ;;
    elsewhere) # two folders on another disk, and a single file beside the other data
      in_it "$n" bash -c 'mkdir -p /media/Two && mount -t tmpfs -o size=200m two /media/Two && mkdir -p /media/Two/conf/deep /media/Two/more && cd /media/Two && echo old >conf/changed && echo old >conf/deep/gone && ln conf/changed conf/twin &&
        chmod 600 conf/changed && echo stays >more/same && echo old >/DATA/AppData/probe/one.conf && chown 1000:1001 /DATA/AppData/probe/one.conf && cd /var/lib/casaos/apps/probe &&
        sed -i "s|^    volumes:|&\n      - {type: bind, source: /media/Two/conf, target: /conf}\n      - {type: bind, source: /media/Two/more, target: /more}\n      - {type: bind, source: /DATA/AppData/probe/one.conf, target: /one.conf}|" docker-compose.yml &&
        DOCKER_CONFIG=/run/x docker compose up -d' >/dev/null 2>&1; answers "$n"
      both() { in_it "$n" sh -c 'cd /media/Two && tar --sort=name --numeric-owner -cf - conf more | sha256sum; ls -i conf | cut -d" " -f1 | sort | uniq -d | wc -l; stat -c "%u:%g %a" /DATA/AppData/probe/one.conf; cat /DATA/AppData/probe/one.conf; ls -A /DATA/AppData/probe' | xargs; }
      was="$(both)"
      is "$n: they come back" "$(night "$n" 'before works; works() { [ -e /run/once ] || { : >/run/once; echo new >/media/Two/conf/changed; rm /media/Two/conf/deep/gone; echo new >/media/Two/conf/new; echo new >/DATA/AppData/probe/one.conf
        echo half >/DATA/AppData/probe/.one.conf.tidyhome; }; real_works "$@"; }; move_to 1.6.0') $(both) $(in_it "$n" data_sum)" "1: it does not answer as it did before $was $old"
      is "$n: and what was there is set aside, and only that" "$(in_it "$n" sh -c 'cd /DATA/.tidyhome/aside/probe/2*/data && find . -type f ! -path "*/files/*" ! -name "probe.db*" | sed "s|^\./[0-9]*/||" | sort | xargs; find . -name new ! -path "*/files/*" -exec cat {} +; cat */one.conf' | xargs)" "changed new one.conf twin new new"
      is "$n: too little room there for the two together" "$(night "$n" 'before free_at; free_at() { case "$1" in /media/Two*) echo $((SPARE / 30 + 14)) ;; *) real_free_at "$@" ;; esac; }; move_to 1.1.0' | cut -c1-58)" "4: there is not enough free room to bring its data back, 1" ;;
    names) # Compose was killed when it had made the container and not given it its name yet
      stop_at "$n" tags-back move_to 1.6.0
      in_it "$n" sh -c 'cd /var/lib/casaos/apps/probe && DOCKER_CONFIG=/run/x docker compose up --no-start && docker rename probe 0123456789ab_probe' >/dev/null 2>&1
      is "$n: it was so" "$(in_it "$n" docker ps -a --format '{{.Names}} {{.Image}}')" "0123456789ab_probe 127.0.0.1:5000/probe:1.0.0"
      is "$n: it has its own name again" "$(night "$n" night) $(in_it "$n" docker ps -a --format '{{.Names}}') $(in_it "$n" data_sum)" "yes probe $old" ;;
    image-gone) # a part that stays is taken away with its image, and nobody has that any more
      with_side "$n"
      in_it "$n" sh -c 'docker commit side mine:1 && cd /var/lib/casaos/apps/probe && sed -i "s/image: side:1/image: mine:1/" docker-compose.yml && DOCKER_CONFIG=/run/x docker compose up -d' >/dev/null 2>&1; answers "$n"
      stop_at "$n" up move_to 1.6.0; in_it "$n" sh -c 'docker rm -f side; docker rmi mine:1' >/dev/null 2>&1
      for i in first second; do
        is "$n: the $i night: the old version works with its data, the sentence says what is missing, the copy stays" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum) $(night "$n" marks_left)" \
          "1: one of its containers is missing, and the image it was made from is not on this server any more 1.0.0 $old probe:back,data-back,started"
      done
      in_it "$n" sed -i '/^  side:/,/^networks:/{/^networks:/!d}' "$file"
      is "$n: its owner takes it out of the file: then nothing is missing" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum) $(night "$n" marks_left)" "yes 1.0.0 $old none" ;;
    silence) # the way back is done but for its last step, and Docker does not answer once
      stop_at "$n" woken move_to 1.6.0; in_it "$n" sh -c 'echo dear >/DATA/AppData/probe/data/files/diary'
      is "$n: not known is not spoilt" "$(night "$n" 'before spoilt; spoilt() { own_boxes() { return 1; }; real_spoilt "$@"; }; night') $(in_it "$n" cat /DATA/AppData/probe/data/files/diary) $(in_it "$n" version_now)" "1: Docker does not answer dear 1.0.0"
      is "$n: nor is it when only the question for a tag has no answer" "$(night "$n" 'before turned; turned() { known_image() { return 2; }; real_turned "$@"; }; night') $(in_it "$n" cat /DATA/AppData/probe/data/files/diary)" "1: Docker answers, but cannot tell its image dear"
      is "$n: what was written since stays in the app" "$(night "$n" night) $(in_it "$n" cat /DATA/AppData/probe/data/files/diary) $(night "$n" marks_left)" "yes dear none" ;;
    half) # a person asks for a way back that has brought the data back already
      stop_at "$n" woken move_to 1.6.0; in_it "$n" sh -c 'echo dear >/DATA/AppData/probe/data/files/diary'
      was="$(night "$n" 'back_app probe --yes; echo $?' | xargs)"
      like "$n: it says so" "$was" "probe is on its way back to 1.0.0 already, and its data are the old ones."
      like "$n: and ends it" "$was" "probe works again with 1.0.0. 0"
      is "$n: what was written since stays in the app" "$(in_it "$n" cat /DATA/AppData/probe/data/files/diary) $(night "$n" marks_left)" "dear none" ;;
    amount) # something is missing in the copy
      stop_at "$n" up move_to 1.6.0; was="$(in_it "$n" data_sum)"
      in_it "$n" sh -c "touch -r $kept/data/1 /DATA/time; mv $kept/data/1/files /DATA/elsewhere"
      is "$n: nothing is brought back from it" "$(night "$n" night) $(in_it "$n" data_sum)" "1: its copy is not as it was made $was"
      in_it "$n" sh -c "mv /DATA/elsewhere $kept/data/1/files; touch -r /DATA/time $kept/data/1"
      is "$n: whole again it is good" "$(night "$n" night) $(in_it "$n" data_sum)" "yes $old" ;;
  esac
  gone "$n"
}

# What a person does while an update or a way back is at work, and what is not of the app
group_meanwhile() { side_by_side meanwhile_case away edited unfit packing back-edited edited-late foreign beside older closed limit slow fell set-back again renamed renamed-late silent-up policies both panel; }
meanwhile_case() {
  local n="$1" old was apps=/var/lib/casaos/apps file=/var/lib/casaos/apps/probe/docker-compose.yml
  installed "$n" || { is "$n: a machine" no yes; return; }
  has "$n" 1.1.0; has "$n" 1.6.0; old="$(in_it "$n" data_sum)"
  case "$n" in
    away) # the disk with the apps is not there for one night
      stop_at "$n" half-back move_to 1.6.0
      for was in 'mkdir /var/lib/casaos/apps' ':'; do
        in_it "$n" sh -c "mv $apps $apps.away; $was"
        is "$n: no app was removed" "$(night "$n" night) $(night "$n" marks_left)" "1: the folder of the apps is not there, or nothing is in it probe:back,started"
        in_it "$n" sh -c "rm -rf $apps; mv $apps.away $apps"
      done
      in_it "$n" sh -c "mkdir $apps/another; echo 'services: {}' >$apps/another/docker-compose.yml; mv $file /run/file"
      is "$n: nor when only its file is gone" "$(night "$n" night) $(night "$n" marks_left)" "1: its docker-compose.yml is gone, and its containers are not probe:back,started"
      in_it "$n" sh -c "mv /run/file $file; mv $apps/probe /run/probe"
      is "$n: nor when its folder is" "$(night "$n" night) $(night "$n" marks_left)" "1: its folder is gone, and its containers are not probe:back,started"
      in_it "$n" mv /run/probe "$apps/probe"
      is "$n: with all there it is ended" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old" ;;
    edited)
      was='before at_step; at_step() { real_at_step "$@"; [ "$1" != AT ] || sed -i "s/^    restart: .*/&\n    stop_grace_period: 7s/" "$APPS/probe/docker-compose.yml"; }; move_to 1.1.0'
      for i in copied started; do
        is "$n at $i: it is not written over" "$(night "$n" "${was/AT/$i}") $(in_it "$n" grep -c 'stop_grace_period: 7s' "$file")" "4: it was changed by hand meanwhile 1"
        is "$n at $i: nothing else is changed" "$(in_it "$n" version_now) $(night "$n" marks_left) $(in_it "$n" data_sum)" "1.0.0 none $old"
        in_it "$n" sed -i '/stop_grace_period: 7s/d' "$file"
      done
      # While its copy is counted, which may take minutes: what the new file is made from has been read by then. And after the images were changed.
      in_it "$n" sh -c 'printf "%s\n" "s/^    restart: .*/&\\n    stop_grace_period: 7s/" >/run/edit'
      for i in 'before amount; amount() { real_amount "$@"; edit; }' 'before at_step; at_step() { real_at_step "$@"; [ "$1" != changed ] || edit; }'; do
        is "$n, ${i%%;*}: it stays as the person wrote it" "$(night "$n" 'edit() { sed -i -f /run/edit "$APPS/probe/docker-compose.yml"; }; '"$i; move_to 1.1.0") $(in_it "$n" grep -c 'stop_grace_period: 7s' "$file")" "4: it was changed by hand meanwhile 1"
        is "$n, ${i%%;*}: the old version runs on, and none is refused" "$(in_it "$n" version_now) $(night "$n" marks_left) $(in_it "$n" data_sum) $(night "$n" 'refusals probe')" "1.0.0 none $old "
        in_it "$n" sed -i '/stop_grace_period: 7s/d' "$file"
      done ;;
    unfit) # in the moment before the new version is started: what cannot be taken for the version before, though that one runs all the time
      was="$(in_it "$n" docker inspect -f '{{.Id}} {{.State.StartedAt}}' probe)"; in_it "$n" cp "$file" /run/before.yml
      local edit='before at_step; at_step() { real_at_step "$@"; [ "$1" != changed ] || sed -i -f /run/edit "$APPS/probe/docker-compose.yml"; }; '
      written() { in_it "$n" cp /run/before.yml "$file"; in_it "$n" sh -c 'printf "%s\n" "$1" >/run/edit' _ "$1"; }
      for i in 's|source: /DATA/AppData/probe/data|source: /DATA/AppData/probe|' 's|image: .*|image: 127.0.0.1:5000/probe:1.2.0|'; do
        written "$i"
        is "$n, ${i%%: *}: it is not down, only not finished" "$(night "$n" "$edit move_to 1.1.0") $(night "$n" marks_left)" "2: it was changed by hand meanwhile probe:data-back,started"
        is "$n, ${i%%: *}: the next night leaves it to the person, and is done with it" "$(night "$n" night) $(night "$n" marks_left) $(in_it "$n" grep -cE 'source: /DATA/AppData/probe$|probe:1.2.0' "$file")" "yes none 1"
      done
      written 's|image: |stop_grace_period: 7s\n    image: \&img |'
      is "$n: an image that cannot be changed back: nor is it down" "$(night "$n" "$edit move_to 1.1.0") $(night "$n" marks_left)" "2: it was changed by hand meanwhile probe:data-back,started"
      is "$n: nor in the next night, which says what is wrong" "$(night "$n" night) $(in_it "$n" cut -f2,5 /etc/tidyhome/state/apps | tr '\t' ' ')" \
        "1: the image in its docker-compose.yml is written in a way that cannot be changed back failed its last update is not finished: the image in its docker-compose.yml is written in a way that cannot be changed back"
      in_it "$n" sed -i 's/&img //' "$file"
      is "$n: put right, it is ended" "$(night "$n" night) $(night "$n" marks_left) $(in_it "$n" grep -c 'stop_grace_period: 7s' "$file")" "yes none 1"
      is "$n: the old version has run all the time, and no version is refused" "$(in_it "$n" docker inspect -f '{{.Id}} {{.State.StartedAt}}' probe) $(in_it "$n" version_now) $(in_it "$n" data_sum) $(night "$n" 'refusals probe')" "$was 1.0.0 $old "
      # A service that a person has just written into the file has no container yet, and nothing has fallen for that.
      written 's|^networks:|  more:\n    image: 127.0.0.1:5000/probe:1.0.0\n    container_name: more\n&|'
      is "$n, a service more: it is not down" "$(night "$n" "$edit move_to 1.1.0") $(night "$n" marks_left)" "2: it was changed by hand meanwhile probe:data-back,started"
      is "$n, a service more: the next night is done with it, and the list does not go on about it" "$(night "$n" night) $(night "$n" marks_left) $(in_it "$n" cut -f2,5 /etc/tidyhome/state/apps | tr '\t' ' ')" \
        "yes none failed it was changed by hand meanwhile, in the middle of an update, and is left as it is. Its data from before are set aside"
      # It runs on, and does not work any more: that is down, whatever its file says.
      written 's|^    restart: .*|&\n    stop_grace_period: 7s|'
      is "$n: its page is gone: then it is down" "$(night "$n" "$edit"'before undone; undone() { docker exec probe touch /broken; real_undone "$@"; }; move_to 1.1.0' | cut -c1-2) $(night "$n" marks_left)" "3: probe:data-back,started"
      is "$n: so it is in the next night" "$(night "$n" night | cut -c1-2) $(in_it "$n" cut -f2 /etc/tidyhome/state/apps)" "1: down"
      in_it "$n" docker exec probe rm /broken; answers "$n"
      is "$n: it works again, and the night is done with it" "$(night "$n" night) $(night "$n" marks_left) $(night "$n" 'is_down probe || echo up')" "yes none up"
      # What does not run is down, whoever has changed its file.
      written 's|image: |stop_grace_period: 7s\n    image: \&img |'
      was='before wake; wake() { real_wake "$@"; docker stop -t 1 probe >/dev/null; }; before old_file; old_file() { docker stop -t 1 probe >/dev/null; real_old_file "$@"; }; '
      is "$n: it really stands still: then it is down" "$(night "$n" "$edit$was move_to 1.1.0" | cut -c1-2) $(night "$n" "$was night" | cut -c1-2) $(in_it "$n" cut -f2 /etc/tidyhome/state/apps)" "3: 1: down" ;;
    packing) # what else counts for the new version, and changes after its copy was packed
      in_it "$n" sh -c 'cd /var/lib/casaos/apps/probe && sed -i "s/hostname: probe/hostname: \${NAME:-probe}/" docker-compose.yml && DOCKER_CONFIG=/run/x docker compose up -d' >/dev/null 2>&1; answers "$n"
      for i in copied changed; do
        is "$n at $i: another setting in its .env was not tried" "$(night "$n" 'before at_step; at_step() { real_at_step "$@"; [ "$1" != '"$i"' ] || echo NAME=other >$APPS/probe/.env; }; move_to 1.1.0') $(in_it "$n" version_now) $(night "$n" marks_left)" "4: it was changed by hand meanwhile 1.0.0 none"
        in_it "$n" rm -f "$apps/probe/.env"
      done
      is "$n: Compose does not read its file this time: nobody is said to have changed it" "$(night "$n" 'before as_packed; as_packed() { by_compose() { return 124; }; real_as_packed "$@"; }; move_to 1.1.0') $(in_it "$n" version_now) $(night "$n" marks_left)" \
        "4: its docker-compose.yml cannot be read 1.0.0 none"
      is "$n: the tag of the new version stands for another image" "$(night "$n" 'before at_step; at_step() { real_at_step "$@"; [ "$1" != filed ] || docker tag $IMAGE:1.6.0 $IMAGE:1.1.0; }; move_to 1.1.0') $(in_it "$n" version_now) $(night "$n" marks_left)" \
        "4: the tag of its new version stands for another image now 1.0.0 none"
      is "$n: no version is refused, and its data are untouched" "$(night "$n" 'refusals probe') $(in_it "$n" data_sum)" " $old"
      in_it "$n" docker rmi 127.0.0.1:5000/probe:1.1.0 >/dev/null; has "$n" 1.1.0
      is "$n: a person stops it: it is not started" "$(night "$n" 'before at_step; at_step() { real_at_step "$@"; [ "$1" != copied ] || docker stop -t 1 probe >/dev/null; }; move_to 1.1.0') $(in_it "$n" docker inspect -f '{{.State.Running}} {{.Config.Image}}' probe) $(night "$n" marks_left)" \
        "4: it is switched off false 127.0.0.1:5000/probe:1.0.0 none"
      in_it "$n" docker start probe >/dev/null; answers "$n"
      is "$n: left in peace it is moved" "$(night "$n" move_to 1.1.0) $(in_it "$n" version_now)" "yes 1.1.0" ;;
    back-edited)
      was='before at_step; at_step() { real_at_step "$@"; [ "$1" != copied-back ] || sed -i -f /run/edit "$APPS/probe/docker-compose.yml"; }; move_to 1.6.0'
      in_it "$n" sh -c 'printf "%s\n" "s/^    restart: .*/&\\n    stop_grace_period: 7s/" >/run/edit'
      is "$n: what was written during the way back stays" "$(night "$n" "$was") $(in_it "$n" grep -c 'stop_grace_period: 7s' "$file") $(in_it "$n" version_now)" "1: it does not answer as it did before 1 1.0.0"
      in_it "$n" sh -c 'printf "%s\n" "s/image: /image: \\&img /" >/run/edit'
      like "$n: so does what cannot be changed back" "$(night "$n" "$was")" "3: the image in its docker-compose.yml is written in a way"
      is "$n: and the copy with it" "$(in_it "$n" grep -c 'image: &img 127.0.0.1:5000/probe:1.6.0' "$file") $(night "$n" marks_left)" "1 probe:back,data-back,started"
      in_it "$n" sed -i 's/&img //' "$file"
      is "$n: put right, it is ended" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old" ;;
    edited-late) # in the very moment before the file is changed back
      stop_at "$n" data-back move_to 1.6.0
      is "$n: it is not written over, and the night says which file" "$(night "$n" 'before put; put() { [ "${3:-}" != "$DESK/.was.yml" ] || sed -i "s/^    restart: .*/&\n    stop_grace_period: 7s/" "$1"; real_put "$@"; }; night') $(in_it "$n" grep -c 'stop_grace_period: 7s' "$file")" "1: its docker-compose.yml was changed by hand meanwhile 1"
      like "$n: so do the list" "$(in_it "$n" cat /etc/tidyhome/state/apps)" "its last update is not finished: its docker-compose.yml was changed by hand meanwhile"
      like "$n: and the journal" "$(in_it "$n" cat /DATA/journal)" "its last update is not finished: its docker-compose.yml was changed by hand meanwhile"
      is "$n: the next night ends it, with what was written" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" grep -c 'stop_grace_period: 7s' "$file") $(in_it "$n" data_sum)" "yes 1.0.0 1 $old" ;;
    foreign) # another project with the same name
      is "$n: an update" "$(night "$n" move_to 1.1.0)" yes
      in_it "$n" bash -c 'mkdir -p /DATA/mine && cd /DATA/mine && printf "name: probe\nservices:\n  mydb: {image: \"127.0.0.1:5000/probe:1.0.0\", container_name: mydb, restart: always}\n  off: {image: \"127.0.0.1:5000/probe:1.0.0\", container_name: off}\n" >docker-compose.yml &&
        DOCKER_CONFIG=/run/x docker compose up -d && docker stop -t 1 off' >/dev/null 2>&1
      was="$(in_it "$n" docker inspect -f '{{.Id}} {{.State.StartedAt}} {{.State.Running}} {{.HostConfig.RestartPolicy.Name}}' mydb off probe)"
      like "$n: no way back is begun" "$(night "$n" 'back_app probe --yes')" "It is not possible to go back: another project on this server has the same name. Nothing was changed."
      is "$n: nothing of it was touched" "$(in_it "$n" docker inspect -f '{{.Id}} {{.State.StartedAt}} {{.State.Running}} {{.HostConfig.RestartPolicy.Name}}' mydb off probe)" "$was"
      is "$n: nor is an update" "$(has "$n" 2.0.0; in_it "$n" docker start off >/dev/null; night "$n" move_to 2.0.0 | cut -c1-2) $(night "$n" marks_left)" "4: probe:good,started" ;;
    beside) # a part that stays, stopped for the way back when the person changes the app
      with_side "$n"
      stop_at "$n" halted move_to 1.6.0
      is "$n: it stands still" "$(in_it "$n" docker inspect -f '{{.State.Running}}' side) $(policy "$n" side)" "false no"
      in_it "$n" sh -c 'sed -i s/probe:1.6.0/probe:1.1.0/ /var/lib/casaos/apps/probe/docker-compose.yml; cd /var/lib/casaos/apps/probe && DOCKER_CONFIG=/run/x docker compose up -d --no-deps probe' >/dev/null 2>&1
      is "$n: the night is done with it" "$(night "$n" night) $(night "$n" marks_left)" "yes none"
      is "$n: Docker may start it again, and we do not" "$(in_it "$n" docker inspect -f '{{.State.Running}}' side) $(policy "$n" side)" "false unless-stopped"
      like "$n: the journal says so" "$(in_it "$n" cat /DATA/journal)" "It had been stopped for that, and is not started again." ;;
    older) # the copy from the update before
      is "$n: an update" "$(night "$n" move_to 1.1.0)" yes; has "$n" 2.0.0; was="$(in_it "$n" data_sum)"
      is "$n: one that does not begin" "$(night "$n" 'before put; put() { [ "$2" != "$KEPT/new.yml" ] || return 1; real_put "$@"; }; move_to 2.0.0')" "4: its docker-compose.yml could not be changed"
      is "$n: leaves the copy from before" "$(night "$n" marks_left) $(in_it "$n" cut -f2 /DATA/.tidyhome/kept/probe/images) $(in_it "$n" ls -A /DATA/.tidyhome/kept)" "probe:good,started 127.0.0.1:5000/probe:1.0.0 probe"
      is "$n: too little room for a way back" "$(night "$n" 'before room_back; room_back() { free_at() { echo 40000; }; real_room_back; }; move_to 2.0.0' | sed 's|[0-9]* MB|N MB|')" "4: there is not enough free room to bring its data back, N MB more are needed"
      is "$n: nothing was changed for that" "$(in_it "$n" version_now) $(in_it "$n" data_sum) $(night "$n" marks_left)" "1.1.0 $was probe:good,started"
      stop_at "$n" older move_to 2.0.0
      is "$n: nor does one that was cut off" "$(night "$n" night) $(night "$n" marks_left) $(in_it "$n" cut -f2 /DATA/.tidyhome/kept/probe/images)" "yes probe:good,started 127.0.0.1:5000/probe:1.0.0"
      like "$n: so one can still go back" "$(night "$n" 'back_app probe --yes')" "probe works again with 1.0.0"
      is "$n: with the data from then" "$(in_it "$n" data_sum)" "$old" ;;
    closed) # the way back closes while the question waits
      is "$n: an update" "$(night "$n" move_to 1.1.0)" yes
      was="$(docker exec -i "$(box "$n")" script -qec "bash /bench/moves.sh 'before can_go_back; can_go_back() { [ ! -e /run/once ] || echo x >\$COPIES/kept/probe/format; : >/run/once; real_can_go_back \"\$@\"; }; back_app probe'" /dev/null <<<y | tr -d '\r')"
      like "$n: it is asked again after the answer" "$was" "It is not possible to go back: its copy was made by another version of TidyHome. Nothing was changed."
      is "$n: that is so, and nobody is told that it is down" "$(in_it "$n" version_now) $(night "$n" marks_left) $(night "$n" 'refusals probe; is_down probe && echo down')" "1.1.0 probe:good,started " ;;
    limit) # Docker hangs
      stop_at "$n" up move_to 1.6.0; was="$(how_it_is "$n")"
      is "$n: no time at all" "$(night "$n" 'finish_rest; said finish_all 0')" "1: "
      in_it "$n" pkill -STOP dockerd
      is "$n: with Docker hanging it ends" "$(night "$n" 'SECONDS=0; finish_all 20; echo "$?"; [ $SECONDS -le 90 ] && echo soon' | xargs)" "1 soon"
      in_it "$n" pkill -CONT dockerd; sleep 1
      is "$n: nothing was changed" "$(how_it_is "$n")" "$was"
      is "$n: the next night ends it" "$(night "$n" 'said finish_all 200') $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old" ;;
    panel) # as the panel of ZimaOS makes an app: its network has no config-hash, and its containers have another one than Compose works out
      in_it "$n" bash -c 'cd /var/lib/casaos/apps/probe && sed -i "s|^networks:|  side:\n    image: 127.0.0.1:5000/probe:1.1.0\n    container_name: side\n    restart: unless-stopped\n    entrypoint: [sleep]\n    command: [\"100000\"]\n    stop_signal: SIGKILL\n&|" docker-compose.yml &&
        export DOCKER_CONFIG=/run/x && docker rm -f probe && docker network rm probe_default &&
        docker network create --label com.docker.compose.project=probe --label com.docker.compose.network=default --label com.docker.compose.version= probe_default && docker compose up -d --no-recreate &&
        for i in side probe; do
          mapfile -t labels < <(docker inspect $i | jq -r ".[0].Config.Labels | to_entries[] | select(.key != \"com.docker.compose.config-hash\") | \"--label=\(.key)=\(.value)\"")
          docker rm -f $i; more=(-e APP=probe -e PUID=1000 -e PGID=1000 -e TZ=Europe/London -p 8080:8080 -v /DATA/AppData/probe/data:/data "127.0.0.1:5000/probe:1.0.0"); [ $i = probe ] || more=(--stop-signal SIGKILL --entrypoint sleep "127.0.0.1:5000/probe:1.1.0" 100000)
          docker run -d --name $i --restart unless-stopped --network probe_default --network-alias $i "${labels[@]}" --label com.docker.compose.config-hash=0123 "${more[@]}"
        done' >"$T/$GROUP.$n.made" 2>&1 || tail -n 5 "$T/$GROUP.$n.made"
      answers "$n"
      was="$(in_it "$n" sh -c 'docker network inspect -f "{{.Id}} {{index .Labels \"com.docker.compose.config-hash\"}}" probe_default; docker inspect -f "{{.Id}}" side')"
      is "$n: the way back" "$(night "$n" move_to 1.6.0) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "1: it does not answer as it did before 1.0.0 $old"
      is "$n: an update" "$(night "$n" move_to 1.1.0) $(in_it "$n" version_now)" "yes 1.1.0"
      is "$n: neither the network nor what stays was made anew" "$(in_it "$n" sh -c 'docker network inspect -f "{{.Id}} {{index .Labels \"com.docker.compose.config-hash\"}}" probe_default; docker inspect -f "{{.Id}}" side')" "$was"
      is "$n: both run, and are in it" "$(in_it "$n" docker inspect -f '{{.State.Running}} {{json .NetworkSettings.Networks.probe_default.Aliases}}' side probe | grep -c '^true .*\(side\|probe\)')" 2 ;;
    slow) # the files take longer than the night has time
      stop_at "$n" up move_to 1.6.0; was="$(how_it_is "$n")"
      is "$n: too little time: nothing is begun" "$(night "$n" 'finish_rest; said finish_all 3' | cut -c1-2) $([ "$(how_it_is "$n")" = "$was" ] && echo same)" "1: same"
      stop_at "$n" halted night
      is "$n: an app that stands still is brought back all the same" "$(night "$n" 'before heard; heard() { [ "$2" != rsync ] || sleep 9; real_heard "$@"; }; finish_rest; said finish_all 7') $(in_it "$n" version_now) $(in_it "$n" data_sum) $(policy "$n")" "yes 1.0.0 $old always" ;;
    fell) # it falls after "works" has called it good
      is "$n: an update" "$(night "$n" move_to 1.1.0)" yes
      is "$n: it has not fallen" "$(night "$n" 'said still_works probe "$(number_of probe)"') $(in_it "$n" version_now)" "yes 1.1.0"
      in_it "$n" sh -c 'echo later >/DATA/AppData/probe/data/files/later; kill -9 $(docker inspect -f "{{.State.Pid}}" probe); rm -f /run/told'; answers "$n"; was="$(how_it_is "$n")"
      is "$n: an update of another night is not judged" "$(night "$n" 'said still_works probe 1-1; said still_works probe') $([ "$(how_it_is "$n")" = "$was" ] && echo same)" $'4: it was not called good in this night\n4: it was not called good in this night same'
      is "$n: now it has, and the old one is back" "$(night "$n" 'said still_works probe "$(number_of probe)"') $(in_it "$n" version_now) $(in_it "$n" data_sum)" "1: one of its containers has stopped or was started again 1.0.0 $old"
      is "$n: meanwhile the screen knew, and now it is over" "$(knew "$n")" yes
      is "$n: it is refused" "$(night "$n" 'refused probe 1.1.0 && echo yes') $(night "$n" marks_left) $(night "$n" 'said still_works probe "$(number_of probe)"')" "yes none 4: it was not called good in this night" ;;
    set-back) # the clock of the server is set back by ten minutes in the middle of the night, after the mark "good" was written or before
      for was in '+10 minutes' '-10 minutes'; do
        is "$n, good at $was: an update" "$(night "$n" move_to 1.1.0)" yes
        in_it "$n" sh -c "touch -d '$was' /DATA/.tidyhome/kept/probe/good; kill -9 \$(docker inspect -f '{{.State.Pid}}' probe)"; answers "$n"
        is "$n, good at $was: it has fallen, and the last look brings the old one back" "$(night "$n" 'FRESH[probe]=- FRESH_IS[probe]="$(number_of probe)"; last_look; echo "$UNSEEN"') $(in_it "$n" version_now) $(in_it "$n" data_sum)" "  probe: one of its containers has stopped or was started again 1.0.0 $old"
        in_it "$n" rm -f /etc/tidyhome/state/refused-probe
      done ;;
    again) # what "still_works" makes of a person, of silence, and of no way back
      is "$n: an update" "$(night "$n" move_to 1.1.0)" yes
      in_it "$n" docker restart -t 1 probe >/dev/null; answers "$n"
      is "$n: a start by a person is no fall" "$(night "$n" 'said still_works probe "$(number_of probe)"') $(in_it "$n" version_now) $(night "$n" marks_left)" "yes 1.1.0 probe:good,started"
      in_it "$n" docker stop -t 1 probe >/dev/null; was="$(how_it_is "$n")"
      is "$n: whom a person has stopped is left alone" "$(night "$n" 'said still_works probe "$(number_of probe)"') $([ "$(how_it_is "$n")" = "$was" ] && echo same)" "4: it was stopped by hand meanwhile same"
      in_it "$n" docker start probe >/dev/null; answers "$n"
      is "$n: Docker says nothing" "$(night "$n" 'before own_boxes; own_boxes() { return 1; }; said still_works probe "$(number_of probe)"') $(night "$n" marks_left)" "2: Docker does not answer probe:started"
      like "$n: the list says so" "$(in_it "$n" cat /etc/tidyhome/state/apps)" "its last update is not finished: Docker does not answer"
      is "$n: the next night looks again" "$(night "$n" night) $(in_it "$n" version_now) $(night "$n" marks_left)" "yes 1.1.0 probe:good,started"
      in_it "$n" sh -c 'docker rmi -f 127.0.0.1:5000/probe:1.0.0; kill -9 $(docker inspect -f "{{.State.Pid}}" probe)' >/dev/null; answers "$n"
      is "$n: it has fallen, and there is no way back" "$(night "$n" 'said still_works probe "$(number_of probe)"')" "3: the image of the version before is not on this server any more"
      is "$n: it is on the list as down" "$(night "$n" 'is_down probe && echo down')" down
      has "$n" 1.0.0
      is "$n: the next night can" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes 1.0.0 $old" ;;
    renamed) # its container bears another name than Compose gives it
      in_it "$n" docker rename probe my-probe; was="$(how_it_is "$n")"
      is "$n: no update" "$(night "$n" move_to 1.1.0)" "4: one of its containers has another name than its docker-compose.yml gives it"
      is "$n: nothing was touched" "$([ "$(how_it_is "$n")" = "$was" ] && echo same) $(night "$n" marks_left)" "same none"
      is "$n: met on the way back it is right under either name" "$(night "$n" 'called_right() { :; }; move_to 1.6.0') $(in_it "$n" version_now) $(in_it "$n" data_sum) $(night "$n" marks_left)" "1: it does not answer as it did before 1.0.0 $old none"
      in_it "$n" sh -c 'cd /var/lib/casaos/apps/probe && sed -i "/container_name:/d" docker-compose.yml && DOCKER_CONFIG=/run/x docker compose up -d' >/dev/null 2>&1; answers "$n"
      is "$n: the name Compose makes up is right too" "$(in_it "$n" docker ps -a --format '{{.Names}}') $(night "$n" move_to 1.1.0)" "probe-probe-1 yes" ;;
    renamed-late) # by a person, after its copy was made
      stop_at "$n" started move_to 1.1.0; in_it "$n" docker rename probe my-probe
      is "$n: before anything was changed: the night is done with it, and it keeps the name" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" docker ps -a --format '{{.Names}}') $(night "$n" marks_left)" "yes 1.0.0 my-probe none"
      in_it "$n" docker rename my-probe probe
      stop_at "$n" up move_to 1.6.0; in_it "$n" docker rename probe my-probe
      is "$n: the new version: the old one is back" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum) $(night "$n" marks_left)" "yes 1.0.0 $old none"
      in_it "$n" sh -c 'docker rename my-probe probe 2>/dev/null; rm -rf /etc/tidyhome/state/refused-probe'
      stop_at "$n" woken move_to 1.6.0; in_it "$n" docker rename probe my-probe
      is "$n: the old version when it is back" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum) $(night "$n" marks_left)" "yes 1.0.0 $old none" ;;
    silent-up) # Docker does not answer once, just when the new version has been started
      is "$n: that is not known, and no word about the new version" "$(night "$n" 'before at_step; at_step() { real_at_step "$@"; [ "$1" != up ] || : >/run/silent; }
        before own_boxes; own_boxes() { [ ! -e /run/silent ] || { rm /run/silent; return 1; }; real_own_boxes "$@"; }; move_to 1.1.0') $(night "$n" 'refused probe 1.1.0 && echo refused') $(night "$n" marks_left)" "2: Docker does not answer  probe:started"
      is "$n: the next night finds it good" "$(night "$n" night) $(in_it "$n" version_now) $(night "$n" marks_left)" "yes 1.1.0 probe:good,started" ;;
    policies) # Docker is silent just when it is asked for them
      with_side "$n"
      is "$n: not known is not done" "$(night "$n" 'before policies; before dock; before described; dock() { real_dock "$@"; }; described() { real_described "$@"; }
        policies() { local rc=0; dock() { return 1; }; described() { return 1; }; real_policies "$@" || rc=$?; dock() { real_dock "$@"; }; described() { real_described "$@"; }; return $rc; }; move_to 1.6.0') $(night "$n" marks_left)" "2: Docker does not answer probe:back,data-back,started"
      is "$n: nor does the door take it for done" "$(night "$n" 'policies() { :; }; night') $(policy "$n" side)" "1: Docker does not start all of it with the server as before no"
      is "$n: the next night does it" "$(night "$n" night) $(policy "$n" side) $(in_it "$n" version_now) $(in_it "$n" data_sum)" "yes unless-stopped 1.0.0 $old"
      in_it "$n" rm -rf /etc/tidyhome/state/refused-probe
      stop_at "$n" halted move_to 1.6.0
      in_it "$n" sed -i 's|source: /DATA/AppData/probe/data|source: /DATA/AppData/probe|' "$file"
      is "$n: other folders in the file, and Docker is silent" "$(night "$n" 'dock() { return 1; }; described() { return 1; }; night') $(night "$n" marks_left)" "1: Docker does not answer probe:back,started"
      is "$n: later all that was stopped has its policy again" "$(night "$n" night) $(night "$n" marks_left) $(policy "$n") $(policy "$n" side)" "yes none always unless-stopped" ;;
    both) # the plug was pulled when "back" was written and "good" was still there
      is "$n: an update" "$(night "$n" move_to 1.1.0)" yes
      in_it "$n" sh -c 'echo "$(date +%s) bad" >/DATA/.tidyhome/kept/probe/back'
      is "$n: it is not finished" "$(night "$n" 'unfinished probe && echo so; days 0 clean_copies; days 9 clean_copies')" so
      is "$n: the night ends it" "$(night "$n" night) $(in_it "$n" version_now) $(in_it "$n" data_sum) $(night "$n" marks_left)" "yes 1.0.0 $old none" ;;
  esac
  gone "$n"
}

group_words() { # what is written into the journal and the state
  local x was
  installed w || return 1
  has w 1.1.0
  in_it w sh -c "sed -i 's|^    command: .*|    entrypoint: [/bin/app-that-is-not-there, --token=S3CRET-EP]|' /var/lib/casaos/apps/probe/docker-compose.yml"
  is "a rehearsal of it does not start" "$(night w 'finish_rest; take probe $TRY; said rehearse probe "" $TRY; finish_rest' | tail -n 1)" "1: it does not start"
  x="$(in_it w cat /DATA/journal)"; like "a rehearsal: what Compose said is in the journal" "$x" "a rehearsal: Compose "
  is "a rehearsal: but nothing of what the app was called with" "$(grep -cE 'S3CRET|not-there' <<<"$x")" 0
  in_it w sh -c 'rm /DATA/journal; mkdir -p /opt/fake; printf "#!/bin/sh\necho \"Error: bad EnvSecret66 here\" >&2; exit 1\n" >/opt/fake/docker; chmod +x /opt/fake/docker'
  night w 'desk; echo "{\"services\": {\"probe\": {\"environment\": {\"TOKEN\": \"EnvSecret66\"}}}}" >"$DESK/.try.json"; PATH="/opt/fake:$PATH"; trial 9 up -d'
  is "a rehearsal: nor a value from its settings" "$(in_it w cat /DATA/journal)" "a rehearsal: Compose could not start it."
  in_it w rm /DATA/journal
  night w 'copies_ready; read_spec probe; MOVING=(probe); KEPT=/run/kept; mkdir -p $KEPT; printf "probe\tno\tx\tprobe\n" >$KEPT/boxes; up probe'
  x="$(in_it w cat /DATA/journal)"
  like "it says that it could not be started" "$x" "docker logs probe"
  is "and nothing of what the app was called with" "$(grep -cE 'S3CRET|not-there' <<<"$x")" 0
  is "only what comes before the first quoted word" "$(night w 'echo "Error: cannot start service probe: exec: \"/bin/x\": no" >/run/said; KEPT=/run/kept MOVING=(probe); spoken probe /run/said')" "Compose said: Error: cannot start service probe:  … See: docker logs probe"
  is "a line with a value from its settings is not written" "$(night w 'echo "Error: S3CRET-EP is wrong" >/run/said; KEPT=/run/kept MOVING=(probe); spoken probe /run/said')" "Compose could not start it. See: docker logs probe"
  # Values in every place where a password may stand, and what Docker may say of each: as it is, or a part of it
  in_it w python3 -c 'p = "/var/lib/casaos/apps/probe/docker-compose.yml"; t = open(p).read()
t = t.replace("      TZ: $TZ\n", """      TZ: $TZ
      A: "Gäste-Secret-42"
      B: "tab\\tSecretAfterTab"
      C: "postgres://bob:UrlSecret77@db"
      D: "aa,CommaSecret55,bb"
      E: "line one\\nSecretLine2"
      F: "Dollar$$Secret"
""").replace("    labels:\n", """    logging: {driver: json-file, options: {tag: "LogSecret-9"}}
    labels:
      token: "LabelSecret-1"
""")
open(p, "w").write(t)'
  for x in 'Gäste-Secret-42' $'tab\tSecretAfterTab' 'UrlSecret77' 'bob:UrlSecret77@db:5432' 'CommaSecret55' 'SecretLine2' 'Dollar$Secret' 'LogSecret-9' 'LabelSecret-1' 'there --token=S3C'; do
    is "not written: ${x//$'\t'/ }" "$(in_it w env X="$x" bash /bench/moves.sh 'printf "Error: bad %s here\n" "$X" >/run/said; KEPT=/run/kept MOVING=(probe); spoken probe /run/said')" "Compose could not start it. See: docker logs probe"
  done
  # A line that is held back: its cause, if it is a known one. What everybody may know holds nothing back
  while IFS='|' read -r x was; do
    is "told in our own words: $was" "$(in_it w env X="$x UrlSecret77" bash /bench/moves.sh 'echo "$X" >/run/said; KEPT=/run/kept MOVING=(probe); spoken probe /run/said')" "Compose could not start it: $was. See: docker logs probe"
  done <<'X'
Error: mkdir /DATA/x: no space left on device|there is no room left on the disk
Error: listen tcp 0.0.0.0:80: bind: address already in use|its port is taken
Error: No such image: a/b:1|its image is not on this server
Error: error gathering device information while adding custom device|a device it needs is not there
Error: mkdir /DATA/x: Permission denied|a permission is missing
Error response from daemon: network 5f0c1a not found|a network it needs is not there
network proxy declared as external, but could not be found|a network it needs is not there
Error response from daemon: Conflict. The container name "/probe" is already in use by container "5f0c1a"|another container has its name
Error response from daemon: invalid mount config for type "bind": bind source path does not exist: /media/x|a folder it needs is not there
X
  in_it w sh -c 'cd /var/lib/casaos/apps && cp -a probe jellyfin && sed -i -e "s|      icon:.*|      icon: https://cdn.example.org/Apps/jellyfin/icon.png|" -e "s|      TZ: .*|&\n      MYSQL_DATABASE: jellyfin|" jellyfin/docker-compose.yml'
  is "the address of its icon and its own name hold nothing back" "$(in_it w bash /bench/moves.sh 'echo "Error: mkdir /DATA/AppData/jellyfin/config: no space left on device" >/run/said; KEPT=/run/kept MOVING=(probe); spoken jellyfin /run/said')" "Compose said: Error: mkdir /DATA/AppData/jellyfin/config: no space left on device … See: docker logs probe"
  is "another part of it does" "$(in_it w bash /bench/moves.sh 'echo "Error: jellyfin LabelSecret-1" >/run/said; KEPT=/run/kept MOVING=(probe); spoken jellyfin /run/said')" "Compose could not start it. See: docker logs probe"
  is "what is of no value is" "$(night w 'echo "Error: no such network" >/run/said; KEPT=/run/kept MOVING=(probe); spoken probe /run/said')" "Compose said: Error: no such network … See: docker logs probe"
  like "a port that Docker itself holds" "$(night w 'echo "Bind for 0.0.0.0:8080 failed: port is already allocated" >/run/said; KEPT=/run/kept MOVING=(probe); spoken probe /run/said')" "port is already allocated … If no other app has this port, Docker itself holds it after a power cut: then a restart of the server helps"
  is "the status says so too" "$(night w 'copies_ready; compose() { echo "Bind for 0.0.0.0:8080 failed: port is already allocated" >&2; return 1; }; KEPT=/run/kept MOVING=(probe); said up probe')" "1: its port is taken; if no other app has it, a restart of the server helps"
  # An image that is gone, and a Docker that does not say whether it is
  is "there, gone, not known" "$(night w 'known_image "$IMAGE:1.1.0" | cut -c1-7; known_image "$IMAGE:7.0.0"; echo $?; timeout() { return 124; }; known_image "$IMAGE:7.0.0"; echo $?; said is_image "$IMAGE:1.1.0" x' | xargs)" "sha256: 1 2 2: Docker does not answer"
  is "it answers, and cannot tell an image" "$(night w 'docker() { [ "$1" != image ] || { echo "Error response from daemon: layer does not exist" >&2; return 1; }; command docker "$@"; }
    timeout() { shift; "$@"; }; said is_image "$IMAGE:1.1.0" x; WHY="$UNTOLD"; silent; echo $?' | xargs)" "2: Docker answers, but cannot tell its image 2"
  # Versions that are refused
  is "an app called x.new keeps its own" "$(night w 'refuse x.new 1.0.0 always; refuse x 2.0.0; refusals x.new')" 1.0.0
  is "seven days begin when the clock is right" "$(night w 'export TIDYHOME_NOW=1000; CLOCK=1000 NOW=1000; refuse probe 3.0.0; refusals probe'; night w days 1 refusals probe; night w days 7 refusals probe; night w days 9 refusals probe)" $'3.0.0\n3.0.0\n3.0.0'
  # The file "clock" tells when the last night was. "at": the clock shows so many days more than then
  was='seen=$(($(date +%s) + 90 * 86400)); echo "$seen 0 0 0" >"$(state clock)"; at() { export TIDYHOME_NOW=$((seen + $1 * 86400)); CLOCK=0; "${@:2}"; }; rm -f "$(state refused-probe)"; '
  is "refused by a clock that lies behind: the seven days begin when it is right" "$(night w "$was"'at -30 refuse probe 3.0.0; at 1 refusals probe; echo "$((seen + 7 * 86400)) 0 0 0" >"$(state clock)"; at 7 refusals probe; at 9 refusals probe' | xargs)" "3.0.0 3.0.0"
  is "a clock that is far ahead lets nothing go that was refused before" "$(night w "$was"'at 0 refuse probe 3.0.0; at 365 refuse probe 4.0.0; at 365 refusals probe; at 1 refusals probe' | xargs)" "3.0.0 4.0.0 3.0.0 4.0.0"
  night w 'rm -f "$(state clock)" "$(state refused-probe)"'
}

group_together() { side_by_side together_case versions digests beside; }
together_case() { # what chooses the version, tries it and moves the app, one after the other as in a night
  local n="$1" old turned="1: it does not answer as it did before | failed it does not answer as it did before"
  if [ "$n" = versions ]; then
    installed "$n" || return 1
    # In a registry folder of its own, where a new version is there only when it comes out.
    comes_out() { in_it "$n" sh -c 'docker pull -q 127.0.0.1:5000/probe:$1 && docker tag 127.0.0.1:5000/probe:$1 127.0.0.1:5000/night:$1 && docker push -q 127.0.0.1:5000/night:$1; docker rmi 127.0.0.1:5000/night:$1 127.0.0.1:5000/probe:$1' _ "$1" >/dev/null 2>&1; }
    comes_out 1.0.0; comes_out 1.1.0
    in_it "$n" sh -c 'cd /var/lib/casaos/apps/probe && sed -i s,5000/probe:,5000/night:, docker-compose.yml && DOCKER_CONFIG=/run/x docker compose up -d' >/dev/null 2>&1; answers "$n"
    # Right before the change, when all the rehearsals are over: "here" is asked of the app itself.
    meanwhile() { night "$n" "before settled_answer; settled_answer() { [ \"\$2\" != here ] || { $1; } >/dev/null 2>&1; real_settled_answer \"\$@\"; }; tonight 0"; }   # COMMANDS
    old="1: it was changed while its new version was tried | failed it was changed while its new version was tried"
    is "$n: another image stands for the tag than the one that was tried" "$(meanwhile 'docker pull -q $IMAGE:1.2.0; docker tag $IMAGE:1.2.0 127.0.0.1:5000/night:1.1.0')" "$old"
    is "$n: the app is as it was" "$(in_it "$n" version_now), $(in_it "$n" data_says), $(night "$n" marks_left)" "1.0.0, whole, step 1, none"
    in_it "$n" docker rmi 127.0.0.1:5000/night:1.1.0 >/dev/null 2>&1
    is "$n: a person gives it another setting, and it runs with it" \
      "$(meanwhile 'sed -i "s/hostname: probe/hostname: other/" $APPS/probe/docker-compose.yml; cd $APPS/probe; DOCKER_CONFIG=/run/x docker compose up -d; sleep 3')" "$old"
    is "$n: that stays" "$(in_it "$n" version_now), $(in_it "$n" data_says), $(in_it "$n" docker inspect -f '{{.Config.Hostname}}' probe), $(night "$n" marks_left)" "1.0.0, whole, step 1, other, none"
    # While "move" makes its own copy, which takes minutes for a large app.
    chosen() { night "$n" "before at_step; at_step() { real_at_step \"\$@\"; [ \"\$1\" != copied ] || echo $1 >\$HERE/settings.conf; }; tonight 0"; in_it "$n" rm /etc/tidyhome/settings.conf; }   # LINE of the settings
    is "$n: a person switches the updates off while it is copied" "$(chosen UPDATE=0)" "1: updates were switched off in settings.conf while its new version was tried | failed it was changed while its new version was tried"
    is "$n: a person wants it left alone while it is copied" "$(chosen UPDATE_SKIP=probe)" "1: UPDATE_SKIP in the settings leaves it out | skipped UPDATE_SKIP in the settings leaves it out"
    is "$n: so it is, and no week begins" "$(in_it "$n" version_now), $(in_it "$n" data_says), $(night "$n" marks_left)" "1.0.0, whole, step 1, none"
    is "$n: a good one, chosen, tried and put in place" "$(night "$n" tonight 0)" "0: it has a new version | ok"
    is "$n: it works, with its data, and a copy is kept" "$(in_it "$n" version_now), $(in_it "$n" data_says), $(night "$n" marks_left)" "1.1.0, whole, step 2, probe:good,started"
    is "$n: a week of rest" "$(night "$n" tonight 3) $(in_it "$n" version_now)" "0: less than a week has passed since its last update was begun | ok 1.1.0"
    in_it "$n" sh -c 'cd /DATA/AppData/probe/data/files && rm new && echo mine >nothing'   # what the next version is going to write, and to delete
    old="$(in_it "$n" data_sum)"; comes_out 1.6.0
    is "$n: 1.6.0 is good on a copy, and bad in its place" "$(night "$n" tonight 8)" "$turned"
    is "$n: the one before is back with its data" "$(in_it "$n" version_now) $(in_it "$n" data_sum) $(policy "$n")" "1.1.0 $old always"
    is "$n: the bad one is refused, by its image too" "$(night "$n" 'refusals probe | cut -c1-7 | sort -u | paste -sd " " -')" "1.6.0 sha256:"
    is "$n: its image is not kept" "$(in_it "$n" docker image ls -q "127.0.0.1:5000/night:1.6.0" | wc -l)" 0
  elif [ "$n" = beside ]; then # a part that stays gets another image between the rehearsal and the change
    installed "$n" || return 1
    with_side "$n"; has "$n" 1.1.0; has "$n" 1.2.0
    is "$n: that was not tried" "$(night "$n" 'finish_rest; runs probe && faithful probe; passes probe "$(new 1.1.0)" && echo passed
      { docker tag $IMAGE:1.2.0 side:1; docker rm -f side; cd $APPS/probe; DOCKER_CONFIG=/run/x docker compose up -d side; } >/dev/null 2>&1; said move probe "$(new 1.1.0)"') $(in_it "$n" version_now) $(night "$n" marks_left)" \
      $'passed\n4: it was changed while its new version was tried 1.0.0 none'
    is "$n: nor was it when the copy is being made" "$(night "$n" 'finish_rest; runs probe && faithful probe; passes probe "$(new 1.1.0)" && echo passed
      before at_step; at_step() { real_at_step "$@"; [ "$1" != copied ] || { docker tag $IMAGE:1.1.0 side:1; docker rm -f side; cd $APPS/probe; DOCKER_CONFIG=/run/x docker compose up -d side; } >/dev/null 2>&1; }; said move probe "$(new 1.1.0)"') $(in_it "$n" version_now) $(night "$n" marks_left)" \
      $'passed\n4: it was changed while its new version was tried 1.0.0 none'
    is "$n: the next time it is tried with that one, and moved" "$(night "$n" update_to 1.1.0) $(in_it "$n" version_now)" "yes 1.1.0"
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
    is "$n: that was looked at" "$(cut -d: -f1 "$T/$GROUP.$n.said") $(night "$n" 'days 9 refusals probe | grep -c "^sha256:"')" "0 3"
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
  is "cut off in the middle: the night ends it" "$(night u night) $(in_it u version_now) $(in_it u data_sum) $(knew u)" "yes 1.0.0 $old yes"
  is "never offered again, but the next one is" "$(night u 'days 400 refusals probe | grep -v sha256') $(night u 'refused probe 2.0.0 && echo yes || echo no')" "1.1.0 no"
  is "again" "$(night u move_to 1.1.0)" yes
  in_it u sh -c 'echo later >/DATA/AppData/probe/data/files/later; rm -f /run/told'
  said="$(night u 'back_app probe --yes; echo $?')"
  is "at every step of it the screen knew, and now it is over" "$(knew u)" yes
  like "a person goes back" "$said" "probe works again with 1.0.0. What was written since is in /DATA/.tidyhome/aside/probe/"
  is "it is so" "$(in_it u version_now) $(in_it u data_sum) $(night u marks_left)" "1.0.0 $old none"
  is "and what was written since is there" "$(in_it u bash -c "cat $(sed -n 's/.*What was written since is in \(.*\)\.$/\1/p' <<<"$said")/data/1/files/later")" later
  # The data are back, and while the question stands there the new version is started once more and writes to them. Before that: Docker falls silent.
  night u move_to 1.1.0 >/dev/null; stop_at u data-back 'back_app probe --yes'
  said="$(docker exec -i -e DO='before spoilt; spoilt() { [ ! -e /run/first ] || { WHY="$SILENT"; return 2; }; : >/run/first; real_spoilt "$@"; }; back_app probe' \
    "$(box u)" script -qec 'bash /bench/moves.sh "$DO"' /dev/null <<<y | tr -d '\r')"
  like "whether something has changed cannot be told: it says so" "$said" "It is not possible to go back: Docker does not answer. Nothing was changed."
  said="$(docker exec -i -e DO='before can_go_back; can_go_back() { [ ! -e /run/asked ] || { docker start probe >/dev/null; sleep 2; }; : >/run/asked; real_can_go_back "$@"; }; back_app probe' \
    "$(box u)" script -qec 'bash /bench/moves.sh "$DO"' /dev/null <<<y | tr -d '\r')"
  like "only the rest of it was to be done" "$said" "its data are the old ones. Only the rest of it is done now."
  like "they are not the old ones any more: it does not go on" "$said" "Something has changed since the question was asked. Nothing was done"
  is "nothing was done" "$(night u marks_left) $(in_it u data_says)" "probe:back,data-back,started whole, step 2"
  is "the next night brings them back once more" "$(night u night) $(in_it u version_now) $(in_it u data_sum)" "yes 1.0.0 $old"
}

group_ages() {
  local all
  installed g || return 1
  has g 1.1.0; night g move_to 1.1.0 >/dev/null
  # Beside the copy: what was set aside, and what this program has not made.
  in_it g sh -c 'cd /DATA/.tidyhome && mkdir -p aside/probe/2026-01-02-030405/data aside/probe/mine "aside/probe/2026-01-02-030406 b" kept/broken /DATA/theirs && echo x >aside/probe/2026-01-02-030405/data/1 &&
    echo x >/DATA/theirs/file && ln -s /DATA/theirs aside/probe/2026-01-02-030407 && ln -s /DATA/theirs kept/linked && echo 1 >kept/broken/started && ln -s /DATA/theirs aside/linked && mkdir /DATA/theirs/2026-01-02-030405 && ln -s /DATA/theirs aside/a-link'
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
  is "the rest is not ours" "$(left | grep -v '^kept/broken\|^gone' | sort -u | xargs)" "aside/a-link aside/a-link/2026-01-02-030405 aside/a-link/file aside/linked aside/linked/2026-01-02-030405 aside/linked/file aside/probe aside/probe/2026-01-02-030406 b aside/probe/2026-01-02-030407 aside/probe/mine kept/linked"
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
