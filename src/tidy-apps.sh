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
      | select(if $same == 1 then .is.repo == $i.repo else .is.by == $i.by end) | select(.is.tag == $i.tag)]
    | sort_by(.key != $m)[] | .key + "\t" + (if .is.digest != "" then "@" else .own end)' "$SPEC" 2>/dev/null)" && [ -n "$list" ] ||
    { cannot "its images cannot be told"; return; }
  # An update changes these very words in the file, so they must stand there, and not come from a variable or another file.
  awk -F '\t' 'FNR == NR { if ($0 ~ /^[ \t]*image:/) { sub(/\r$/, ""); sub(/^[ \t]*image:[ \t]*/, ""); sub(/[ \t]+#.*$/, ""); sub(/[ \t]+$/, "")
      gsub(/^["\047]|["\047]$/, ""); there[$0] }; next }
    $2 == "@" { rc = 3; exit }
    !($2 in there) { rc = 4; exit }
    END { exit rc }' "$APPS/$1/docker-compose.yml" <(printf '%s\n' "$list") 2>/dev/null
  case $? in
    0) cut -f1 <<<"$list" ;;
    3) cannot "its image is pinned by digest" ;;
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
faithful() { # APP: what runs is what the files say. Else to make it anew would change more than the version
  local mine
  read_spec "$1" || return 1
  # A variable without a value is empty for us; whoever started the app may have had one.
  ! grep -q 'variable is not set' "$DESK/$1.said" || { WHY="$APART"; return 1; }
  mine="$(own_boxes "$1")" || { WHY="Docker does not answer"; return 1; }
  # Not compared: the hash Compose writes on a container (the panel of ZimaOS computes another one), and a variable the
  # container has beyond the file: the panel gives every container the ones of its own settings.
  holds "$APART" '($mine | length) == ($s.services | length) and all($s.services | to_entries[]; .value as $v | .key as $n
    | [$mine[] | select(labelled("service") == $n)] | length == 1 and (.[0]
      | labelled("project") == $s.name and labelled("project.working_dir") == $dir and labelled("project.config_files") == $dir + "/docker-compose.yml"
      and (.Config.Image | image) == ($v.image | said | image)
      and ((.Config.Env // []) as $env | all($v.environment // {} | to_entries[]; .key as $k | .value as $e
        | if $e == null then any($env[]; startswith($k + "=")) | not else any($env[]; . == $k + "=" + ($e | said)) end))
      and ([.Mounts[]? | select(.Type == "bind") | [(.Source | clean), (.Destination | clean), .RW]] | unique)
        == ([$v.volumes[]? | select(.type == "bind") | [(.source | said | clean), (.target | said | clean), (.read_only != true)]] | unique)
      and (.HostConfig.NetworkMode as $has | ($v.network_mode // "") as $m
        | if $m == "" then ([$v.networks // {"default": null} | keys[] | ($s.networks[.].name // ($s.name + "_" + .)) | said] | unique) as $nets
            | any($nets[]; . == $has) and ((.NetworkSettings.Networks // {} | keys) == $nets)
          elif $m | startswith("service:") or startswith("container:") then $has | startswith("container:")
          else $has == $m or ($m == "bridge" and $has == "default") end)))' "$mine" "$1"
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
looked() { # PATH SECONDS: it was looked through, and no database lies there. 1: one does, or that is not known, and WHY says it
  local out rc
  WHY="a database lies in a large folder outside /DATA/AppData"
  [ "$2" -gt 0 ] || return 1
  # Not -xdev: nothing is mounted in there, and a subvolume of btrfs would be passed over.
  out="$(LC_ALL=C timeout -k 5 "$2" find "$1" \( -name PG_VERSION -o -name ibdata1 -o -name WiredTiger -o -name '*.wt' -o -name dump.rdb \
    -o -name appendonly.aof -o -name appendonlydir \) -exec bash -c "$PEEK" _ \; -o -type f -size +15c -exec bash -c "$PEEK" _ {} + 2>/dev/null)"; rc=$?
  [ $rc = 0 ] && [ -z "$out" ] && WHY=""
}

# For the shell, a line each: "why<TAB>sentence" and nothing else, or
# "bind<TAB>number<TAB>rw|ro<TAB>target<TAB>source" for each folder of the app and "other<TAB>source" for each of the others.
MOUNTS=' def unclean: explode | any(.[]; . < 32 or . == 127);
  def cut: explode | (map(. < 32) | index(true)) as $i | (if $i then .[:$i] else . end) | implode;
  $s[0] as $s | . as $all | [.[] | select(labelled("project.working_dir") == $dir)] as $mine
  | [$s.services[].volumes[]?] as $v
  | [$s.services | to_entries[] | .key as $n | .value.volumes[]? | select(.type == "bind") | [$n, (.target | said | clean)]] as $known
  | [$v[] | select(.type == "bind") | {from: (.source | said), to: (.target | said), mode: (if .read_only == true then "ro" else "rw" end)}] as $binds
  | if any($s.services[]; (.network_mode // "") | startswith("service:") or startswith("container:")) then "why\tit lives in the network of another container"
    elif any($all[]; (.HostConfig.NetworkMode // "") as $m | any($mine[]; $m == "container:" + .Id or $m == "container:" + (.Name // "/")[1:]))
      then "why\tanother container lives in its network"
    elif any($s.services | keys[]; . as $n | any($mine[]; labelled("service") == $n) | not) then "why\tit is switched off"
    elif any($v[], $mine[].Mounts[]?; (.type // .Type) as $t | $t == "volume" or $t == "cluster") then "why\tits data lies in a Docker volume"
    elif any($v[], $mine[].Mounts[]?; (.type // .Type) as $t | $t != "bind" and $t != "tmpfs") then "why\tone of its folders is of a kind that cannot be copied"
    elif any($binds[]; .from, .to | unclean) then "why\tthere is a tab or a line break in the path of one of its folders"
    elif any($binds[]; .from | (startswith("/") | not) or any(split("/")[]; . == "..")) then "why\tthe path of one of its folders is not a plain one"
    elif any($mine[]; labelled("service") as $n | .Mounts[]? | select(.Type == "bind") | [$n, (.Destination | clean)] as $m | any($known[]; . == $m) | not)
      then "why\t" + $apart
    else ($binds | to_entries[] | "bind\t\(.key + 1)\t\(.value.mode)\t\(.value.to | clean)\t\(.value.from | clean)"),
      ($all[] | select(labelled("project.working_dir") != $dir) | .Mounts[]? | select(.Type == "bind") | "other\t" + (.Source | cut | clean)) end'

data_of() { # APP -> "number<TAB>path", a folder or a file: all that must be copied for a way back. The number is its place among the
  # folders in the spec, the path the real one ("lies" leads from a path in the spec to it). A folder of the app that is not
  # among them, nor in one of them, was left out on purpose, and the new version must not be tried with it.
  local all list kind i j n mode to from begun size shared t
  local -a nums=() modes=() tos=() froms=() others=() got=() paths=() where=()
  all="$(described container)" || { cannot "Docker does not answer"; return; }
  read_spec "$1" || { cannot "$WHY"; return; }
  list="$(jq -r --arg dir "$APPS/$1" --arg apart "$APART" --slurpfile s "$SPEC" "$WORDS$MOUNTS" <<<"$all" 2>/dev/null)" && mounts ||
    { cannot "its folders cannot be told"; return; }
  while IFS=$'\t' read -r kind n mode to from; do
    case "$kind" in
      why) cannot "$n"; return ;;
      bind) nums+=("$n") modes+=("$mode") tos+=("$to") froms+=("$from") ;;
      other) others+=("$n") ;;
    esac
  done <<<"$list"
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
    if [ "$mode" = ro ]; then   # what it can only read is copied from /DATA/AppData alone: the new version is tried with it
      t="$(realpath -e -- "$from" 2>/dev/null)" || { cannot "one of its folders is missing"; return; }
      inside "$t" "$ROOT/DATA/AppData" && [ "$t" != "$ROOT/DATA/AppData" ] || continue
    fi
    lies "$from" || { cannot "$WHY"; return; }
    where[i]="$REAL" shared=0
    for t in ${others[@]+"${others[@]}"}; do
      ! inside "$t" "$REAL" && ! inside "$REAL" "$t" || { shared=1; break; }
    done
    if inside "$REAL" "$ROOT/DATA/AppData"; then
      [ $shared = 0 ] || { cannot "another app uses one of its folders"; return; }
    else
      begun=$SECONDS size=""
      # Shared: whatever its size, it is nobody's to roll back.
      if [ $shared = 0 ]; then
        size="$(timeout -k 5 "$LOOK" du -sk -- "$REAL" 2>/dev/null | cut -f1)"
        [[ "$size" =~ ^[0-9]{1,15}$ ]] || size=$((LARGE + 1))
      fi
      if [ $shared = 1 ] || [ "$size" -gt "$LARGE" ]; then
        looked "$REAL" $((LOOK - SECONDS + begun)) && continue
        [ $shared = 0 ] || WHY="a database lies in a folder that another app uses too"
        cannot "$WHY"; return
      fi
    fi
    got+=("${nums[i]}") paths+=("$REAL")
  done
  # The seven apps: what a new version may rewrite must be in the copy, wherever it lies.
  for t in $(own_data "$(own_kind "$1")"); do
    n=0
    for i in "${!tos[@]}"; do
      [ "${tos[i]}" = "$t" ] || continue
      n=0
      for from in ${paths[@]+"${paths[@]}"}; do [ -z "${where[i]}" ] || ! inside "${where[i]}" "$from" || n=1; done
      [ $n = 1 ] || break
    done
    [ $n = 1 ] || { cannot "the folder with its own data is not among those that can be copied"; return; }
  done
  for i in "${!paths[@]}"; do   # one inside another goes with it; of two equal ones the first stays
    for j in "${!paths[@]}"; do
      [ "$i" != "$j" ] && inside "${paths[i]}" "${paths[j]}" || continue
      [ "${paths[i]}" = "${paths[j]}" ] && [ "$i" -lt "$j" ] || continue 2
    done
    printf '%s\t%s\n' "${got[i]}" "${paths[i]}"
  done
}
