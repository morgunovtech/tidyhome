#!/bin/bash
# What an app of ZimaOS is, for its updates: which of its images move together, whether it runs as its files say, and which
# folders must be copied so that the way back is whole. It only reads; the updates themselves are not here.
# Read by src/tidy after src/tidyhome and src/tidy-clean.sh: PROC, plain, ROOT, APPS, LOCK, dock, described and mounts are theirs.
# "floating" is of src/tidy-registry.sh.
#
# APP is always the name of a folder in $APPS. One rule for all of it: what cannot be told is a no.
# A no has a reason, a plain sentence without a name, a path or an address, and without a full stop:
#   runs, faithful, read_spec, lies, looked   return 1 and set WHY. Not to be called in a subshell, or WHY is lost there
#   spec, main_of, movers, data_of            print what they are asked for. If they return 1, they print only
#                                             "why<TAB>sentence":  list="$(data_of "$app")" || WHY="${list#*$'\t'}"
#
# What an app is made of holds passwords. It is kept in $DESK, a folder in memory only root can open, and is printed by
# "spec" alone: never put that into a journal or into the arguments of a program. clear_desk takes the folder away; it is
# for the beginning of a night, so that nothing old is believed, and for its end.
# In what Compose prints every $ is doubled, for Compose reads it again: "said" in jq gives the value itself.
# On ZimaOS find is the one of BusyBox, and jq may be built without regular expressions.
#
# data_of prints a line for each folder or file of the app that matters, "number<TAB>copy|out<TAB>path". The number is its place
# among the folders in the spec, the path the real one ("lies" leads from a path in the spec to it).
#   copy   must be copied for a way back. One that lies in another goes with it and has no line of its own
#   out    belongs to the app and was left out on purpose: it is large or shared, and no database was found in it. The new version
#          must not be tried with it, and what it changes there does not come back
# A folder without a line that lies in no "copy" either is none of its data: it can only read it, or it is of the running system.
# What the search cannot know: it finds databases. Settings in plain files (JSON, YAML) that an app keeps in the container itself,
# in no folder of the disk, are not noticed, and they are gone when the container is made anew.
# shellcheck disable=SC2016  # $ in single quotes: variables of jq and of the shell that find starts
LARGE="${TIDYHOME_LARGE:-$((5000000000 / 1024))}"   # KB: a folder outside /DATA/AppData up to this size is copied
LOOK="${TIDYHOME_LOOK:-120}"                        # seconds to look through one folder. Both: other values only for a test
DESK="" SPEC="" REAL=""

cannot() { printf 'why\t%s\n' "$1"; return 1; }   # SENTENCE: the no of a function that prints
APART="its settings on the disk are not those it runs with"

