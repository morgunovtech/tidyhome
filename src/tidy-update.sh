#!/bin/bash
# How an app is updated: a copy of its data, a try of the new version on that copy, the change itself, and the way back.
# Read by src/tidy after src/tidy-registry.sh (which version there is) and src/tidy-apps.sh (what an app is made of).
# Functions only. What became of an app is told by app_done, app_failed, app_skipped, app_down, app_up and app_moving of src/tidy.
#
# Whoever calls them holds the lock, and calls finish_rest before anything else. All of them set WHY as those of
# src/tidy-apps.sh do, so none may run in a subshell.
#   finish_rest                      puts right what a night that was killed has left: paused containers, a rehearsal, its copy
#   take APP FOLDER [FOLDERS]        FOLDER, a place in $COPIES, becomes a copy of the data of APP as they are at one moment
#   rehearse APP IMAGES FOLDER [OLD] runs APP on that copy, cut off from everything, and takes the rehearsal away again
#   passes APP [IMAGES]              both of them, for the present version and then for the new one
#   try_app APP [IMAGE]              the same for a person: "tidyhome tidy try"
# IMAGES are lines "service<TAB>image" for the services that get another one; next_images makes them. The images must be here already.
# rehearse and passes return 0: it works; 1: it ran and does not work; 2: it could not be tried, which says nothing about the version.
#
# A copy is a folder with
#   data/NUMBER   a folder or a file of the app, by its number in data_of
#   folders       the lines of data_of it was made by
#   whole         an empty file: the copy is complete, and nobody has written to it since. A rehearsal takes this mark away, and only
#                 "take" gives it back, after it has compared every byte
# shellcheck disable=SC2016  # $ in single quotes: variables of jq and of another shell
COPIES="${TIDYHOME_COPIES:-$ROOT/DATA/.tidyhome}"   # beside the data, for /etc has no room. Both: other values only for a test
SPARE="${TIDYHOME_SPARE:-$((3000000000 / 1024))}"   # KB that stay free on that disk for everybody else
COPYING=7200 STILL=120                              # seconds: for copying while the app runs, and while it is paused
MEMORY=$((512 * 1024))                              # KB that stay free beside a second copy of the app
OURS=tidyhome.rehearsal                             # the label by which a rehearsal is found again
BRIDGE=tidyhome-try0                                # the name of its network card on the server, which the wall is built around
BUSY="" HALF="" WATCHER="" TRYING="" GUARDED="" FOLDERS="" ANSWER="" ALOUD=0

aloud() { [ "$ALOUD" = 0 ] || echo "$1"; }   # SENTENCE: for the person who waits

