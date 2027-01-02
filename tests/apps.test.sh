#!/bin/bash
# What an app is and what of it must come back, src/tidy-apps.sh: bash tests/apps.test.sh
# Docker is made up, folders and files are real ones. The last part asks a real Docker, as root; without one it says "skip".
# Needs Bash 5, jq and GNU tools.
# shellcheck disable=SC2016,SC2034,SC1091,SC2015,SC2030,SC2031,SC2059,SC2329  # src/tidy calls what is made up here
set -u
cd "$(dirname "$0")/.." || exit 1
{ [ -n "${EPOCHREALTIME:-}" ] && command -v flock jq >/dev/null; } || { echo "skip  what an app is: it needs Bash 5, flock and jq"; exit 0; }
WAS="$PATH"
T="$(mktemp -d)" || exit 1
T="$(cd -P "$T" && pwd)" || exit 1
made=0
bye() { [ "$made" = 0 ] || real_gone; [ -z "${server:-}" ] || kill "$server" 2>/dev/null; rm -rf "${T:?}"; }
trap bye EXIT
R="$T/root" D="$T/docker.has"
mkdir -p "$T/bin" "$T/proc" "$D" "$R/DATA/AppData" "$R/media/Films" "$R/media/Unplugged" "$R/var/lib/casaos/apps" "$R/run" "$R/dev" "$R/etc"
ln -s "$R/DATA" "$R/media/ZimaOS-HD"
printf '%s\n' '/dev/sda8 /DATA ext4 rw 0 0' '/dev/sdb1 /media/Films btrfs rw 0 0' 'overlay /DATA/.docker/overlay2/x/merged overlay rw 0 0' >"$T/proc/mounts"
export TIDYHOME_ROOT="$R" TIDYHOME_PROC="$T/proc" TIDYHOME_LOCK="$T/lock" TIDYHOME_STATE="$T/state" PATH="$T/bin:$PATH"
# 5 MB stand for 5 GB
export TIDYHOME_LARGE=5000 TIDYHOME_LOOK=20
# and seconds for minutes
export TIDYHOME_PATIENCE=5 TIDYHOME_SECOND_LOOK=1 TIDYHOME_STARTING=2
ln -s /proc/uptime "$T/proc/uptime"
# Docker: the containers are in one file, and what Compose says of an app lies beside its docker-compose.yml. It is called
# without any environment, so it looks for its files beside itself.
cat >"$T/bin/docker" <<'X'
#!/bin/bash
D="${0%/bin/docker}/docker.has"
echo "$*" >>"$D/asked"
[ ! -e "$D/silent" ] || exit 1
# "hangs": no answer about one container in time, or none to the command that stands there. "awake": but "exec … true" ends at once, with the code that stands there
if [ -e "$D/hangs" ]; then case "$1 ${*: -1}" in "exec true") [ -e "$D/awake" ] || exit 124; exit "$(cat "$D/awake")" ;; exec*|inspect*|logs*) [[ "$1" != "$(cat "$D/hangs")"* ]] || exit 124 ;; esac; fi
case "$1" in
  ps) jq -r '.[].Id' "$D/container.json" ;;
  container) shift 2; jq '[$ARGS.positional[] as $n | .[] | select(.Id == $n)]' "$D/container.json" --args "$@" ;;
  image|volume) what="$1"; shift 2
    jq '[$ARGS.positional[] as $n | .[] | select(.Id == $n or .Name == $n)] | if length == ($ARGS.positional | length) then . else error("no such thing") end' "$D/$what.json" --args "$@" ;;
  inspect) jq -r --arg id "${*: -1}" --arg what "$3" '.[] | select(.Id == $id).State | if $what | contains("Health") then .Health.Status // "" elif $what | contains(".Pid") then "\(.StartedAt) \(.Pid // 0)" else .StartedAt end' "$D/container.json" ;;
  logs) since="$3"; [[ "$since" != *-* ]] || since="$(date -d "$since" +%s)"   # "logs.at": the second at which all of it was written
    [ -e "$D/logs.at" ] && [ "$(cat "$D/logs.at")" -lt "$since" ] || cat "$D/logs" 2>/dev/null ;;
  exec) cat "$D/$1" 2>/dev/null ;;
  compose)
    env >"$D/env"; at="${3%/*}"
    [ ! -e "$at/said" ] || cat "$at/said" >&2
    # As Compose does it: a name without a value is empty, and it says so
    [ -n "${TZ:-}" ] || ! grep -q @TZ@ "$at/spec.json" 2>/dev/null || echo 'level=warning msg="The \"TZ\" variable is not set. Defaulting to a blank string."' >&2
    [ -f "$at/spec.json" ] && jq -S . "$at/spec.json" | sed "s|@TZ@|${TZ:-}|g; s|@PUID@|${PUID:-}|g" ;;
esac
X
chmod +x "$T/bin/docker"
. src/tidy
. src/tidy-registry.sh
. src/tidy-apps.sh
bad=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\", not \"$3\""; bad=1; fi; }