# --- the app as Compose reads it
desk() { # DESK: where the specs of this night lie. One fixed name: whoever works here holds the lock, so nobody else does
  DESK="${LOCK:?}-apps"
  [ -d "$DESK" ] || mkdir -m 700 "$DESK" 2>/dev/null || return 1
  [ ! -L "$DESK" ] && [ -O "$DESK" ] && { [ -d "$DESK/docker" ] || mkdir -m 700 "$DESK/docker" 2>/dev/null; }
}
clear_desk() { rm -rf "${LOCK:?}-apps"; }
compose() { # SECONDS APP ARGUMENTS…: the one way Compose is called for an app, to read it and to start it. What it says on stderr is the caller's
  # Nothing of our own environment gets in, or a $HOME in the file would become ours. "-f": no compose.yaml or
  # docker-compose.override.yml beside it is read. DOCKER_CONFIG: the home folder of root is read-only on ZimaOS.
  local docker
  docker="$(type -P docker)" && desk || return 1
  ( cd "$APPS/$2" 2>/dev/null && exec timeout "$1" env -i AppID="$2" DOCKER_CONFIG="$DESK/docker" \
      "$docker" compose -f "$APPS/$2/docker-compose.yml" "${@:3}" </dev/null )
}
named() { local LC_ALL=C; [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; }
read_spec() { # APP -> SPEC, the file with its compose as JSON. Read once, and again only when a file of the app has changed
  local dir="$APPS/$1" is
  SPEC="" WHY="its docker-compose.yml cannot be read"
  named "$1" && [ -d "$dir" ] && [ ! -L "$dir" ] && [ -f "$dir/docker-compose.yml" ] && [ ! -L "$dir/docker-compose.yml" ] && desk || return 1
  is="$(stat -c '%i %s %y %z' "$dir/docker-compose.yml")" && is+=" and $(stat -c '%i %s %y %z' "$dir/.env" 2>/dev/null)"
  # What the files were is written last, so half an answer never counts as one.
  [ "$(cat "$DESK/$1.is" 2>/dev/null)" = "$is" ] || (
    umask 077
    : >"$DESK/$1.is" && compose 60 "$1" config --format json >"$DESK/$1.json" 2>"$DESK/$1.said" &&
      jq -e '(.name | type) == "string" and (.services | type) == "object" and (.services | length) > 0' "$DESK/$1.json" >/dev/null 2>&1 &&
      printf '%s\n' "$is" >"$DESK/$1.is"
  ) || return 1
  SPEC="$DESK/$1.json" WHY=""
}
spec() { read_spec "$1" || { cannot "$WHY"; return; }; cat "$SPEC"; }
apps() { # the names of all apps that Compose can read; 1: the folder of the apps is not there
  local dir
  ls -A "$APPS" >/dev/null 2>&1 || return 1
  for dir in "$APPS"/*/; do
    dir="${dir%/}"
    ! read_spec "${dir##*/}" || echo "${dir##*/}"
  done
}

# Words of jq for what follows. "image": an address in its parts, so that two ways to write the same one are equal.
# The images Docker Hub calls its own come from many hands: there each name is a publisher ("by") of its own.
WORDS='def said: split("$$") | join("$");
  def clean: "/" + (split("/") | map(select(. != "" and . != ".")) | join("/"));
  def labelled(n): (.Config.Labels // {})["com.docker.compose." + n];
  def image: split("@") as $a | ($a[0] | split("/")) as $p
    | (if ($p | length) > 1 and ($p[0] | (contains(".") or contains(":") or . == "localhost")) then $p else ["docker.io"] + $p end)
    | (if .[0] == "index.docker.io" or .[0] == "registry-1.docker.io" or .[0] == "registry.hub.docker.com" then .[0] = "docker.io" else . end)
    | (if .[0] == "docker.io" and length == 2 then [.[0], "library", .[1]] else . end)
    | (.[-1] | split(":")) as $l
    | {repo: (.[:-1] + [$l[0]] | join("/")), tag: ($l[1] // (if $a[1] then "" else "latest" end)), digest: ($a[1] // "")}
    | .by = (.repo | split("/") | if .[0] == "docker.io" and .[1] == "library" then join("/") else .[:2] | join("/") end);'

main_of() { # APP -> its main service
  local first
  read_spec "$1" || { cannot "$WHY"; return; }
  # Compose sorts the services in its JSON, so the first one is looked for in the file itself.
  first="$(awk '{ sub(/\r$/, "") }
    /^[ \t]*(#.*)?$/ { next }
    on { if ($0 ~ /^ /) { sub(/^ +/, ""); sub(/[ \t]*:([ \t].*)?$/, ""); gsub(/^["\047]|["\047]$/, ""); print }; exit }
    /^services:[ \t]*(#.*)?$/ { on = 1 }' "$APPS/$1/docker-compose.yml" 2>/dev/null)"
  jq -er --arg first "$first" '.services as $s | (.["x-casaos"] | if type == "object" then .main else null end) as $m
    | if ($m | type) == "string" and ($s | has($m)) then $m elif $s | has($first) then $first
      elif ($s | length) == 1 then $s | keys[0] else empty end' "$SPEC" 2>/dev/null || cannot "which of its services is the main one cannot be told"
}
movers() { # APP -> the services whose image moves, the main one first: those of its publisher with its version
  local main tag same=0 list
  main="$(main_of "$1")" || { printf '%s\n' "$main"; return 1; }
  read_spec "$1" || { cannot "$WHY"; return; }
  tag="$(jq -er --arg m "$main" "$WORDS"' .services[$m] | if (.image | type) == "string" and .image != "" and .build == null
    then .image | said | image | if .digest != "" then "@" else .tag end else error("no image") end' "$SPEC" 2>/dev/null)" ||
    { cannot "its image was built here and is in no registry"; return; }
  [ "$tag" != @ ] || { cannot "its image is pinned by digest"; return; }
  # A tag that is fetched anew says no version, so an equal one proves nothing: only the very same image goes along.
  ! floating "$tag" || same=1
  list="$(jq -r --arg m "$main" --argjson same "$same" "$WORDS"' .services as $s | ($s[$m].image | said | image) as $i
    | [$s | to_entries[] | select((.value.image | type) == "string") | {key, own: .value.image | said, is: .value.image | said | image}
      | .other = (.is.by == $i.by and (.is.tag | startswith($i.tag + "-")))
      | select(.other or (.is.tag == $i.tag and (if $same == 1 then .is.repo == $i.repo else .is.by == $i.by end)))]
    | sort_by(.key != $m)[] | .key + "\t" + (if .other then "-" elif .is.digest != "" then "@" else .own end)' "$SPEC" 2>/dev/null)" && [ -n "$list" ] ||
    { cannot "its images cannot be told"; return; }
  # An update changes these very words in the file, so they must stand there, and not come from a variable or another file.
  awk -F '\t' 'FNR == NR { if ($0 ~ /^[ \t]*image:/) { sub(/\r$/, ""); sub(/^[ \t]*image:[ \t]*/, ""); sub(/[ \t]+#.*$/, ""); sub(/[ \t]+$/, "")
      gsub(/^["\047]|["\047]$/, ""); there[$0] }; next }
    $2 == "-" { rc = 5; exit }   # "v2.4.1-cuda" beside "v2.4.1": the two belong together, and only one of them would move
    $2 == "@" { rc = 3; exit }
    !($2 in there) { rc = 4; exit }
    END { exit rc }' "$APPS/$1/docker-compose.yml" <(printf '%s\n' "$list") 2>/dev/null
  case $? in
    0) cut -f1 <<<"$list" ;;
    3) cannot "its image is pinned by digest" ;;
    5) cannot "its parts carry different versions" ;;
    *) cannot "its image is not written out in docker-compose.yml" ;;
  esac
}