# --- the place for the copies
copies_ready() { # [PATH in it]: it is a folder of root alone, on the disk it should be on, and no link leads out of it on the way to
  # PATH. Asked before every write and every delete there: /DATA, where it lies, is open to apps.
  local top="${COPIES%/*}" at="${1:-$COPIES}" real place
  WHY="the folder for the copies is not as it was made"
  [[ "$at/" = "$COPIES/"* && "$at/" != */../* && "$at/" != */./* && "$at" != *//* ]] && real="$(realpath -e -- "$top" 2>/dev/null)" && [ -d "$real" ] || return 1
  [ -e "$COPIES" ] || [ -L "$COPIES" ] || mkdir -m 700 -- "$COPIES" 2>/dev/null || return 1
  [ "$(realpath -m -- "$at" 2>/dev/null)" = "$real${at#"$top"}" ] || return 1
  # The first of four figures is only the group that a folder may hand down to those made in it.
  [[ "$(stat -c '%u %a %F' -- "$COPIES" 2>/dev/null)" =~ ^0\ [0-7]?700\ directory$ ]] && [ "$(stat -c %d -- "$COPIES")" = "$(stat -c %d -- "$real")" ] && mounts || return 1
  for place in ${PLACES[@]+"${PLACES[@]}"}; do ! inside "$ROOT$place" "$real/${COPIES##*/}" || return 1; done
  WHY=""
}
wipe() { # PATH in $COPIES goes, with all that is in it. WHY stays as it is
  local WHY
  [ "$1" != "$COPIES" ] && copies_ready "$1" && rm -rf --one-file-system -- "$1" 2>/dev/null && [ ! -e "$1" ] && [ ! -L "$1" ]
}
free_at() { # PATH -> how many KB are free on its disk
  local said
  said="$(timeout 10 df -P -k -- "$1" 2>/dev/null)" && [[ "$said" =~ \ ([0-9]{1,15})\ +[0-9]+%\ +/[^$'\n']*$ ]] && echo $((10#${BASH_REMATCH[1]}))
}
taken() { # PATH -> how many KB it takes. The app works meanwhile, and a file that goes away just then is an error for du: so three times
  local size _
  for _ in 1 2 3; do
    size="$(set -o pipefail; timeout 600 du -sk -- "$1" 2>/dev/null | cut -f1)" && [[ "$size" =~ ^[0-9]{1,15}$ ]] && { echo "$size"; return; }
    sleep 1
  done
  return 1
}

# --- whatever happens, the app goes on
on_guard() { # from here on nothing stays behind when this program ends or is told to end. Who has a trap for EXIT of its own calls
  # let_go in it, and sets GUARDED=$BASHPID to keep it
  [ "$GUARDED" != "$BASHPID" ] || return 0
  trap let_go EXIT; trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
  GUARDED=$BASHPID
}
let_go() {
  local WHY
  trap : HUP INT TERM   # systemd may ask twice. Not '': the programs started here would then not hear it either
  [ -z "$BUSY" ] || kill "$BUSY" 2>/dev/null
  thaw
  [ -z "$TRYING" ] || try_down
  [ -z "$BUSY" ] || wait   # until nothing writes to the copy any more
  [ -z "$HALF" ] || wipe "$HALF"
  BUSY="" HALF=""
}
thaw() { # what we have paused goes on. The file "frozen" in the state names it, so this works in the next night too. 1: something is still paused
  local id all left="" i
  [ -e "$(state frozen)" ] || return 0
  while read -r id; do
    [[ "$id" =~ ^[0-9a-f]{64}$ ]] || continue
    for i in 1 2 3 4 5; do
      dock 30 unpause "$id" >/dev/null
      [ "$(dock 20 inspect -f '{{.State.Paused}}' "$id")" != false ] || continue 2
      # One that somebody has removed meanwhile is not paused. No answer from Docker is not the same as none there.
      all="$(dock 20 ps -aq --no-trunc)" && [[ $'\n'"$all"$'\n' != *$'\n'"$id"$'\n'* ]] && continue 2
      sleep "$i"
    done
    left+="$id"$'\n'
  done < <(cat "$(state frozen)" 2>/dev/null)
  [ -n "$left" ] || { rm -f "$(state frozen)"; return; }
  keep frozen "${left%$'\n'}"
  WHY="it is paused, and Docker does not let it go on"; return 1
}
finish_rest() {
  thaw || return 1
  try_down || return 1
  [ ! -e "$COPIES/try" ] && [ ! -L "$COPIES/try" ] || wipe "$COPIES/try" || { WHY="the folder for the copies is not as it was made"; return 1; }
}

# --- the copy
heard() { # SECONDS PROGRAM…: runs it so that a signal is heard at once, and not only when it has ended: the app may be paused just now.
  # How it ended lies in a file: to ask with "wait" is unsure, see "steps" in src/tidy. No file: it ran out of time.
  rm -f "$DESK/rc"
  timeout -k 5 "$1" bash -c '"$@"; echo $? >"$0"' "$DESK/rc" "${@:2}" </dev/null >/dev/null 2>"$DESK/copy.said" &
  BUSY=$!
  wait
  BUSY=""
  return "$(cat "$DESK/rc" 2>/dev/null || echo 124)"
}
copied() { # LIST FOLDER SECONDS [OPTION…]: one pass over all of it. 23 or 24: some files could not be copied, or went away meanwhile
  local n kind from to rc=0 one end=$((SECONDS + $3))
  while IFS=$'\t' read -r -u 3 n kind from; do
    [ "$kind" = copy ] || continue
    to="$2/data/$n" one=0
    [ ! -d "$from" ] || { from+=/ to+=/; }
    [ "$SECONDS" -lt "$end" ] || return 124
    # -A -X -H -S: rights, attributes, files under two names and files with holes stay what they are. Times are compared to the
    # nanosecond: a database writes twice in a second to a file whose size does not change.
    heard $((end - SECONDS)) rsync -aHAXS --numeric-ids --delete --modify-window=-1 "${@:4}" -- "$from" "$to" || one=$?
    case $one in 0) ;; 23) rc=23 ;; 24) [ $rc = 23 ] || rc=24 ;; *) return $one ;; esac
  done 3<<<"$1"
  return $rc
}
take() { # APP FOLDER [FOLDERS]: FOLDERS are the lines of data_of, if they were asked for just now. 1: there is no copy, and the app runs as before
  local list ids n kind from size need=0 have=0 free began rc id again=() copy=0
  runs "$1" && copies_ready "$2" || return 1
  WHY="its data cannot be copied whole here"
  [ "$2" != "$COPIES" ] && list="$(rsync --version 2>/dev/null)" && [[ "$list" = *ACLs* && "$list" != *"no ACLs"* && "$list" = *xattrs* && "$list" != *"no xattrs"* ]] || return 1
  if [ $# -gt 2 ]; then list="$3"; else list="$(data_of "$1")" || { WHY="${list#*$'\t'}"; return 1; }; fi
  WHY="one of its folders cannot be measured"
  while IFS=$'\t' read -r n kind from; do
    [ "$kind" = copy ] || continue
    copy=1; size="$(taken "$from")" || return 1
    need=$((need + size))
  done <<<"$list"
  # What lies there already is written over.
  [ ! -e "$2" ] || have="$(taken "$2")" || return 1
  WHY="there is not enough free room for a copy of its data"
  free="$(free_at "$COPIES")" && [ $((free + have)) -gt $((need + SPARE)) ] || return 1

  on_guard
  copies_ready "$2" && desk || return 1
  WHY="its data could not be copied"
  # A copy somebody has written to is compared byte by byte: a file may have been changed there and still have its old size and time.
  [ ! -e "$2" ] || [ -e "$2/whole" ] || again=(--checksum)
  HALF="$2"
  ( umask 077; mkdir -p -- "$2/data" && rm -f -- "$2/whole" && printf '%s\n' "$list" >"$2/folders" ) 2>/dev/null || { torn "$2"; return 1; }
  for from in "$2/data"/*; do   # what an older copy had and this one has not, or had as a file where there is a folder now
    [ -e "$from" ] || [ -L "$from" ] || continue
    n="$(awk -F '\t' -v n="${from##*/}" '$1 == n && $2 == "copy" { print $3; exit }' <<<"$list")"
    [ -n "$n" ] && { { [ -d "$n" ] && [ -d "$from" ]; } || { [ -f "$n" ] && [ -f "$from" ]; }; } && [ ! -L "$from" ] || wipe "$from" || { torn "$2"; return 1; }
  done
  # While the app runs: until little is left to do, three times at most. Files may come and go meanwhile.
  for _ in 1 2 3; do
    [ $copy = 1 ] || break
    began=$SECONDS rc=0; copied "$list" "$2" $COPYING ${again[@]+"${again[@]}"} || rc=$?
    case $rc in 0|24) again=() ;; 23) ;; *) torn "$2"; return 1 ;; esac
    [ $rc = 23 ] || [ $((SECONDS - began)) -gt 5 ] || break
  done
  [ ${#again[@]} = 0 ] || [ $copy = 0 ] || { torn "$2"; return 1; }   # not every byte was compared
  if [ $copy = 1 ]; then
    # Paused and not stopped: a stopped container stays off after a power cut. The copy is then one of a single moment, as after such a cut.
    runs "$1" && ids="$(own_boxes "$1" | jq -r '.[].Id' 2>/dev/null)" && [ -n "$ids" ] || { torn "$2"; return 1; }
    WHY="it could not be written down which containers are paused"
    keep frozen "$ids" || { torn "$2"; return 1; }   # before the first of them is
    WHY="it could not be paused for the copy" rc=0
    for id in $ids; do dock 30 pause "$id" >/dev/null || { rc=1; break; }; done
    if [ $rc = 0 ]; then
      copied "$list" "$2" $STILL || rc=$?   # nothing may go away now, so 23 and 24 are errors
      WHY="its data could not be copied"; [ $rc != 124 ] || WHY="its data change too much to be copied while it is paused"
    fi
    thaw || { from="$WHY"; torn "$2"; WHY="$from"; return 1; }
    [ $rc = 0 ] || { torn "$2"; return 1; }
    WHY="its data could not be copied"
  fi
  : 2>/dev/null >"$2/whole" || { torn "$2"; return 1; }
  HALF="" FOLDERS="$list" WHY=""
}
torn() { # FOLDER: half a copy is none
  ! grep -qs 'No space left' "$DESK/copy.said" || WHY="there is not enough free room for a copy of its data"
  wipe "$1"; HALF=""
}

# --- the rehearsal
wall() { # up|down. The network of the rehearsal has no way out, but the server itself is on it, with all that listens there. The server may
  # ask the rehearsal; the rehearsal may ask nobody. Always put first anew: a rule after one that lets everything in is none.
  local with rule line _
  for with in iptables ip6tables; do
    [ $with = iptables ] || [ -e "$PROC/net/if_inet6" ] || continue   # a server without IPv6
    for rule in "INPUT -i $BRIDGE -m conntrack ! --ctstate ESTABLISHED,RELATED" "FORWARD -i $BRIDGE ! -o $BRIDGE" "FORWARD -o $BRIDGE ! -i $BRIDGE"; do
      read -ra line <<<"$rule -j DROP"
      for _ in {1..9}; do timeout 20 $with -w 10 -D "${line[@]}" 2>/dev/null || break; done
      [ "$1" = down ] || timeout 20 $with -w 10 -I "${line[@]}" 2>/dev/null || { WHY="its rehearsal cannot be cut off from the network"; return 1; }
    done
  done
}
trial_gone() { # nothing is there of a rehearsal, ours or one of a person who calls a project by the same name
  local a b c
  WHY="what is left of a rehearsal could not be taken away"
  a="$(dock 60 ps -aq --filter "label=$OURS")" && b="$(dock 60 ps -aq --filter "label=com.docker.compose.project=$TRIAL")" &&
    c="$(dock 60 network ls -q --filter "name=^$TRIAL")" && [ -z "$a$b$c" ] && WHY=""
}
trial_away() { # its containers with the volumes that Docker made for them alone. By our own label: nothing else has it
  local ids list
  ids="$(dock 60 ps -aq --no-trunc --filter "label=$OURS")" || return 1
  [ -z "$ids" ] || { mapfile -t list <<<"$ids"; dock 120 rm -f -v "${list[@]}" >/dev/null; }
}
try_down() { # 1: something of it is still there; then no other one begins, and the wall stays
  local ids list
  [ -z "$WATCHER" ] || kill "$WATCHER" 2>/dev/null
  WATCHER="" TRYING=""
  rm -f "${LOCK:?}-apps/try.json"   # the passwords of the app are in it
  trial_away
  ids="$(dock 60 network ls -q --no-trunc --filter "label=$OURS")" && [ -n "$ids" ] && { mapfile -t list <<<"$ids"; dock 60 network rm "${list[@]}" >/dev/null; }
  trial_gone || return 1
  wall down; WHY=""
}
enough_memory() { # APP: a second one of it fits in, and leaves something free
  local ids list used free
  WHY="there is not enough free memory to try it"
  read_spec "$1" && ids="$(own_boxes "$1" | jq -r '.[].Id' 2>/dev/null)" && [ -n "$ids" ] && mapfile -t list <<<"$ids" || return 1
  WHY="there is not enough free memory to try it"
  used="$(dock 60 stats --no-stream --format '{{.MemUsage}}' "${list[@]}" | LC_ALL=C awk -v n="${#list[@]}" '
    { size = $1 + 0; unit = $1; sub(/^[0-9.]+/, "", unit); p = index("BKMGT", substr(unit, 1, 1))
      if (!p || size <= 0) exit; for (size /= 1024; p > 1; p--) size *= 1024; kb += size; seen++ }   # no "^": BusyBox may lack it
    END { if (seen == n && n > 0) printf "%.0f\n", kb }')"
  free="$(awk '$1 == "MemAvailable:" { print $2 }' "$PROC/meminfo" 2>/dev/null)"
  [[ "$used" =~ ^[0-9]{1,12}$ && "$free" =~ ^[0-9]{1,12}$ ]] && [ "$free" -gt $((used + MEMORY)) ] && WHY=""
}
watch_room() { # a new version may write its database a second time. Before the disk of all apps is full, the rehearsal ends
  ( exec 9>&-
    while kill -0 $$; do
      ! free="$(free_at "$COPIES")" || [ "$free" -ge $((SPARE / 3)) ] || { : >"$DESK/full"; trial_away; exit; }
      nap_short
    done ) >/dev/null 2>&1 &
  WATCHER=$!; disown "$WATCHER"
}
next_images() { # APP IMAGE -> IMAGES: IMAGE for the main service and those with the same one, for the others that move along their own with its tag
  local moving list
  moving="$(movers "$1")" || { printf '%s\n' "$moving"; return 1; }
  [[ "$2" =~ ^[A-Za-z0-9][A-Za-z0-9._/:@-]{0,300}$ ]] && read_spec "$1" || { cannot "this is not the name of an image"; return; }
  list="$(jq -r --arg new "$2" --arg moving "$moving" "$WORDS"' ($moving | split("\n")) as $m | .services as $s | ($new | image) as $to
    | ($s[$m[0]].image | said | image | .repo) as $repo
    | $m[] | . as $n | ($s[$n].image | said) as $own
    | if ($own | image | .repo) == $repo then "\($n)\t\($new)"
      elif $to.tag == "" then error("no tag") else ($own | split("@")[0] | split("/")) as $p | "\($n)\t\($p[:-1] + [($p[-1] | split(":")[0]) + ":" + $to.tag] | join("/"))" end' "$SPEC" 2>/dev/null)" &&
    [ -n "$list" ] || { cannot "its images cannot be told"; return; }
  printf '%s\n' "$list"
}
image_id() { dock 60 image inspect -f '{{.Id}}' -- "$1"; }   # NAME -> the image it stands for here
cast_images() { # APP IMAGES -> $DESK/try.images, "service<TAB>image<TAB>id" for each service: that of IMAGES, else the very one that runs now
  local list service image id new
  list="$(own_boxes "$1" | jq -r "$WORDS"'.[] | [labelled("service"), .Config.Image, .Image] | @tsv' 2>/dev/null)" && [ -n "$list" ] || { WHY="Docker does not answer"; return 1; }
  while IFS=$'\t' read -r -u 3 service image id; do
    new="$(awk -F '\t' -v s="$service" '$1 == s { print $2; exit }' <<<"$2")"
    if [ -n "$new" ]; then
      image="$new"; id="$(image_id "$new")" && [ -n "$id" ] || { WHY="the new version is not on this server"; return 1; }
    # Its name may stand for a newer image by now. The checks of some apps read the name, so the bare number is the last choice.
    elif [ "$(image_id "$image")" != "$id" ]; then
      image="$(dock 60 image inspect -f '{{if .RepoDigests}}{{index .RepoDigests 0}}{{end}}' "$id")"; [ -n "$image" ] || image="$id"
    fi
    printf '%s\t%s\t%s\n' "$service" "$image" "$id"
  done 3<<<"$list" >"$DESK/try.images"
}
cast_folders() { # FOLDER, after read_spec -> $DESK/try.folders, "number<TAB>source<TAB>ro|rw" for each folder of the app that the rehearsal gets
  local list n mode from real at number kind path seen=" "
  WHY="its folders cannot be told"
  list="$(jq -r "$WORDS"'[.services[].volumes[]? | select(.type == "bind")] | to_entries[]
    | "\(.key + 1)\t\(if .value.read_only == true then "ro" else "rw" end)\t\(.value.source | said | clean)"' "$SPEC" 2>/dev/null)" && wipe "$1/empty" || return 1
  : >"$DESK/try.folders" || return 1
  while IFS=$'\t' read -r -u 3 n mode from; do
    [ -n "$n" ] || continue
    real="$(realpath -e -- "$from" 2>/dev/null)" || { WHY="one of its folders is missing"; return 1; }
    # Of the running system it gets nothing: the socket of Docker would open the whole server to it.
    for at in /dev /proc /sys /run /var/run; do ! inside "$from" "$ROOT$at" && ! inside "$real" "$ROOT$at" || continue 2; done
    [ -d "$real" ] || [ -f "$real" ] || continue
    at=""
    while IFS=$'\t' read -r number kind path; do
      [ "$kind" = copy ] && inside "$real" "$path" || continue
      at="$1/data/$number${real#"$path"}" seen+="$number "
      [ -e "$at" ] && copies_ready "$at" || { WHY="its data could not be copied"; return 1; }
    done <"$1/folders"
    if [ -n "$at" ]; then :
    elif [ -d "$real" ]; then   # it finds an empty folder there, with the same rights
      at="$1/empty/$n"; ( umask 077; mkdir -p -- "$at" ) && chown --reference="$real" -- "$at" && chmod --reference="$real" -- "$at" || return 1
    else   # a file of the system it reads, as the time zone. Nothing of the disks: what is not copied stays unseen
      ! inside "$from" "$ROOT/DATA" && ! inside "$real" "$ROOT/DATA" && ! inside "$from" "$ROOT/media" && ! inside "$real" "$ROOT/media" || continue
      case "$mode ${from#"$ROOT"}" in ro\ *|*\ /etc/localtime|*\ /etc/timezone|*\ /etc/TZ) ;; *) continue ;; esac
      at="$from" mode=ro
    fi
    printf '%s\t%s\t%s\n' "$n" "$at" "$mode" >>"$DESK/try.folders" || return 1
  done 3<<<"$list"
  # On empty folders every version works: each folder of the copy must be in use.
  WHY="its folders cannot be told"
  while IFS=$'\t' read -r number kind path; do [ "$kind" != copy ] || [[ "$seen" = *" $number "* ]] || return 1; done <"$1/folders"
  WHY=""
}
# What the rehearsal is made of: only what is named here comes over from the app. So no ports, devices, rights, sockets, networks or names of it.
STAGE='def twice: split("$") | join("$$");
  ([$images | split("\n")[] | split("\t") | select(length == 3) | {key: .[0], value: .[1]}] | from_entries) as $image
  | ([$folders | split("\n")[] | split("\t") | select(length == 3) | {key: .[0], value: {source: .[1], ro: (.[2] == "ro")}}] | from_entries) as $folder
  | ([.services | to_entries[] | .key as $n | .value.volumes[]? | select(.type == "bind") | {of: $n, target}] | to_entries) as $binds
  | {name: $trial, networks: {default: {driver: "bridge", internal: true, labels: {($ours): "1"}, driver_opts: {"com.docker.network.bridge.name": $bridge}}},
    services: (.services | with_entries(.key as $n | .value |= (. as $v
      | with_entries(select(.value != null and (.key | IN("command", "entrypoint", "environment", "user", "group_add", "working_dir", "hostname", "depends_on", "links",
          "healthcheck", "init", "tty", "stdin_open", "stop_signal", "shm_size", "tmpfs", "ulimits", "sysctls", "read_only", "cap_drop",
          "mem_limit", "memswap_limit", "mem_reservation", "cpus", "cpuset", "cpu_shares", "cpu_quota", "cpu_period", "pids_limit"))))
      + (if $v.deploy.resources.limits then {deploy: {resources: {limits: $v.deploy.resources.limits}}} else {} end)
      + {image: ($image[$n] | twice), pull_policy: "never", restart: "no", oom_score_adj: 1000, labels: {($ours): "1"},
        networks: {default: {aliases: ([$v.container_name, ($v.networks // {} | .[] | .aliases? // [] | .[])] | map(select(. != null)) | unique)}},
        volumes: ([$binds[] | select(.value.of == $n) | .value.target as $to | $folder["\(.key + 1)"] | select(. != null)
            | {type: "bind", source: (.source | twice), target: $to, read_only: .ro, bind: {create_host_path: false}}]
          + [$v.volumes[]? | select(.type == "tmpfs")])}
      # Cut off it may not make a network card of its own. With its keys it still starts, and that is the question.
      + (if $n == $tail then {entrypoint: ["tailscaled", "--tun=userspace-networking", "--state=/var/lib/tailscale/tailscaled.state"], command: null} else {} end))))}'
# The same once more, asked of Docker after the containers were made and before the first one starts: what was meant is what is there.
HARMLESS='[$images | split("\n")[] | split("\t") | select(length == 3)] as $want | ([$folders | split("\n")[] | split("\t") | .[1] // empty]) as $given
  | [.[] | select(labelled("project") == $trial)] as $mine | ($trial + "_default") as $net
  | ($mine | length) == ($want | length) and all($want[]; . as $w | any($mine[]; labelled("service") == $w[0] and .Image == $w[2])) and all($mine[]; .HostConfig as $h
    | .Config.Labels[$ours] == "1" and $h.Privileged != true and $h.PublishAllPorts != true and $h.OomScoreAdj == 1000
      and all($h.CapAdd, $h.Devices, $h.DeviceRequests, $h.DeviceCgroupRules, $h.VolumesFrom, $h.ExtraHosts; . == null or . == []) and ($h.PortBindings // {}) == {}
      and $h.NetworkMode == $net and (.NetworkSettings.Networks // {} | keys) == [$net] and all($h.PidMode, $h.UTSMode, $h.UsernsMode; . == null or . == "")
      and ($h.IpcMode // "" | . != "host" and (startswith("container:") | not)) and ($h.RestartPolicy.Name // "no" | . == "no" or . == "")
      and all(.Mounts[]?; if .Type == "bind" then (.Source | startswith($copy + "/")) or (.RW == false and (.Source as $f | any($given[]; . == $f)))
        elif .Type == "volume" then (.Name | length) == 64 else .Type == "tmpfs" end))'
trial() { # SECONDS ARGUMENTS…: Compose for the rehearsal, as "compose" of src/tidy-apps.sh does it for an app
  local docker
  docker="$(type -P docker)" || return 1
  ( cd "$DESK" && exec timeout "$1" env -i DOCKER_CONFIG="$DESK/docker" "$docker" compose -p "$TRIAL" -f "$DESK/try.json" "${@:2}" </dev/null >/dev/null 2>"$DESK/try.said" ) && return
  journal "a rehearsal: $(grep . "$DESK/try.said" | tail -1 | LC_ALL=C tr -c '\n -~' '?')"
  return 1
}
try_up() { # APP IMAGES FOLDER: the return codes of rehearse
  local all net tail="" moving list others=() end
  read_spec "$1" && cast_images "$1" "$2" && cast_folders "$3" || return 2
  moving="$(movers "$1")" || { WHY="${moving#*$'\t'}"; return 2; }
  [ "$(own_kind "$1")" != tailscale ] || tail="${moving%%$'\n'*}"
  wall up || return 2
  WHY="its rehearsal could not be made"
  ( umask 077; jq --rawfile images "$DESK/try.images" --rawfile folders "$DESK/try.folders" --arg trial "$TRIAL" --arg ours "$OURS" --arg bridge "$BRIDGE" --arg tail "$tail" \
      "$STAGE" "$SPEC" >"$DESK/try.json" 2>/dev/null ) || return 2
  watch_room
  trial 120 create --pull never --no-build || return 2
  all="$(described container)" && net="$(dock 60 network inspect "${TRIAL}_default")" || { WHY="Docker does not answer"; return 2; }
  is_true --rawfile images "$DESK/try.images" --rawfile folders "$DESK/try.folders" --arg trial "$TRIAL" --arg ours "$OURS" --arg copy "$3" "$WORDS$HARMLESS" <<<"$all" &&
    is_true --arg b "$BRIDGE" 'length == 1 and .[0].Internal and .[0].Options["com.docker.network.bridge.name"] == $b' <<<"$net" || return 2
  WHY="it does not start"
  # First what stays as it is, a database for instance, until it is ready: many files do not say that the app needs it, and nothing
  # is started a second time here.
  mapfile -t list < <(cut -f1 "$DESK/try.images")
  for net in "${list[@]}"; do [[ $'\n'"$moving"$'\n' = *$'\n'"$net"$'\n'* ]] || others+=("$net"); done
  if [ "${#others[@]}" != 0 ]; then
    trial 300 up -d --no-recreate --pull never --no-build "${others[@]}" || return 1
    end=$((SECONDS + 120))
    while [ "$SECONDS" -lt "$end" ] && all="$(described container)" &&
        is_true --arg trial "$TRIAL" "$WORDS"'any(.[]; labelled("project") == $trial and .State.Health.Status == "starting" and .State.Running)' <<<"$all"; do nap_short; done
  fi
  trial 300 up -d --no-recreate --pull never --no-build || return 1
  WHY=""
}
last_words() { # -> $DESK/try.log: what its containers said last, for the person who asked. Nobody else gets it: an app may write anything there
  local ids id
  ids="$(dock 60 ps -aq --filter "label=$OURS")" || return
  ( umask 077; for id in $ids; do timeout 30 docker logs --tail 10 "$id" </dev/null 2>&1; done | LC_ALL=C tr -c '\n -~' '?' | cut -c1-200 >"$DESK/try.log" )
}
rehearse() { # APP IMAGES FOLDER [OLD]: without OLD its lasting answer goes to ANSWER; with OLD it must answer as well as that
  local rc=0 said
  ANSWER=""
  desk && copies_ready "$3" && trial_gone || return 2
  WHY="its data could not be copied"; [ -e "$3/whole" ] && rm -f -- "$3/whole" "$DESK/full" "$DESK/try.log" || return 2
  on_guard
  TRYING=1
  try_up "$1" "$2" "$3" || rc=$?
  if [ $rc != 0 ]; then :
  elif [ $# -gt 3 ]; then works "$1" try "$4" || rc=1
  else ANSWER="$(settled_answer "$1" try)" || { WHY="${ANSWER#*$'\t'}" ANSWER="" rc=1; }
  fi
  [ "$WHY" != "Docker does not answer" ] || rc=2
  [ $rc != 1 ] || last_words
  [ ! -e "$DESK/full" ] || { WHY="there is not enough free room to try it" ANSWER="" rc=2; }
  said="$WHY"
  try_down || { ANSWER=""; return 2; }
  WHY="$said"
  return $rc
}
passes() { # APP [IMAGES]: without IMAGES only the present version is tried. If the new one works, its copy stays in $COPIES/try, without "whole",
  # and ANSWER is what the present version said in its rehearsal
  local at="$COPIES/try" rc=0 old
  ANSWER=""
  finish_rest && enough_memory "$1" || return 2
  aloud "Copying its data. It is paused for a moment at the end of that."
  take "$1" "$at" || return 2
  aloud "Trying its present version on the copy, to know what to compare with. This takes a minute at least, and ten at most."
  rehearse "$1" "" "$at" || rc=$?
  if [ $rc != 0 ]; then
    [ $rc = 2 ] || [ "$WHY" = "$NO_PROOF" ] || WHY="its present version does not work on a copy, so there is nothing to compare with"
    wipe "$at"; return 2
  fi
  [ -n "${2:-}" ] || { wipe "$at"; return 0; }
  old="$ANSWER"
  # The present version has written to the copy.
  take "$1" "$at" "$FOLDERS" && enough_memory "$1" || { wipe "$at"; return 2; }
  aloud "Trying the new version on a fresh copy. That can take ten minutes too."
  rehearse "$1" "$2" "$at" "$old" || rc=$?
  ANSWER="$old"
  [ $rc = 0 ] || wipe "$at"
  return $rc
}
try_app() { # APP [IMAGE]: the rehearsal alone. 0: it works; 1: it does not; 2: it could not be tried
  local images="" what="Its present version" name free rc=0 ALOUD=1
  clear_desk
  FOLDERS=""
  finish_rest && runs "$1" && faithful "$1" || rc=2
  if [ $rc = 0 ] && [ -n "${2:-}" ]; then
    what="This version"
    images="$(next_images "$1" "$2")" || { WHY="${images#*$'\t'}"; rc=2; }
    [ $rc != 0 ] || while IFS=$'\t' read -r _ name; do
      [ -z "$(image_id "$name")" ] || continue
      free="$(free_at "$ROOT/DATA")" && [ "$free" -gt "$SPARE" ] || { WHY="there is not enough free room to fetch its image"; rc=2; break; }
      aloud "Fetching $name."
      dock 1200 pull -q "$name" >/dev/null || { WHY="its image could not be fetched"; rc=2; break; }
    done <<<"$images"
  fi
  [ $rc != 0 ] || passes "$1" "$images" || rc=$?
  case $rc in
    0) echo "$what works on a copy of its data." ;;
    1) echo "$what does not pass: $WHY."
      [ ! -s "$DESK/try.log" ] || { echo "The last it said:"; sed 's/^/  /' "$DESK/try.log"; } ;;
    *) echo "It could not be tried: $WHY." ;;
  esac
  [ $rc = 2 ] || ! grep -q $'\tout\t' <<<"$FOLDERS" || echo "One of its folders was left out, for it is large or another app uses it too: the rehearsal found it empty."
  if [ -e "$(state frozen)" ]; then echo "It is still paused. To let it go on: docker unpause, or a restart of the server."
  else echo "The app itself stays as it is."; fi
  wipe "$COPIES/try"; clear_desk
  return $rc
}