# --- made-up apps
echo '[]' >"$D/container.json"
echo '[{"Id": "sha256:made", "Config": {"Env": ["PATH=/bin"], "Cmd": ["its own"]}}]' >"$D/image.json"   # all containers were made from it
app() { # NAME SERVICES [MORE]: an app that runs as its files say. A folder is written [source, target] or [source, target, "ro"], a volume {…}
  local at="$APPS/$1"
  mkdir -p "$at"
  jq -n --arg n "$1" --argjson s "$2" --argjson more "${3:-{\}}" '{name: $n, networks: {default: {name: ($n + "_default")}},
    services: ($s | map_values((if .network_mode then {} else {networks: {default: null}} end) + . + {volumes: [.volumes[]?
      | if type == "array" then {type: "bind", source: .[0], target: .[1]} + (if .[2] == "ro" then {read_only: true} else {} end) else . end]}))} + $more' >"$at/spec.json"
  jq -r '"name: \(.name)\nservices:", (.services | to_entries[] | "  \(.key):", "    image: \(.value.image // "")")' "$at/spec.json" >"$at/docker-compose.yml"
  boxes "$1"
}
pid=5000000   # no process of this machine has such a number
boxes() { # NAME: its containers anew, as Docker makes them from the spec, each with what it sees and the layer it writes to
  local p from to
  pid=$((pid + 100))
  jq --arg n "$1" --arg at "$APPS/$1" --arg t "$T" --argjson pid "$pid" --slurpfile s "$APPS/$1/spec.json" 'def said: split("$$") | join("$");
    $s[0] as $s | ($s.services | keys) as $all | map(select(.Id | startswith("id-" + $n + "-") | not)) + [$s.services | to_entries[] | .value as $v | .key as $k
    | ($pid + ($all | index($k))) as $p
    | {Id: ("id-" + $n + "-" + .key), Name: ("/" + $s.name + "-" + .key), Image: "sha256:made", State: {Running: true, Status: "running", Pid: $p},
       GraphDriver: {Name: "overlay2", Data: {UpperDir: "\($t)/layer/\($p)"}},
       Config: {Image: $v.image, Env: ([$v.environment // {} | to_entries[] | if .value == null then .key else .key + "=" + (.value | said) end] + ["PATH=/bin", "OPENAI_API_KEY=sk-xxxxxx"]),
         Cmd: (if ($v.command // []) != [] then $v.command | map(said) elif ($v.entrypoint // []) != [] then null else ["its own"] end), Entrypoint: ($v.entrypoint | if . then map(said) else . end), User: ($v.user // ""),
         Labels: {"com.docker.compose.project": $s.name, "com.docker.compose.service": .key, "com.docker.compose.project.working_dir": $at,
           "com.docker.compose.project.config_files": ($at + "/docker-compose.yml")}},
       HostConfig: {NetworkMode: ($v.network_mode // ($s.name + "_default")), Privileged: ($v.privileged == true),
         PortBindings: ([$v.ports[]? | {key: "\(.target)/\(.protocol)", value: [{HostIp: (.host_ip // ""), HostPort: (.published // "")}]}] | from_entries)},
       NetworkSettings: {Networks: (if $v.network_mode then {($v.network_mode): {}} else {($s.name + "_default"): {}} end)},
       Mounts: [$v.volumes[]? | if .type == "bind" then {Type: "bind", Source: (.source | said), Destination: (.target | said), RW: (.read_only != true)}
         else {Type: .type, Name: .source, Driver: "local", Source: "", Destination: .target, RW: true} end]}]' "$D/container.json" >"$D/new" && mv "$D/new" "$D/container.json"
  while IFS=$'\t' read -r p from to; do
    mkdir -p "$T/layer/$p" "$T/proc/$p/root"
    [ -n "$to" ] || continue
    to="${to%/}"; printf -v from %b "$from"; printf -v to %b "$to"; mkdir -p "$(dirname "$T/proc/$p/root$to")"
    [ -L "$T/proc/$p/root$to" ] || ln -s "$from" "$T/proc/$p/root$to"
  done < <(jq -r --arg n "$1" '.[] | select(.Id | startswith("id-" + $n + "-")) | .State.Pid as $p | [$p], (.Mounts | sort_by(.Destination | length)[] | select(.Type == "bind") | [$p, .Source, .Destination]) | @tsv' "$D/container.json")
}
of() { jq -r --arg i "id-$1" '.[] | select(.Id == $i).State.Pid' "$D/container.json"; }   # APP-SERVICE -> its process
change() { jq "$1" "$D/container.json" "${@:2}" >"$D/new" && mv "$D/new" "$D/container.json"; }   # FILTER: something about the containers is different
alone() { echo '[]' >"$D/container.json"; rm -rf "${APPS:?}"/*; }
folder() { local d; for d; do mkdir -p "$R$d"; echo text >"$R$d/a file"; done; }
big() { mkdir -p "$R$1"; head -c 6000000 /dev/zero >"$R$1/film.mkv"; }
data() { data_of "${1:-a}" | sed "s|$R||" | tr '\t\n' ' ;'; }   # the root of the test is cut out
says() { WHY=""; if "$@"; then echo yes; else echo "$WHY"; fi; }
one() { jq -nc --arg r "$R" '{web: {image: "maker/thing:1.2.3", volumes: [$ARGS.positional[] | split("|") | [if .[0][:1] == "/" then $r + .[0] else .[0] end, .[1], .[2] // ""]]}}' --args "$@"; }

# --- which apps there are
app good '{"web":{"image":"maker/thing:1.2.3"}}'
app Second.app-1 '{"web":{"image":"maker/thing:1.2.3"}}'
for i in "with space" .hidden -dash "ünder"; do mkdir -p "$APPS/$i"; cp "$APPS/good/"* "$APPS/$i/"; done
ln -s "$APPS/good" "$APPS/link"
mkdir "$APPS/linked-file" "$APPS/empty" "$APPS/broken"; cp "$APPS/good/spec.json" "$APPS/linked-file/"; ln -s "$APPS/good/docker-compose.yml" "$APPS/linked-file/docker-compose.yml"
echo "services: [" >"$APPS/broken/docker-compose.yml"
is "apps: only plain folders that Compose can read" "$(apps | sort | xargs)" "Second.app-1 good"
is "a name with a way out is no app" "$(says read_spec ../apps/good)" "its docker-compose.yml cannot be read"
is "spec: the compose as JSON" "$(spec good | jq -r .name)" good
is "spec: a no has its reason" "$(spec broken)" "why"$'\t'"its docker-compose.yml cannot be read"
is "spec: nobody else can read it" "$(stat -c %a "$LOCK-apps" "$LOCK-apps/docker" "$LOCK-apps"/*.* | sort -u | xargs)" "600 700"
is "Compose sees nothing of our environment" "$(grep -vE '^(PWD|SHLVL|_)=' "$D/env" | cut -d= -f1 | sort | xargs)" "AppID DOCKER_CONFIG DefaultPassword DefaultUserName PGID PUID"
: >"$D/asked"; spec good >/dev/null; spec good >/dev/null
is "spec: Compose is asked once" "$(grep -c config "$D/asked")" 0
jq '.name = "other"' "$APPS/good/spec.json" >"$D/new"; mv "$D/new" "$APPS/good/spec.json"; echo "# more" >>"$APPS/good/docker-compose.yml"
is "spec: and again when the file has changed" "$(spec good | jq -r .name)" other
clear_desk; is "the desk is cleared" "$([ -e "$LOCK-apps" ] && echo there)" ""
mv "$APPS" "$T/away"; is "no folder of the apps: an error" "$(apps; echo $?)" 1; mv "$T/away" "$APPS"
alone

# --- the main service and those that move with it
app a '{"zeta":{"image":"x/y:1.0.0"},"alpha":{"image":"x/z:2.0.0"}}'
is "main: the first in the file, not by the alphabet" "$(main_of a)" zeta
app b '{"zeta":{"image":"x/y:1.0.0"},"alpha":{"image":"x/z:2.0.0"}}' '{"x-casaos":{"main":"alpha"}}'
is "main: what ZimaOS says" "$(main_of b)" alpha
app c '{"zeta":{"image":"x/y:1.0.0"},"alpha":{"image":"x/z:2.0.0"}}' '{"x-casaos":{"main":"gone"}}'
is "main: ZimaOS names a service that is not there" "$(main_of c)" zeta
printf 'name: a\r\nservices:   # all\r\n\r\n  # the first\r\n  "zeta": &x\r\n    image: x/y:1.0.0\r\n  alpha:\r\n    image: x/z:2.0.0\r\n' >"$APPS/a/docker-compose.yml"
is "main: quotes, comments, line ends of Windows" "$(main_of a)" zeta
echo 'services: {zeta: {image: x/y:1.0.0}, alpha: {image: x/z:2.0.0}}' >"$APPS/a/docker-compose.yml"
is "main: a file written another way is not guessed at" "$(main_of a)" "why"$'\t'"which of its services is the main one cannot be told"
moves() { app m "$1" "${2:-{\}}"; movers m | xargs; }
immich='{"immich-server":{"image":"ghcr.io/immich-app/immich-server:v2.4.1"},"immich-machine-learning":{"image":"ghcr.io/immich-app/immich-machine-learning:v2.4.1"},
  "redis":{"image":"docker.io/valkey/valkey:8-bookworm@sha256:fea8"},"database":{"image":"ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0@sha256:bcf6"}}'
is "movers: Immich without its databases" "$(moves "$immich")" "immich-server immich-machine-learning"
drift="why its parts carry different versions"
is "movers: a companion in another variant" "$(moves "$(jq -c '.["immich-machine-learning"].image += "-openvino"' <<<"$immich")")" "$drift"
is "movers: a variant pinned by digest" "$(moves '{"web":{"image":"a/web:1.2.3"},"job":{"image":"a/job:1.2.3-cuda@sha256:ab"}}')" "$drift"
is "movers: a variant of another publisher stays" "$(moves '{"web":{"image":"a/web:1.2.3"},"db":{"image":"b/db:1.2.3-alpine"},"job":{"image":"a/job:1.2.30"}}')" web
is "movers: another publisher with the same tag stays" "$(moves '{"web":{"image":"a/web:1.2.3"},"db":{"image":"b/db:1.2.3"},"far":{"image":"ghcr.io/a/web:1.2.3"}}')" web
is "movers: two ways to write one registry" "$(moves '{"web":{"image":"a/web:1.2.3"},"job":{"image":"docker.io/a/job:1.2.3"}}')" "web job"
is "movers: Docker Hub's own images have no common publisher" "$(moves '{"web":{"image":"nextcloud:30.0.1"},"db":{"image":"library/postgres:30.0.1"}}')" web
is "movers: a floating tag takes only the same image along" "$(moves '{"web":{"image":"a/web:latest"},"job":{"image":"a/job:latest"},"cron":{"image":"docker.io/a/web"}}')" "web cron"
is "movers: written without a tag" "$(moves '{"web":{"image":"a/web"},"job":{"image":"a/job"},"cron":{"image":"a/web"}}')" "web cron"
is "movers: a registry with a port" "$(moves '{"web":{"image":"127.0.0.1:5000/probe:1.0.0"}}')" web
is "movers: pinned by digest" "$(moves '{"web":{"image":"a/web:1.2.3@sha256:ab"}}')" "why its image is pinned by digest"
is "movers: a companion pinned by digest" "$(moves '{"web":{"image":"a/web:1.2.3"},"job":{"image":"a/job:1.2.3@sha256:ab"}}')" "why its image is pinned by digest"
is "movers: built by hand" "$(moves '{"web":{"image":"a/web:1.2.3","build":{"context":"."}}}')" "why its image was built here and is in no registry"
app m '{"web":{"image":"a/web:1.2.3"}}'; printf 'services:\n  web:\n    image: "a/web:${TAG}"\n' >"$APPS/m/docker-compose.yml"
is "movers: the image comes from a variable" "$(movers m | xargs)" "why its image is not written out in docker-compose.yml"
printf "services:\n  web:\n    image: 'a/web:1.2.3'   # mine\n" >"$APPS/m/docker-compose.yml"
is "movers: in quotes, with a comment" "$(movers m)" web

# A tag that is fetched anew stands on the server once. What one app moves, the other one gets with its next start.
app m '{"web":{"image":"a/web:latest"},"db":{"image":"b/db:latest"}}'
shared() { WHY=""; shares_tag m "${1:-a/web:latest}"; echo "$?${WHY:+ $WHY}"; }
move_on() { local MOVERS ENDS; called_right() { :; }; if may_move m; then echo yes; else echo "$ENDS: $WHY"; fi; }
is "one tag: no other app has it" "$(shared) $(move_on)" "1 yes"
for i in a/web a/web:latest docker.io/a/web:latest index.docker.io/a/web; do
  app other '{"x":{"image":"'"$i"'"}}'; is "one tag: another app has it as $i" "$(shared) | $(move_on)" "0 $SHARED | stays: $SHARED"
done
is "one tag: written in another way in the app itself" "$(shared docker.io/a/web)" "0 $SHARED"
jq 'map(if .Id == "id-other-x" then .State = {Running: false, Status: "exited", Pid: 0} else . end)' "$D/container.json" >"$T/c" && cp "$T/c" "$D/container.json"
is "one tag: the other one is stopped" "$(move_on)" "stays: $SHARED"
jq 'map(if .Id == "id-other-x" then .Config.Labels = null else . end)' "$D/container.json" >"$T/c" && cp "$T/c" "$D/container.json"
is "one tag: a container that was started by hand" "$(move_on)" "stays: $SHARED"
app other '{"x":{"image":"a/web:latest"}}'; : >"$D/silent"; is "one tag: Docker is silent: not known" "$(shared)" "2 $SILENT"; rm "$D/silent"
is "one tag: jq says nothing: not known" "$(jq() { :; }; shared)" "2 $UNCLEAR"
app other '{"x":{"image":"b/db:latest"}}'; is "one tag: only of a companion that does not move" "$(move_on)" yes
for i in a/web:nightly ghcr.io/a/web:latest a/web2; do app other '{"x":{"image":"'"$i"'"}}'; is "one tag: another one, $i" "$(move_on)" yes; done
# Taken down with "docker compose down": its file is there, and no container. Its next start takes what the tag stands for then.
down() { jq --arg i "id-$1-" 'map(select(.Id | startswith($i) | not))' "$D/container.json" >"$T/c" && cp "$T/c" "$D/container.json"; }
app other '{"y":{"image":"b/more:1"},"x":{"image":"index.docker.io/a/web"}}'; down other
is "one tag: the other one was taken down and has only its file" "$(shared) | $(move_on)" "0 $SHARED | stays: $SHARED"
is "one tag: it is asked with the file of the other one, and that of the app stays the one that was read" "$(read_spec m; shares_tag m a/web:latest; echo "${SPEC##*/}")" m.json
app other '{"x":{"image":"a/web:nightly"}}'; down other; is "one tag: it has only its file, and another tag in it" "$(shared) $(move_on)" "1 yes"
untold="whether another app uses the same tag of its image cannot be told: the docker-compose.yml of other cannot be read"
rm "$APPS/other/spec.json"; echo "# broken" >>"$APPS/other/docker-compose.yml"
is "one tag: the file of another app cannot be read: not known, and whose it is" "$(shared) | $(move_on)" "2 $untold | stays: $untold"
app third '{"x":{"image":"a/web"}}'; down third; is "one tag: and a third one has it: that is known" "$(shared)" "0 $SHARED"; rm -r "$APPS/third"
app m '{"web":{"image":"a/web:1.2.3"}}'; is "one tag: a broken file of another app stops none with a fixed one" "$(move_on)" yes
rm "$APPS/other/docker-compose.yml"; app m '{"web":{"image":"a/web:latest"}}'; is "one tag: a folder without that file is no app" "$(move_on)" yes
app m '{"web":{"image":"a/web:1.2.3"}}'; app other '{"x":{"image":"a/web:1.2.3"}}'
is "one tag: a fixed one does not move" "$(shared a/web:1.2.3) $(move_on)" "1 yes"
app m '{"web":{"image":"a/web"},"cron":{"image":"a/web"}}'; app other '{"x":{"image":"c/none:1"}}'
is "one tag: two services of one app" "$(move_on)" yes
app m '{"web":{"image":"a/web:1.2.3"}}'
jq 'map(select(.Id | startswith("id-other-") | not))' "$D/container.json" >"$T/c" && cp "$T/c" "$D/container.json"; rm -r "$APPS/other"
alone

# --- does it run, and as its files say
two='{"web":{"image":"maker/thing:1.2.3","environment":{"PASS":"a$$b=c d","EMPTY":"","NONE":null},"volumes":[["'$R'/DATA/AppData/a/","/data"],["/etc/localtime","/etc/localtime","ro"]]},"db":{"image":"postgres:16","network_mode":"bridge"}}'
folder /DATA/AppData/a
app a "$two"
is "runs: all of it" "$(says runs a)" yes
is "faithful: all of it, with the placeholder of the panel and a variable of the image" "$(says faithful a)" yes
off() { change "$2"; is "runs: $1" "$(says runs a)" "it is switched off"; boxes a; }
off "one part is stopped" '.[1].State = {Running: false, Status: "exited"}'
off "one part restarts for ever" '.[0].State.Status = "restarting"'
off "one part is frozen" '.[0].State.Status = "paused"'
off "one part was removed" '.[1:]'
off "there is none" '[]'
: >"$D/silent"; spec a >/dev/null
is "runs: Docker does not answer" "$(says runs a)" "Docker does not answer"
is "faithful: Docker does not answer" "$(says faithful a)" "Docker does not answer"
is "data: Docker does not answer" "$(data)" "why Docker does not answer;"
rm "$D/silent"
differs() { change "$2"; is "faithful: $1" "$(says faithful a)" "$APART"; boxes a; }
differs "another image" '.[0].Config.Image = "maker/thing:1.2.4"'
differs "another value" '.[0].Config.Env[0] = "PASS=other"'
differs "a value that is gone" '.[0].Config.Env |= .[1:]'
differs "a value the file does not know" '.[0].Config.Env += ["NONE=x"]'
differs "another folder" '.[0].Mounts[0].Source = "/DATA/AppData/b"'
differs "another place in the container" '.[0].Mounts[0].Destination = "/other"'
differs "a folder that may be written to now" '.[0].Mounts[1].RW = true'
differs "a folder more" '.[1].Mounts = [{Type: "bind", Source: "/x", Destination: "/x", RW: true}]'
differs "a folder less" '.[0].Mounts |= .[1:]'
differs "another network mode" '.[1].HostConfig.NetworkMode = "host"'
differs "another network" '.[0].HostConfig.NetworkMode = "x" | .[0].NetworkSettings.Networks = {x: {}}'
differs "one network more, beside the bridge" '.[1].NetworkSettings.Networks.x = {}'
change '.[1].HostConfig.NetworkMode = "default"'; is "faithful: Docker says default for the bridge" "$(says faithful a)" yes; boxes a
app a "$(jq -c '.db.network_mode = "default"' <<<"$two")"; change '.[1] |= (.HostConfig.NetworkMode = "bridge" | .NetworkSettings.Networks = {bridge: {}})'
is "faithful: and bridge for the default" "$(says faithful a)" yes
change '.[1].HostConfig.NetworkMode = "host" | .[1].NetworkSettings.Networks = {host: {}}'; is "faithful: the default is not the host" "$(says faithful a)" "$APART"
app a "$two"
differs "a variable from nowhere" '.[0].Config.Env += ["KEY=mine"]'
differs "a real key in the place of the placeholder" '.[0].Config.Env |= map(if startswith("OPENAI") then "OPENAI_API_KEY=mine" else . end)'
differs "a variable of the image with another value" '.[0].Config.Env |= map(if startswith("PATH") then "PATH=/mine" else . end)'
differs "the image it was made from is gone" '.[0].Image = "sha256:gone"'
differs "one network more" '.[0].NetworkSettings.Networks.x = {}'
differs "started from another file too" '.[0].Config.Labels["com.docker.compose.project.config_files"] += ",/x.yml"'
differs "started from another folder" '.[0].Config.Labels["com.docker.compose.project.working_dir"] = "/x"'
differs "another name of the project" '.[0].Config.Labels["com.docker.compose.project"] = "x"'
differs "a part twice" '. + [.[0] | .Id = "id-a-more"]'
differs "a part the file does not know" '. + [.[0] | .Id = "id-a-more" | .Config.Labels["com.docker.compose.service"] = "x"]'
differs "a part that is gone" '.[1:]'
change '.[0].Config.Image = "docker.io/maker/thing:1.2.3" | .[1].Config.Image = "docker.io/library/postgres:16"'
is "faithful: the same image written another way" "$(says faithful a)" yes; boxes a
echo 'time="…" level=warning msg="The \"TAG\" variable is not set. Defaulting to a blank string."' >"$APPS/a/said"; echo "#" >>"$APPS/a/docker-compose.yml"
is "faithful: a variable without a value" "$(says faithful a)" "$NAMELESS"
rm "$APPS/a/said"

# What ZimaOS fills in when it starts an app: $PUID, $PGID, $TZ. In the file they stay names.
zoned='{"web":{"image":"maker/thing:1.2.3","environment":{"PUID":"@PUID@","TZ":"@TZ@"}}}'
as_made() { change '.[0].Config.Env |= map(if startswith("PUID=") then "PUID='"$1"'" elif startswith("TZ=") then "TZ='"$2"'" else . end)'; }   # PUID TZ: how it runs
at_zone() { ln -sfn "$1" "$R/etc/localtime"; clear_desk; }   # LINK
given() { spec a | jq -r '.services.web.environment | "\(.PUID) \(.TZ)"'; }
app a "$zoned"; as_made 1000 Europe/London; at_zone ../usr/share/zoneinfo/Europe/London
is "values: as ZimaOS gives them" "$(says faithful a) $(given)" "yes 1000 Europe/London"
as_made 1001 Europe/London; is "values: it runs with another user" "$(says faithful a)" "$APART"
as_made "" Europe/London; is "values: it runs with none" "$(says faithful a)" "$APART"
as_made 1000 Europe/London; at_zone /usr/share/zoneinfo/Asia/Tokyo; faithful a
is "values: the zone of the server is another one since: that of the app stays" "$WHY$(given)" "1000 Europe/London"
faithful a; is "values: and stays when it is asked again" "$WHY$(given)" "1000 Europe/London"
rm "$R/etc/localtime"; : >"$R/etc/localtime"; clear_desk
is "values: the zone of the server is not known, that of the app is" "$(says faithful a)" yes
as_made 1000 ""; clear_desk; is "values: no zone is known" "$(says faithful a)" "$NAMELESS"
as_made 1000 'x$(id) y'; is "values: that is no zone" "$(says faithful a)" "$NAMELESS"
at_zone "/usr/share/zoneinfo/a b"; is "values: nor is that" "$(says faithful a)" "$NAMELESS"
as_made 1000 Europe/London; change '.[0].Config.Env += ["ZONE=x"]'; is "values: the right zone does not help what is wrong otherwise" "$(says faithful a)" "$APART"
is "values: nobody else can read them" "$(stat -c %a "$DESK/a.values")" 600
rm "$R/etc/localtime"

# The .env beside the file sets one of these names too: what we give would win, and nobody knows whether it did for ZimaOS.
app a "$zoned"; as_made 1000 Europe/London; at_zone ../usr/share/zoneinfo/Europe/London
beside() { printf "$2" >"$APPS/a/.env"; is ".env: $1" "$(says faithful a)" "$3"; }   # WHAT TEXT ANSWER
as_made 1001 Europe/London; beside "two of them, and it runs with those" 'PUID=1001\nPGID=1001\n' "$BOTH_GIVE"; as_made 1000 Europe/London
for i in 'PGID=1005' '  PUID=1' 'export TZ=UTC' '\texport  AppID=x' 'PUID = 1' 'A=1\nPUID= 1\n' 'DefaultPassword="x"' "DefaultUserName='x'" 'PUID' 'export TZ' 'A=1\r\nPUID\r\n' 'PUID=1000\r\n' 'TZ: UTC' \
  '\xef\xbb\xbfPUID=1' 'A="x" PUID=2' 'A="x # y" PUID=2' 'A=1\rTZ=UTC' '# a word\nPGID=' '"PUID"=1' '\xc2\xa0PUID\xc2\xa0=1' 'A="1\n2"\nPUID=1'; do beside "$i" "$i" "$BOTH_GIVE"; done
for i in '' '\n' 'A=1\nB="two words"\n' '# PUID=1001\nA=1\n' '  #TZ=UTC' 'A=1 # PUID=2' 'MYTZ=1\nTZ_OF=2\nPUIDS=3\nX_PGID=4\npuid=5\n' 'USER=${PUID}:$PGID\nZONE=${TZ:-UTC}\n' 'A=PUID\n'; do beside "other names only: $i" "$i" yes; done
printf 'A=%070000d' 1 >"$APPS/a/.env"; is ".env: too long" "$(says faithful a)" "$ENV_UNREAD"
rm "$APPS/a/.env"; mkdir "$APPS/a/.env"; is ".env: a folder" "$(says faithful a)" "$ENV_UNREAD"; rmdir "$APPS/a/.env"
ln -s /nowhere "$APPS/a/.env"; is ".env: a link to nowhere" "$(says faithful a)" "$ENV_UNREAD"
rm "$APPS/a/.env"; echo TZ=UTC >"$T/env-elsewhere"; ln -s "$T/env-elsewhere" "$APPS/a/.env"; is ".env: a link is followed, as Compose does" "$(says faithful a)" "$BOTH_GIVE"
rm "$APPS/a/.env"; is ".env: there is none any more" "$(says faithful a)" yes; rm "$R/etc/localtime"

# An image with a tag and a digest: ZimaOS leaves the digest out when it makes the container.
sum=sha256:$(printf '%064d' 1)
app a '{"web":{"image":"maker/thing:1.2.3"},"db":{"image":"docker.io/x/db:9@'"$sum"'"}}'
db() { change '(.[] | select(.Id == "id-a-db")).Config.Image = "'"$1"'"'; is "digest: $2" "$(says faithful a)" "$3"; boxes a; }
db "docker.io/x/db:9@$sum" "the same" yes
db x/db:9 "left out by ZimaOS" yes
db x/db:8 "another tag" "$APART"
db "x/db:9@${sum%1}2" "another digest" "$APART"
db x/other:9 "another image" "$APART"
app a '{"web":{"image":"maker/thing:1.2.3"},"db":{"image":"x/db:9"}}'; db "x/db:9@$sum" "one that the file does not know" "$APART"

# What may name one of the values of ZimaOS as well, and was compared nowhere: an app made anew would have had other rights.
for i in 'groups|"group_add":["1005","video"]|.GroupAdd = ["1005","video"]|.GroupAdd = ["1000","video"]' \
  'temporary folders|"tmpfs":["/run","/tmp/x:uid=1005,size=64m"]|.Tmpfs = {"/run": "", "/tmp/x": "uid=1005,size=64m"}|.Tmpfs["/tmp/x"] = "uid=1000,size=64m"' \
  'settings of the kernel|"sysctls":{"net.core.somaxconn":"1024"}|.Sysctls = {"net.core.somaxconn": "1024"}|.Sysctls["net.core.somaxconn"] = "1000"'; do
  IFS='|' read -r x own has other <<<"$i"
  app a '{"web":{"image":"maker/thing:1.2.3",'"$own"'}}'; change ".[0].HostConfig |= ($has)"; is "faithful: $x" "$(says faithful a)" yes
  change ".[0].HostConfig |= ($other)"; is "faithful: other $x" "$(says faithful a)" "$APART"
  boxes a; is "faithful: $x that it has not got" "$(says faithful a)" "$APART"
  app a '{"web":{"image":"maker/thing:1.2.3"}}'; change ".[0].HostConfig |= ($has)"; is "faithful: $x that the file does not know" "$(says faithful a)" "$APART"
done
app a '{"web":{"image":"maker/thing:1.2.3"}}'
for i in null '[] {}' '{} {}'; do change '.[0].HostConfig += {GroupAdd: ($e[0] // null), Tmpfs: $e[1], Sysctls: $e[1]}' --argjson e "$(case "$i" in null) echo '[null,null]' ;; '[] {}') echo '[[],{}]' ;; *) echo '[null,{}]' ;; esac)"
  is "faithful: none of the three, written $i" "$(says faithful a)" yes; done
app a '{"web":{"image":"maker/thing:1.2.3","group_add":[],"tmpfs":null,"sysctls":{}}}'; is "faithful: none of the three in the file" "$(says faithful a)" yes

# Devices: ZimaOS leaves out those that are not there. Compose does not, and the app would not start any more.
app a '{"web":{"image":"maker/thing:1.2.3","devices":[{"source":"/dev/dri","target":"/dev/dri","permissions":"rwm"},{"source":"/dev/none","target":"/dev/none","permissions":"rwm"}]}}'
has_device() { change '.[0].HostConfig.Devices = [$ARGS.positional[] | {PathOnHost: ., PathInContainer: ., CgroupPermissions: "rwm"}]' --args "$@"; }
mkdir -p "$R/dev/dri"; has_device /dev/dri
is "devices: one is not there" "$(says faithful a)" "$NO_DEVICE"
: >"$R/dev/none"; is "devices: it is there now, but the app has not got it" "$(says faithful a)" "$OTHER_DEVICES"
has_device /dev/none /dev/dri; is "devices: all of them" "$(says faithful a)" yes
has_device /dev/none /dev/dri /dev/more; is "devices: one more than the file says" "$(says faithful a)" "$OTHER_DEVICES"
rm -r "$R/dev/dri" "$R/dev/none"
app a '{"web":{"image":"maker/thing:1.2.3","command":["run","a$$b",""],"entrypoint":["/init","$$x"],"user":"1000:1000","privileged":true,"ports":[
  {"mode":"ingress","target":80,"published":"8080","protocol":"tcp"},{"mode":"ingress","host_ip":"0.0.0.0","target":53,"published":"53","protocol":"udp"},
  {"mode":"ingress","target":90,"protocol":"tcp"},{"mode":"ingress","target":91,"published":"7000-7010","protocol":"tcp"}]}}'
is "faithful: command, entrypoint, user, privileged, ports" "$(says faithful a)" yes
differs "another command" '.[0].Config.Cmd[1] = "b"'
differs "a command less" '.[0].Config.Cmd |= .[:2]'
differs "another entrypoint" '.[0].Config.Entrypoint = null'
differs "another user" '.[0].Config.User = "0"'
differs "no longer privileged" '.[0].HostConfig.Privileged = false'
differs "another port" '.[0].HostConfig.PortBindings["80/tcp"][0].HostPort = "8081"'
differs "a port on another address" '.[0].HostConfig.PortBindings["80/tcp"][0].HostIp = "127.0.0.1"'
differs "a port with another protocol" '.[0].HostConfig.PortBindings |= (.["53/tcp"] = .["53/udp"] | del(.["53/udp"]))'
differs "a port less" '.[0].HostConfig.PortBindings |= del(.["80/tcp"])'
differs "a port more" '.[0].HostConfig.PortBindings["22/tcp"] = [{HostIp: "", HostPort: "22"}]'
change '.[0].HostConfig.PortBindings["90/tcp"][0].HostPort = "32768" | .[0].HostConfig.PortBindings["91/tcp"][0].HostPort = "7003" | .[0].HostConfig.PortBindings["53/udp"][0].HostIp = ""'
is "faithful: a random port and a range are passed over, all addresses are one" "$(says faithful a)" yes
app a '{"web":{"image":"maker/thing:1.2.3","command":[],"entrypoint":[]}}'; change '.[0].Config.Entrypoint = null'
is "faithful: an empty command is the one of the image" "$(says faithful a)" yes
differs "a command the file does not have" '.[0].Config.Cmd = ["other"]'
differs "an entrypoint the file does not have" '.[0].Config.Entrypoint = ["/other"]'
differs "a user the file does not have" '.[0].Config.User = "1000"'
cp "$D/image.json" "$T/image.was"; jq '.[0].Config += {Entrypoint: ["/init"], User: "abc"}' "$T/image.was" >"$D/image.json"
app a '{"web":{"image":"maker/thing:1.2.3"}}'; change '.[0].Config += {Entrypoint: ["/init"], User: "abc"}'
is "faithful: what the file does not say is as the image has it" "$(says faithful a)" yes
differs "without the entrypoint of its image" '.[0].Config.Entrypoint = null'
differs "without the user of its image" '.[0].Config.User = ""'
app a '{"web":{"image":"maker/thing:1.2.3","entrypoint":["/run"],"user":"0"}}'
is "faithful: with an entrypoint in the file the command of the image does not count" "$(says faithful a)" yes
differs "the command of the image all the same" '.[0].Config.Cmd = ["its own"]'
mv "$T/image.was" "$D/image.json"
app a '{"web":{"image":"maker/thing:1.2.3","command":[],"entrypoint":[]}}'
differs "it is privileged now" '.[0].HostConfig.Privileged = true'
alone

# --- the data: what is copied
folder /DATA/AppData/a "/DATA/AppData/a dir/Папка 'x' \"y\" \\n" /DATA/AppData/-rf /DATA/own /media/Films/small
app a "$(one '/DATA/AppData/a|/config' "/DATA/AppData/a dir/Папка 'x' \"y\" \\n|/b" '/DATA/AppData/-rf|/c' '/DATA/AppData/a/a file|/d|ro')"
is "data: in AppData; strange names pass, one inside another goes with it" "$(data_of a)" "1"$'\t'copy$'\t'"$R/DATA/AppData/a"$'\n'"2"$'\t'copy$'\t'"$R/DATA/AppData/a dir/Папка 'x' \"y\" \\n"$'\n'"3"$'\t'copy$'\t'"$R/DATA/AppData/-rf"
app a "$(one '/DATA/AppData/a/a file|/x' '/DATA/AppData/a|/y' '/DATA/AppData/a/|/z')"
is "data: the outer one once, though it comes later" "$(data)" "2 copy /DATA/AppData/a;"
app a "$(one '/DATA/AppData/a/a file|/x' '/media/ZimaOS-HD/AppData/-rf|/y')"
is "data: a single file; the other name of the disk" "$(data)" "1 copy /DATA/AppData/a/a file;2 copy /DATA/AppData/-rf;"
folder '/DATA/AppData/pa$th'
app a '{"web":{"image":"x/y:1.0.0","volumes":[["'"$R"'/DATA/AppData/pa$$th","/x"]]}}'
is "data: a dollar in a path" "$(data)" '1 copy /DATA/AppData/pa$th;'
big /DATA/AppData/large; echo >"$R/DATA/AppData/large/PG_VERSION"
app a "$(one '/DATA/AppData/large|/x|ro' '/DATA/own|/y' '/media/Films/small|/z' '/DATA/own/a file|/w|ro' '/media/Films/small|/v|ro')"
is "data: AppData of any size, though only read; a small one elsewhere that it writes to" "$(data)" "1 copy /DATA/AppData/large;2 copy /DATA/own;3 copy /media/Films/small;"
app a '{"web":{"image":"x/y:1.0.0"}}'; is "data: none at all" "$(data_of a; echo $?)" 0
app a "$(one '/DATA/AppData/a|/x')"; jq '.services.web.volumes += [{"type":"tmpfs","target":"/t"}]' "$APPS/a/spec.json" >"$D/new"; mv "$D/new" "$APPS/a/spec.json"; echo "#" >>"$APPS/a/docker-compose.yml"; boxes a
is "data: a folder in memory is none" "$(data)" "1 copy /DATA/AppData/a;"

# --- a large folder elsewhere
big /media/Films/large; cp "$(type -P true)" "$R/media/Films/large/program"
printf 'not SQLite format' >"$R/media/Films/large/Thumbs.db"; printf 'SQLite' >"$R/media/Films/large/short"
app a "$(one '/DATA/AppData/a|/config' '/media/Films/large|/films' '/media/Films/small|/z')"
is "data: films are left out, and it says so" "$(data)" "1 copy /DATA/AppData/a;2 out /media/Films/large;3 copy /media/Films/small;"
base="why a database lies in a large folder outside /DATA/AppData;"
sign() { # WHAT PATH [TEXT]
  mkdir -p "$(dirname "$R/media/Films/large/$2")"; printf "${3:-x}" >"$R/media/Films/large/$2"
  is "data: $1" "$(data)" "$base"
  ( PATH="$T/box:$PATH"; is "data: $1, with the find of BusyBox" "$(data)" "$base"; exit $bad ) || bad=1
  rm "$R/media/Films/large/$2"
}
mkdir "$T/box"
if command -v busybox >/dev/null; then printf '#!/bin/bash\nexec busybox find "$@"\n' >"$T/box/find"; chmod +x "$T/box/find"; else echo "skip  the find of BusyBox: there is none"; fi
sign "a SQLite database by any name" "deep/er/-no name" 'SQLite format 3\0 and more of it'
sign "PostgreSQL" deep/PG_VERSION
sign "MariaDB" deep/ibdata1
sign "MongoDB" WiredTiger
sign "a file of MongoDB" "deep/x y.wt"
sign "Redis" dump.rdb
sign "another file of Redis" appendonly.aof
sign "LMDB" deep/data.mdb
sign "H2" deep/h2.mv.db
sign "bbolt" "deep/x.bolt"
sign "LevelDB and RocksDB" deep/MANIFEST-000004
sign "whatever calls itself a database" "deep/Any THING.DB"
printf x >"$R/media/Films/large/deep/THUMBS.DB"; printf x >"$R/media/Films/large/deep/ehthumbs.db"; printf x >"$R/media/Films/large/deep/MANIFEST-x"
mkdir "$R/media/Films/large/appendonlydir"; is "data: an empty folder of Redis" "$(data)" "$base"; rmdir "$R/media/Films/large/appendonlydir"
is "data: and without them it goes again" "$(data)" "1 copy /DATA/AppData/a;2 out /media/Films/large;3 copy /media/Films/small;"
( PATH="$T/box:$PATH"; is "data: with the find of BusyBox too" "$(data)" "1 copy /DATA/AppData/a;2 out /media/Films/large;3 copy /media/Films/small;"; exit $bad ) || bad=1
mkdir "$T/slow"; : >"$R/media/Films/large/deep/PG_VERSION"; printf '#!/bin/bash\nkill -9 $$\n' >"$T/slow/sh"; chmod +x "$T/slow/sh"
for i in "$T/slow" "$T/slow:$T/box"; do ( PATH="$i:$PATH"; is "data: a name that was found is not lost with a helper that is killed" "$(data)" "$base"; exit $bad ) || bad=1; done
mv "$T/slow/sh" "$T/slow/head"; is "data: nor with the one that hands it on" "$(PATH="$T/slow:$PATH"; data)" "$base"; rm "$T/slow/head" "$R/media/Films/large/deep/PG_VERSION"
printf '#!/bin/bash\n[ "$2" != 16 ] || sleep 30\nexec %s "$@"\n' "$(type -P head)" >"$T/slow/head"; chmod +x "$T/slow/head"
( PATH="$T/slow:$PATH" LOOK=2; is "data: not looked through in time" "$(data)" "$base"; exit $bad ) || bad=1
rm "$T/slow/head"; printf '#!/bin/bash\nsleep 30\n' >"$T/slow/du"; chmod +x "$T/slow/du"
( PATH="$T/slow:$PATH" LOOK=1; is "data: not measured in time" "$(data)" "$base"; exit $bad ) || bad=1
printf '#!/bin/bash\nexit 1\n' >"$T/slow/head"; chmod +x "$T/slow/head"; rm "$T/slow/du"
( PATH="$T/slow:$PATH"; is "data: files that cannot be read" "$(data)" "$base"; exit $bad ) || bad=1
rm "$T/slow/head"; printf '#!/bin/bash\necho "12 x" | tr " " "\\t"; exit 1\n' >"$T/slow/du"; chmod +x "$T/slow/du"
( PATH="$T/slow:$PATH"; is "data: half an answer about the size" "$(data)" "why one of its folders cannot be measured;"; exit $bad ) || bad=1
sed -i 's/12 x/9000 x/' "$T/slow/du"
( PATH="$T/slow:$PATH"; is "data: half of it is too large already" "$(data)" "1 copy /DATA/AppData/a;2 out /media/Films/large;3 out /media/Films/small;"; exit $bad ) || bad=1
rm "$T/slow/du"; printf '#!/bin/bash\n[ "$1" = -k ] || exec %s "$@"\n[ "$4" != find ] || sleep 2\nexec "${@:4}"\n' "$(type -P timeout)" >"$T/slow/timeout"; chmod +x "$T/slow/timeout"
( PATH="$T/slow:$PATH" LOOK=2; is "data: no time is left after the names" "$(data)" "$base"; exit $bad ) || bad=1
rm "$T/slow/timeout"
# The limits go by the seconds since the server was started, not by $SECONDS, which moves with its clock. Here an hour passes in one of them only.
hour_on="rm '$T/proc/uptime'; echo '99999999.1 1' >'$T/proc/uptime'"
printf '#!/bin/bash\n[[ " $* " != *" -print "* ]] || { %s; }\nexec %s "$@"\n' "$hour_on" "$(type -P find)" >"$T/slow/find"; chmod +x "$T/slow/find"
( PATH="$T/slow:$PATH"; is "data: the time for looking goes by the start of the server" "$(data)" "$base"; exit $bad ) || bad=1
ln -sfn /proc/uptime "$T/proc/uptime"; rm "$T/slow/find"
printf '#!/bin/bash\n%s\nexec %s "$@"\n' "$hour_on" "$(type -P du)" >"$T/slow/du"; chmod +x "$T/slow/du"
( PATH="$T/slow:$PATH"; is "data: and that for measuring with it" "$(data)" "$base"; exit $bad ) || bad=1
ln -sfn /proc/uptime "$T/proc/uptime"; rm "$T/slow/du"
php="why its program lies in a large folder outside /DATA/AppData;"
: >"$R/media/Films/large/version.php"; is "data: its program lies in the large folder" "$(data)" "$php"
mv "$R/media/Films/large/version.php" "$R/media/Films/large/deep/INDEX.PHP"; is "data: its program, one level down" "$(data)" "$php"
( PATH="$T/box:$PATH"; is "data: its program, with the find of BusyBox" "$(data)" "$php"; exit $bad ) || bad=1
mv "$R/media/Films/large/deep/INDEX.PHP" "$R/media/Films/large/deep/er/"; is "data: two levels down it is no program" "$(data)" "1 copy /DATA/AppData/a;2 out /media/Films/large;3 copy /media/Films/small;"
# A hard disk needs minutes to open some ten thousand files: here each one costs five thousandths of a second. "read" says which.
cat >"$T/slow/head" <<X
#!/bin/bash
if [ "\$2" = 16 ]; then printf '%s\\n' "\${@:4}" >>"$T/read"; n=\$(((\$# - 3) * 5)); sleep "\$((n / 1000)).\$(printf %03d \$((n % 1000)))"; fi
exec "$(type -P head)" "\$@"
X
chmod +x "$T/slow/head"
many="$R/media/Films/many"; mkdir -p "$many"; big /media/Films/many
ext="jpg jpeg png webp gif heic avif bmp tif tiff svg raw cr2 nef arw dng mp4 mkv avi mov m4v webm ts m2ts mpg mpeg wmv mp3 flac m4a m4b aac ogg opus wav wma srt ass sub idx nfo epub mobi azw3 pdf cbz cbr"
awk -v d="$many" -v e="$ext" 'BEGIN { n = split(e " " toupper(e), x, " "); for (i = 0; i < 50000; i++) printf "%s/%d.%s%c", d, i, x[i % n + 1], 0 }' | xargs -0 truncate -s 99
app a "$(one '/DATA/AppData/a|/config' '/media/Films/many|/films')"
quick() { # WHAT ANSWER READ: found in seconds, and only these files were opened
  local begun=$SECONDS; : >"$T/read"
  is "many: $1" "$(data)" "$2"; is "many: $1, in seconds" "$([ $((SECONDS - begun)) -le 8 ] && echo yes)" yes
  is "many: $1, opened" "$(sed 's|.*/||' "$T/read" | sort -u | xargs)" "$3"
}
for i in "$T/slow" "$T/slow:$T/box"; do ( PATH="$i:$PATH"
  quick "fifty thousand pictures" "1 copy /DATA/AppData/a;2 out /media/Films/many;" ""
  printf 'SQLite format 3\0 and more' >"$many/library"; quick "a database among them" "$base" library
  : >"$many/PG_VERSION"; quick "one known by its name, and nothing is read before" "$base" ""; rm "$many/library" "$many/PG_VERSION"
  printf 'SQLite format 3\0 and more' >"$many/xjpg"; quick "a name that only ends like a picture" "$base" xjpg; rm "$many/xjpg"
  exit $bad ) || bad=1; done
rm -rf "${many:?}" "${T:?}/slow/head"
app a "$(one '/DATA/AppData/a|/config' '/media/Films/large/film.mkv|/film')"; is "data: a large file by itself" "$(data)" "1 copy /DATA/AppData/a;2 out /media/Films/large/film.mkv;"
is "large means more than 5 GB, and looking takes two minutes" "$(unset TIDYHOME_LARGE TIDYHOME_LOOK; . src/tidy-apps.sh; echo $((LARGE * 1024 / 1000000)) "$LOOK")" "4999 120"

# --- a no
no() { app a "$2"; is "data: $1" "$(data)" "why $3;"; }
no "a named volume" '{"web":{"image":"x/y:1.0.0","volumes":[{"type":"volume","source":"db","target":"/x"}]}}' "its data lies in a Docker volume"
no "a volume without a name, written in the file" '{"web":{"image":"x/y:1.0.0","volumes":[{"type":"volume","target":"/x"}]}}' "its data lies in a Docker volume"
hex="$(printf '%064d' 7)" V="$T/volumes/v" docker_volume="why its data lies in a Docker volume;" fine="1 copy /DATA/AppData/a;"
held() { # WHAT ANSWER [redis] FILE… [-- FILTER]: the image of "web", or of "redis" that does not move, asks for a volume with these in it. "x/" is a folder
  local what="$1" answer="$2" who=web f
  shift 2; rm -rf "${T:?}/volumes"; mkdir -p "$V"
  [ "$1" != redis ] || { who=redis; shift; }
  while [ $# != 0 ] && [ "$1" != -- ]; do f="$V/$1"; case "$f" in */) mkdir -p "$f" ;; *) mkdir -p "${f%/*}"; echo x >"$f" ;; esac; shift; done
  app a "$(one '/DATA/AppData/a|/config' | jq -c '.redis = {image: "valkey/valkey:8"}')"
  change '(.[] | select(.Id == "id-a-'$who'")).Mounts += [{Type: "volume", Name: "'"$hex"'", Driver: "local", Source: "'"$V"'", Destination: "/held", RW: true}]'
  [ $# = 0 ] || change "(.[] | select(.Id == \"id-a-$who\")).Mounts[-1]$2"
  is "volume: $what" "$(data)" "$answer"
}
held "the image asks for it, nothing in it" "$fine" ""
held "only places for the folders of the disk" "$fine" config/ library/deep/
held "a file in it" "$docker_volume" config/x
held "it has a name" "$docker_volume" config/ -- '.Name = "db"'
held "it lies on another machine" "$docker_volume" config/ -- '.Driver = "nfs"'
held "it cannot be looked into" "$docker_volume" config/ -- '.Source = "/nowhere"'
held "a Redis that stays" "$fine" redis dump.rdb temp-12.rdb appendonlydir/appendonly.aof.1.base.rdb appendonly.aof
held "a Redis with something else" "$docker_volume" redis dump.rdb users.acl
held "a Redis that moves" "$docker_volume" dump.rdb
held "anything else that stays" "$docker_volume" redis PG_VERSION
no "in the network of another part" '{"web":{"image":"x/y:1.0.0","network_mode":"service:vpn"},"vpn":{"image":"x/z:1.0.0"}}' "it lives in the network of another container"
no "in the network of another container" '{"web":{"image":"x/y:1.0.0","network_mode":"container:vpn"}}' "it lives in the network of another container"
app a "$(one '/DATA/AppData/a|/config')"; app b '{"web":{"image":"x/y:1.0.0"}}'; change '(.[] | select(.Id == "id-b-web")).HostConfig.NetworkMode = "container:id-a-web"'
is "data: another app lives in its network" "$(data)" "why another container lives in its network;"
alone
for i in pid ipc; do
  no "$i of another part" '{"web":{"image":"x/y:1.0.0","'$i'":"service:db"},"db":{"image":"x/z:1.0.0"}}' "it shares the processes or the memory of another container"
  no "$i of another container" '{"web":{"image":"x/y:1.0.0","'$i'":"container:db"}}' "it shares the processes or the memory of another container"
done
for i in PidMode IpcMode; do for f in id-a-web a-web; do
  app a "$(one '/DATA/AppData/a|/config')"; app b '{"web":{"image":"x/y:1.0.0"}}'
  change '(.[] | select(.Id == "id-a-web")).Name = "/a-web" | (.[] | select(.Id == "id-b-web")).HostConfig.'$i' = "container:'$f'"'
  is "data: $i of another app is that of $f" "$(data)" "why another container shares its processes or its memory;"
done; done
alone
app a "$(one '/DATA/AppData/a|/config' | jq -c '.web += {pid: "host", ipc: "shareable"}')"; change '(.[] | select(.Id == "id-a-web")).HostConfig.PidMode = "host"'
is "data: the processes of the server are no other container" "$(data)" "$fine"
alone
app a "$(one '/DATA/AppData/a|/config')"; change '.[0].Mounts += [{Type: "bind", Source: "/DATA/AppData/b", Destination: "/more", RW: true}]'
is "data: the container has a folder the file does not know" "$(data)" "why $APART;"
app a "$(one '/DATA/AppData/a|/config' | jq -c '.db = {image: "z/db:1"}')"; change '(.[] | select(.Id == "id-a-db")).Mounts = [{Type: "bind", Source: "/x", Destination: "/config", RW: true}]'
is "data: a folder the file gives to another part" "$(data)" "why $APART;"
change '[]'; is "data: no container to look at" "$(data)" "why it is switched off;"
app a "$(one '/DATA/AppData/a|/config' '/media/Films/large|/films')"; change '.[0].State.Pid = 0'; is "data: it does not run" "$(data)" "why it is switched off;"
boxes a; is "data: the container sees what lies there" "$(data)" "1 copy /DATA/AppData/a;2 out /media/Films/large;"
ln -sfn "$R/DATA/own" "$T/proc/$(of a-web)/root/config"; is "data: something was mounted over a folder since" "$(data)" "why $APART;"
boxes a; ln -sfn "$R/DATA/own" "$T/proc/$(of a-web)/root/films"; is "data: over one that is left out" "$(data)" "why $APART;"
rm "$T/proc/$(of a-web)/root/films"; is "data: what the container sees is not known" "$(data)" "why $APART;"
ln -s "$R/DATA/AppData/a" "$R/DATA/AppData/link"; ln -s "$R/DATA/own" "$R/DATA/AppData/away"; mkdir "$R/DATA/own/sub"
link="one of its folders is a link or lies behind one"
no "a link" "$(one '/DATA/AppData/link|/x')" "$link"
no "a link it only reads" "$(one '/DATA/AppData/link|/x|ro')" "$link"
no "a link on the way" "$(one '/DATA/AppData/away/sub|/x')" "$link"
ln -s "$R/DATA/own" "$R/media/Films/link"; no "a link on another disk" "$(one '/media/Films/link|/x')" "$link"
ln -s "$R/DATA/own" "$R/media/Odd"; no "a disk that is a link into a folder" "$(one '/media/Odd/sub|/x')" "$link"
no "it is missing" "$(one '/DATA/AppData/none|/x')" "one of its folders is missing"
no "one it only reads is missing" "$(one '/media/Films/none|/x|ro')" "one of its folders is missing"
folder /media/Unplugged/x; no "the disk is not plugged in" "$(one '/media/Unplugged/x|/x')" "one of its disks is not there"
folder /DATA/AppData/a/in/side; cp "$T/proc/mounts" "$T/mounts"
mount="something else is mounted in one of its folders"
for i in /DATA/AppData/a /DATA/AppData/a/in /DATA/AppData/a/in/side '/DATA/AppData/a/in/side/d\040e'; do
  echo "/dev/sdc1 $i ext4 rw 0 0" | cat "$T/mounts" - >"$T/proc/mounts"
  no "mounted at $i" "$(one '/DATA/AppData/a/in/side|/x')" "$mount"
done
echo "/dev/sdc1 /DATA/AppData/a/inn ext4 rw 0 0" | cat "$T/mounts" - >"$T/proc/mounts"
app a "$(one '/DATA/AppData/a/in|/x')"; is "data: mounted beside it does not matter" "$(data)" "1 copy /DATA/AppData/a/in;"
rm "$T/proc/mounts"; is "data: the mounts cannot be read" "$(data)" "why its folders cannot be told;"; mv "$T/mounts" "$T/proc/mounts"
for i in /DATA /DATA/ /DATA/AppData /media/Films /media/ZimaOS-HD /media/ZimaOS-HD/AppData; do no "open to it: $i" "$(one "$i|/x")" "a whole disk is open to it"; done
for i in /media / /etc; do no "open to it: $i" "$(one "$i|/x")" "it writes into the system itself"; done
for i in $'/DATA/AppData/a\tb' $'/DATA/AppData/a\nb'; do folder "$i"; no "a tab or a line break in the path" "$(one "$i|/x")" "there is a tab or a line break in the path of one of its folders"; done
no "a way up in the path" "$(one '/DATA/AppData/a/../../own|/x')" "the path of one of its folders is not a plain one"

# --- the running system is no data
: >"$R/etc/localtime"; : >"$R/dev/null"; : >"$R/run/docker.sock"
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$R/DATA/AppData/a/s" 2>/dev/null || echo "skip  a socket: it needs python3"
app a "$(one '/run/docker.sock|/s' '/var/run/docker.sock|/s2' '/dev|/dev' '/sys|/sys|ro' '/proc|/p|ro' '/etc/localtime|/etc/localtime|ro' '/etc|/e|ro' '/|/host|ro' '/DATA|/all|ro' '/DATA/AppData|/apps|ro' '/DATA/AppData/a|/config' '/DATA/AppData/a/s|/s3')"
is "data: sockets, devices, what it only reads elsewhere" "$(data)" "11 copy /DATA/AppData/a;"
: >"$R/etc/timezone"; : >"$R/etc/TZ"; : >"$R/etc/other"
app a "$(one '/etc/localtime|/etc/localtime' '/etc/timezone|/etc/timezone' '/etc/TZ|/etc/TZ')"; is "data: the time zone, without :ro" "$(data)" ""
no "another file of the system it may write to" "$(one '/etc/other|/etc/other')" "it writes into the system itself"
rm -f "$R/DATA/AppData/a/s"

# --- in the container itself
itself="why its data lies in the container itself;"
layer() { # WHAT ANSWER PATH [SERVICE]: it has written this into its own container
  local at; at="$T/layer/$(of "a-${4:-web}")"
  mkdir -p "$(dirname "$at/$3")"; printf 'SQLite format 3\0 and more' >"$at/$3"; is "itself: $1" "$(data)" "$2"; rm -rf "${T:?}/layer"; boxes a
}
app a '{"web":{"image":"x/y:1.0.0"},"db":{"image":"z/db:1"}}'
layer "it has no folder at all" "$itself" app/library
layer "a part that does not move keeps its own" "" app/library db
for i in tmp var/tmp run var/run var/cache; do layer "$i is no place for data" "" "$i/x.db"; done
( PATH="$T/box:$PATH"; layer "with the find of BusyBox" "$itself" app/tmp/library; layer "and what it passes over" "" var/cache/x.db; exit $bad ) || bad=1
boxes a; mkdir -p "$T/layer/$(of a-web)/app"
if mknod "$T/layer/$(of a-web)/app/x.db" c 0 0 2>/dev/null; then is "itself: a file of the image that was deleted" "$(data)" ""; else echo "skip  a deleted file in a layer: it cannot be made here"; fi
change 'del(.[].GraphDriver)'; is "itself: where it writes to is not known" "$(data)" "$itself"
app a "$(one '/DATA/AppData/a|/config')"; layer "with a folder in the copy it is a cache" "1 copy /DATA/AppData/a;" app/library
change 'del(.[].GraphDriver)'; is "itself: then it need not be known" "$(data)" "1 copy /DATA/AppData/a;"
app a "$(one '/run/docker.sock|/run/docker.sock' '/etc/localtime|/etc/localtime')"; layer "with the socket of Docker only" "$itself" app/library
app a "$(one '/media/Films/large|/films')"; layer "with films that are left out" "$itself" app/library
app a "$(one '/DATA/AppData/a|/config|ro')"; layer "with settings it only reads" "$itself" app/library
app a "$(one '/DATA/AppData/a/a file|/settings')"; layer "with a single file" "$itself" app/library
printf x >"$R/DATA/AppData/a/one.db"; app a "$(one '/DATA/AppData/a/one.db|/app/one.db')"
layer "a single file of the disk leaves an empty one of its name" "1 copy /DATA/AppData/a/one.db;" app/one.db
layer "but not beside it" "$itself" app/one.db2/library; layer "nor another *.db" "$itself" app/two.db
printf x >"$R/DATA/own/one.db"; app a "$(one '/DATA/own/one.db|/app/one.db|ro' '/DATA/own/one.db|/[a]?*\x/one.db|ro')"
layer "a file it only reads" "" app/one.db
layer "a place with signs of a pattern" "" '[a]?*\x/one.db'; for i in 'a?*\x' '[a]b*\x' '[a]?b\x' '[a]?*x'; do layer "which stand for nothing else: $i" "$itself" "$i/one.db"; done
( PATH="$T/box:$PATH"; layer "that place, with the find of BusyBox" "" '[a]?*\x/one.db'; layer "and nothing else" "$itself" '[a]?b\x/one.db'; exit $bad ) || bad=1
rm "$T/proc/$(of a-web)/root/app/one.db"; layer "a file that is not mounted there after all" "$itself" app/one.db
app a "$(one '/DATA/AppData/a/one.db|/app/one.db' | jq -c '.job = {image: "maker/thing:1.2.3"}')"; layer "what is mounted in another part does not count" "$itself" app/one.db job
rm "$R/DATA/AppData/a/one.db" "$R/DATA/own/one.db"
app a "$(one '/DATA/AppData/a|/config' | jq -c '.job = {image: "maker/thing:1.2.3"}')"; layer "a second part that moves" "$itself" app/library job

# --- shared with another app
shared() { # WHAT OURS THEIRS ANSWER
  alone; app b "$(one "$3|/theirs")"; app a "$(one "$2|/ours")"; is "shared: $1" "$(data)" "$4"
}
folder /media/Films/nc; : >"$R/media/Films/nc/version.php"
theirs="why another app uses one of its folders;"
shared "a folder in AppData" /DATA/AppData/a /DATA/AppData/a "$theirs"
shared "by its other name" /DATA/AppData/a /media/ZimaOS-HD/AppData/a "$theirs"
shared "through a link" /DATA/AppData/a /DATA/AppData/link "$theirs"
shared "a part of it" /DATA/AppData/a /DATA/AppData/a/in "$theirs"
only() { alone; app b "$(one "$2|/theirs$3")"; app a "$(one '/DATA/AppData/a|/ours')"; is "shared: $1" "$(data)" "1 copy /DATA/AppData/a;"; }
for i in / /DATA /DATA/AppData /media /media/ZimaOS-HD; do only "who sees all of $i is no partner" "$i" ""; done
only "another app only reads it" /DATA/AppData/a "|ro"
volume() { # WHAT DEVICE ANSWER: another app has a volume that is this folder
  alone; app b '{"web":{"image":"x/y:1.0.0"}}'; app a "$(one '/DATA/AppData/a|/ours')"
  change '(.[] | select(.Id == "id-b-web")).Mounts = [{Type: "volume", Name: "rv", Driver: "local", Source: "/var/lib/docker/volumes/rv/_data", Destination: "/x", RW: true}]'
  jq -n --arg d "$R$2" '[{Name: "rv", Options: {type: "none", o: "bind", device: $d}}]' >"$D/volume.json"
  is "shared: $1" "$(data)" "$3"
}
volume "a volume that is this folder" /DATA/AppData/a "$theirs"
volume "a volume that is another folder" /DATA/AppData/b "1 copy /DATA/AppData/a;"
jq '.[0].Options = null' "$D/volume.json" >"$D/new"; mv "$D/new" "$D/volume.json"; is "shared: an ordinary volume" "$(data)" "1 copy /DATA/AppData/a;"
echo '[]' >"$D/volume.json"; is "shared: a volume Docker does not tell of" "$(data)" "why its folders cannot be told;"
shared "a name that begins the same is another folder" /DATA/AppData/a "/DATA/AppData/a dir" "1 copy /DATA/AppData/a;"
shared "elsewhere, without a database" /media/Films/small /media/Films/small "1 out /media/Films/small;"
shared "elsewhere, the whole disk" /media/Films/small /media/Films "1 out /media/Films/small;"
shared "elsewhere, who sees everything may be writing there" /media/Films/small / "1 out /media/Films/small;"
shared "elsewhere on the disk of the apps" /DATA/own /DATA "1 out /DATA/own;"
shared "elsewhere, a program" /media/Films/nc /media/Films/nc "why its program lies in a folder that another app uses too;"
printf 'SQLite format 3\0 and more' >"$R/media/Films/small/library"
shared "elsewhere, with a small database" /media/Films/small /media/Films/small "why a database lies in a folder that another app uses too;"
alone; app a '{"web":{"image":"x/y:1.0.0","volumes":[["'"$R"'/media/Films/small","/x"]]},"job":{"image":"x/z:1.0.0","volumes":[["'"$R"'/media/Films/small","/x"]]}}'
is "shared: two parts of one app are no strangers" "$(data)" "1 copy /media/Films/small;"
rm "$R/media/Films/small/library"; alone

# --- the seven with a check of their own
kinds() { app a "$(jq -nc --arg i "$1" '{web: {image: $i}}')"; own_kind a; }
is "own check: by the image" "$(for i in adguard/adguardhome:v0.107.1 docker.io/tailscale/tailscale:v1.90.2 jellyfin/jellyfin index.docker.io/syncthing/syncthing:2 \
  crocodilestick/calibre-web-automated:v3.1.4 rommapp/romm:4.0.1 ghcr.io/home-assistant/home-assistant:stable; do kinds "$i"; done | xargs)" "adguard tailscale jellyfin syncthing calibre romm homeassistant"
is "own check: others have none" "$(kinds lscr.io/linuxserver/jellyfin:10)$(kinds x/romm:1)" ""
is "own check: every kind has folders" "$(for i in adguard tailscale jellyfin syncthing calibre romm homeassistant; do own_data $i | wc -w; done | xargs)" "2 1 1 1 2 4 1"
books() { one "$@" | jq -c '.web.image = "crocodilestick/calibre-web-automated:v3.1.4"'; }
folder /media/Films/books; printf 'SQLite format 3\0 and more' >"$R/media/Films/books/metadata.db"
app a "$(books '/DATA/AppData/a|/config' '/media/Films/books|/calibre-library')"
is "own data: the library of Calibre is in the copy, on whatever disk" "$(data)" "1 copy /DATA/AppData/a;2 copy /media/Films/books;"
own="the folder with its own data is not among those that can be copied"
no "Calibre without its library" "$(books '/DATA/AppData/a|/config')" "$own"
no "Calibre that only reads its library" "$(books '/DATA/AppData/a|/config' '/media/Films/books|/calibre-library|ro')" "$own"
rm "$R/media/Films/books/metadata.db"; big /media/Films/books
no "Calibre with a large library that was left out" "$(books '/DATA/AppData/a|/config' '/media/Films/books|/calibre-library/')" "$own"
# shellcheck disable=SC2032  # only the name is that of the program
sync() { one "$@" | jq -c '.web.image = "syncthing/syncthing:2.0.1"'; }
app a "$(sync '/DATA/AppData/a|/var/syncthing')"; is "own data: a folder above it is mounted" "$(data)" "1 copy /DATA/AppData/a;"
no "Syncthing with a nearer folder that was left out" "$(sync '/DATA/AppData/a|/var/syncthing' '/media/Films/books|/var/syncthing/config')" "$own"
no "Syncthing, the nearer one written first" "$(sync '/media/Films/books|/var/syncthing/config' '/DATA/AppData/a|/var/syncthing')" "$own"
no "Syncthing with a name that only begins the same" "$(sync '/DATA/AppData/a|/var/sync')" "$own"
no "Jellyfin with its settings nowhere" "$(one '/DATA/AppData/a|/data' | jq -c '.web.image = "jellyfin/jellyfin"')" "$own"
# RomM fetches pictures and a catalogue by itself. Where its own data lie is known, so what lies elsewhere is not searched.
romm() { one '/DATA/AppData/a|/romm/assets' '/DATA/AppData/a|/romm/config' '/DATA/AppData/a|/redis-data' '/DATA/AppData/a|/var/lib/mysql' "$@" | jq -c '.web.image = "rommapp/romm:4.0.1"'; }
rich="$R/media/Films/rich"; big /media/Films/rich; printf 'SQLite format 3\0 and more' >"$rich/launchbox.v1.sqlite"; : >"$rich/index.php"
fine="1 copy /DATA/AppData/a;5 out /media/Films/rich;"
app a "$(romm '/media/Films/rich|/romm/resources')"; is "own data: RomM with its large catalogue" "$(data)" "$fine"
( LOOK=1; mkdir -p "$T/late"; printf '#!/bin/bash\nsleep 30\n' >"$T/late/du"; chmod +x "$T/late/du"; PATH="$T/late:$PATH"; is "own data: its size need not be known" "$(data)" "$fine"; exit $bad ) || bad=1
app b "$(one '/media/Films/rich|/x')"; is "own data: another app uses the catalogue too" "$(data)" "$fine"; alone
no "the same catalogue of an app nobody knows" "$(romm '/media/Films/rich|/romm/resources' | jq -c '.web.image = "x/y:1.0.0"')" "a database lies in a large folder outside /DATA/AppData"
for i in /romm/assets/deep /romm; do no "RomM with a large database at $i" "$(romm "/media/Films/rich|$i")" "a database lies in a large folder outside /DATA/AppData"; done
rm "$R/DATA/AppData/a/deep"
no "Calibre with a large library that holds one" "$(books '/DATA/AppData/a|/config' '/media/Films/rich|/calibre-library')" "a database lies in a large folder outside /DATA/AppData"
app a "$(romm '/media/Films/rich|/romm/assetsx')"; is "own data: a name that only begins the same" "$(data)" "$fine"
no "a database beside RomM" "$(romm | jq -c --arg f "$rich" '.db = {image: "postgres:16", volumes: [[$f, "/var/lib/postgresql/data"]]}')" "a database lies in a large folder outside /DATA/AppData"
# But a setting may have moved its data to another place, and then the known one says nothing.
film() { one '/DATA/AppData/a|/config' "/media/Films/rich|$1" | jq -c --argjson more "$2" '.web += {image: "jellyfin/jellyfin:10.10.7"} + $more'; }   # TARGET MORE
left="1 copy /DATA/AppData/a;2 out /media/Films/rich;" searched="a database lies in a large folder outside /DATA/AppData"
app a "$(film /data '{}')"; is "own data: the films of Jellyfin are not searched" "$(data)" "$left"
for i in '{"environment":{"JELLYFIN_DATA_DIR":"/data"}}' '{"environment":{"X":"/data/"}}' '{"environment":{"X":"/data/deep/er"}}' '{"environment":{"X":"sqlite:////data/x.db?a=b"}}' '{"environment":{"X":"/tmp:/data:/x"}}' \
  '{"command":["--datadir","/data"]}' '{"command":["--datadir=\u0027/data\u0027"]}' '{"entrypoint":["sh","-c","exec x -d //data/./x"]}'; do no "Jellyfin that is told of it: $i" "$(film /data "$i")" "$searched"; done
for i in /media '"/media/"' /media/films /media/films/more; do no "Jellyfin, a folder above it or in it: $i" "$(film /media/films "$(jq -nc --arg i "$i" '{command: ["-d", $i]}')")" "$searched"; done
for i in -d/data '-xd /tmp -d/data/x' --dir=/data -d/config/../data /config/../data /config/x/.././../data/y '/a:/config/../data:/b' '"/x/.."/data' /data/x/..:/y /../data '/my place/../data' '/data x/../y'; do
  no "Jellyfin, a path in another form: $i" "$(film /data "$(jq -nc --arg i "$i" '{environment: {X: $i}}')")" "$searched"; done
no "Jellyfin, a path that sticks to an option" "$(film /data '{"command":["-d/data"]}')" "$searched"; no "Jellyfin, a folder above it in that form" "$(film /media/films '{"command":["-d/media"]}')" "$searched"
for i in / /media/filmsx /media/film /media/films.old /media/music /x/media/films media/films x-d/media/films /x/-d/media/films /media/films/../music /media/films/..x/../../music /media/filmsx/..-/films https://example.org/x; do
  app a "$(film /media/films "$(jq -nc --arg i "$i" '{environment: {X: $i}}')")"; is "own data: another place than the films: $i" "$(data)" "$left"
done
app a "$(film '/my films' '{"command":["-d","/my films/x"]}')"; is "own data: a name with a blank" "$(data)" "why $searched;"
app a "$(film /data '{}')"; change 'map(.Config.Env += ["JELLYFIN_DATA_DIR=/config", "JELLYFIN_CACHE_DIR=/cache", "JELLYFIN_WEB_DIR=/jellyfin/jellyfin-web"])'
is "own data: what the image says of other places" "$(data)" "$left"
change 'map(.Config.Env += ["STHOMEDIR=/data"])'; is "own data: a variable from nowhere names it" "$(data)" "why $searched;"
# What the image says of itself: Syncthing lives in /var/syncthing, and that says nothing about the folders beside its own.
says_image() { jq --arg e "$1" '.[0].Config.Env = ["PATH=/bin", $e]' "$D/image.json" >"$D/new" && mv "$D/new" "$D/image.json"; change "map(.Config.Env += [\"$1\"])"; }
phone() { sync '/DATA/AppData/a|/var/syncthing/config' '/media/Films/rich|/var/syncthing/phone' | jq -c --argjson more "$1" '.web += $more'; }
app a "$(phone '{}')"; says_image HOME=/var/syncthing; is "own data: the image names a folder above it" "$(data)" "$left"
app a "$(phone '{"environment":{"HOME":"/var/syncthing"}}')"; is "own data: the file says the same" "$(data)" "why $searched;"
app a "$(phone '{}')"; change 'map(.Config.Env += ["HOME=/var/syncthing", "X=/var/syncthing"])'; is "own data: something else says it too" "$(data)" "why $searched;"
app a "$(phone '{}')"; mv "$D/image.json" "$D/away"; change 'map(.Config.Env += ["HOME=/var/syncthing"])'; is "own data: the image is gone, so nobody knows who says it" "$(data)" "why $searched;"; mv "$D/away" "$D/image.json"
for i in /var/syncthing/phone /var/syncthing/phone/db /var/syncthing/x/../phone; do app a "$(phone '{}')"; says_image "HOME=$i"; is "own data: the image names it: $i" "$(data)" "why $searched;"; done
app a "$(phone '{"command":["/var/syncthing"]}')"; is "own data: a command names a folder above it" "$(data)" "why $searched;"
says_image A=1
app a "$(film /data '{}' | jq -c '.db = {image: "x/y:1", environment: {X: "/data"}}')"; is "own data: another service names it" "$(data)" "$left"
rm -rf "${rich:?}"
alone; clear_desk

# --- does it work: a page and what of it is compared
page() { printf '%b' "$1" | LC_ALL=C tr -d '\000\r' | jq -Rrs --arg scheme "${2:-http}" --arg host 172.18.0.5 --arg port 8080 "$PAGE_WORDS" | tr '\t' ' '; }
title() { page "HTTP/1.1 200 OK\r\nServer: x\r\n\r\n<html><head><title>$1</title></head>"; }
to() { page "HTTP/1.1 302 Found\r\nLocation: $1\r\n\r\n" "${2:-}" | cut -d' ' -f2; }
is "page: code and title" "$(title "My  Things")" "200 = =my things"
is "page: no title" "$(page 'HTTP/1.1 404 Not Found\r\n\r\nno')" "404 = ="
is "page: headers alone" "$(page 'HTTP/2 401 \r\nx: y\r\n\r\n')" "401 = ="
is "page: early hints come before the answer" "$(page 'HTTP/1.1 103 Early Hints\r\nLink: x\r\n\r\nHTTP/1.1 200 OK\r\n\r\n<title>a</title>')" "200 = =a"
is "page: another program than a web server" "$(page 'SSH-2.0-OpenSSH_9.6\r\n')$(page '')$(page 'HTTP/1.1 abc\r\n\r\n')$(page 'HTTP/1.1\r\n\r\n')" ""
is "page: a title with attributes, over lines, in capitals" "$(page 'HTTP/1.1 200 OK\n\n<TITLE data-x="1">\n  Big\tthing \n</TITLE><svg><title>arrow</title>')" "200 = =big thing"
is "page: a word that only begins like a title" "$(page 'HTTP/1.1 200 OK\n\n<titlebar>no</titlebar><title>yes</title>')" "200 = =yes"
is "page: a title that never ends" "$(page 'HTTP/1.1 200 OK\n\n<title>open')" "200 = =open"
is "page: another alphabet" "$(title 'Моя Библиотека 图书馆')" "200 = =Моя Библиотека 图书馆"
is "page: broken letters and control characters" "$(title 'a\0377b\0033[31m\0007c\0000d')" "200 = =a"$'\xef\xbf\xbd'"b [#m cd"
is "page: a title of 1 MB is cut" "$(title "$(head -c 1000000 /dev/zero | tr '\0' x)" | wc -c)" 208
is "page: what looks like a command is text" "$(title '\044(touch /tmp/x) \0140id\0140 ; rm -rf /')" '200 = =$(touch /tmp/x) `id` ; rm -rf /'
same() { is "title, no fault: $1 | $2" "$(title "$1")" "$(title "$2")"; }
other() { if [ "$(title "$1")" != "$(title "$2")" ]; then echo "ok    title, a fault: $1 | $2"; else echo "FAIL  title, a fault: $1 | $2 are the same: $(title "$1")"; bad=1; fi; }
same "Thing v1.2.3" "Thing v1.10.0"; same "Thing 1.2.3" "Thing 1.3"; same "Thing (1.2.3-ls45)" "Thing (1.2.4-ls101)"; same "Thing 4.0 (a1b2c3d)" "Thing 4.1 (9f8e7d6)"
same "Thing 31 December 2026, 11:59 PM" "Thing 1 January 2027, 12:03 AM"; same "2026-12-31T04:30:00+05:00" "2027-01-01T05:31:10+05:00"; same "Thu 31/12/2026" "Fri 1/1/2027"
same "Thing on 172.18.0.5:8080" "Thing on 172.19.0.12:8080"; same "Thing 3f2a9c1be07d" "Thing 77ab01cd9e4f"; same "id 550e8400-e29b-41d4-a716-446655440000" "id 6ba7b810-9dad-11d1-80b4-00c04fd430c8"
same "id 550e8400-beef-41d4-a716-446655440000" "id 6ba7b810-9dad-11d1-cafe-00c04fd430c8"; same "id 550e8400-beef-dead-face-446655440000" "id 6ba7b810-9dad-11d1-80b4-00c04fd430c8"
other "Thing" "Error"; other "Thing 1.2.3" "Thing"; other "Thing 1.2.3" "Setup 1.2.3"; other "Thing v2" "Thing b2"; other "Thing" "Starting Thing"; other "Моя 1.2.3" "Ваша 1.2.3"; other "Cafe-face 1" "Cafe-dead 1"
is "redirect: a path" "$(to /login)" "=/login"
is "redirect: the same with the address" "$(to http://172.18.0.5:8080/login) $(to //172.18.0.5:8080/login) $(to http://localhost:8080/login) $(to login) $(to ./login)" "=/login =/login =/login =/login =/login"
is "redirect: to HTTPS" "$(to https://172.18.0.5/login) $(to https://172.18.0.5:8443/)" "=https://@:443/login =https://@:8443/"
is "redirect: the port of the scheme" "$(to https://172.18.0.5:8080/a https)" "=/a"
is "redirect: to somebody else" "$(to https://auth.example.org/start)" "=https://auth.example.org:443/start"
is "redirect: a version, a token" "$(to /v1.2.3/web/) $(to '/login;id=8f7a6b5c4d3e2f1a')" "=/v#/web/ =/login;id=#"
is "redirect: names of the query, not what they hold" "$(to '/login?state=Xyz&next=%2Fhome&b') $(to '/login?next=%2F&b&state=Abc#x')" "=/login?b&next&state =/login?b&next&state"
is "redirect: a way of the page itself" "$(to '/#/setup') $(to '/#/login?x=1')" "=/#/setup =/#/login?x"
is "redirect: an empty one" "$(page 'HTTP/1.1 302 Found\r\nLocation:\r\n\r\n')" "302 = ="
is "redirect: only of an answer that sends one on" "$(page 'HTTP/1.1 200 OK\r\nLocation: /x\r\n\r\n')" "200 = ="
is "redirect: letters of the header" "$(page 'HTTP/1.1 301 Moved\r\nLOCATION:   /x \r\n\r\n')" "301 =/x = /x"
goes() { page "HTTP/1.1 ${3:-302} Found\r\nLocation: $1\r\n\r\n" "${2:-}" | sed 's/^[^=]*=[^=]*=//' | tr -d ' \n'; }   # where it is followed to
is "redirect: followed on the same address and port" "$(for i in /login '/login?next=%2F#top' login '?a=1' http://172.18.0.5:8080 'http://172.18.0.5:8080?x' HTTP://localhost:8080/a//b //172.18.0.5:8080/c; do goes "$i"; echo -n " "; done)" "/login /login?next=%2F login ?a=1 / /?x /a//b /c "
is "redirect: not to somebody else, not to another port or HTTPS" "$(for i in https://172.18.0.5:8080/ http://172.18.0.5/ http://172.18.0.5:80801/ http://172.18.0.6:8080/ //example.org/x http://172.18.0.5:8080@example.org/ http://x@172.18.0.5:8080/ http://172.18.0.5:8080:1/ mailto:x@example.org http:/x; do goes "$i"; done)" ""
is "redirect: not to a place with signs that do not belong there" "$(for i in '/a b' '/a"b' '/a\\\\b' '/a\033b' /ä "/$(head -c 3000 /dev/zero | tr '\0' x)"; do goes "$i"; done)" ""
is "redirect: only of a code that sends one on" "$(goes /x '' 300)$(goes /x '' 304)$(goes /x '' 200)$(goes /x '' 307)$(goes /x '' 308)$(goes /x '' 303)" "/x/x/x"

# --- which ports are open: the lists of Linux itself
mkdir -p "$T/proc/7/net"
echo "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode" | tee "$T/proc/7/net/tcp" >"$T/proc/7/net/tcp6"
printf '   0: %s 00000000:0000 %s 00000000:00000000 00:00000000 00000000     0        0 1 1\n' 00000000:1F90 0A 0B00007F:A001 0A 0100007F:0050 0A 050012AC:0051 0A 050012AC:0052 01 "x[\$(id)]:1" 0A >>"$T/proc/7/net/tcp"
any=00000000000000000000000000000000
printf '   0: %s 0:0 %s 0\n' $any:1F90 0A $any:0035 0A 00000000000000000000000001000000:0053 0A 0000000000000000FFFF00000100007F:0054 0A 0000000000000000FFFF0000050012AC:0055 0A >>"$T/proc/7/net/tcp6"
is "ports: open ones, not those of the container alone, each once" "$(open_ports 7 | xargs)" "53 81 85 8080"
rm "$T/proc/7/net/tcp6"; is "ports: without IPv6" "$(open_ports 7 | xargs)" "81 8080"
is "ports: a process that is gone" "$(open_ports 8)" ""
is "addresses: those of containers" "$(for i in 10.0.0.2 172.16.0.1 172.31.255.4 192.168.1.9 172.32.0.1 172.15.0.1 8.8.8.8 100.64.0.1 192.169.0.1 '10.0.0.2@x.org' 10.0.0.2.x 10.0.0 ""; do ! private "$i" || echo "$i"; done | xargs)" \
  "10.0.0.2 172.16.0.1 172.31.255.4 192.168.1.9"

# --- an app that answers. The server is real and has an address of its own; each port sends what lies in the file with its number.
# "8080_login" is the answer to /login there, "8080@localhost" that to somebody who says "Host: localhost". "log" says who asked for what
W="$T/web" at="127.9.$(($$ / 250 % 250)).$(($$ % 250 + 1))"; mkdir "$W"   # several runs of this test side by side: each has its own
private() { [ "$1" = "$at" ]; }
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -subj /CN=home -days 2 -keyout "$W/key" -out "$W/cert" 2>/dev/null
cat >"$T/server.py" <<'X'
import os, secrets, socket, ssl, sys, threading, time
at, folder = sys.argv[1:]
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); tls.load_cert_chain(folder + "/cert", folder + "/key")
def one(c, port, n):
    try:
        c.settimeout(20)
        if port == 8443: c = tls.wrap_socket(c, server_side=True)
        asked = c.recv(65536).decode("latin-1")
        path = (asked.split(" ") + ["", ""])[1]; host = "@localhost" if "\nhost: localhost\r" in asked.lower() else ""
        with open(folder + "/log", "a") as f: f.write(f"{port} {path}{host}\n")
        said = None
        for name in (path.replace("/", "_") + host, path.replace("/", "_"), host, ""):
            if said is None and name != "_" and os.path.exists(f"{folder}/{port}{name}"): said = open(f"{folder}/{port}{name}", "rb").read()
        if said is None: return c.close()
        if said == b"silent": time.sleep(15)
        elif said == b"endless":
            c.sendall(b"HTTP/1.1 200 OK\r\n\r\n<title>Large</title>")
            while True: c.sendall(b"x" * 1000000)
        else: c.sendall(said.replace(b"@N@", b"a" * (n % 7 + 1)).replace(b"@CODE@", b"200" if n % 2 else b"404"))
        c.close()
    except OSError: pass
def serve(s, port):
    n = 0
    while True:
        c, _ = s.accept(); n += 1
        threading.Thread(target=one, args=(c, port, n), daemon=True).start()
for port in (8080, 8081, 8082, 8096, 8123, 8443, 40001, 40002): threading.Thread(target=serve, args=(socket.create_server((at, port), backlog=50), port), daemon=True).start()
open(folder + "/up", "w").close()
while True: time.sleep(60)
X
python3 -I "$T/server.py" "$at" "$W" & server=$!
for _ in {1..100}; do [ ! -e "$W/up" ] || break; sleep 0.1; done
[ -e "$W/up" ] || { echo "FAIL  the server of the test does not start"; exit 1; }
says_page() { printf 'HTTP/1.1 %b\r\n\r\n<title>%b</title>' "$2" "$3" >"$W/$1.new"; mv "$W/$1.new" "$W/$1"; }   # PORT CODE-AND-HEADERS TITLE
listens() { # APP-SERVICE PORT…: these are open in its container, which has the address of the server
  local p port; p="$(of "$1")"; shift; mkdir -p "$T/proc/$p/net"
  for port; do printf '   0: 00000000:%04X 00000000:0000 0A 0\n' "$port"; done >"$T/proc/$p/net/tcp"
  change "map(if .State.Pid == $p then .NetworkSettings.Networks[] += {IPAddress: \"$at\"} | .State.StartedAt = \"2026-12-30T04:30:00Z\" else . end)"
}
health() { change "map(if .Id == \"id-$1\" then .State.Health = {Status: \"$2\"} else . end)"; }
look() { answer "${1:-a}" "${2:-here}" ${3+"$3"} ${4+"$4"} | grep -v '^box' | tr '\t\n' ' ;'; }
web='{"web":{"image":"maker/thing:1.2.3"}}'

app a "$web"; listens a-web 8080 8081 8082 8443
says_page 8080 "302 Found\r\nLocation: https://example.org/login" "Thing 1.2.3"; says_page 8081 "200 OK" "Второй"; printf 'SSH-2.0-x\r\n' >"$W/8082"; says_page 8443 "200 OK" "Safe"
is "answer: every port that speaks HTTP, HTTPS too, each with its line" "$(look)" "health web none;page web 8080 http 302 =https://example.org:443/login =thing #;page web 8081 http 200 = =Второй;page web 8443 https 200 = =safe;"
is "answer: the containers" "$(answer a here | grep '^box' | tr '\t' ' ')" "box web runs 0 id-a-web@2026-12-30T04:30:00Z main"
some=$'page\tweb\t8081\thttp\t200\t=\t=x\npage\tother\t8080\thttp\t200\t=\t=x\nleft\tweb\t8443\t502'
is "answer: what the rehearsal knows does not limit a container with an address of its own" "$(look a here "$some")" "$(look)"
is "answer: only the pages that are compared" "$(look a here "$some" only)" "health web none;page web 8081 http 200 = =Второй;"
is "answer: a port that is no number is not asked" "$(look a here $'page\tweb\t8081/x\thttp\t200\t=\t=x\npage\tweb\t$(id)\thttp\t200\t=\t=x' only)" "health web none;"
is "answer: the rehearsal is another project" "$(answer a try | tr '\t' ' ')" "box web missing 0 - main"
change 'map(.Config.Labels["com.docker.compose.project"] = "tidyhome-try")'
is "answer: and is found by its name" "$(look a try | cut -d';' -f1,2)" "health web none;page web 8080 http 302 =https://example.org:443/login =thing #"
is "answer: it is never taken for the app" "$(answer a here | tr '\t' ' ')" "box web missing 0 - main"
printf silent >"$W/8082"; printf endless >"$W/8081"; app a "$web"; listens a-web 8080 8081 8082
began=$SECONDS; is "answer: a silent port is none, of an endless body the beginning is read" "$(look)" "health web none;page web 8080 http 302 =https://example.org:443/login =thing #;page web 8081 http 200 = =large;"
is "answer: silence is waited for 10 seconds, once" "$([ $((SECONDS - began)) -ge 9 ] && [ $((SECONDS - began)) -le 14 ] && echo yes)" yes
app a '{"web":{"image":"maker/thing:1.2.3","network_mode":"host"}}'; listens a-web 8080
is "answer: on the network of the server nothing is asked without the rehearsal" "$(look)" "health web none;"
host() { # COMMAND…: which ports are asked there. 8080 is open in a process of the app, 8081 in one of somebody else, both are in one list
  local p; p="$(of a-web)"; mkdir -p "$T/proc/$p/net" "$T/proc/$((p + 50))/fd" "$T/proc/$((p + 51))/fd"
  printf '   0: 00000000:1F90 0:0 0A 0:0 0:0 0 0 0 701 1\n   1: 00000000:1F91 0:0 0A 0:0 0:0 0 0 0 702 1\n' >"$T/proc/$p/net/tcp"
  echo "0::/system.slice/docker-id-a-web.scope/inner" >"$T/proc/$((p + 50))/cgroup"; ln -sfn 'socket:[701]' "$T/proc/$((p + 50))/fd/3"
  echo "0::/system.slice/other.service" >"$T/proc/$((p + 51))/cgroup"; ln -sfn 'socket:[702]' "$T/proc/$((p + 51))/fd/3"
  ( ask_app() { echo "${*:2:3}" >>"$T/asked"; }; : >"$T/asked"; "$@" >/dev/null; sort -u "$T/asked" | xargs )
}
is "answer: and with it 127.0.0.1" "$(host answer a here $'page\tweb\t8080\thttp\t200\t=\t=x')" "127.0.0.1 8080 /"
is "answer: a page that did not answer well in the rehearsal is asked here" "$(host answer a here $'left\tweb\t8080\t502')" "127.0.0.1 8080 /"
is "answer: but not when it did not do so here" "$(host answer a here $'left\tweb\t8080\t502' only)" ""
is "answer: another program on that port is not the app" "$(host answer a here $'page\tweb\t8081\thttp\t200\t=\t=x')" ""
is "answer: nor are the open ports of the server looked up" "$(open_ports() { echo 8080; }; ask_app() { echo "$*" >>"$T/asked2"; }; answer a here >/dev/null; cat "$T/asked2" 2>/dev/null)" ""
is "asking: only this server and containers, never the internet" "$(private() { [ "$1" = 10.0.0.2 ]; }; curl() { cat; }; for i in 127.0.0.1 10.0.0.2 192.0.2.1 example.org; do ask_app http $i 80 /; done | xargs)" "url = http://127.0.0.1:80/ url = http://10.0.0.2:80/"
touch "$D/silent"; is "answer: Docker does not answer" "$(answer a here)" "why"$'\t'"Docker does not answer"; rm "$D/silent"
is "answer: no such app" "$(answer nobody here)" "why"$'\t'"its docker-compose.yml cannot be read"
app a "$web"; listens a-web 8080; says_page 8080 "200 OK" "Thing"
change '(.[] | select(.Id == "id-a-web")).NetworkSettings.Networks = {a: {IPAddress: "192.0.2.1"}, b: {IPAddress: "127.9.255.250"}, c: {IPAddress: "'"$at"'"}}'
is "answer: of more networks the first one that answers" "$(private() { [[ "$1" = 127.9.* ]]; }; look)" "health web none;page web 8080 http 200 = =thing;"

# --- a redirect is followed, a refused name is asked for once more
wipe_pages() { rm -f "$W"/8[0-9]*; : >"$W/log"; }
sends() { printf 'HTTP/1.1 302 Found\r\nLocation: %s\r\n\r\n' "$2" >"$W/$1"; }   # PORT[_PATH] WHERE-TO
asked_for() { cut -d' ' -f2 "$W/log" | xargs; }
app a "$web"; listens a-web 8080; wipe_pages
sends 8080 /login; says_page 8080_login "200 OK" "Sign in"
is "follow: the last answer counts" "$(look)" "health web none;page web 8080 http 200 =/login =sign in;"; is "follow: each once" "$(asked_for)" "/ /login"
says_page 8080_login "500 No" "Error"; is "follow: what is broken behind it is seen" "$(look)" "health web none;page web 8080 http 500 =/login =error;"
sends 8080_login "http://$at:8080/web/"; sends 8080_web_ "index.html?a=1"; says_page '8080_web_index.html?a=1' "200 OK" "Inside"
is "follow: a whole address, one beside the last place" "$(look)" "health web none;page web 8080 http 200 =/index.html?a =inside;"
sends 8080_login "https://$at:8443/"; says_page 8443 "200 OK" "Other"; : >"$W/log"; is "follow: elsewhere it is the answer itself" "$(look)" "health web none;page web 8080 http 302 =https://@:8443/ =;"; is "follow: and nobody goes there" "$(asked_for)" "/ /login"
wipe_pages; sends 8080 /; is "follow: in a circle" "$(look)" "health web none;page web 8080 http 302 =/ =;"; is "follow: five times at most" "$(asked_for)" "/ / / / / /"
wipe_pages; sends 8080 '/a"b'; is "follow: not where the signs are odd" "$(look)" 'health web none;page web 8080 http 302 =/a"b =;'
wipe_pages; sends 8080 /gone; printf 'x' >"$W/8080_gone"; is "follow: behind it nobody speaks HTTP" "$(look)" "health web none;page web 8080 http 302 =/gone =;"
is "asking: what an app says is in no argument of a program" "$(curl() { echo "$*" >&2; cat >/dev/null; }; ask_app http 127.0.0.1 80 /secret 2>&1 | grep -c secret)" 0
wipe_pages; says_page 8080 "400 Bad Request" "No"; says_page 8080@localhost "200 OK" "Thing"
is "a refused name: asked once more as localhost" "$(look)" "health web none;page web 8080 http 200 = =thing;"; is "a refused name: in two steps" "$(asked_for)" "/ /@localhost"
sends 8080@localhost /login; says_page 8080_login "400 Bad Request" "No"; says_page 8080_login@localhost "200 OK" "Thing"; is "a refused name: and so behind a redirect" "$(look)" "health web none;page web 8080 http 200 =/login =thing;"
wipe_pages; says_page 8080 "400 Bad Request" "No"; is "a refused name: it stays so" "$(look)" "health web none;page web 8080 http 400 = =no;"
wipe_pages; printf silent >"$W/8080"; began=$SECONDS; ( UNTIL=$(($(ticks) + 2)); look >/dev/null ); is "asking: no longer than there is time" "$([ $((SECONDS - began)) -le 5 ] && echo yes)" yes; wipe_pages

# --- is one answer as good as the other
box=$'box\tweb\truns\t0\tx@1\tmain' db=$'box\tdb\truns\t0\ty@1\tbeside' more=$'box\tworker\truns\t0\tz@1\tmoves' none=$'health\tweb\tnone' well=$'health\tweb\thealthy' first=$'page\tweb\t80\thttp\t200\t=\t=thing #' login=$'page\tweb\t81\thttp\t302\t=/login\t='
lines() { printf '%s\n' "$@"; }
judge() { local got; if same_answer "$3" "$4"; then got=0; else got=1; fi; is "same: $1" "$got" "$2"; }   # WHAT 0|1 OLD NEW
judge "the same" 0 "$(lines "$box" "$none" "$first" "$login")" "$(lines "$box" "$none" "$first" "$login")"
judge "another order, another container" 0 "$(lines "$box" "$none" "$first" "$login")" "$(lines "$login" "$first" "$none" "${box/x@1/y@2}")"
judge "a new port" 0 "$(lines "$box" "$none" "$first")" "$(lines "$box" "$none" "$first" "$login")"
judge "a port is gone" 1 "$(lines "$box" "$none" "$first" "$login")" "$(lines "$box" "$none" "$first")"
for i in 401 500 404 302 204; do judge "200 -> $i" 1 "$(lines "$box" "$none" "$first")" "$(lines "$box" "$none" "${first/200/$i}")"; done
judge "a redirect to another path" 1 "$(lines "$box" "$none" "$login")" "$(lines "$box" "$none" "${login/login/setup}")"
judge "another title" 1 "$(lines "$box" "$none" "$first")" "$(lines "$box" "$none" "${first/thing/error}")"
judge "HTTPS instead of HTTP" 1 "$(lines "$box" "$none" "$first")" "$(lines "$box" "$none" "${first/http/https}")"
judge "a title that is another one each time" 0 "$(lines "$box" "$none" "${first/=thing #/\~}")" "$(lines "$box" "$none" "$first")"
judge "an app that calls itself ~" 1 "$(lines "$box" "$none" "${first/=thing #/=\~}")" "$(lines "$box" "$none" "$first")"
judge "one that became restless" 1 "$(lines "$box" "$none" "$first")" "$(lines "$box" "$none" "${first/=thing #/\~}")"
judge "a port that says something else each time is gone" 1 "$(lines "$box" "$none" "$login" $'page\tweb\t82\thttp\t200\t~\t~')" "$(lines "$box" "$none" "$login")"
judge "stopped" 1 "$(lines "$box" "$none" "$first")" "$(lines "${box/runs/stopped}" "$none" "$first")"
judge "a container is missing" 1 "$(lines "$box" "$none" "$first" "$db")" "$(lines "$box" "$none" "$first")"
judge "healthy and healthy, no page" 0 "$(lines "$box" "$well")" "$(lines "$box" "$well")"
for i in starting unhealthy; do judge "healthy -> $i" 1 "$(lines "$box" "$well" "$first")" "$(lines "$box" "${well/healthy/$i}" "$first")"; judge "none -> $i" 1 "$(lines "$box" "$none" "$first")" "$(lines "$box" "${well/healthy/$i}" "$first")"; done
judge "a health check that is new" 0 "$(lines "$box" "$none" "$first")" "$(lines "$box" "$well" "$first")"
judge "no health check any more, but a page" 0 "$(lines "$box" "$well" "$first")" "$(lines "$box" "$none" "$first")"
judge "no health check any more, and nothing else" 1 "$(lines "$box" "$well")" "$(lines "$box" "$none")"
judge "one of two has no health check any more, and there is no page" 1 "$(lines "$box" "$well" $'health\tdb\thealthy')" "$(lines "$box" "$well" $'health\tdb\tnone')"
judge "one of two has none any more, and the page is that of the other" 1 "$(lines "$box" "$db" "$none" "$first" $'health\tdb\thealthy')" "$(lines "$box" "$db" "$none" "$first" $'health\tdb\tnone')"
judge "a sound database beside a main service that says nothing" 1 "$(lines "$box" "$db" "$none" $'health\tdb\thealthy')" "$(lines "$box" "$db" "$none" $'health\tdb\thealthy')"
judge "a page beside a main service that says nothing" 1 "$(lines "$box" "$db" "$none" $'page\tdb\t80\thttp\t200\t=\t=x')" "$(lines "$box" "$db" "$none" $'page\tdb\t80\thttp\t200\t=\t=x')"
judge "another part of the app speaks for it" 0 "$(lines "$box" "$more" "$none" $'health\tworker\thealthy')" "$(lines "$box" "$more" "$none" $'health\tworker\thealthy')"
judge "but not when the main page has an error" 1 "$(lines "$box" "$more" "$none" $'left\tweb\t80\t502' $'health\tworker\thealthy')" "$(lines "$box" "$more" "$none" $'health\tworker\thealthy')"
judge "nor when that part is ill" 1 "$(lines "$box" "$more" "$none" $'health\tworker\thealthy')" "$(lines "$box" "$more" "$none" $'health\tworker\tunhealthy')"
judge "a page that was left out is not compared" 0 "$(lines "$box" "$none" "$first" $'left\tweb\t81\t502')" "$(lines "$box" "$none" "$first")"
for i in 400 421 500; do judge "$i proves nothing" 1 "$(lines "$box" "$none" "${first/200/$i}")" "$(lines "$box" "$none" "${first/200/$i}")"; done
judge "it is being started again" 1 "$(lines "$box" "$none" "$first")" "$(lines "${box/runs/restarts}" "$none" "$first")"
judge "a new container is ill" 1 "$(lines "$box" "$none" "$first")" "$(lines "$box" "$none" "$first" $'health\tnew\tunhealthy')"
judge "nothing to go by" 1 "$(lines "$box" "$none")" "$(lines "$box" "$none")"
judge "nothing at all" 1 "" ""; judge "no old answer" 1 "" "$(lines "$box" "$none" "$first")"; judge "no new answer" 1 "$(lines "$box" "$none" "$first")" ""
judge "its own check" 0 "$(lines "$box" "$none" $'own\tadguard\t0')" "$(lines "$box" "$none" $'own\tadguard\t0')"
judge "its own check fails, the page is the same" 1 "$(lines "$box" "$none" "$first" $'own\tadguard\t0')" "$(lines "$box" "$none" "$first" $'own\tadguard\tno')"
judge "more books" 0 "$(lines "$box" "$well" $'own\tcalibre\t9')" "$(lines "$box" "$well" $'own\tcalibre\t10')"
judge "fewer books" 1 "$(lines "$box" "$well" $'own\tcalibre\t10')" "$(lines "$box" "$well" $'own\tcalibre\t9')"

# --- the lasting answer
later() { ( sleep "$1"; eval "$2" ) & late=$!; }   # SECONDS COMMAND: something happens while the app is looked at
settled() { settled_answer a here | grep -v '^box' | tr '\t\n' ' ;'; }
app a "$web"; listens a-web 8080 8081; wipe_pages; says_page 8080 "200 OK" "Thing 1.2.3"
is "settled: two looks that agree" "$(settled)" "health web none;page web 8080 http 200 = =thing #;"
says_page 8080 "200 OK" "Thing @N@"; is "settled: another title each time" "$(settled)" "health web none;page web 8080 http 200 = ~;"
says_page 8080 "302 Found\r\nLocation: https://example.org/@N@" "Thing"; is "settled: another redirect each time" "$(settled)" "health web none;page web 8080 http 302 ~ =thing;"
says_page 8080 "@CODE@ OK" "Thing"; says_page 8081 "200 OK" "Second"; is "settled: another code each time, and a port that is steady" "$(settled)" "health web none;left web 8080 ~;page web 8081 http 200 = =second;"
rm "$W/8081"; is "settled: nothing is steady" "$(settled)" "why $NO_PROOF;"
rm "$W/8080"; is "settled: nobody speaks HTTP" "$(settled)" "why $NO_PROOF;"
health a-web healthy; is "settled: but it has a health check" "$(settled)" "health web healthy;"
health a-web unhealthy; says_page 8080 "200 OK" "Thing"; is "settled: the health check fails" "$(settled)" "why its own health check does not pass;"
health a-web none
says_page 8080 "200 OK" "Starting"; later 0.6 "says_page 8080 \"200 OK\" \"Thing\""; is "settled: a page of the start is not the answer" "$(settled)" "health web none;page web 8080 http 200 = =thing;"; wait "$late"
says_page 8080 "503 No" "Thing"; later 1.5 "says_page 8080 \"200 OK\" \"Thing\""; is "settled: an error of the server is waited for" "$(settled)" "health web none;page web 8080 http 200 = =thing;"; wait "$late"
says_page 8080 "502 No" "Thing"; is "settled: an error that stays proves nothing" "$(settled)" "why $NO_PROOF;"
says_page 8081 "200 OK" "Second"; is "settled: and is left out beside a good page" "$(settled)" "health web none;left web 8080 502;page web 8081 http 200 = =second;"
later 2.5 "says_page 8080 \"200 OK\" \"Thing\""; is "settled: and waited for there too" "$(settled)" "health web none;page web 8080 http 200 = =thing;page web 8081 http 200 = =second;"; wait "$late"
says_page 8080 "200 OK" "Thing"; change 'map(.RestartCount = 3)'; is "settled: what Docker did last month does not count" "$(settled | grep -c thing)" 1
later 0.7 "change 'map(.RestartCount = 4)'"; is "settled: started again meanwhile" "$(settled)" "why $FELL;"; wait "$late"
is "settled: Docker does not answer, and that is no word about the app" "$(touch "$D/silent"; settled; settled_answer a here >/dev/null; echo $?; rm "$D/silent")" "why Docker does not answer;2"
change 'map(.State.Status = "exited")'; is "settled: it has stopped" "$(settled)" "why $FELL;"
for i in 400 421; do app a "$web"; listens a-web 8080; wipe_pages; says_page 8080 "$i No" "Thing"; is "settled: $i proves nothing" "$(settled)" "why $NO_PROOF;"; done
health a-web healthy; began=$SECONDS; is "settled: and nobody waits for it to change" "$(settled) $([ $((SECONDS - began)) -le 3 ] && echo yes)" "health web healthy;left web 8080 421; yes"
is "not asked: which pages" "$(not_asked $'left\tweb\t8080\t421\nleft\tdb\t81\t~\npage\tweb\t82\thttp\t200\t=\t=x') $(not_asked $'page\tweb\t82\thttp\t200\t=\t=x')" "web 8080, db 81 "

# Only the app itself proves that it works. The database beside it is sound all the time.
two='{"web":{"image":"maker/thing:1.2.3"},"db":{"image":"postgres:16"}}' pair='{"web":{"image":"maker/thing:1.2.3"},"worker":{"image":"maker/thing-worker:1.2.3"}}'
part() { app a "$1"; listens a-web "${@:3}"; listens "a-$2"; health "a-$2" healthy; wipe_pages; }   # SERVICES THE-OTHER PORT…
timed() { began=$(ticks); "$@"; took=$(($(ticks) - began)); }   # by the clock the limits go by: the whole seconds of another one fall elsewhere
part "$two" db 8080; says_page 8080 "502 No" "Thing"; is "settled: an error of the app, a sound database" "$(settled)" "why $NO_PROOF;"
part "$two" db; is "settled: the app has nothing to show, its database is sound" "$(settled)" "why $NO_PROOF;"
part "$two" db 8080; later 2.5 "says_page 8080 \"200 OK\" \"Thing\""; is "settled: the app needs longer than its database" "$(settled)" "health db healthy;health web none;page web 8080 http 200 = =thing;"; wait "$late"
part "$two" db; listens a-db 8081; says_page 8081 "200 OK" "Tables"; is "settled: the page of a program beside it" "$(settled)" "why $NO_PROOF;"
part "$pair" worker; timed settled_answer a here >"$T/said"; is "settled: another part of the app speaks for it, but only at the end" "$(grep -c '^box' "$T/said") $([ $took -ge 5 ] && echo yes)" "2 yes"
later 2.5 "touch '$D/silent'"; is "settled: but not if Docker is silent at the end" "$(settled_answer a here; echo $?)" $'why\tDocker does not answer\n2'; wait "$late"; rm "$D/silent"
known="$(cat "$T/said")"; timed settled_answer a here "$known" >"$T/said"; is "settled: which is known from the rehearsal" "$(grep '^health' "$T/said" | xargs) $([ $took -le 3 ] && echo yes)" "health web none health worker healthy yes"
part "$pair" worker 8080; says_page 8080 "500 No" "Thing"; is "settled: but not for an app with an error" "$(settled)" "why $NO_PROOF;"
part "$pair" worker; listens a-worker 8081; health a-worker none; says_page 8081 "200 OK" "Work"; is "settled: with its page too" "$(settled)" "health web none;health worker none;page worker 8081 http 200 = =work;"
# In place a database is not asked for pages, or it shuts out everybody who comes from the server.
part "$two" db 8080; listens a-db 8081; says_page 8080 "200 OK" "Thing"; says_page 8081 "200 OK" "Tables"; other=$'left\tdb\t8081\t404'
for i in "here||0" "here|$other|1" "try||1"; do
  IFS='|' read -r where known n <<<"$i"; : >"$W/log"; [ "$where" = here ] || change 'map(.Config.Labels["com.docker.compose.project"] = "tidyhome-try")'
  answer a "$where" "$known" >/dev/null; is "beside: asked $where, known \"$known\"" "$(grep -c '^8080' "$W/log") $(grep -c '^8081' "$W/log")" "1 $n"
done

# An app that starts before its database does ends, and Docker starts it again.
app a "$web"; listens a-web 8080; wipe_pages; change 'map(.State.Status = "restarting" | .RestartCount = 40)'
later 1.5 "says_page 8080 \"200 OK\" \"Thing\"; change 'map(.State.Status = \"running\" | .RestartCount = 43)'"; is "settled: started again before its first good answer" "$(settled)" "health web none;page web 8080 http 200 = =thing;"; wait "$late"
rm "$W/8080"; later 1.5 "change 'map(.State.Status = \"restarting\" | .RestartCount = 49)'"; is "settled: but not again and again" "$(settled)" "why $FELL;"; wait "$late"

# In a rehearsal nobody knows yet how it looks when it is ready.
tried_out() { settled_answer a try | grep -v '^box' | tr '\t\n' ' ;'; }
app a "$web"; listens a-web 8080; change 'map(.Config.Labels["com.docker.compose.project"] = "tidyhome-try")'
says_page 8080 "200 OK" "Starting"; later 1.6 "says_page 8080 \"200 OK\" \"Thing\""; is "settled: in a rehearsal it is looked at three times" "$(tried_out)" "health web none;page web 8080 http 200 = =thing;"; wait "$late"
change 'map(.RestartCount = 6)'; is "settled: started again until its database was there" "$(tried_out)" "health web none;page web 8080 http 200 = =thing;"
wipe_pages; later 3 "says_page 8080 \"200 OK\" \"Thing\""; is "settled: it has run since, and says nothing for a while" "$(PATIENCE=20; tried_out)" "health web none;page web 8080 http 200 = =thing;"; wait "$late"
wipe_pages; change 'map(.State.Status = "restarting")'; is "settled: its containers are new there, so each start counts" "$(tried_out)" "why $FELL;"

# In place every page of the app is asked, whatever the rehearsal had.
app a "$web"; listens a-web 8080 8081; health a-web healthy; says_page 8080 "200 OK" "Thing"; says_page 8081 "502 No" ""
timed settled_answer a here $'box\tweb\truns\t0\tx@1\tmain\nhealth\tweb\thealthy\nleft\tweb\t8080\t502\nleft\tweb\t8081\t503' >"$T/said"
is "in place: a page that had an error in the rehearsal" "$(grep -v '^box' "$T/said" | tr '\t\n' ' ;')" "health web healthy;left web 8081 502;page web 8080 http 200 = =thing;"
is "in place: an error the rehearsal had too is not waited for" "$([ $took -le 3 ] && echo yes)" yes
says_page 8080 "500 No" "Error"; : >"$W/log"; is "in place: and broken by the update" "$(works a here "$(cat "$T/said")" || echo "$WHY")" "it does not answer as it did before"
is "in place: the one with an error before is not asked" "$(grep -c '^8081' "$W/log")" 0; wipe_pages
# A port by chance, which the rehearsal did not have: another one at each start.
known=$'box\tweb\truns\t0\tx@1\tmain\nhealth\tweb\tnone\npage\tweb\t8080\thttp\t200\t=\t=thing'
app a "$web"; listens a-web 8080 8081 40001; for i in 8080 8081 40001 40002; do says_page $i "200 OK" "Thing"; done
settled_answer a here "$known" >"$T/said"; is "by chance: such a page is no duty, another one is" "$(grep -v '^box' "$T/said" | tr '\t\n' ' ;')" "health web none;left web 40001 ~;page web 8080 http 200 = =thing;page web 8081 http 200 = =thing;"
app a "$web"; listens a-web 8080 8081 40002; rm "$W/40001"; is "by chance: after the update it is another port" "$(works a here "$(cat "$T/said")" || echo "$WHY")" ""
change 'map(.Config.Labels["com.docker.compose.project"] = "tidyhome-try")'
# So it is in a rehearsal: the present version and the new one get another port each. One that the app names is no chance.
settled_answer a try >"$T/said"; is "by chance: in a rehearsal neither" "$(grep -v '^box' "$T/said" | tr '\t\n' ' ;')" "health web none;left web 40002 ~;page web 8080 http 200 = =thing;page web 8081 http 200 = =thing;"
listens a-web 8080 8081 40001; says_page 40001 "200 OK" "Thing"; rm "$W/40002"; is "by chance: the new version may have another port" "$(works a try "$(cat "$T/said")" || echo "$WHY")" ""
high() { settled_answer a try | grep '40001' | cut -f1; }
change 'map(.Config.ExposedPorts = {"8080/tcp": {}, "40001/tcp": {}})'; is "by chance: not if the image names it" "$(high)" page; change 'map(del(.Config.ExposedPorts))'
is "by chance: it is so without" "$(high)" left
for i in '"ports":[{"target":40001,"published":"80"}]' '"expose":["40001/tcp"]' '"expose":["40001"]'; do
  app a '{"web":{"image":"maker/thing:1.2.3",'"$i"'}}'; listens a-web 8080 40001; change 'map(del(.Config.ExposedPorts) | .Config.Labels["com.docker.compose.project"] = "tidyhome-try")'
  is "by chance: not if the file names it, $i" "$(high)" page
done
app a "$web"; listens a-web 8080 8081 40002; says_page 40002 "200 OK" "Thing"; rm "$W/40001"; change 'map(del(.Config.Labels["com.docker.compose.project"]))'
is "by chance: the rehearsal had it" "$(settled_answer a here "${known/8080/40002}" | grep -c $'^page\tweb\t40002')" 1; is "by chance: or had it with an error" "$(settled_answer a here "$known"$'\nleft\tweb\t40002\t500' | grep -c $'^page\tweb\t40002')" 1
wipe_pages; says_page 40002 "200 OK" "Thing"; is "by chance: it proves nothing" "$(settled_answer a here "$known")" "why"$'\t'"$NO_PROOF"; wipe_pages

# The main service has only such a page: another service must not speak for it in the rehearsal. What it says is not lost.
app a '{"web":{"image":"maker/thing:1.2.3"},"api":{"image":"maker/api:1.2.3"}}'; listens a-web 40001; listens a-api 8081; says_page 8081 "200 OK" "Api"
change 'map(del(.Config.ExposedPorts) | .Config.Labels["com.docker.compose.project"] = "tidyhome-try")'
for i in "200 OK" "500 No"; do says_page 40001 "$i" "Thing"; is "by chance: the only page of the main service, with ${i% *}: nobody speaks for it" "$(settled_answer a try)" "why"$'\t'"$NO_PROOF"; done
is "by chance: an error of the server is told" "$(by_chance $'page\tweb\t40001\thttp\t500 No\t=\t=x\npage\tapi\t40002\thttp\t404\t=\t=x' "" left | tr '\t\n' ' ;')" "left web 40001 500 No;left api 40002 ~;"
is "by chance: a broken page of the main service: no other one speaks" "$(speaker $'box\tapi\truns\t0\ta@1\tmoves\nbox\tweb\truns\t0\tb@1\tmain\npage\tapi\t8081\thttp\t200\t=\t=x\nleft\tweb\t40001\t500')" ""
listens a-web; is "by chance: a main service that shows nothing at all: the other one speaks" "$(settled_answer a try | grep -c $'^page\tapi')" 1
# Immich: its own page has a name, and one more is there by chance that says 404.
app a '{"web":{"image":"maker/thing:1.2.3","expose":["8080"]},"api":{"image":"maker/api:1.2.3"}}'; listens a-web 8080 40001; listens a-api 8081
change 'map(del(.Config.ExposedPorts) | .Config.Labels["com.docker.compose.project"] = "tidyhome-try")'
says_page 8080 "200 OK" "Thing"; for i in "404 No" "500 No"; do says_page 40001 "$i" "x"; began=$SECONDS; settled_answer a try >"$T/said"
  is "by chance: the main service has a good page with a name, and one more with ${i% *}" "$(grep -v '^box' "$T/said" | grep -c $'^page\tweb\t8080')$(speaker "$(cat "$T/said")")" 1main
  is "by chance: and the time is not waited out, ${i% *}" "$([ $((SECONDS - began)) -lt "$PATIENCE" ] && echo yes)" yes; done
wipe_pages

# --- the new version is there: does it work
fresh() { wipe_pages; app a "$web"; listens a-web 8080; says_page 8080 "200 OK" "Thing 1.2.4"; }
want="$(lines "$box" "$none" "$first")"; want="${want/$'\t80\t'/$'\t8080\t'}"
tried() { local began; began=$(ticks) WHY=""; if works a here "$want" "$@"; then took=$(($(ticks) - began)); echo yes; else took=$(($(ticks) - began)); echo "$WHY"; fi; echo $took >"$T/took"; }
fresh; is "works: the same with another version" "$(tried)" yes
rm "$W/8080"; later 2 "says_page 8080 \"200 OK\" \"Thing 1.2.4\""; is "works: it needs a while" "$(tried)" yes; wait "$late"
says_page 8080 "500 No" "Thing 1.2.4"; is "works: another code" "$(tried)" "it does not answer as it did before"
is "works: it was given its time" "$([ "$(cat "$T/took")" -ge 5 ] && echo yes)" yes
fresh; later 0.8 "says_page 8080 \"500 No\" \"Thing\""; is "works: only at first" "$(tried)" "it does not answer as it did before"; wait "$late"
fresh; later 0.8 "change 'map(.RestartCount = 1)'"; is "works: Docker had to start it again after the first look" "$(tried)" "$FELL"; wait "$late"
fresh; later 0.8 "change 'map(.State.StartedAt = \"2026-12-31T04:40:00Z\")'"; is "works: somebody started it again" "$(tried)" "$FELL"; wait "$late"
fresh; change 'map(.RestartCount = 5)'; is "works: and before it, as its database was not ready" "$(tried)" yes
fresh; change 'map(.RestartCount = 9)'; is "works: as often as it likes at first" "$(tried)" yes
fresh; rm "$W/8080"; change 'map(.RestartCount = 5)'; later 3 "says_page 8080 \"200 OK\" \"Thing 1.2.4\""; is "works: five times, and it has run since, silent for a while" "$(PATIENCE=20; tried)" yes; wait "$late"
rm "$W/8080"; is "works: silent for good, which is another fault" "$(tried)" "it does not answer as it did before"
later 3.5 "change 'map(.RestartCount = 6)'"; is "works: and once more after that time" "$(tried)" "$FELL"; wait "$late"
change 'map(.State.Status = "restarting" | .RestartCount = 5)'; is "works: five times, and still nothing" "$(tried)" "$FELL"; n="$(cat "$T/took")"; is "works: known as soon as a start may last" "$([ "$n" -ge 2 ] && [ "$n" -le 4 ] && echo yes)" yes
change 'map(.State.Status = "running" | .RestartCount = 4)'; is "works: four times is not enough for that" "$(tried)" "it does not answer as it did before"
fresh; change 'map(.State.Status = "restarting")'; later 1.5 "change 'map(.State.Status = \"running\" | .RestartCount = 2)'"; is "works: it is waited for between two starts" "$(tried)" yes; wait "$late"
fresh; change 'map(.State.Status = "restarting")'; is "works: and that has an end" "$(tried)" "$FELL"
fresh; change 'map(.RestartCount = 40)'; is "works: which does not count for one that has run for longer" "$(tried still)" yes
rm "$W/8080"; later 1 "change 'map(.State.Status = \"restarting\" | .RestartCount = 46)'"; is "works: but what comes then does" "$(tried still)" "$FELL"; wait "$late"
fresh; later 5 "rm '$W/8080'"; ( sleep 9; says_page 8080 "200 OK" "Thing 1.2.4" ) & is "works: silent for a moment a minute later" "$(SECOND_LOOK=6; tried)" yes; wait "$late" $!
fresh; later 5 "rm '$W/8080'"; ( sleep 9; change 'map(.RestartCount = 1)'; says_page 8080 "200 OK" "Thing 1.2.4" ) & is "works: but not with a new start" "$(SECOND_LOOK=6; tried)" "$FELL"; wait "$late" $!
fresh; change 'map(.State.Status = "exited")'; is "works: it has stopped" "$(tried)" "$FELL"; is "works: and nobody waits for it" "$([ "$(cat "$T/took")" -le 2 ] && echo yes)" yes
fresh; touch "$D/silent"; later 2 "rm \"\$D/silent\""; is "works: Docker is slow, that is no stop" "$(tried)" yes; wait "$late"
fresh; read_spec a; touch "$D/silent"; is "works: it says nothing at all, and that is no word about the app" "$(works a here "$want"; echo "$? $WHY")" "2 Docker does not answer"; rm "$D/silent"
fresh; later 0.8 "touch '$D/silent'"; is "works: or nothing any more" "$(works a here "$want"; echo "$? $WHY")" "2 Docker does not answer"; wait "$late"; rm "$D/silent"
# A tool that fails is no word about the app, whichever it is, and whether it ends with 1 or with 2.
for tool in awk jq grep sed tr head sort cut cat; do
  for i in 1 2; do
    mkdir -p "$T/ill"; printf '#!/bin/sh\nexit %s\n' $i >"$T/ill/$tool"; chmod +x "$T/ill/$tool"
    fresh; is "works: $tool fails with $i" "$(PATH="$T/ill:$PATH"; works a here "$want" >/dev/null 2>&1; case $? in 0|2) echo "no word" ;; *) echo "against it: $WHY" ;; esac)" "no word"
    rm -r "$T/ill"
  done
done
# Nor is a curl that was killed or never ran, that ends well and says nothing, or a head that hands nothing on. All of that looks like an app that is silent.
for i in "curl exit 1" "curl exit 137" "curl exit 127" "curl exit 0" "head cat >/dev/null"; do
  mkdir -p "$T/ill"; printf '#!/bin/sh\n%s\n' "${i#* }" >"$T/ill/${i%% *}"; chmod +x "$T/ill/${i%% *}"
  fresh; is "works: no word about the app: $i" "$(PATH="$T/ill:$PATH"; works a here "$want" 2>/dev/null; echo "$? $WHY")" "2 what is there cannot be told"
  is "own check: no word about the app: $i" "$(PATH="$T/ill:$PATH"; for j in jellyfin romm homeassistant; do own_answer $j here id-a-web "$at" rommapp/romm:4.0.1 - >/dev/null; echo $?; done | paste -sd' ')" "2 2 2"
  rm -r "$T/ill"
done
fresh; mkdir -p "$T/ill"; printf '#!/bin/sh\n[ -e "%s" ] || { : >"%s"; exit 137; }\nexec %s "$@"\n' "$T/once" "$T/once" "$(type -P curl)" >"$T/ill/curl"; chmod +x "$T/ill/curl"
is "works: a curl that is killed once is asked again" "$(PATH="$T/ill:$PATH"; tried)" yes; rm -r "$T/ill"; rm -f "$T/once"
fresh; rm "$W/8080"; is "works: nobody listens, and that is a word" "$(works a here "$want"; echo "$? $WHY")" "1 it does not answer as it did before"
fresh; { printf 'HTTP/1.1 200 OK\r\n\r\n<title>Thing 1.2.4</title>'; head -c 3000000 /dev/zero | tr '\0' x; } >"$W/8080"; is "works: a page too long to be read to its end" "$(tried)" yes
fresh; printf 'SSH-2.0-OpenSSH_9.6\r\n' >"$W/8080"; is "works: a program that does not speak HTTP is no failure of curl" "$(works a here "$want"; echo "$? $WHY")" "1 it does not answer as it did before"
fresh
is "works: a fault is one" "$(says_page 8080 "500 No" ""; works a here "$want"; echo $?)" 1
# After a pause Docker calls each container "unhealthy", whatever its last check said, until the next one has ended; after a start "starting".
# That next one is waited for, and nothing else that is wrong with the app.
checks() { change "(.[] | select(.Id == \"id-$1\")) |= (.State.Health = {Status: \"$2\", FailingStreak: $3} | .Config.Healthcheck = {Interval: (${4:-3} * 1000000000), Timeout: 1000000000, Retries: ${5:-0}})"; }   # APP-SERVICE STATUS FAILED [EVERY [RETRIES]]
paused() { part "$two" db 8080; says_page 8080 "200 OK" "Thing 1.2.4"; checks a-db "$@"; }
want="$(lines "$box" "$db" "$none" $'health\tdb\thealthy' "$first")"; want="${want/$'\t80\t'/$'\t8080\t'}"
healed() { later "$1" "change '(.[] | select(.Id == \"id-a-db\")).State.Health = {Status: \"healthy\", FailingStreak: 0}'"; }
# shellcheck disable=SC2086  # two words and more
for i in "unhealthy 0" "unhealthy 2" "starting 0"; do
  paused $i; is "check: $i, its next one has not come" "$(answer a here "$want" | grep '^health.db' | xargs)" "health db starting 9"
done
# shellcheck disable=SC2086
for i in "unhealthy 3" "unhealthy 1 3 1"; do paused $i; is "check: $i, that is its own word" "$(answer a here "$want" | grep '^health.db' | xargs)" "health db unhealthy"; done
paused unhealthy 0; healed 8; is "check: a companion that was paused, and its next check comes late" "$(tried)" yes; wait "$late"
paused starting 0; healed 8; is "check: after a start as well" "$(tried)" yes; wait "$late"
paused unhealthy 0; healed 8; is "check: before the update" "$(settled)" "health db healthy;health web none;page web 8080 http 200 = =thing #;"; wait "$late"
paused unhealthy 0; is "check: and that has an end" "$(tried) $([ "$(cat "$T/took")" -ge 9 ] && [ "$(cat "$T/took")" -le 14 ] && echo yes)" "it does not answer as it did before yes"
paused unhealthy 3; is "check: one that has failed is not waited for" "$(tried) $([ "$(cat "$T/took")" -le 8 ] && echo yes)" "it does not answer as it did before yes"
paused unhealthy 0; says_page 8080 "500 No" "Error"; is "check: nor for an app that is broken anyway" "$(tried) $([ "$(cat "$T/took")" -le 8 ] && echo yes)" "it does not answer as it did before yes"
paused unhealthy 0 20; later 9 'says_page 8080 "500 No" "Error"'; is "check: the app breaks while it is waited for: a second look is enough" "$(tried) $([ "$(cat "$T/took")" -ge 8 ] && [ "$(cat "$T/took")" -le 13 ] && echo yes)" "it does not answer as it did before yes"; wait "$late"
paused unhealthy 0 20; later 9 'rm "$W/8080"'; is "check: or it is silent then" "$(tried) $([ "$(cat "$T/took")" -le 13 ] && echo yes)" "it does not answer as it did before yes"; wait "$late"
# One look in which a page is missing or odd is no fault, in a wait of many looks. SECOND_LOOK later it is one.
for i in 'rm "$W/8080"' 'says_page 8080 "500 No" "Error"'; do
  paused unhealthy 0 12; healed 15; soon=$late; later 8.5 "$i; sleep 1.5; says_page 8080 '200 OK' 'Thing 1.2.4'"
  is "check: one odd look while it is waited for is no fault: $i" "$(SECOND_LOOK=5; tried)" yes; wait "$late" "$soon"
done
paused unhealthy 0 3; later 7 'rm "$W/8080"; sleep 2.5; says_page 8080 "200 OK" "Thing 1.2.4"'; healed 8; is "check: nor is one at the very end of the wait" "$(SECOND_LOOK=5; tried)" yes; wait "$late"
paused unhealthy 0 30; later 8 'rm "$W/8080"'; is "check: for SECOND_LOOK, and then it goes back" "$(SECOND_LOOK=5; tried) $([ "$(cat "$T/took")" -ge 12 ] && [ "$(cat "$T/took")" -le 17 ] && echo yes)" "it does not answer as it did before yes"; wait "$late"
paused unhealthy 0 30; later 8 'checks a-db unhealthy 3'; is "check: what the check itself says counts at once" "$(SECOND_LOOK=10; tried) $([ "$(cat "$T/took")" -le 12 ] && echo yes)" "it does not answer as it did before yes"; wait "$late"
paused unhealthy 0 30; later 8 'rm "$W/8080"; sleep 1.5; touch "$D/silent"; sleep 6; says_page 8080 "200 OK" "Thing 1.2.4"; rm "$D/silent"; healed 0'; is "check: looks that could not be made count for nothing" "$(SECOND_LOOK=3; tried)" yes; wait "$late"
paused unhealthy 0 20; later 9 "change 'map(.State.StartedAt = \"2026-12-31T04:40:00Z\")'"; is "check: or it is started again" "$(tried) $([ "$(cat "$T/took")" -le 13 ] && echo yes)" "$FELL yes"; wait "$late"
paused unhealthy 0 20; later 9 "change '(.[] | select(.Id == \"id-a-web\")).State.Status = \"exited\"'"; is "check: or it stops" "$(tried) $([ "$(cat "$T/took")" -le 13 ] && echo yes)" "$FELL yes"; wait "$late"
paused unhealthy 0 12; later 1 'says_page 8080 "500 No" "Error"'; healed 11; soon=$late; sleep 1.5; later 1 'says_page 8080 "200 OK" "Thing 1.2.4"'; is "check: a fault at the start that goes away takes nothing from its time" "$(tried)" yes; wait "$late" "$soon"
paused unhealthy 0 20; later 9 'says_page 8080 "500 No" "Error"'; began=$SECONDS; is "check: before the update as well" "$(settled_answer a here; echo $?)" "why"$'\t'"its own health check does not pass"$'\n'1; is "check: at once too" "$([ $((SECONDS - began)) -le 13 ] && echo yes)" yes; wait "$late"
paused unhealthy 0 3600; is "check: one that comes too late says nothing about the app" "$(CHECK_WAIT=8; works a here "$want"; echo "$? $WHY")" "2 its own health check has not spoken yet"
paused unhealthy 0 3600; is "check: nor before the update" "$(CHECK_WAIT=5; settled_answer a here; echo $?)" "why"$'\t'"its own health check has not spoken yet"$'\n'2
paused unhealthy 3; is "check: a failed one does" "$(settled_answer a here; echo $?)" "why"$'\t'"its own health check does not pass"$'\n'1
# Somebody sets the clock back while an app is looked at that will never answer. $SECONDS of Bash goes back with it.
for i in "works a here '$want'" "settled_answer a here"; do
  fresh; rm "$W/8080"; ( sleep() { SECONDS=$((SECONDS - 1000)); command sleep "$@"; }; eval "$i" >/dev/null; : >"$T/ended" ) & n=$!
  sleep 12; is "the clock is set back: ${i%% *} ends all the same" "$(ls "$T/ended" 2>/dev/null)" "$T/ended"; kill $n 2>/dev/null; wait $n 2>/dev/null; rm -f "$T/ended"
done
want="$(lines "$box" "$none")"; is "works: with nothing to go by" "$(tried)" "$NO_PROOF"

# --- jq 1.6: with "-e" it says yes to an answer that is empty. Docker ends well and says nothing: that is no word about its images
jq_16() { jq() { local rc=0; command jq "$@" || rc=$?; [ $rc != 4 ] || rc=0; return $rc; }; }
is "jq 1.6: the stand-in says yes to nothing" "$(jq_16; jq -e .x </dev/null && echo yes)" yes
is "jq 1.6: no list of images is no list" "$(jq_16; dock() { [ "$3" != ls ] || echo sha256:a; }; described image; echo $?)" 1
is "jq 1.6: an image with two names stays when Docker does not say whose they are" "$(jq_16; DRY=0 CLOCK=$((3 * WEEK)) NOW=$((3 * WEEK))
  recall() { :; }; remember() { :; }; seen() { SEEN=0; }; words() { echo "image: a/b:1"; }
  described() { if [ "$1" = image ]; then echo '[{"Id":"sha256:old","Size":5,"Created":"1970-01-02T00:00:00Z","RepoTags":["c/d:1","c/d:2"],"RepoDigests":["c/d@sha256:1"]},{"Id":"sha256:new","Size":5,"Created":"1970-01-05T00:00:00Z","RepoTags":["c/d:3"],"RepoDigests":["c/d@sha256:2"]},{"Id":"sha256:mid","Size":5,"Created":"1970-01-04T00:00:00Z","RepoTags":["c/d:4"],"RepoDigests":["c/d@sha256:3"]}]'; else echo '[{"Image":"sha256:new","Config":{"Image":"c/d:3"}}]'; fi; }
  dock() { echo "$2 $3" >>"$T/dock"; }; : >"$T/dock"; clean_images; cat "$T/dock")" "image inspect"

# --- the seven
own() { if o="$(own_answer "$1" "${2:-here}" id-a-web "$at" "${3:-x/y:1.2.3}" "${4:--}")"; then echo "yes $o"; else echo "no$o"; fi; }
cat >"$T/bin/nslookup" <<'X'
#!/bin/bash
D="${0%/bin/nslookup}/docker.has"; echo "$*" >>"$D/names"
printf 'Server:\t%s\nAddress:\t%s:53\n\n' "$2" "$2"
if [ "$1" = example.org ]; then [ -e "$D/online" ]; else cat "$D/listed"; fi
X
chmod +x "$T/bin/nslookup"
echo "Address: 0.0.0.0" >"$D/listed"
is "AdGuard Home: in a rehearsal its lists are enough" "$(own adguard try)" "yes 0"; is "AdGuard Home: here it must also reach the internet" "$(own adguard)" no
for i in 137 0; do mkdir -p "$T/ill"; printf '#!/bin/sh\nexit %s\n' $i >"$T/ill/nslookup"; chmod +x "$T/ill/nslookup"
  is "AdGuard Home: an nslookup that fails itself with $i" "$(PATH="$T/ill:$PATH"; own_answer adguard try id-a-web "$at" x/y:1 - >/dev/null; echo $?)" 2; rm -r "$T/ill"; done
touch "$D/online"; is "AdGuard Home: and it does" "$(own adguard)" "yes 0"; echo "Address: 10.0.0.0" >"$D/listed"; is "AdGuard Home: the name is not blocked" "$(own adguard)$(own adguard try)" nono
echo '{"BackendState":"Running","HaveNodeKey":true}' >"$D/exec"; is "Tailscale: running" "$(own tailscale) $(own tailscale try)" "yes 0 yes 0"
echo '{"BackendState":"Starting","HaveNodeKey":true}' >"$D/exec"; is "Tailscale: cut off it has its keys" "$(own tailscale) $(own tailscale try)" "no yes 0"
echo '{"BackendState":"NeedsLogin","HaveNodeKey":true}' >"$D/exec"; is "Tailscale: it asks to sign in" "$(own tailscale)$(own tailscale try)" nono
echo '{"BackendState":"Starting","HaveNodeKey":false}' >"$D/exec"; is "Tailscale: without keys" "$(own tailscale try)" no
rm "$D/exec"; is "Tailscale: silent" "$(own tailscale)$(own tailscale try)" nono
echo OK >"$D/exec"; is "Syncthing" "$(own syncthing)" "yes 0"; rm "$D/exec"; is "Syncthing: silent" "$(own syncthing)" no
wipe_pages; raw() { printf 'HTTP/1.1 %s\r\n\r\n%s' "$2" "$3" >"$W/$1"; }
cat >"$W/8096" <<<"HTTP/1.1 200 OK"$'\r\n\r\n'"Healthy"; is "Jellyfin: health alone is not enough" "$(own jellyfin)" no
ask_real="$(declare -f ask_app)"
ask_app() { case "$4" in /health) printf %s "$H" ;; /System/Info/Public) printf %s "$I" ;; esac; printf %s "${OVER:-}"; }
H=Healthy I='{"StartupWizardCompleted":true}'; is "Jellyfin: its database is read" "$(own jellyfin)" "yes 0"
I='{"StartupWizardCompleted":false}'; is "Jellyfin: the first setup is offered" "$(own jellyfin)" no; I=""; is "Jellyfin: healthy, and says nothing more" "$(own jellyfin)" no; H=Degraded I='{"StartupWizardCompleted":true}'; is "Jellyfin: not healthy" "$(own jellyfin)" no
eval "$ask_real"
beat() { raw 8080 "${3:-200 OK}" "{\"SYSTEM\":{\"VERSION\":\"$1\",\"SHOW_SETUP_WIZARD\":$2}}"; }
beat 4.0.1 false; is "RomM: the version asked for" "$(own romm here rommapp/romm:4.0.1)" "yes 0"; is "RomM: another one" "$(own romm here rommapp/romm:4.0.2)" no
is "RomM: a tag without a version" "$(own romm here rommapp/romm:latest) $(own romm here "rommapp/romm@sha256:1")" "yes 0 yes 0"
is "RomM: a tag with more than the version" "$(own romm here rommapp/romm:4.0.1-slim) $(own romm here rommapp/romm:v4.0.1) $(own romm here rommapp/romm:4.0.2-slim)" "yes 0 yes 0 no"
beat "" false; is "RomM: which must name one still" "$(own romm here rommapp/romm:latest)" no; beat 4.0.1 true; is "RomM: the setup is offered" "$(own romm here rommapp/romm:4.0.1)" no
beat 4.0.1 false "500 No"; is "RomM: an error" "$(own romm here rommapp/romm:4.0.1)" no
raw 8123 "200 OK" '{}'; echo "all is well" >"$D/logs"; app a "$web"; listens a-web 8123; is "Home Assistant" "$(own homeassistant)" "yes 0"
# All files together, as the night loads them: src/tidy comes last, and a function of its own would take the place of one that these checks call.
beat 4.0.1 false
is "the checks of Jellyfin, RomM and Home Assistant, in the program of the night" "$(export at; bash -c '. src/tidy
  private() { [ "$1" = "$at" ]; }   # the server of the test
  asked="$(declare -f ask_app)"; ask_app() { case "$4" in /health) printf Healthy ;; /System/Info/Public) printf "{\"StartupWizardCompleted\":true}" ;; esac; printf %s "$OVER"; }
  own_answer jellyfin here id-a-web "$at" x/y:1 -; echo $?; eval "$asked"
  own_answer romm here id-a-web "$at" rommapp/romm:4.0.1 -; echo $?; own_answer homeassistant here id-a-web "$at" x/y:1 -; echo $?' 2>&1 | xargs)" "0 0 0 0 0 0"
echo "Activating recovery mode" >>"$D/logs"; is "Home Assistant: in recovery mode" "$(own homeassistant)" no; echo "finish process" >>"$D/logs"; is "Home Assistant: started again from its page" "$(own homeassistant)" "yes 0"
# It was started half a minute ago, and the clock was set back by ten minutes since: what it has written is older than its start
cp "$D/container.json" "$T/kept.json"; cp "$D/logs" "$T/kept.logs"; echo "Activating recovery mode" >"$D/logs"; echo $((EPOCHSECONDS - 20)) >"$D/logs.at"; read -r up _ </proc/uptime
mkdir -p "$T/proc/4712"; echo "4712 (python3) S 1 $(printf '0 %.0s' {1..17})$(((${up%%.*} - 30) * 100)) 0" >"$T/proc/4712/stat"
change "map(.State.StartedAt = \"$(date -u -d "@$((EPOCHSECONDS + 570))" +%FT%TZ)\" | .State.Pid = 4712)"; is "Home Assistant: in recovery mode, and the clock was set back" "$(own homeassistant)" no
rm -r "$T/proc/4712" "$D/logs.at"; cp "$T/kept.json" "$D/container.json"; cp "$T/kept.logs" "$D/logs"
mkdir -p "$T/ill"; printf '#!/bin/sh\nexit 1\n' >"$T/ill/awk"; chmod +x "$T/ill/awk"
is "own check: an awk or a jq that fails is no word about the app" "$(PATH="$T/ill:$PATH"; own_answer homeassistant here id-a-web "$at" x/y:1 - >/dev/null; echo $?; mv "$T/ill/awk" "$T/ill/jq"; own_answer romm here id-a-web "$at" rommapp/romm:4.0.1 - >/dev/null; echo $?)" $'2\n2'
rm -r "$T/ill"
app a "$web"; touch "$D/hangs"; for i in tailscale syncthing calibre homeassistant; do
  rm -f "$D/awake"; own_answer $i here id-a-web "$at" x/y:1 /x >/dev/null; n=$?
  for j in 0 126; do echo $j >"$D/awake"; own_answer $i here id-a-web "$at" x/y:1 /x >/dev/null; n+=" $?"; done
  is "$i: no answer in time, and Docker hangs, or not" "$n" "2 1 1"
done
rm "$D/awake"; echo logs >"$D/hangs"; own_answer homeassistant here id-a-web "$at" x/y:1 /x >/dev/null; n=$?; echo 0 >"$D/awake"
own_answer homeassistant here id-a-web "$at" x/y:1 /x >/dev/null; is "homeassistant: only its log hangs" "$n $?" "2 1"
rm "$D/hangs" "$D/awake"
rm "$D/logs"; is "Home Assistant: its log cannot be read" "$(own homeassistant)" no; echo x >"$D/logs"; raw 8123 "500 No" ''; is "Home Assistant: an error" "$(own homeassistant)" no
app a '{"web":{"image":"syncthing/syncthing:2"}}'; listens a-web; health a-web healthy; echo OK >"$D/exec"; known=$'box\tweb\truns\t0\tx@1\tmain\nhealth\tweb\thealthy\nown\tsyncthing\t0'
is "Syncthing: it works" "$(works a here "$known"; echo "$? $WHY")" "0 "; touch "$D/hangs"
is "Syncthing: Docker hangs, and that is no word about the app" "$(works a here "$known"; echo "$? $WHY") $(settled_answer a here >/dev/null; echo $?)" "2 Docker does not answer 2"
echo 0 >"$D/awake"; is "Syncthing: it hangs itself" "$(works a here "$known"; echo "$? $WHY")" "1 it does not answer as it did before"; rm "$D/hangs" "$D/awake" "$D/exec"
is "the seven: another app has no such check" "$(own thing)" no

lib="$R/DATA/AppData/lib"; mkdir -p "$lib/calibre-library" "$lib/in"; sqlite3 "$lib/calibre-library/metadata.db" 'CREATE TABLE books(id INTEGER); INSERT INTO books VALUES(1),(2),(3)'
app a "$(jq -nc --arg l "$lib" '{web: {image: "crocodilestick/calibre-web-automated:v3.1.4", volumes: [[$l, "/config"], [($l + "/calibre-library"), "/calibre-library/"], [($l + "/in"), "/cwa-book-ingest"]]}}')"
listens a-web; health a-web healthy
is "Calibre: its books are counted where they lie on the disk" "$(look)" "health web healthy;own calibre 3;"
( { echo "BEGIN EXCLUSIVE;"; sleep 1.5; echo "COMMIT;"; } | sqlite3 "$lib/calibre-library/metadata.db" ) & sleep 0.3; is "Calibre: its database is locked for a moment" "$(look)" "health web healthy;own calibre 3;"; wait $!
is "Calibre: a rehearsal of it is asked about its copy" "$(change 'map(.Config.Labels["com.docker.compose.project"] = "tidyhome-try")'; look a try)" "health web healthy;own calibre 3;"
health a-web starting; is "Calibre: not healthy yet" "$(look a try)" "health web starting 65;own calibre no;"
boxes a; listens a-web; health a-web healthy
want=$'box\tweb\truns\t0\tx@1\tmain\nhealth\tweb\thealthy\nown\tcalibre\t4'; is "Calibre: a book is missing" "$(tried)" "it does not answer as it did before"; is "Calibre: after a power cut that is no fault" "$(tried still)" yes
printf 'x' | dd of="$lib/calibre-library/metadata.db" bs=1 seek=20 conv=notrunc 2>/dev/null; head -c 5000 /dev/zero | dd of="$lib/calibre-library/metadata.db" bs=1 seek=4000 conv=notrunc 2>/dev/null
is "Calibre: a spoilt database" "$(look)" "health web healthy;own calibre no;"
takes() { importing a; case $? in 0) echo yes ;; 1) echo no ;; *) echo not known ;; esac; }
is "Calibre: no books on their way" "$(takes)" no; touch "$lib/in/.hidden"; is "Calibre: a hidden file is none" "$(takes)" no
mkdir "$lib/in/more"; touch "$lib/in/more/a book.epub"; is "Calibre: a book is on its way" "$(takes)" yes; rm -r "$lib/in"; is "Calibre: the folder cannot be looked through" "$(takes)" "not known"
app a "$web"; is "importing: another app does not" "$(takes)" no
kill "$server"; wait 2>/dev/null; server=""
alone; clear_desk

# --- a real Docker
# Two of these may run at once: all it makes in Docker bears a name of this run, and only that is taken away.
me="tidyapps-$(od -An -N5 -tx1 /dev/urandom | tr -d ' \n')"
real_gone() { # its projects, one container, one volume, one network and its images
  local p
  umount "$R/DATA/AppData/tidyapps one" 2>/dev/null
  docker rm -f -v "$me-other" >/dev/null 2>&1
  for p in "$me-one" "$me-two" "$me-three"; do docker compose -f "$APPS/$p/docker-compose.yml" down -v -t 0 >/dev/null 2>&1; done
  docker network rm "$me-extra" >/dev/null 2>&1; docker volume rm "$me-dev" >/dev/null 2>&1
  docker rmi "$me/thing:1.0.0" "$me/held:1.0.0" >/dev/null 2>&1
}
PATH="$WAS"
if [ "$(id -u)" != 0 ] || ! docker compose version >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then echo "skip  a real Docker: it needs root and Docker with Compose"
else
  made=1
  # Thirty ports in a row that nobody listens on; the numbers in the kernel's list are hexadecimal.
  while :; do
    port=$((10000 + RANDOM % 600 * 30)) i=0
    while [ $i -lt 30 ] && ! grep -qi "$(printf ':%04X [0-9A-F]*:0000 ' $((port + i)))" /proc/net/tcp /proc/net/tcp6; do i=$((i + 1)); done
    [ $i != 30 ] || break
  done
  # Nothing is downloaded: the images hold one program of this machine, which sleeps, and its libraries.
  sleep="$(realpath "$(type -P sleep)")"; mapfile -t libs < <(ldd "$sleep" | grep -oE '/[^ ]+')
  tar -hcf "$T/image.tar" "$sleep" "${libs[@]}" 2>/dev/null
  docker import --change "CMD [\"$sleep\", \"500\"]" --change 'ENV A=1 B=x' --change 'USER 0' "$T/image.tar" "$me/thing:1.0.0" >/dev/null
  docker import --change 'VOLUME /held' "$T/image.tar" "$me/held:1.0.0" >/dev/null
  for i in one two; do
    mkdir -p "$APPS/$me-$i" "$R/DATA/AppData/tidyapps $i"
    [ $i = one ] && what=thing || what=held
    cat >"$APPS/$me-$i/docker-compose.yml" <<Y
name: $me-$i
services:
  zeta:
    image: $me/$what:1.0.0
    container_name: $me-$i-zeta
    command: ["$sleep", "600"]
    environment:
      PASS: 'a\$\$b "c" d'
      ID: \$AppID
    volumes:
      - $R/DATA/AppData/tidyapps $i/:/data
      - /etc/hostname:/etc/name:ro
      - /dev/null:/nothing
  alpha:
    image: docker.io/$me/$what:1.0.0
    command: ["$sleep", "600"]
    network_mode: none
    volumes:
      - $R/DATA/AppData/tidyapps $i/alpha:/data
x-casaos:
  main: zeta
Y
    compose 60 "$me-$i" up -d --pull never 2>"$T/said" || { echo "FAIL  a real Docker: the app did not start"; tail -3 "$T/said"; bad=1; }
  done
  # Every form in which a file may say how to start, as this version of Compose and of Docker writes it.
  mkdir -p "$APPS/$me-three"
  cat >"$APPS/$me-three/docker-compose.yml" <<Y
name: $me-three
services:
  plain:
    image: $me/thing:1.0.0
    command: $sleep 600
    user: "1000"
    privileged: false
    group_add: ["1005", 44]
    tmpfs: [/run/one, "/run/two/:size=64k,mode=1777"]
    sysctls: {net.core.somaxconn: 1024}
    environment: {A: "2", C: "p\$\$q", EMPTY: ""}
    ports: ["$((port + 1)):80", "127.0.0.1:$((port + 2)):81/udp", "$((port + 10))-$((port + 11)):90-91", "82", "$((port + 20))-$((port + 29)):83", "0.0.0.0:$((port + 3)):84"]
  host:
    image: $me/thing:1.0.0
    entrypoint: ["$sleep"]
    command: "700"
    user: "0:0"
    privileged: true
    network_mode: host
    ports: ["$((port + 5)):80"]
  bridge:
    image: $me/thing:1.0.0
    command: []
    network_mode: bridge
  usual:
    image: $me/thing:1.0.0
    network_mode: default
  none:
    image: $me/thing:1.0.0
    command: ""
    network_mode: none
  empty:
    image: $me/thing:1.0.0
    entrypoint: ""
    command: ["$sleep", "300"]
x-casaos:
  main: plain
Y
  compose 60 "$me-three" up -d --pull never 2>"$T/said" || { echo "FAIL  a real Docker: the third app did not start"; tail -3 "$T/said"; bad=1; }
  # What a process sees is asked of the real /proc; the mounts stay the made-up ones.
  for i in $(docker ps -q --filter name="$me-" | xargs docker inspect -f '{{.State.Pid}}'); do ln -s "/proc/$i" "$T/proc/$i"; done
  one="$me-one" two="$me-two" three="$me-three"
  is "real: the apps" "$(apps | sort | xargs)" "$one $three $two"
  is "real: the main one" "$(main_of "$one")" zeta
  is "real: the movers" "$(movers "$one" | xargs)" "zeta alpha"
  is "real: it runs" "$(says runs "$one")" yes
  is "real: as its files say" "$(says faithful "$one")" yes
  is "real: its data" "$(data "$one")" "2 copy /DATA/AppData/tidyapps one;"
  is "real: every way to say how to start" "$(says faithful "$three")" yes
  echo 'PGID=1005' >"$APPS/$three/.env"; is "real: its .env sets a name of ZimaOS" "$(says faithful "$three")" "$BOTH_GIVE"
  echo 'OTHER=1005' >"$APPS/$three/.env"; is "real: its .env sets another" "$(says faithful "$three")" yes; rm "$APPS/$three/.env"
  not() { # WHAT SED: the file of the third app says something else now
    cp "$APPS/$three/docker-compose.yml" "$T/keep"; sed -i "$2" "$APPS/$three/docker-compose.yml"
    ! cmp -s "$T/keep" "$APPS/$three/docker-compose.yml" || { echo "FAIL  real: $1 was not changed"; bad=1; }
    is "real: another $1 in the file" "$(says faithful "$three")" "$APART"; cp "$T/keep" "$APPS/$three/docker-compose.yml"
  }
  not command 's/sleep 600$/sleep 601/'; not "command as a list" 's/"300"/"301"/'; not entrypoint '/entrypoint: \["/s/"]/", "1"]/'
  not user 's/user: "1000"/user: "1001"/'; not "answer to privileged" 's/privileged: true/privileged: false/'
  not port "s/$((port + 1)):80/$((port + 6)):80/"; not "address of a port" "s/127.0.0.1:$((port + 2))/$((port + 2))/"; not "port of the host network" "s/$((port + 5)):80/$((port + 6)):80/"
  not group 's/"1005"/"1000"/'; not "temporary folder" 's/size=64k/size=128k/'; not "setting of the kernel" 's/somaxconn: 1024/somaxconn: 1000/'
  not "set of variables" 's/, C: [^,]*,/,/'
  is "real: and as it was" "$(says faithful "$three")" yes
  docker network create "$me-extra" >/dev/null; docker network connect "$me-extra" "$three-bridge-1"
  is "real: a network somebody added to the bridge" "$(says faithful "$three")" "$APART"
  docker network disconnect "$me-extra" "$three-bridge-1"; is "real: and took away" "$(says faithful "$three")" yes
  up="$(docker inspect "$three-plain-1" | jq -r '.[0].GraphDriver.Data.UpperDir // empty')"
  if [ -z "$up" ]; then
    is "real: Docker does not tell where a container writes to" "$(data "$three")" "why its data lies in the container itself;"
  else
    is "real: nothing in the container itself" "$(data "$three")" ""
    printf 'SQLite format 3\0 and more' >"/proc/$(docker inspect -f '{{.State.Pid}}' "$three-plain-1")/root/library"
    is "real: a database in the container itself" "$(data "$three")" "why its data lies in the container itself;"
  fi
  is "real: an empty volume the image asks for" "$(data "$two")" "2 copy /DATA/AppData/tidyapps two;"
  echo x >"$(docker inspect "$two-zeta" | jq -r '.[0].Mounts[] | select(.Type == "volume").Source')/x"
  is "real: and with a file in it" "$(data "$two")" "why its data lies in a Docker volume;"
  at="$R/DATA/AppData/tidyapps one"
  mount -t tmpfs none "$at"; mkdir -p "$at/alpha"; is "real: a disk was mounted over the folder" "$(data "$one")" "why $APART;"; umount "$at"
  mv "$at" "$at.old"; mkdir -p "$at/alpha"; is "real: the folder was deleted and made again" "$(data "$one")" "why $APART;"
  rm -r "${at:?}"; mv "$at.old" "$at"; is "real: and it is back" "$(data "$one")" "2 copy /DATA/AppData/tidyapps one;"
  docker volume create -o type=none -o o=bind -o device="$at" "$me-dev" >/dev/null
  docker run -d --name "$me-other" -v "$me-dev:/x" "$me/thing:1.0.0" >/dev/null
  is "real: another container has the folder as a volume" "$(data "$one")" "why another app uses one of its folders;"
  docker rm -f "$me-other" >/dev/null; is "real: and it is gone" "$(data "$one")" "2 copy /DATA/AppData/tidyapps one;"
  docker network connect "$me-extra" "$me-one-zeta"
  is "real: a network somebody added by hand" "$(says faithful "$one")" "$APART"
  docker network disconnect "$me-extra" "$me-one-zeta"; is "real: and took away" "$(says faithful "$one")" yes
  sed -i 's/ID: .*/ID: other/' "$APPS/$one/docker-compose.yml"; is "real: the file was changed since" "$(says faithful "$one")" "$APART"
  sed -i 's/ID: .*/ID: $AppID/' "$APPS/$one/docker-compose.yml"; is "real: and changed back" "$(says faithful "$one")" yes
  sed -i 's/"600"\]$/"600", "$NOBODY"]/' "$APPS/$one/docker-compose.yml"; is "real: a variable without a value" "$(says faithful "$one")" "$NAMELESS"
  docker stop -t 0 "$me-one-zeta" >/dev/null; is "real: a part is stopped" "$(says runs "$one")" "it is switched off"
fi
exit $bad