# --- the app as it runs
own_boxes() { # APP, after read_spec -> its containers in JSON, those too that only bear its name
  local all
  all="$(described container)" && jq -c --arg dir "$APPS/$1" --slurpfile s "$SPEC" "$WORDS"'
    [.[] | select(labelled("project.working_dir") == $dir or labelled("project") == $s[0].name)]' <<<"$all" 2>/dev/null
}
holds() { # SENTENCE PROGRAM CONTAINERS APP: is it so of the containers ($mine), with the spec in $s? 1: no, and WHY is the sentence
  jq -e --arg dir "$APPS/$4" --slurpfile s "$SPEC" "$WORDS"' $s[0] as $s | . as $mine | '"$2" <<<"$3" >/dev/null 2>&1 && return
  WHY="$1"; return 1
}
runs() { # APP: every container of it is there and runs. An update must not start what a person stopped
  local mine
  read_spec "$1" || return 1
  mine="$(own_boxes "$1")" || { WHY="Docker does not answer"; return 1; }
  holds "it is switched off" 'all($s.services | keys[]; . as $n | any($mine[]; labelled("service") == $n)) and all($mine[]; .State.Status == "running")' "$mine" "$1"
}
made_of() { # CONTAINERS -> the same, each with the settings of the image it was made from as .Made. 1: one of the images is gone
  local ids images
  mapfile -t ids < <(jq -r '.[].Image // "-"' <<<"$1" 2>/dev/null)
  images="$(dock 60 image inspect "${ids[@]}")" && jq -ces 'if (.[0] | length) == (.[1] | length)
    then .[1] as $i | .[0] | to_entries | map(.value + {Made: ($i[.key].Config // {})}) else error("another number") end' <<<"$1$images" 2>/dev/null
}
# Is one container as the file says? $v is its service there. Compose writes a command and an entrypoint as a list, whatever the
# file has; an empty command means the one of the image. A variable without a value is one the container must not have.
# Ports: a random one or a range does not say which port is the right one, so it is passed over.
SAME='def pair: if .value == null then .key else .key + "=" + (.value | said) end;
  def anywhere: if . == null or . == "0.0.0.0" then "" else . end;
  def known: (.published // "" | tostring) as $p | $p != "" and $p != "0" and ($p | contains("-") | not);
  def port: "\(.target)/\(.protocol // "tcp")";
  def same_env($v): (.Config.Env // []) as $has | (.Made.Env // []) as $made | [$v.environment // {} | to_entries[]] as $file
    | all($file[]; . as $e | if $e.value == null then any($has[]; startswith($e.key + "=")) | not else any($has[]; . == ($e | pair)) end)
      and all($has[]; . as $x | $x == "OPENAI_API_KEY=sk-xxxxxx" or any($file[]; pair == $x) or any($made[]; . == $x));
  def same_ports($v): [$v.ports[]? | select(known | not) | port] as $open
    | ([$v.ports[]? | [port, (.host_ip | anywhere), "\(.published)"] | select(.[0] as $p | any($open[]; . == $p) | not)] | unique)
      == ([.HostConfig.PortBindings // {} | to_entries[] | .key as $p | select(any($open[]; . == $p) | not) | .value[]? | [$p, (.HostIp | anywhere), .HostPort // ""]] | unique);
  def same_start($v): (($v.command // []) == [] or (.Config.Cmd // []) == ($v.command | map(said)))
    and ($v.entrypoint == null or (.Config.Entrypoint // []) == ($v.entrypoint | map(said)))
    and (($v.user // "") == "" or .Config.User == ($v.user | said)) and (.HostConfig.Privileged == true) == ($v.privileged == true);
  def same_folders($v): ([.Mounts[]? | select(.Type == "bind") | [(.Source | clean), (.Destination | clean), .RW]] | unique)
    == ([$v.volumes[]? | select(.type == "bind") | [(.source | said | clean), (.target | said | clean), (.read_only != true)]] | unique);
  def same_networks($v; $s): .HostConfig.NetworkMode as $has | (.NetworkSettings.Networks // {} | keys) as $in | ($v.network_mode // "") as $m
    | if $m == "" then ([$v.networks // {"default": null} | keys[] | ($s.networks[.].name // ($s.name + "_" + .)) | said] | unique) as $nets
        | any($nets[]; . == $has) and $in == $nets
      elif $m | startswith("service:") or startswith("container:") then $has | startswith("container:")
      else ($has == $m or ($m == "bridge" and $has == "default")) and $in == [if $m == "default" then "bridge" else $m end] end;'
faithful() { # APP: what runs is what the files say. Else to make it anew would change more than the version
  local mine
  read_spec "$1" || return 1
  # A variable without a value is empty for us; whoever started the app may have had one.
  ! grep -q 'variable is not set' "$DESK/$1.said" || { WHY="$APART"; return 1; }
  mine="$(own_boxes "$1")" || { WHY="Docker does not answer"; return 1; }
  mine="$(made_of "$mine")" || { WHY="$APART"; return 1; }
  # A variable that is neither in the file nor in the image came from whoever started the app, and would be lost. The one
  # exception is a placeholder the panel of ZimaOS gives to every app. Not compared: the hash Compose writes on a container,
  # for the panel computes another one.
  holds "$APART" "$SAME"' ($mine | length) == ($s.services | length) and all($s.services | to_entries[]; .value as $v | .key as $n
    | [$mine[] | select(labelled("service") == $n)] | length == 1 and (.[0]
      | labelled("project") == $s.name and labelled("project.working_dir") == $dir and labelled("project.config_files") == $dir + "/docker-compose.yml"
      and (.Config.Image | image) == ($v.image | said | image)
      and same_env($v) and same_ports($v) and same_start($v) and same_folders($v) and same_networks($v; $s)))' "$mine" "$1"
}

# --- the seven apps with a check of their own, known by their image: the folder of one installed by hand has any name
own_kind() { # APP -> which of them it is; nothing if it is none
  local main
  main="$(main_of "$1")" && read_spec "$1" || return 0
  case "$(jq -r --arg m "$main" "$WORDS"' .services[$m].image // "" | said | image | .repo' "$SPEC" 2>/dev/null)" in
    docker.io/adguard/adguardhome) echo adguard ;;
    docker.io/tailscale/tailscale) echo tailscale ;;
    docker.io/jellyfin/jellyfin) echo jellyfin ;;
    docker.io/syncthing/syncthing) echo syncthing ;;
    docker.io/crocodilestick/calibre-web-automated) echo calibre ;;
    docker.io/rommapp/romm) echo romm ;;
    ghcr.io/home-assistant/home-assistant) echo homeassistant ;;
  esac
}
own_data() { # KIND -> the folders, as the app sees them, that a new version may rewrite: settings and databases, not films or games
  case "$1" in
    adguard) echo "/opt/adguardhome/conf /opt/adguardhome/work" ;;
    tailscale) echo "/var/lib/tailscale" ;;
    jellyfin|homeassistant) echo "/config" ;;
    syncthing) echo "/var/syncthing/config" ;;
    calibre) echo "/config /calibre-library" ;;
    romm) echo "/romm/assets /romm/config /redis-data /var/lib/mysql" ;;
  esac
}

# --- the data
inside() { [[ "$1/" = "${2%/}/"* ]]; }   # PATH FOLDER: is it the folder itself or something in it
lies() { # PATH, after "mounts" -> REAL, where on a disk it really is. 1: that is no plain place on a disk, and WHY says what is wrong
  local top base disk at
  case "$1/" in
    "$ROOT/DATA/"*) top="$ROOT/DATA" ;;
    "$ROOT/media/"?*) top="${1#"$ROOT/media/"}"; top="$ROOT/media/${top%%/*}" ;;
    *) WHY="it writes into the system itself"; return 1 ;;
  esac
  REAL="$(realpath -e -- "$1" 2>/dev/null)" && base="$(realpath -e -- "$top" 2>/dev/null)" || { WHY="one of its folders is missing"; return 1; }
  # The name of a disk may be a link, /media/ZimaOS-HD is one to /DATA. Below it nothing may be.
  disk="${base#"$ROOT"}"
  [ "$REAL" = "$base${1#"$top"}" ] && { [ "$disk" = /DATA ] || [[ "$disk" = /media/* && "${disk#/media/}" != */* ]]; } ||
    { WHY="one of its folders is a link or lies behind one"; return 1; }
  at="${REAL#"$ROOT"}"
  case "$at" in "$disk"|/DATA/AppData) WHY="a whole disk is open to it"; return 1 ;; esac
  # Where a disk is not plugged in, its folder is an empty one of the system.
  [ "$disk" = /DATA ] || [ -n "${DEVICE[$disk]:-}" ] || { WHY="one of its disks is not there"; return 1; }
  for base in ${PLACES[@]+"${PLACES[@]}"}; do
    [ "$base" != "$disk" ] && inside "$base" "$disk" || continue
    ! inside "$at" "$base" && ! inside "$base" "$at" || { WHY="something else is mounted in one of its folders"; return 1; }
  done
}

