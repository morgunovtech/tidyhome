#!/bin/bash
# What an app is and what of it must come back, src/tidy-apps.sh: bash tests/apps.test.sh
# Docker is made up, folders and files are real ones. The last part asks a real Docker, as root; without one it says "skip".
# Needs Bash 5, jq and GNU tools.
# shellcheck disable=SC2016,SC2034,SC1091,SC2015,SC2030,SC2031,SC2059
set -u
cd "$(dirname "$0")/.." || exit 1
{ [ -n "${EPOCHREALTIME:-}" ] && command -v flock jq >/dev/null; } || { echo "skip  what an app is: it needs Bash 5, flock and jq"; exit 0; }
WAS="$PATH"
T="$(mktemp -d)" || exit 1
T="$(cd -P "$T" && pwd)" || exit 1
made=0
bye() { [ "$made" = 0 ] || real_gone; rm -rf "${T:?}"; }
trap bye EXIT
R="$T/root" D="$T/docker.has"
mkdir -p "$T/bin" "$T/proc" "$D" "$R/DATA/AppData" "$R/media/Films" "$R/media/Unplugged" "$R/var/lib/casaos/apps" "$R/run" "$R/dev" "$R/etc"
ln -s "$R/DATA" "$R/media/ZimaOS-HD"
printf '%s\n' '/dev/sda8 /DATA ext4 rw 0 0' '/dev/sdb1 /media/Films btrfs rw 0 0' 'overlay /DATA/.docker/overlay2/x/merged overlay rw 0 0' >"$T/proc/mounts"
export TIDYHOME_ROOT="$R" TIDYHOME_PROC="$T/proc" TIDYHOME_LOCK="$T/lock" TIDYHOME_STATE="$T/state" PATH="$T/bin:$PATH"
# 5 MB stand for 5 GB
export TIDYHOME_LARGE=5000 TIDYHOME_LOOK=20
# Docker: the containers are in one file, and what Compose says of an app lies beside its docker-compose.yml. It is called
# without any environment, so it looks for its files beside itself.
cat >"$T/bin/docker" <<'X'
#!/bin/bash
D="${0%/bin/docker}/docker.has"
echo "$*" >>"$D/asked"
[ ! -e "$D/silent" ] || exit 1
case "$1" in
  ps) jq -r '.[].Id' "$D/container.json" ;;
  container) shift 2; jq '[$ARGS.positional[] as $n | .[] | select(.Id == $n)]' "$D/container.json" --args "$@" ;;
  image|volume) what="$1"; shift 2
    jq '[$ARGS.positional[] as $n | .[] | select(.Id == $n or .Name == $n)] | if length == ($ARGS.positional | length) then . else error("no such thing") end' "$D/$what.json" --args "$@" ;;
  compose)
    env >"$D/env"; at="${3%/*}"
    [ ! -e "$at/said" ] || cat "$at/said" >&2
    [ -f "$at/spec.json" ] && jq -S . "$at/spec.json" ;;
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
         Cmd: (if ($v.command // []) == [] then ["its own"] else $v.command | map(said) end), Entrypoint: ($v.entrypoint | if . then map(said) else . end), User: ($v.user // "0"),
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
    to="${to%/}"; printf -v from %b "$from"; mkdir -p "$(dirname "$T/proc/$p/root$to")"
    [ -L "$T/proc/$p/root$to" ] || ln -s "$from" "$T/proc/$p/root$to"
  done < <(jq -r --arg n "$1" '.[] | select(.Id | startswith("id-" + $n + "-")) | .State.Pid as $p | [$p], (.Mounts | sort_by(.Destination | length)[] | select(.Type == "bind") | [$p, .Source, .Destination]) | @tsv' "$D/container.json")
}
of() { jq -r --arg i "id-$1" '.[] | select(.Id == $i).State.Pid' "$D/container.json"; }   # APP-SERVICE -> its process
change() { jq "$1" "$D/container.json" >"$D/new" && mv "$D/new" "$D/container.json"; }   # FILTER: something about the containers is different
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
is "Compose sees nothing of our environment" "$(grep -vE '^(PWD|SHLVL|_)=' "$D/env" | cut -d= -f1 | sort | xargs)" "AppID DOCKER_CONFIG"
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
is "faithful: a variable without a value" "$(says faithful a)" "$APART"
rm "$APPS/a/said"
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
mkdir "$T/slow"; printf '#!/bin/bash\nsleep 30\n' >"$T/slow/head"; chmod +x "$T/slow/head"
( PATH="$T/slow:$PATH" LOOK=2; is "data: not looked through in time" "$(data)" "$base"; exit $bad ) || bad=1
cp "$T/slow/head" "$T/slow/du"; rm "$T/slow/head"
( PATH="$T/slow:$PATH" LOOK=1; is "data: not measured in time" "$(data)" "$base"; exit $bad ) || bad=1
printf '#!/bin/bash\nexit 1\n' >"$T/slow/head"; chmod +x "$T/slow/head"; rm "$T/slow/du"
( PATH="$T/slow:$PATH"; is "data: files that cannot be read" "$(data)" "$base"; exit $bad ) || bad=1
rm "$T/slow/head"; printf '#!/bin/bash\necho "12 x" | tr " " "\\t"; exit 1\n' >"$T/slow/du"; chmod +x "$T/slow/du"
( PATH="$T/slow:$PATH"; is "data: half an answer about the size" "$(data)" "why one of its folders cannot be measured;"; exit $bad ) || bad=1
sed -i 's/12 x/9000 x/' "$T/slow/du"
( PATH="$T/slow:$PATH"; is "data: half of it is too large already" "$(data)" "1 copy /DATA/AppData/a;2 out /media/Films/large;3 out /media/Films/small;"; exit $bad ) || bad=1
php="why its program lies in a large folder outside /DATA/AppData;"
: >"$R/media/Films/large/version.php"; is "data: its program lies in the large folder" "$(data)" "$php"
mv "$R/media/Films/large/version.php" "$R/media/Films/large/deep/INDEX.PHP"; is "data: its program, one level down" "$(data)" "$php"
( PATH="$T/box:$PATH"; is "data: its program, with the find of BusyBox" "$(data)" "$php"; exit $bad ) || bad=1
mv "$R/media/Films/large/deep/INDEX.PHP" "$R/media/Films/large/deep/er/"; is "data: two levels down it is no program" "$(data)" "1 copy /DATA/AppData/a;2 out /media/Films/large;3 copy /media/Films/small;"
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
sync() { one "$@" | jq -c '.web.image = "syncthing/syncthing:2.0.1"'; }
app a "$(sync '/DATA/AppData/a|/var/syncthing')"; is "own data: a folder above it is mounted" "$(data)" "1 copy /DATA/AppData/a;"
no "Syncthing with a nearer folder that was left out" "$(sync '/DATA/AppData/a|/var/syncthing' '/media/Films/books|/var/syncthing/config')" "$own"
no "Syncthing, the nearer one written first" "$(sync '/media/Films/books|/var/syncthing/config' '/DATA/AppData/a|/var/syncthing')" "$own"
no "Syncthing with a name that only begins the same" "$(sync '/DATA/AppData/a|/var/sync')" "$own"
no "Jellyfin with its settings nowhere" "$(one '/DATA/AppData/a|/data' | jq -c '.web.image = "jellyfin/jellyfin"')" "$own"
alone; clear_desk

# --- a real Docker
real_gone() { # only what this test made: its projects, one container, one volume and its images
  local p
  umount "$R/DATA/AppData/tidyapps one" 2>/dev/null
  docker rm -f -v tidyapps-other >/dev/null 2>&1
  for p in tidyapps-one tidyapps-two tidyapps-three; do docker compose -f "$APPS/$p/docker-compose.yml" down -v -t 0 >/dev/null 2>&1; done
  docker network rm tidyapps-extra >/dev/null 2>&1; docker volume rm tidyapps-dev >/dev/null 2>&1
  docker rmi tidyapps/thing:1.0.0 tidyapps/held:1.0.0 >/dev/null 2>&1
}
PATH="$WAS"
if [ "$(id -u)" != 0 ] || ! docker compose version >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then echo "skip  a real Docker: it needs root and Docker with Compose"
elif [ -n "$(docker ps -aq --filter name=tidyapps-)$(docker images -q 'tidyapps/*')" ]; then echo "skip  a real Docker: something of this test is there already"
else
  made=1
  # Nothing is downloaded: the images hold one program of this machine, which sleeps, and its libraries.
  sleep="$(realpath "$(type -P sleep)")"; mapfile -t libs < <(ldd "$sleep" | grep -oE '/[^ ]+')
  tar -hcf "$T/image.tar" "$sleep" "${libs[@]}" 2>/dev/null
  docker import --change "CMD [\"$sleep\", \"500\"]" --change 'ENV A=1 B=x' --change 'USER 0' "$T/image.tar" tidyapps/thing:1.0.0 >/dev/null
  docker import --change 'VOLUME /held' "$T/image.tar" tidyapps/held:1.0.0 >/dev/null
  for i in one two; do
    mkdir -p "$APPS/tidyapps-$i" "$R/DATA/AppData/tidyapps $i"
    [ $i = one ] && what=thing || what=held
    cat >"$APPS/tidyapps-$i/docker-compose.yml" <<Y
name: tidyapps-$i
services:
  zeta:
    image: tidyapps/$what:1.0.0
    container_name: tidyapps-$i-zeta
    command: ["$sleep", "600"]
    environment:
      PASS: 'a\$\$b "c" d'
      ID: \$AppID
    volumes:
      - $R/DATA/AppData/tidyapps $i/:/data
      - /etc/hostname:/etc/name:ro
      - /dev/null:/nothing
  alpha:
    image: docker.io/tidyapps/$what:1.0.0
    command: ["$sleep", "600"]
    network_mode: none
    volumes:
      - $R/DATA/AppData/tidyapps $i/alpha:/data
x-casaos:
  main: zeta
Y
    compose 60 "tidyapps-$i" up -d --pull never 2>"$T/said" || { echo "FAIL  a real Docker: the app did not start"; tail -3 "$T/said"; bad=1; }
  done
  # Every form in which a file may say how to start, as this version of Compose and of Docker writes it.
  mkdir -p "$APPS/tidyapps-three"
  cat >"$APPS/tidyapps-three/docker-compose.yml" <<Y
name: tidyapps-three
services:
  plain:
    image: tidyapps/thing:1.0.0
    command: $sleep 600
    user: "1000"
    privileged: false
    environment: {A: "2", C: "p\$\$q", EMPTY: ""}
    ports: ["18301:80", "127.0.0.1:18302:81/udp", "18310-18311:90-91", "82", "18320-18330:83", "0.0.0.0:18303:84"]
  host:
    image: tidyapps/thing:1.0.0
    entrypoint: ["$sleep"]
    command: "700"
    user: "0:0"
    privileged: true
    network_mode: host
    ports: ["18305:80"]
  bridge:
    image: tidyapps/thing:1.0.0
    command: []
    network_mode: bridge
  none:
    image: tidyapps/thing:1.0.0
    command: ""
    network_mode: none
  empty:
    image: tidyapps/thing:1.0.0
    entrypoint: ""
    command: ["$sleep", "300"]
x-casaos:
  main: plain
Y
  compose 60 tidyapps-three up -d --pull never 2>"$T/said" || { echo "FAIL  a real Docker: the third app did not start"; tail -3 "$T/said"; bad=1; }
  # What a process sees is asked of the real /proc; the mounts stay the made-up ones.
  for i in $(docker ps -q --filter name=tidyapps- | xargs docker inspect -f '{{.State.Pid}}'); do ln -s "/proc/$i" "$T/proc/$i"; done
  one=tidyapps-one two=tidyapps-two three=tidyapps-three
  is "real: the apps" "$(apps | sort | xargs)" "$one $three $two"
  is "real: the main one" "$(main_of $one)" zeta
  is "real: the movers" "$(movers $one | xargs)" "zeta alpha"
  is "real: it runs" "$(says runs $one)" yes
  is "real: as its files say" "$(says faithful $one)" yes
  is "real: its data" "$(data $one)" "2 copy /DATA/AppData/tidyapps one;"
  is "real: every way to say how to start" "$(says faithful $three)" yes
  not() { # WHAT SED: the file of the third app says something else now
    cp "$APPS/$three/docker-compose.yml" "$T/keep"; sed -i "$2" "$APPS/$three/docker-compose.yml"
    ! cmp -s "$T/keep" "$APPS/$three/docker-compose.yml" || { echo "FAIL  real: $1 was not changed"; bad=1; }
    is "real: another $1 in the file" "$(says faithful $three)" "$APART"; cp "$T/keep" "$APPS/$three/docker-compose.yml"
  }
  not command 's/sleep 600$/sleep 601/'; not "command as a list" 's/"300"/"301"/'; not entrypoint '/entrypoint: \["/s/"]/", "1"]/'
  not user 's/user: "1000"/user: "1001"/'; not "answer to privileged" 's/privileged: true/privileged: false/'
  not port 's/18301:80/18306:80/'; not "address of a port" 's/127.0.0.1:18302/18302/'; not "port of the host network" 's/18305:80/18306:80/'
  not "set of variables" 's/, C: [^,]*,/,/'
  is "real: and as it was" "$(says faithful $three)" yes
  docker network create tidyapps-extra >/dev/null; docker network connect tidyapps-extra $three-bridge-1
  is "real: a network somebody added to the bridge" "$(says faithful $three)" "$APART"
  docker network disconnect tidyapps-extra $three-bridge-1; is "real: and took away" "$(says faithful $three)" yes
  up="$(docker inspect $three-plain-1 | jq -r '.[0].GraphDriver.Data.UpperDir // empty')"
  if [ -z "$up" ]; then
    is "real: Docker does not tell where a container writes to" "$(data $three)" "why its data lies in the container itself;"
  else
    is "real: nothing in the container itself" "$(data $three)" ""
    printf 'SQLite format 3\0 and more' >"/proc/$(docker inspect -f '{{.State.Pid}}' $three-plain-1)/root/library"
    is "real: a database in the container itself" "$(data $three)" "why its data lies in the container itself;"
  fi
  is "real: an empty volume the image asks for" "$(data $two)" "2 copy /DATA/AppData/tidyapps two;"
  echo x >"$(docker inspect $two-zeta | jq -r '.[0].Mounts[] | select(.Type == "volume").Source')/x"
  is "real: and with a file in it" "$(data $two)" "why its data lies in a Docker volume;"
  at="$R/DATA/AppData/tidyapps one"
  mount -t tmpfs none "$at"; mkdir -p "$at/alpha"; is "real: a disk was mounted over the folder" "$(data $one)" "why $APART;"; umount "$at"
  mv "$at" "$at.old"; mkdir -p "$at/alpha"; is "real: the folder was deleted and made again" "$(data $one)" "why $APART;"
  rm -r "${at:?}"; mv "$at.old" "$at"; is "real: and it is back" "$(data $one)" "2 copy /DATA/AppData/tidyapps one;"
  docker volume create -o type=none -o o=bind -o device="$at" tidyapps-dev >/dev/null
  docker run -d --name tidyapps-other -v tidyapps-dev:/x tidyapps/thing:1.0.0 >/dev/null
  is "real: another container has the folder as a volume" "$(data $one)" "why another app uses one of its folders;"
  docker rm -f tidyapps-other >/dev/null; is "real: and it is gone" "$(data $one)" "2 copy /DATA/AppData/tidyapps one;"
  docker network connect tidyapps-extra tidyapps-one-zeta
  is "real: a network somebody added by hand" "$(says faithful $one)" "$APART"
  docker network disconnect tidyapps-extra tidyapps-one-zeta; is "real: and took away" "$(says faithful $one)" yes
  sed -i 's/ID: .*/ID: other/' "$APPS/$one/docker-compose.yml"; is "real: the file was changed since" "$(says faithful $one)" "$APART"
  sed -i 's/ID: .*/ID: $AppID/' "$APPS/$one/docker-compose.yml"; is "real: and changed back" "$(says faithful $one)" yes
  sed -i 's/"600"\]$/"600", "$NOBODY"]/' "$APPS/$one/docker-compose.yml"; is "real: a variable without a value" "$(says faithful $one)" "$APART"
  docker stop -t 0 tidyapps-one-zeta >/dev/null; is "real: a part is stopped" "$(says runs $one)" "it is switched off"
fi
exit $bad