# What find starts for a heap of files: is one of them a SQLite database, whatever its name? Without a file: one was found by its name.
# A file that went away meanwhile is none; one that is there and cannot be read could be one.
PEEK='set -o pipefail
  if [ $# = 0 ]; then n=1 rc=0; else
    n="$(head -qc 16 -- "$@" 2>/dev/null | { tr "\0" "\n" | grep -cF "SQLite format 3" || :; })"; rc=$?; fi
  [ "$n" = 0 ] || { echo found; kill "$PPID"; exit; }
  [ $rc = 0 ] || for f; do [ ! -e "$f" ] || head -c 16 -- "$f" >/dev/null 2>&1 || { echo unread; exit; }; done'
looked() { # PATH SECONDS [FOLDER…]: it was looked through, but for these folders in it, and no database lies there.
  # 1: one does, or that is not known, and WHY says it
  local out rc top="$1" long="$2" but=()
  WHY="a database lies in a large folder outside /DATA/AppData"
  [ "$long" -gt 0 ] || return 1
  shift 2
  while [ $# != 0 ]; do but+=(-path "$top/$1" -prune -o); shift; done
  # By name: PostgreSQL, MariaDB, MongoDB, Redis, LMDB, LevelDB and RocksDB (MANIFEST), bbolt, H2 (*.mv.db) and whatever calls itself
  # *.db, but for the small pictures of Windows. A device in the layer of a container marks a file that was deleted there.
  # Not -xdev: nothing is mounted in there, and a subvolume of btrfs would be passed over.
  out="$(LC_ALL=C timeout -k 5 "$long" find "$top" ${but[@]+"${but[@]}"} -type c -o \( -name PG_VERSION -o -name ibdata1 -o -name WiredTiger -o -name '*.wt' \
    -o -name dump.rdb -o -name appendonly.aof -o -name appendonlydir -o -name data.mdb -o -name 'MANIFEST-[0-9]*' -o -name '*.bolt' \
    -o -iname '*.db' ! -iname thumbs.db ! -iname ehthumbs.db \) -exec bash -c "$PEEK" _ \; -o -type f -size +15c -exec bash -c "$PEEK" _ {} + 2>/dev/null)"; rc=$?
  [ $rc = 0 ] && [ -z "$out" ] && WHY=""
}
nothing() { # FOLDER FIND-TEST…: it was looked through, and nothing in it is of that kind
  local out
  out="$(set -o pipefail; cd "$1" 2>/dev/null && LC_ALL=C timeout -k 5 "$LOOK" find . "${@:2}" 2>/dev/null | head -c 1)" && [ -z "$out" ]
}
to_spare() { # MOVES NAME FOLDER: a volume that need not be copied. One the image asked for and nobody named, with no file in it (it only
  # holds the places where folders of the disk are mounted), or the memory of a Redis that is not made anew and so keeps it.
  [[ "$2" =~ ^[0-9a-f]{64}$ ]] || return 1
  nothing "$3" -type f && return
  [ "$1" = 0 ] && nothing "$3" -type f ! -path ./dump.rdb ! -path './temp-*.rdb' ! -path './appendonly.aof*' ! -path './appendonlydir/*'
}
same_place() { # PATH PID TARGET: the container sees at TARGET the very thing that lies at PATH now. It does not when a disk was mounted
  # over the folder after the start, or the folder was deleted and made again: then PATH is not what the app writes to.
  local here there
  here="$(stat -Lc %d:%i -- "$1" 2>/dev/null)" && there="$(stat -Lc %d:%i -- "$PROC/$2/root$3" 2>/dev/null)" && [ "$here" = "$there" ]
}
window() { # PATH: does it hold the folders of all apps? Who mounts that sees everything, as a file manager does, and shares nothing with us
  case "${1#"$ROOT"}" in ''|/|/DATA|/DATA/AppData) ;; *) return 1 ;; esac
}
kilobytes() { # PATH -> SIZE; nothing if there was not time enough. 1: it cannot be measured. An error makes the number too small, never too large
  local rc
  SIZE="$(set -o pipefail; timeout -k 5 "$LOOK" du -sk -- "$1" 2>/dev/null | cut -f1)"; rc=$?
  case $rc in 124|137) SIZE=""; return 0 ;; esac
  [[ "$SIZE" =~ ^[0-9]{1,15}$ ]] && { [ $rc = 0 ] || [ "$SIZE" -gt "$LARGE" ]; }
}

# For the shell, a line each: "why<TAB>sentence" and nothing else, or
#   bind    number, rw|ro, service, process, target, source    each folder of the app
#   volume  service, name, folder                              each volume of its containers: only the images ask for them
#   layer   service, folder                                    where a container keeps what it writes into itself; "-": not known
#   other   source      theirs  name                           folders and volumes other containers may write to
MOUNTS=' def unclean: explode | any(.[]; . < 32 or . == 127);
  def cut: explode | (map(. < 32) | index(true)) as $i | (if $i then .[:$i] else . end) | implode;
  $s[0] as $s | . as $all | [.[] | select(labelled("project.working_dir") == $dir)] as $mine
  | [$s.services | to_entries[] | .key as $n | .value.volumes[]? | .of = $n] as $v
  | [$v[] | select(.type == "bind") | {of, from: (.source | said), to: (.target | said), mode: (if .read_only == true then "ro" else "rw" end)}] as $binds
  | [$mine[] | labelled("service") as $n | .Mounts[]? | .of = $n] as $has
  | if any($s.services[]; (.network_mode // "") | startswith("service:") or startswith("container:")) then "why\tit lives in the network of another container"
    elif any($all[]; (.HostConfig.NetworkMode // "") as $m | any($mine[]; $m == "container:" + .Id or $m == "container:" + (.Name // "/")[1:]))
      then "why\tanother container lives in its network"
    elif any($s.services | keys[]; . as $n | any($mine[]; labelled("service") == $n and (.State.Pid // 0) > 0) | not) then "why\tit is switched off"
    elif any($v[]; .type == "volume" or .type == "cluster") or any($has[]; .Type == "cluster" or (.Type == "volume" and .Driver != "local"))
      then "why\tits data lies in a Docker volume"
    elif any($v[], $has[]; (.type // .Type) as $t | $t != "bind" and $t != "tmpfs" and $t != "volume") then "why\tone of its folders is of a kind that cannot be copied"
    elif any($binds[]; .from, .to | unclean) then "why\tthere is a tab or a line break in the path of one of its folders"
    elif any($binds[]; .from | (startswith("/") | not) or any(split("/")[]; . == "..")) then "why\tthe path of one of its folders is not a plain one"
    elif any($has[] | select(.Type == "bind"); . as $m | any($binds[]; .of == $m.of and (.to | clean) == ($m.Destination | clean)) | not)
      then "why\t" + $apart
    else ($binds | to_entries[] | .value.of as $n | first($mine[] | select(labelled("service") == $n)).State.Pid as $pid
        | "bind\t\(.key + 1)\t\(.value.mode)\t\($n)\t\($pid)\t\(.value.to | clean)\t\(.value.from | clean)"),
      ($has[] | select(.Type == "volume") | "volume\t\(.of)\t\(.Name // "-")\t\(.Source // "-" | cut)"),
      ($mine[] | "layer\t\(labelled("service"))\t\(.GraphDriver.Data.UpperDir // "-" | cut)"),
      ($all[] | select(labelled("project.working_dir") != $dir) | .Mounts[]? | select(.RW != false)
        | if .Type == "bind" then "other\t" + (.Source | cut | clean) elif .Type == "volume" then "theirs\t" + .Name else empty end) end'

data_of() { # APP -> "number<TAB>copy|out<TAB>path", see the head of this file
  local all list moving kind a b c d e f i j n t mode from begun shared SIZE
  local -a nums=() modes=() of=() pids=() tos=() froms=() others=() wraps=() volumes=() got=() paths=() out=() where=()
  local -A layer=() keeps=()
  all="$(described container)" || { cannot "Docker does not answer"; return; }
  read_spec "$1" || { cannot "$WHY"; return; }
  list="$(jq -r --arg dir "$APPS/$1" --arg apart "$APART" --slurpfile s "$SPEC" "$WORDS$MOUNTS" <<<"$all" 2>/dev/null)" && mounts ||
    { cannot "its folders cannot be told"; return; }
  while IFS=$'\t' read -r kind a b c d e f; do
    case "$kind" in
      why) cannot "$a"; return ;;
      bind) nums+=("$a") modes+=("$b") of+=("$c") pids+=("$d") tos+=("$e") froms+=("$f") ;;
      volume) volumes+=("$a"$'\t'"$b"$'\t'"$c") ;;
      layer) layer[$a]="$b" ;;
      other) others+=("$a") ;;
      theirs) wraps+=("$a") ;;
    esac
  done <<<"$list"
  moving="$(movers "$1")" || { printf '%s\n' "$moving"; return 1; }
  for t in ${volumes[@]+"${volumes[@]}"}; do
    IFS=$'\t' read -r a b c <<<"$t"
    n=0; [[ $'\n'"$moving"$'\n' != *$'\n'"$a"$'\n'* ]] || n=1
    to_spare $n "$b" "$c" || { cannot "its data lies in a Docker volume"; return; }
  done
  if [ "${#wraps[@]}" != 0 ]; then   # a volume may be nothing but another name for a folder
    list="$(dock 60 volume inspect "${wraps[@]}")" &&
      list="$(jq -r '.[].Options.device // empty | select(startswith("/") and (explode | all(.[]; . > 31)))' <<<"$list" 2>/dev/null)" ||
      { if [ -n "${2:-}" ]; then cannot "its folders cannot be told"; else data_of "$1" again; fi; return; }   # one may have gone away meanwhile
    [ -z "$list" ] || { mapfile -t wraps <<<"$list"; others+=("${wraps[@]}"); }
  fi
  if [ "${#others[@]}" != 0 ]; then
    n="${#others[@]}"
    mapfile -d '' -t others < <(realpath -mz -- "${others[@]}" 2>/dev/null)
    [ "${#others[@]}" = "$n" ] || { cannot "its folders cannot be told"; return; }
  fi
  for i in "${!froms[@]}"; do
    from="${froms[i]}" mode="${modes[i]}" where[i]=""
    # Of the running system, never data: the socket of Docker above all.
    for t in /dev /proc /sys /run /var/run; do ! inside "$from" "$ROOT$t" || continue 2; done
    [ ! -S "$from" ] && [ ! -b "$from" ] && [ ! -c "$from" ] || continue
    [ -d "$from" ] || [ -f "$from" ] || { cannot "one of its folders is missing"; return; }
    # The time zone: many files forget to say that it is only read.
    case "${from#"$ROOT"}" in /etc/localtime|/etc/timezone|/etc/TZ) continue ;; esac
    if [ "$mode" = ro ]; then   # what it can only read is copied from /DATA/AppData alone: the new version is tried with it
      t="$(realpath -e -- "$from" 2>/dev/null)" || { cannot "one of its folders is missing"; return; }
      inside "$t" "$ROOT/DATA/AppData" && [ "$t" != "$ROOT/DATA/AppData" ] || continue
    fi
    lies "$from" || { cannot "$WHY"; return; }
    same_place "$from" "${pids[i]}" "${tos[i]}" || { cannot "$APART"; return; }
    where[i]="$REAL" shared=0
    for t in ${others[@]+"${others[@]}"}; do
      inside "$t" "$REAL" || inside "$REAL" "$t" || continue
      # Outside AppData, whoever sees the whole disk may well be writing into this very folder.
      ! inside "$REAL" "$ROOT/DATA/AppData" || ! window "$t" || continue
      shared=1; break
    done
    if inside "$REAL" "$ROOT/DATA/AppData"; then
      [ $shared = 0 ] || { cannot "another app uses one of its folders"; return; }
    else
      begun=$SECONDS SIZE=""
      # Shared: whatever its size, it is nobody's to roll back.
      [ $shared = 1 ] || kilobytes "$REAL" || { cannot "one of its folders cannot be measured"; return; }
      if [ -z "$SIZE" ] || [ "$SIZE" -gt "$LARGE" ]; then
        [ $shared = 0 ] && t="a large folder outside /DATA/AppData" || t="a folder that another app uses too"
        looked "$REAL" $((LOOK - SECONDS + begun)) || { cannot "a database lies in $t"; return; }
        # An app in PHP writes its new program over the old one there, and the old image does not start on that.
        [ ! -d "$REAL" ] || nothing "$REAL" -maxdepth 2 -type f -iname '*.php' || { cannot "its program lies in $t"; return; }
        out+=("${nums[i]}"$'\t'"out"$'\t'"$REAL"); continue
      fi
    fi
    got+=("${nums[i]}") paths+=("$REAL")
  done
  # The seven apps: what a new version may rewrite must be in the copy, wherever it lies. What counts is the folder mounted nearest to it.
  for t in $(own_data "$(own_kind "$1")"); do
    e="" n=0
    for i in "${!tos[@]}"; do ! inside "$t" "${tos[i]}" || [ "${#tos[i]}" -le "${#e}" ] || e="${tos[i]}"; done
    for i in "${!tos[@]}"; do
      [ -n "$e" ] && [ "${tos[i]}" = "$e" ] || continue
      n=0
      for from in ${paths[@]+"${paths[@]}"}; do [ -z "${where[i]}" ] || ! inside "${where[i]}" "$from" || n=1; done
      [ $n = 1 ] || break
    done
    [ $n = 1 ] || { cannot "the folder with its own data is not among those that can be copied"; return; }
  done
  # Who has no folder in the copy to write to may keep its database in the container itself, and that one goes away with the old
  # version. Who has one keeps its data there; what lies in its container are caches. What does not move is not made anew.
  for i in "${!where[@]}"; do
    [ "${modes[i]}" = rw ] && [ -d "${where[i]}" ] || continue
    for from in ${paths[@]+"${paths[@]}"}; do ! inside "${where[i]}" "$from" || keeps[${of[i]}]=1; done
  done
  while read -r t; do
    [ -z "${keeps[$t]:-}" ] || continue
    [ -d "${layer[$t]:--}" ] && looked "${layer[$t]}" "$LOOK" tmp var/tmp run var/run var/cache || { cannot "its data lies in the container itself"; return; }
  done <<<"$moving"
  {
    [ "${#out[@]}" = 0 ] || printf '%s\n' "${out[@]}"
    for i in "${!paths[@]}"; do   # one inside another goes with it; of two equal ones the first stays
      for j in "${!paths[@]}"; do
        [ "$i" != "$j" ] && inside "${paths[i]}" "${paths[j]}" || continue
        [ "${paths[i]}" = "${paths[j]}" ] && [ "$i" -lt "$j" ] || continue 2
      done
      printf '%s\tcopy\t%s\n' "${got[i]}" "${paths[i]}"
    done
  } | LC_ALL=C sort -n
}
