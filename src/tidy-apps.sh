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
#   out    belongs to the app and was left out on purpose: it is large or shared, and no database was found in it, or it is one of
#          the seven apps whose data are known to lie elsewhere. The new version must not be tried with it, and what it changes
#          there does not come back
# A folder without a line that lies in no "copy" either is none of its data: it can only read it, or it is of the running system.
# What the search cannot know: it finds databases, but none that bears the name of a picture, a film, a sound or a book. Settings
# in plain files (JSON, YAML) that an app keeps in the container itself, in no folder of the disk, are not noticed, and they are
# gone when the container is made anew.
# shellcheck disable=SC2016  # $ in single quotes: variables of jq and of the shell that find starts
LARGE="${TIDYHOME_LARGE:-$((5000000000 / 1024))}"   # KB: a folder outside /DATA/AppData up to this size is copied
LOOK="${TIDYHOME_LOOK:-120}"                        # seconds to look through one folder. Both: other values only for a test
DESK="" SPEC="" REAL=""

cannot() { printf 'why\t%s\n' "$1"; return 1; }   # SENTENCE: the no of a function that prints
APART="its settings on the disk are not those it runs with" NAMELESS="its docker-compose.yml names a value that is not known"
NO_DEVICE="a device its docker-compose.yml names is not there" OTHER_DEVICES="it has other devices than its docker-compose.yml names"
BOTH_GIVE="its .env sets a name that ZimaOS fills in too, so it cannot be told which one counts" ENV_UNREAD="its .env cannot be read"

# --- the app as Compose reads it
desk() { # DESK: where the specs of this night lie. One fixed name: whoever works here holds the lock, so nobody else does
  DESK="${LOCK:?}-apps"
  [ -d "$DESK" ] || mkdir -m 700 "$DESK" 2>/dev/null || return 1
  [ ! -L "$DESK" ] && [ -O "$DESK" ] && { [ -d "$DESK/docker" ] || mkdir -m 700 "$DESK/docker" 2>/dev/null; }
}
clear_desk() { rm -rf "${LOCK:?}-apps"; }
# In the file of an app from its store ZimaOS leaves names, $PUID, $PGID, $TZ, and fills them in when it makes the containers. Read without
# them the file says something else than what runs, and an app made anew with an empty PUID loses the rights to its own data. So
# Compose gets the same values each time it is called for an app, to judge, to try, to change and to go back. They lie in $DESK/APP.values,
# and in the copy an app goes back to. ZimaOS 1.8.1 gives everyone these; whether they are right for an app says "faithful".
GIVEN=(PUID=1000 PGID=1000 DefaultUserName=admin DefaultPassword=casaos)
is_zone() { local LC_ALL=C; [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_+/-]{0,63}$ ]]; }   # WORD: it can be the name of a time zone
server_zone() { # -> the time zone of the server. ZimaOS reads it from this link too; /etc/timezone says another one there
  local at
  at="$(readlink -- "$ROOT/etc/localtime" 2>/dev/null)" && [[ "$at" = */zoneinfo/* ]] && is_zone "${at##*/zoneinfo/}" && echo "${at##*/zoneinfo/}"
}
give() { # APP [ZONE]: from now on these are its values. Without a time zone Compose says of a file that names it that it is not set, and that is a no
  ( umask 077; printf '%s\n' "${GIVEN[@]}" ${2:+"TZ=$2"} >"$DESK/$1.values" ) 2>/dev/null
}
sets_given() { # APP: 0: the .env in its folder sets one of these names too, or that cannot be told, and WHY says it. For Compose what it is given counts more
  # than .env, but which one ZimaOS took when it made the app nobody knows. 1: there is none, or it sets other names only
  # Compose takes "export NAME=", blanks around everything, ":" for "=", a name alone, and goes on reading behind a value in quotes. So the
  # name counts wherever it stands before one of the two signs or alone in its line; "$NAME" in the value of another does not.
  local LC_ALL=C at="$APPS/$1/.env" text line name bom=$'\xef\xbb\xbf' part='[^A-Za-z0-9_]' before='(^|[^][A-Za-z0-9_.${-])'
  [ -e "$at" ] || [ -L "$at" ] || return 1
  WHY="$ENV_UNREAD"
  # shellcheck disable=SC2020  # both become the end of a line
  [ -f "$at" ] && text="$(set -o pipefail; timeout 5 head -c 65537 "$at" 2>/dev/null | tr '\r\0' '\n\n')" && [ "${#text}" -le 65536 ] || return 0
  WHY="$BOTH_GIVE"
  while IFS= read -r line; do
    [[ ! "$line" =~ ^[[:space:]]*# ]] || continue
    [[ "$line" = *[\"\'\`]* ]] || line="${line%%[[:space:]]#*}"   # a remark; between quotes it could be a part of the value
    for name in "${GIVEN[@]%%=*}" TZ AppID; do
      [[ ! "$line" =~ $before$name$part*[=:] && ! "$line" =~ ^$part*(export$part+)?$name$part*$ ]] || return 0
    done
  done <<<"${text#"$bom"}"
  WHY=""; return 1
}
by_compose() { # SECONDS APP ARGUMENTS…: the one way Compose is called for an app, to read it and to start it. What it says on stderr is the caller's
  # Nothing of our own environment gets in, or a $HOME in the file would become ours. DOCKER_CONFIG: the home folder of root is read-only on ZimaOS.
  local docker values
  docker="$(type -P docker)" && desk || return 1
  [ -s "$DESK/$2.values" ] || give "$2" "$(server_zone)" || return 1
  mapfile -t values <"$DESK/$2.values" && [ "${#values[@]}" != 0 ] || return 1
  ( cd "$APPS/$2" 2>/dev/null && exec timeout "$1" env -i "${values[@]}" AppID="$2" DOCKER_CONFIG="$DESK/docker" "$docker" compose "${@:3}" </dev/null )
}
compose() { by_compose "$1" "$2" -f "$APPS/$2/docker-compose.yml" "${@:3}"; }   # the same for its own file. "-f": no compose.yaml or docker-compose.override.yml beside it is read
named() { local LC_ALL=C; [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; }
SHARED="another app or container uses the same tag of its image"
shares_tag() { # APP IMAGES, one in a line: is one of them a tag that is fetched anew, and has another folder that name too, in a container, be it a stopped
  # one, or only in its file? An update moves the tag, and the other one would get the new version unasked. 1: no; 2: that is not known, and WHY says why
  local said name tag wanted="" all
  WHY="$UNCLEAR"
  said="$(jq -rn --arg i "$2" "$WORDS"'$i | split("\n")[] | . as $n | image | $n + "\t" + .tag' 2>/dev/null)" && [ -n "$2" ] && [ "$(cut -f1 <<<"$said")" = "$2" ] || return 2
  while IFS=$'\t' read -r name tag; do ! floating "$tag" || wanted+="${wanted:+$'\n'}$name"; done <<<"$said"
  WHY=""; [ -n "$wanted" ] || return 1
  WHY="$SILENT"; all="$(described container)" || return 2
  WHY="$SHARED"; is_true --arg dir "$APPS/$1" --arg trial "$TRIAL" --arg i "$wanted" "$WORDS"'($i | split("\n") | map(image)) as $wanted
    | any(.[]; labelled("project.working_dir") != $dir and labelled("project") != $trial and ((.Config.Image // "") | . != "" and (image as $has | any($wanted[]; . == $has))))' <<<"$all" && return
  [ $? = 1 ] || { WHY="$UNCLEAR"; return 2; }
  in_a_file "$1" "$wanted"
}
in_a_file() { # APP IMAGES: the same of the files, for an app that was taken down has no container and gets its image with its next start
  local dir rc unseen=""
  for dir in "$APPS"/*/; do
    dir="${dir%/}" rc=0
    [ "$dir" != "$APPS/$1" ] && { [ -e "$dir/docker-compose.yml" ] || [ -L "$dir/docker-compose.yml" ]; } || continue
    # In a shell of its own: SPEC and WHY stay those of APP.
    ( read_spec "${dir##*/}" || exit 2; is_true --arg i "$2" "$WORDS"'($i | split("\n") | map(image)) as $wanted
      | any(.services[].image // empty; said | image as $has | any($wanted[]; . == $has))' <"$SPEC" ) || rc=$?
    case $rc in 0) WHY="$SHARED"; return 0 ;; 1) ;; *) unseen=" of another app"; ! named "${dir##*/}" || unseen=" of ${dir##*/}" ;; esac
  done
  WHY=""; [ -n "$unseen" ] || return 1
  WHY="whether another app uses the same tag of its image cannot be told: the docker-compose.yml$unseen cannot be read"; return 2
}
read_spec() { # APP -> SPEC, the file with its compose as JSON. Read once, and again only when a file of the app or its values have changed
  local dir="$APPS/$1" is
  SPEC="" WHY="its docker-compose.yml cannot be read"
  named "$1" && [ -d "$dir" ] && [ ! -L "$dir" ] && [ -f "$dir/docker-compose.yml" ] && [ ! -L "$dir/docker-compose.yml" ] && desk || return 1
  is="$(stat -c '%i %s %y %z' "$dir/docker-compose.yml")" && is+=" and $(stat -c '%i %s %y %z' "$dir/.env" 2>/dev/null)"
  [ -s "$DESK/$1.values" ] || give "$1" "$(server_zone)" || return 1
  is+=" with $(cat "$DESK/$1.values")"
  # What the files were is written last, so half an answer never counts as one.
  [ "$(cat "$DESK/$1.is" 2>/dev/null)" = "$is" ] || (
    umask 077
    : >"$DESK/$1.is" && compose 60 "$1" config --format json >"$DESK/$1.json" 2>"$DESK/$1.said" &&
      is_true '(.name | type) == "string" and (.services | type) == "object" and (.services | length) > 0' "$DESK/$1.json" &&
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
# Docker and Compose quote the command of an app when it cannot be started, and there may be a password in it. So only what comes before the
# first quoted word is written down, and nothing of a line that has eight characters in a row from a value of the settings: a password may stand
# in an address, a list or an argument with blanks. Both are made plain in the same way before, a blank for each byte that is not ASCII.
# The address of its icon and a value that is only the name of the app are no secrets, and they stand in most lines of an ordinary app. Of a
# line that is not written down a few known causes are told in our own words.
VALUES='def plain: [explode[] | if . < 32 or . == 127 then 32 elif . < 127 then . elif . < 2048 then (32, 32) elif . < 65536 then (32, 32, 32) else (32, 32, 32, 32) end] | implode;
  [(.services[] | .environment, .command, .entrypoint, (.labels | if type == "object" then del(.icon) else . end), .logging.options, .healthcheck.test), (.volumes // {} | .[] | .driver_opts?), (.configs // {} | .[] | .content?)
    | .. | select(. != null and type != "object" and type != "array") | tostring | (., said) | plain | select(length >= 8 and (ascii_downcase | . != $app and . != $name))] | unique[]'
cleaned() { # SPEC FILE [APP] [NAME of its container]: the last line of FILE, for the journal
  local line stop values all cause="" app="${3:-}" name="${4:-}"
  line="$(LC_ALL=C tr -c '\n -~' ' ' <"$2" | sed 's/ *$//; /^$/d' | tail -n 1)"
  line="${line:0:2000}" all="${line,,}"
  case "$all" in
    *"no space left on device"*) cause="there is no room left on the disk" ;;
    *"port is already allocated"*|*"address already in use"*) cause="its port is taken" ;;
    *"no such image"*) cause="its image is not on this server" ;;
    *"no such device"*|*"error gathering device information"*) cause="a device it needs is not there" ;;
    *"network "*" not found"*|*"no such network"*|*"network "*"could not be found"*) cause="a network it needs is not there" ;;
    *" name "*"already in use"*) cause="another container has its name" ;;
    *"bind source path does not exist"*) cause="a folder it needs is not there" ;;
    *"permission denied"*) cause="a permission is missing" ;;
  esac
  values="$(jq -r --arg app "${app,,}" --arg name "${name,,}" "$WORDS$VALUES" "$1" 2>/dev/null)" && printf '%s\n' "$line" "$values" |
    LC_ALL=C awk 'NR == 1 { line = $0; next } { all = all "\n" $0 } END { for (i = 1; i + 7 <= length(line); i++) if (index(all, substr(line, i, 8))) exit 1 }' || line=""
  for stop in "exec:" "unable to start" '"' "'" '`'; do line="${line%%"$stop"*}"; done
  if [ -n "${line// /}" ]; then echo "Compose said: ${line:0:150} …"; else echo "Compose could not start it${cause:+: $cause}."; fi
}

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
holds() { # SENTENCE PROGRAM CONTAINERS APP: is it so of the containers ($mine), with the spec in $s? 1: no, and WHY is the sentence, or
  # that it cannot be told
  is_true --arg dir "$APPS/$4" --slurpfile s "$SPEC" "$WORDS"' $s[0] as $s | . as $mine | '"$2" <<<"$3" && return
  [ $? = 1 ] && WHY="$1" || WHY="$UNCLEAR"
  return 1
}
runs() { # APP: every container of it is there and runs. An update must not start what a person stopped
  local mine
  read_spec "$1" || return 1
  mine="$(own_boxes "$1")" || { WHY="Docker does not answer"; return 1; }
  holds "it is switched off" 'all($s.services | keys[]; . as $n | any($mine[]; labelled("service") == $n)) and all($mine[]; .State.Status == "running")' "$mine" "$1"
}
made_of() { # CONTAINERS -> the same, each with the settings of the image it was made from as .Made. 1: one of the images is gone; 2: jq has failed
  local ids images
  ids="$(jq -r 'length, (.[].Image // "-")' <<<"$1" 2>/dev/null)" && [ -n "$ids" ] || return 2
  mapfile -t ids <<<"$ids"
  images="$(dock 60 image inspect "${ids[@]:1}")" || return 1
  jq -ces 'if (.[0] | length) == (.[1] | length)
    then .[1] as $i | .[0] | to_entries | map(.value + {Made: ($i[.key].Config // {})}) else error("another number") end' <<<"$1$images" 2>/dev/null || return 2
}
# Is one container as the file says? $v is its service there. Compose writes a command and an entrypoint as a list, whatever the
# file has; an empty command means the one of the image, or none if the file has an entrypoint. A variable without a value is one the container must not have.
# Ports: a random one or a range does not say which port is the right one, so it is passed over.
# Image: of "name:tag@digest" ZimaOS leaves the digest out. Such a service never moves ("movers"), so it is not made anew from that line.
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
  def same_start($v): ($v.command // [] | map(said)) as $command | ($v.entrypoint // [] | map(said)) as $entry
    | (.Config.Cmd // []) == (if $command != [] or $entry != [] then $command else .Made.Cmd // [] end)
    and (.Config.Entrypoint // []) == (if $v.entrypoint != null then $entry else .Made.Entrypoint // [] end)
    and (.Config.User // "") == (if ($v.user // "") != "" then $v.user | said else .Made.User // "" end) and (.HostConfig.Privileged == true) == ($v.privileged == true);
  def same_folders($v): ([.Mounts[]? | select(.Type == "bind") | [(.Source | clean), (.Destination | clean), .RW]] | unique)
    == ([$v.volumes[]? | select(.type == "bind") | [(.source | said | clean), (.target | said | clean), (.read_only != true)]] | unique);
  def same_image($v): (.Config.Image | image) as $has | ($v.image | said | image) as $want | $has == $want or ($has.digest == "" and $has == ($want | .digest = ""));
  def same_devices($v): ([.HostConfig.Devices[]? | [.PathOnHost, .PathInContainer, .CgroupPermissions]] | unique)
    == ([$v.devices[]? | select(.source | startswith("/")) | [(.source | said), (.target | said), .permissions]] | unique);
  def same_rights($v): ([.HostConfig.GroupAdd[]? | tostring] | unique) == ([$v.group_add[]? | tostring | said] | unique)
    and ([.HostConfig.Tmpfs // {} | to_entries[] | [(.key | clean), .value // ""]] | unique)
      == ([$v.tmpfs // [] | if type == "array" then .[] else . end | said | split(":") | [(.[0] | clean), (.[1:] | join(":"))]] | unique)
    and (.HostConfig.Sysctls // {} | map_values(tostring)) == ($v.sysctls // {} | if type == "object" then map_values(tostring | said) else {} end);
  def bridged: if . == "default" then "bridge" else . end;
  def same_networks($v; $s): .HostConfig.NetworkMode as $has | (.NetworkSettings.Networks // {} | keys) as $in | ($v.network_mode // "") as $m
    | if $m == "" then ([$v.networks // {"default": null} | keys[] | ($s.networks[.].name // ($s.name + "_" + .)) | said] | unique) as $nets
        | any($nets[]; . == $has) and $in == $nets
      elif $m | startswith("service:") or startswith("container:") then $has | startswith("container:")
      else ($has | bridged) == ($m | bridged) and $in == [$m | bridged] end;'
faithful() { # APP: what runs is what the files say. Else to make it anew would change more than the version
  local mine zone
  ! sets_given "$1" && read_spec "$1" || return 1
  mine="$(own_boxes "$1")" || { WHY="Docker does not answer"; return 1; }
  mine="$(made_of "$mine")" || { [ $? = 1 ] && WHY="$APART" || WHY="$UNCLEAR"; return 1; }
  ! as_said "$1" "$mine" || { WHY=""; return 0; }
  # ZimaOS reads the time zone when it starts, and an app keeps the one it was made with. So the server may have another one by now.
  while IFS= read -r -u 3 zone; do
    is_zone "$zone" && ! grep -qxF "TZ=$zone" "$DESK/$1.values" || continue
    give "$1" "$zone" && read_spec "$1" || return 1
    ! as_said "$1" "$mine" || { WHY=""; return 0; }
  done 3< <(server_zone; jq -r '[.[].Config.Env[]? | select(startswith("TZ=")) | .[3:]] | unique[]' <<<"$mine" 2>/dev/null)
  return 1
}
as_said() { # APP CONTAINERS, after read_spec: "faithful" with the values it has now
  local said at list
  # A variable without a value is empty for us; whoever started the app may have had one.
  WHY="$NAMELESS"; said="$(cat "$DESK/$1.said" 2>/dev/null)" && [[ "$said" != *"variable is not set"* ]] || return 1
  # A variable that is neither in the file nor in the image came from whoever started the app, and would be lost. The one
  # exception is a placeholder the panel of ZimaOS gives to every app. Not compared: the hash Compose writes on a container,
  # for the panel computes another one.
  holds "$APART" "$SAME"' ($mine | length) == ($s.services | length) and all($s.services | to_entries[]; .value as $v | .key as $n
    | [$mine[] | select(labelled("service") == $n)] | length == 1 and (.[0]
      | labelled("project") == $s.name and labelled("project.working_dir") == $dir and labelled("project.config_files") == $dir + "/docker-compose.yml"
      and same_image($v) and same_env($v) and same_ports($v) and same_start($v) and same_folders($v) and same_networks($v; $s) and same_rights($v)))' "$2" "$1" || return 1
  # ZimaOS leaves out the devices that the server has not. Compose does not: the app would be taken away and could not be started, nor the one before.
  WHY="$APART"; list="$(jq -r "$WORDS"'.services[].devices[]? | .source | said | select(startswith("/"))' "$SPEC" 2>/dev/null)" || return 1
  while IFS= read -r at; do [ -z "$at" ] || [ -e "$ROOT$at" ] || { WHY="$NO_DEVICE"; return 1; }; done <<<"$list"
  holds "$OTHER_DEVICES" "$SAME"' all($mine[]; labelled("service") as $n | same_devices($s.services[$n]))' "$2" "$1"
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
own_place() { # TARGET KIND: may its own data lie there? It is one of these folders, holds one or lies in one
  local t
  for t in $(own_data "$2"); do ! inside "$1" "$t" && ! inside "$t" "$1" || return 0; done
  return 1
}
# The settings of a container (in $c, with those of its image as .Made) name the folder it sees at $to, or one in it, or one above it. Of what
# the image says of itself one above it does not count: HOME=/var/syncthing says nothing about the folders somebody has put there.
# What the file has too, and what is not known to be of the image, counts as said by the file. "/data" is not named by "/mnt/data" nor by
# "/database", but by "-d/data": a path may stick to an option. "/config/../data" is "/data". Where a name with a blank or a sign goes
# away with "..", it may have been two words, and the text is looked at as it stands too.
NAMED=' def letter: . == 45 or . == 46 or . == 95 or (. >= 48 and . <= 57) or (. >= 65 and . <= 90) or (. >= 97 and . <= 122) or . >= 128;
  def option: explode as $e | ([range($e | length) | select($e[.] | letter | not)] | last // -1) as $i | $e[$i + 1] == 45 and ($i < 0 or $e[$i] != 47);
  def readings: split("/") as $x | reduce $x[1:][] as $n ({way: $x[:1], odd: false};
      if $n == "" or $n == "." then .
      elif ($n | startswith("..")) and ($n | explode | length == 2 or (.[2] | letter | not)) then
        (if (.way | length) == 1 then . else {way: .way[:-1], odd: (.odd or (.way[-1] | explode | all(.[]; letter) | not))} end)
        | .way = .way[:-1] + [.way[-1] + $n[2:]]
      else .way += [$n] end)
    | (.way | join("/")), (if .odd then $x[:1] + ($x[1:] | map(select(. != "" and . != "."))) | join("/") else empty end);
  def names($at; $above): split($at) as $x | any(range(1; $x | length); . as $i
    | ($x[$i - 1] | if . == "" then $i == 1 else (explode[-1] | letter | not) or option end)
      and ($x[$i] | if $above then ltrimstr("/") else . end | if . == "" then ($above | not) or $i == ($x | length) - 1 else explode[0] | letter | not end));
  ($to | clean) as $t | ($t | split("/")[1:]) as $p | ($s[0].services[$of].environment // {} | keys) as $file
  | if length != 1 then true else .[0] as $c
    | [$c.Config.Env // [] | .[] | . as $e | {said: $e, own: (any($c.Made.Env // [] | .[]; . == $e) and (any($file[]; . as $k | $e == $k or ($e | startswith($k + "="))) | not))}]
      + [$c.Config | (.Cmd, .Entrypoint) // [] | .[] | {said: ., own: false}]
    | any(.[]; .own as $own | .said | readings
      | names($t; false) or ($own | not) and (. as $said | any(range(1; $p | length); ("/" + ($p[:.] | join("/"))) as $a | $said | names($a; true)))) end'
told_of() { # SERVICE PROCESS TARGET CONTAINERS: its settings name that folder, or it cannot be told
  local mine made
  mine="$(jq -c --arg pid "$2" '[.[] | select(.State.Pid == ($pid | tonumber))]' <<<"$4" 2>/dev/null)"
  made="$(made_of "$mine")" || made="$mine"
  [ "$(jq --arg of "$1" --arg to "$3" --slurpfile s "$SPEC" "$WORDS$NAMED" <<<"$made" 2>/dev/null)" != false ]
}
lies() { # PATH, after "mounts" -> REAL, where on a disk it really is. 1: that is no plain place on a disk, and WHY says what is wrong
  local top base disk at
  case "$1/" in
    "$ROOT/DATA/"*) top="$ROOT/DATA" ;;
    "$ROOT/media/"?*) top="${1#"$ROOT/media/"}"; top="$ROOT/media/${top%%/*}" ;;
    *) WHY="it writes into the system itself"; return 1 ;;
  esac
  REAL="$(realpath -e -- "$1" 2>/dev/null)" && base="$(realpath -e -- "$top" 2>/dev/null)" || { WHY="one of its folders is missing"; [ ! -e "$1" ] || WHY="$UNCLEAR"; return 1; }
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

# By name: PostgreSQL, MariaDB, MongoDB, Redis, LMDB, LevelDB and RocksDB (MANIFEST), bbolt, H2 (*.mv.db) and whatever calls itself
# *.db, but for the small pictures of Windows.
SIGNS=(-name PG_VERSION -o -name ibdata1 -o -name WiredTiger -o -name '*.wt' -o -name dump.rdb -o -name appendonly.aof -o -name appendonlydir
  -o -name data.mdb -o -name 'MANIFEST-[0-9]*' -o -name '*.bolt' -o -iname '*.db' ! -iname thumbs.db ! -iname ehthumbs.db)
# Pictures, films, sounds, subtitles and books are not opened: a hard disk needs minutes for some ten thousand of them. So a
# database that bears such a name is not found.
MEDIA=()
for t in jpg jpeg png webp gif heic avif bmp tif tiff svg raw cr2 nef arw dng mp4 mkv avi mov m4v webm ts m2ts mpg mpeg wmv \
  mp3 flac m4a m4b aac ogg opus wav wma srt ass sub idx nfo epub mobi azw3 pdf cbz cbr; do MEDIA+=(! -iname "*.$t"); done
unset t
# What find starts for a heap of files: is one of them a SQLite database, whatever its name?
# A file that went away meanwhile is none; one that is there and cannot be read could be one.
PEEK='set -o pipefail
  n="$(head -qc 16 -- "$@" 2>/dev/null | { tr "\0" "\n" | grep -cF "SQLite format 3" || :; })"; rc=$?
  [ "$n" = 0 ] || { echo found; kill "$PPID"; exit; }
  [ $rc = 0 ] || for f; do [ ! -e "$f" ] || head -c 16 -- "$f" >/dev/null 2>&1 || { echo unread; exit; }; done'
looked() { # PATH SECONDS [FOLDER…]: it was looked through, but for these places in it, and no database lies there.
  # 1: one does, or that is not known, and WHY says it
  local out top="$1" long="$2" begun p but=()
  WHY="a database lies in a large folder outside /DATA/AppData"
  [ "$long" -gt 0 ] || return 1
  begun="$(ticks)"
  shift 2
  for p; do   # find takes a path for a pattern, and one that fits more than the place itself would hide data
    p="$top/$p" p="${p//\\/\\\\}" p="${p//\*/\\*}" p="${p//\?/\\?}" p="${p//\[/\\[}"
    but+=(-path "$p" -prune -o)
  done
  # A device in the layer of a container marks a file that was deleted there.
  # Not -xdev: nothing is mounted in there, and a subvolume of btrfs would be passed over.
  but+=(-type c -o)
  # The names first, and the first one ends it: they cost little, and the reading is slow. find itself says them, for one that is
  # said by a program it starts is lost when that is killed.
  out="$(set -o pipefail; LC_ALL=C timeout -k 5 "$long" find "$top" "${but[@]}" \( "${SIGNS[@]}" \) -print 2>/dev/null | head -c 1)" && [ -z "$out" ] || return 1
  long=$((long - $(ticks) + begun))
  [ "$long" -gt 0 ] || return 1
  out="$(LC_ALL=C timeout -k 5 "$long" find "$top" "${but[@]}" -type f -size +15c "${MEDIA[@]}" -exec bash -c "$PEEK" _ {} + 2>/dev/null)" && [ -z "$out" ] || return 1
  WHY=""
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
    elif any($s.services[]; .pid, .ipc | (. // "") | startswith("service:") or startswith("container:")) then "why\tit shares the processes or the memory of another container"
    elif any($all[]; (.HostConfig.PidMode // ""), (.HostConfig.IpcMode // "") | . as $m | any($mine[]; $m == "container:" + .Id or $m == "container:" + (.Name // "/")[1:]))
      then "why\tanother container shares its processes or its memory"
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
  local all list moving main known kind a b c d e f i j n t mode from begun shared SIZE
  local -a nums=() modes=() of=() pids=() tos=() froms=() others=() wraps=() seen=() volumes=() got=() paths=() out=() where=()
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
  main="${moving%%$'\n'*}" known="$(own_kind "$1")"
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
      begun="$(ticks)" SIZE=""
      # Shared: whatever its size, it is nobody's to roll back.
      [ $shared = 1 ] || kilobytes "$REAL" || { cannot "one of its folders cannot be measured"; return; }
      if [ -z "$SIZE" ] || [ "$SIZE" -gt "$LARGE" ]; then
        # Of the seven it is known where their data lie: films, or pictures fetched from the internet, are not searched. That is
        # known of the program itself, not of a database that somebody runs beside it, and only as long as no setting names the folder:
        # it may have moved the data there.
        if [ -n "$known" ] && [ "${of[i]}" = "$main" ] && ! own_place "${tos[i]}" "$known" && ! told_of "$main" "${pids[i]}" "${tos[i]}" "$all"; then
          out+=("${nums[i]}"$'\t'"out"$'\t'"$REAL"); continue
        fi
        [ $shared = 0 ] && t="a large folder outside /DATA/AppData" || t="a folder that another app uses too"
        looked "$REAL" $((LOOK - $(ticks) + begun)) || { cannot "a database lies in $t"; return; }
        # An app in PHP writes its new program over the old one there, and the old image does not start on that.
        [ ! -d "$REAL" ] || nothing "$REAL" -maxdepth 2 -type f -iname '*.php' || { cannot "its program lies in $t"; return; }
        out+=("${nums[i]}"$'\t'"out"$'\t'"$REAL"); continue
      fi
    fi
    got+=("${nums[i]}") paths+=("$REAL")
  done
  # The seven apps: what a new version may rewrite must be in the copy, wherever it lies. What counts is the folder mounted nearest to it.
  for t in $(own_data "$known"); do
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
    # Where something of the disk is mounted, Docker has made an empty file or folder of that name in the layer.
    seen=()
    for i in "${!tos[@]}"; do [ "${of[i]}" != "$t" ] || ! same_place "${froms[i]}" "${pids[i]}" "${tos[i]}" || seen+=("${tos[i]#/}"); done
    [ -d "${layer[$t]:--}" ] && looked "${layer[$t]}" "$LOOK" tmp var/tmp run var/run var/cache ${seen[@]+"${seen[@]}"} || { cannot "its data lies in the container itself"; return; }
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

# --- does it work: what an app answers before its update is what it must answer after it
#   answer APP PLACE [KNOWN [only]]    prints what it says of itself now, one look
#   settled_answer APP PLACE [KNOWN]   prints what of that is lasting: the one to compare with. Takes a minute at least, 10 at most
#   same_answer OLD NEW                0: NEW is as good as OLD
#   works APP PLACE OLD [still]        waits until the app answers like OLD, and looks once more a minute later
#   not_asked ANSWER                   prints the pages that settled_answer has left out, "service port, service port"
#   importing APP                      0: it is taking in books just now, and an update would cut that short
# PLACE is "here", where the app lives, or "try", its rehearsal: the containers of the project $TRIAL. Compared is only what was
# asked in the same place. KNOWN is the answer of the rehearsal: on the network of the server only the ports named in it are asked,
# for there the ports of all apps are in one list. Without it a container on that network is asked for no page at all. The same
# holds, on any network, for a service that stays: a database may shut out who asks it for a page too often. "only": KNOWN is what
# will be compared, and nothing but its pages is asked.
# What proves that the app works is its main service, by a page, a health check or the check made for this app. If that one has
# nothing of the kind, another service that moves with it may speak for it, but never one that stays: a sound database says
# nothing about the program beside it. Without a proof the app is not updated.
# The first two print "why<TAB>sentence" and return 1, like spec; works sets WHY and returns 1. All three return 2 when it cannot
# be told, because Docker does not answer: that is no word about the app. An answer holds words of the app: it may lie in a folder
# only root can open, and never goes to the status, the journal or into the arguments of a program. Its lines, by tabs:
#   box     service, runs|restarts|stopped|missing, how often Docker had to start it again, container and since when it runs,
#           main|moves|beside: the main service, one that moves with it, one that stays
#   health  service, the health check of the image or of the file: healthy, starting, unhealthy, none. "starting" is also what Docker calls
#           unhealthy after a pause, until the next check has ended. One more field then: within how many seconds that will be
#   page    service, port, http|https, code, =redirect, =title    "~" instead of the last two: another one at each look
#   left    service, port, code                                   a page that is not compared, for it proves nothing. "~": another code at each
#                                                                 look, or a port chosen by chance: another one at each start
#   own     which of the seven, "no" or a number                  the number is that of the books of Calibre, else 0
# Of a redirect and a title only what a new version leaves alone is kept: "Thing v1.2.3" is "thing v#". A redirect within the page
# is followed; then the code and the title are those of the last answer, and the redirect says where that was.
PATIENCE="${TIDYHOME_PATIENCE:-600}"         # seconds a new version has for its first good answer: it may convert its database first
SECOND_LOOK="${TIDYHOME_SECOND_LOOK:-60}"    # seconds to the look after it: some fall only then
STARTING="${TIDYHOME_STARTING:-120}"         # seconds in which it may end as often as it likes: after the tenth end Docker waits until the 103rd second
#                                              before it starts it again. All three: other values only for a test
CHECK_WAIT="${TIDYHOME_CHECK_WAIT:-1800}"    # seconds at most for the next health check of a container, if nothing else is missing. Some come every hour
TRIAL=tidyhome-try                           # the project of a rehearsal
FELL="one of its containers has stopped or was started again"
NO_PROOF="there is no way to tell whether it works"
DIFFERS="it does not answer as it did before"
SILENT="Docker does not answer"
UNCLEAR="what is there cannot be told"         # a program that was asked has failed: that decides nothing about an app
UNCHECKED="its own health check has not spoken yet"
WORKED=""                                    # the lines "box" of an app that "works" has called good: what has started since then has fallen

# Each limit is one of "ticks" (tidy-update.sh), not of $SECONDS, which moves with the clock.
nap_short() { if [ "$PATIENCE" -lt 60 ]; then sleep 1; else sleep 5; fi; }
within() { # SECONDS -> the same, or fewer if a look must be over before that: at the second UNTIL of "ticks", set by whoever looks
  local n="$1" rest
  [ -z "${UNTIL:-}" ] || { rest=$((UNTIL - $(ticks))); [ "$rest" -ge "$n" ] || n="$rest"; }
  [ "$n" -ge 1 ] || n=1
  echo "$n"
}
private() { [[ "$1" =~ ^(10\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])|192\.168)\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; }   # ADDRESS of a container, never one of the internet
ask_app() { # http|https ADDRESS PORT PATH [OPTION…]: the one place where an app is asked. A certificate made at home is good enough
  # To 127.0.0.1 or a container, never elsewhere. A path may come from the app. It goes in by stdin, where nobody who lists the programs can read it.
  { [ "$2" = 127.0.0.1 ] || private "$2"; } && printf 'url = "%s"\n' "$1://$2:$3$4" |
    curl -q -s -k -g -m "$(within 10)" --noproxy '*' "${@:5}" -K - 2>/dev/null
}
# What curl itself writes at its end, whatever became of the question. Without it curl was killed or never ran, and that is no word about the app.
OVER="=asked="
page_says() { # ADDRESS PORT PATH [OPTION…] -> SAID, what the app answers there. 1: nothing, or an error. 2: the program that asks has failed, or another one, so nobody knows
  local how
  SAID="$(ask_app http "$1" "$2" "$3" -f -w "$OVER" "${@:4}" | head -c 262144 | LC_ALL=C tr -d '\000'; printf '\n%s' "${PIPESTATUS[*]}")"
  how="${SAID##*$'\n'}" SAID="${SAID%$'\n'*}"
  [ "${how#* }" = "0 0" ] && [[ "$SAID" = *"$OVER" ]] || return 2
  SAID="${SAID%"$OVER"}"
  [ "${how%% *}" = 0 ]
}
sockets() { # CONTAINER -> the numbers of all sockets its processes have open
  local list
  mapfile -t list < <(grep -lF -- "$1" "$PROC"/[0-9]*/cgroup 2>/dev/null)
  # shellcheck disable=SC2012  # "ls" says where the links lead, all in one go; the names are numbers
  [ "${#list[@]}" = 0 ] || { ls -l "${list[@]/%cgroup/fd}" 2>/dev/null || :; } | sed -n 's/.* -> socket:\[\([0-9]*\)\]$/\1/p'
}
open_ports() { # PROCESS [CONTAINER] -> the TCP ports that are open in its network, but for those that only its own container can reach.
  # With a container only those its own processes have opened: on the network of the server the others are in the same list
  local at state inode mine="" _
  [ $# = 1 ] || { mine="$(sockets "$2")" || return 1; mine=" ${mine//$'\n'/ } "; }
  while read -r _ at _ state _ _ _ _ _ inode _; do
    [ "$state" = 0A ] && [[ "$at" =~ ^([0-9A-F]{8}|[0-9A-F]{32}):[0-9A-F]{4}$ ]] || continue
    [ $# = 1 ] || [[ "$inode" =~ ^[0-9]+$ && "$mine" = *" $inode "* ]] || continue
    # 127.x.x.x, the same written as IPv6, ::1. The numbers stand there backwards.
    case "${at%:*}" in ??????7F|0000000000000000FFFF0000??????7F|00000000000000000000000001000000) continue ;; esac
    echo $((16#${at#*:}))
  done < <(cat "$PROC/$1/net/tcp" "$PROC/$1/net/tcp6" 2>/dev/null) | sort -nu
}

# An HTTP answer on stdin, head and body -> "code<TAB>=redirect<TAB>=title", nothing if it is none. No regular expressions, see above.
# One more field if the redirect stays on the same address and port: where to, as it was said, but only if it is of plain signs.
# "general": versions, dates, times, addresses and random words become "#". A word with digits in it keeps its letters if it is
# short ("v2" is "v#"), and is dropped whole from seven characters on, for so long are the short names of Git, and if it can be a
# part of a UUID. There a part may have no digit at all: "beef" between "#-" and "-".
PAGE_WORDS='def digit: . >= 48 and . <= 57;
  def in_word: digit or (. >= 97 and . <= 122) or (. >= 65 and . <= 90) or . >= 160;
  def of_a_date: . as $w | any(("jan feb mar apr may jun jul aug sep sept oct nov dec january february march april june july august september october "
    + "november december mon tue wed thu fri sat sun monday tuesday wednesday thursday friday saturday sunday am pm" | split(" "))[]; . == $w);
  def general_word: explode as $c
    | if any($c[]; digit) | not then (if of_a_date then "#" else . end)
      elif ($c | length) >= 7 or (($c | length) == 4 and all($c[]; digit or (. >= 97 and . <= 102))) then "#"
      else reduce $c[] as $x (""; if $x | digit | not then . + ([$x] | implode) elif endswith("#") then . else . + "#" end) end;
  def squeeze($between): (reduce $between[] as $b (.; split("#" + $b + "#") | join("#"))) as $new | if $new == . then . else $new | squeeze($between) end;
  def general($between): reduce (.[:2000] | explode[]) as $x ({done: "", word: []};
      if $x | in_word then .word += [$x]
      elif $x == 45 and (.word | length) == 4 and all(.word[]; . >= 97 and . <= 102) and (.done | endswith("#-")) then {done: (.done + "#-"), word: []}
      else {done: (.done + (.word | implode | general_word) + ([$x] | implode)), word: []} end)
    | .done + (.word | implode | general_word) | squeeze($between);
  def one_line: explode | map(if . < 32 or (. >= 127 and . < 160) then 32 else . end) | implode | split(" ") | map(select(. != "")) | join(" ");
  # The address of the server itself says nothing: "/login" alone and "/login" with its address before it are the same. Of what follows "?" the names count.
  def redirect: one_line | if . == "" then . else
    (if startswith("//") then $scheme + ":" + . else . end) | split("?") as $q
    | ($q[1:] | join("?") | (split("#")[0] // "") | split("&") | map((split("=")[0] // "") | general([".", "-", "_"])) | map(select(. != "")) | unique | join("&")) as $names
    | ($q[0] // "") as $to | ($to | split("://")) as $u
    | (if ($u | length) > 1 and ($u[0] | contains("/") | not) then ($u[1:] | join("://") | split("/")) as $r
         | ($u[0] | ascii_downcase) as $s | (($r[0] // "") | ascii_downcase | split(":")) as $h | ($h[1] // (if $s == "https" then "443" else "80" end)) as $p
         | (if ($h[0] // "") != $host and $h[0] != "localhost" then $s + "://" + (($h[0] // "") | general(["."])) + ":" + $p
            elif $s == $scheme and $p == $port then "" else $s + "://@:" + $p end) + "/" + ($r[1:] | join("/") | general([".", "-", "_"]))
       else (if $to | startswith("./") then $to[1:] elif $to | startswith("/") then $to else "/" + $to end) | general([".", "-", "_"]) end)
    + (if $names == "" then "" else "?" + $names end) | .[:300] end;
  def followed: one_line | split("#")[0] // "" | if startswith("//") then $scheme + ":" + . else . end
    | if . == "" or length > 2000 or (explode | any(.[]; . < 33 or . > 126 or . == 34 or . == 92)) then "" else . as $all
      | (split("?")[0] // "" | split("/")[0] // "") as $s
      | if $s | contains(":") | not then $all
        elif ($s | ascii_downcase) != $scheme + ":" or ($all[($s | length):] | startswith("//") | not) then ""
        else $all[($s | length) + 2:] as $rest | ($rest | split("?")[0] // "" | split("/")[0] // "") as $at
          | ($at | ascii_downcase | split(":")) as $h
          | if ($h | length) > 2 or ($h[0] != $host and $h[0] != "localhost") or ($h[1] // (if $scheme == "https" then "443" else "80" end)) != $port then ""
            else $rest[($at | length):] | if startswith("/") then . else "/" + . end end end end;
  def title: ascii_downcase | split("<title") as $t
    | first((range(1; $t | length) | $t[.][:4000] | select(startswith(">") or startswith(" ") or startswith("\n") or startswith("\t"))), "")
    | split(">")[1:] | join(">") | (split("</title")[0] // "") | one_line | general([".", ":", "-", "_", "+", ",", "/"]) | .[:200];
  split("\n\n") as $b
  | first(range($b | length) | select($b[.] | (startswith("HTTP/") and ((split(" ")[1] // "") | startswith("1"))) | not)) as $i   # "103 Early Hints" comes before the answer
  | ($b[$i] | split("\n")) as $h | select(($h[0] // "") | startswith("HTTP/")) | (($h[0] | split(" "))[1] // "") as $code
  | select(($code | length) == 3 and ($code | explode | all(.[]; digit)))
  | (if $code | startswith("3") then first(($h[1:][] | select(ascii_downcase | startswith("location:")) | .[9:]), "") else "" end) as $to
  | "\($code)\t=\($to | redirect)\t=\($b[$i + 1:] | join("\n\n") | title)"
    + (if any("301", "302", "303", "307", "308"; . == $code) then $to | followed | if . == "" then . else "\t" + . end else "" end)'
page_at() { # ADDRESS PORT -> "http|https<TAB>code<TAB>=redirect<TAB>=title" of its first page; nothing if nobody speaks HTTP there. 1: nobody knows, for a program that is needed for it has failed
  local scheme said rc over code to title go path led found="" page="" UNTIL=$(($(ticks) + $(within 30)))
  local -a name
  for scheme in http https; do
    path=/ led="=" name=() found=""
    for _ in 0 1 2 3 4 5; do   # a redirect says nothing yet: what lies behind it may be broken
      while :; do
        # No more than 256 KB are read, whatever comes. The first line says whether curl came to its end, the last one how the asking ended.
        said="$(ask_app "$scheme" "$1" "$2" "$path" -i -w "$OVER" ${name[@]+"${name[@]}"} | head -c 262144 | LC_ALL=C tr -d '\000\r' |
          jq -Rrs --arg scheme "$scheme" --arg host "$1" --arg port "$2" --arg over "$OVER" "endswith(\$over), (rtrimstr(\$over) | $PAGE_WORDS)" 2>/dev/null; echo "${PIPESTATUS[*]}")"
        rc="${said##*$'\n'}" said="${said%"$rc"}" said="${said%$'\n'}"
        [ "${rc#* }" = "0 0 0" ] || return 1
        rc="${rc%% *}" over="${said%%$'\n'*}" said="${said#"$over"}" said="${said#$'\n'}"
        # Of a page that is longer curl cannot write the end any more: 0, 23, or 141 for the signal. That page is an answer all the same.
        [ "$over" = true ] || { [ "$over" = false ] && [ -n "$said" ] && [[ "$rc" = @(0|23|141) ]]; } || return 1
        # Some answer 400 or 421 to whoever asks for them by a name they do not know, before they have looked at anything.
        case "$said" in 400$'\t'*|421$'\t'*) [ "${#name[@]}" = 0 ] || break; name=(-H "Host: localhost") ;; *) break ;; esac
      done
      [ -n "$said" ] || break
      IFS=$'\t' read -r code to title go <<<"$said"
      [ "$to" != "=" ] || to="$led"
      found="$scheme"$'\t'"$code"$'\t'"$to"$'\t'"$title" led="$to"
      case "$go" in "") break ;; /*) path="$go" ;; \?*) path="${path%%\?*}$go" ;; *) path="${path%%\?*}" path="${path%/*}/$go" ;; esac
    done
    [ -z "$found" ] || page="$found"
    # A port that wants a certificate answers a plain question with 400 or hangs up. One that was silent for 10 seconds stays so.
    case "$found" in ""|*$'\t'400$'\t'=*|*$'\t'421$'\t'=*) [ "$rc" != 28 ] || break ;; *) break ;; esac
  done
  [ -z "$page" ] || printf '%s\n' "$page"
}

count_books() { # FOLDER of the library of Calibre -> how many books its database holds, if it is whole. 2: nobody knows
  local said rc=0
  said="$(timeout "$(within 60)" sqlite3 -readonly -cmd '.timeout 5000' "$1/metadata.db" 'PRAGMA trusted_schema=OFF; PRAGMA quick_check; SELECT count(*) FROM books' </dev/null 2>/dev/null)" || rc=$?
  ! broke $rc "$said" || return 2
  [ $rc = 0 ] && [[ "$said" =~ ^ok$'\n'([0-9]{1,9})$ ]] && echo "${BASH_REMATCH[1]}"
}
broke() { # CODE SAID: a program that was to say something ended so. Did it fail itself? It was killed, never ran, or ended well and said nothing
  [ "$1" -ge 125 ] || { [ "$1" = 0 ] && [ -z "$2" ]; }
}
is_true() { # [OPTION…] QUESTION, JSON on stdin. 1: no; 2: jq has said neither. "jq -e" is no judge: for an empty answer version 1.6 says yes
  case "$(jq "$@" 2>/dev/null)" in true) ;; false) return 1 ;; *) return 2 ;; esac
}
is_yes() { # WORD, what a program of awk has said: "yes", or 1 for "no". 2: neither, so awk has failed, and by its code alone nobody could tell that from a no
  case "$1" in yes) ;; no) return 1 ;; *) WHY="$UNCLEAR"; return 2 ;; esac
}
hung() { # CODE CONTAINER: a question to Docker ended with this code, and it was Docker that hung, not the app
  [ "$1" = 124 ] || return 1
  dock 5 exec "$2" true >/dev/null
  [ "$?" = 124 ]   # any answer will do, an error too
}
own_answer() { # KIND PLACE CONTAINER ADDRESS IMAGE LIBRARY: the check made for this one app. Prints the number of its books, 0 for the others.
  # 1: it does not pass. 2: Docker hangs or a tool has failed, so nobody knows
  local p v pid lasted=0 n=0 rc=0 SAID=""
  case "$1" in
    adguard) # a name from its lists; in place also one from the internet
      v="$(timeout "$(within 20)" nslookup doubleclick.net "$4" </dev/null 2>/dev/null)" || rc=$?
      ! broke $rc "$v" || return 2
      [[ "$v" =~ (^|[^0-9.])0\.0\.0\.0([^0-9.]|$) ]] || return 1
      [ "$2" = try ] || { rc=0; v="$(timeout "$(within 20)" nslookup example.org "$4" </dev/null 2>&1)" || rc=$?; ! broke $rc "$v" || return 2; [ $rc = 0 ]; } ;;
    tailscale)
      # Cut off it cannot be Running; there the question is whether it has read its keys. Without them it would ask to sign in,
      # and the way into the server would be gone.
      p='.BackendState == "Running"'; [ "$2" != try ] || p='.HaveNodeKey == true and .BackendState != "NeedsLogin"'
      v="$(dock "$(within 20)" exec "$3" tailscale status --json)"; ! hung $? "$3" || return 2
      is_true "$p" <<<"$v" ;;
    jellyfin) # with its database read, or it would offer the first setup
      page_says "$4" 8096 /health || return
      [ "$SAID" = Healthy ] || return 1
      page_says "$4" 8096 /System/Info/Public || return
      is_true '.StartupWizardCompleted == true' <<<"$SAID" ;;
    syncthing)
      v="$(dock "$(within 20)" exec "$3" curl -fkLsS -m 5 127.0.0.1:8384/rest/noauth/health)"; ! hung $? "$3" || return 2
      [[ "$v" = *OK* ]] ;;
    calibre)
      v="$(dock "$(within 20)" inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$3")"; ! hung $? "$3" || return 2
      [ "$v" = healthy ] && [[ "$6" = /* ]] || return 1
      n="$(count_books "$6")" || return ;;
    romm) # its version, and its database read: the setup wizard is offered when no user is found there
      v="$(jq -rn --arg i "$5" "$WORDS"'$i | image | .tag' 2>/dev/null)" || return 2
      [ -n "$v" ] && ! floating "$v" || v=""   # a tag that is fetched anew names no version to ask for
      v="${v#v}"   # "4.0.1-slim" is another image with the program 4.0.1
      page_says "$4" 8080 /api/heartbeat || return
      is_true --arg v "$v" '.SYSTEM.SHOW_SETUP_WIZARD == false and (.SYSTEM.VERSION | type == "string" and . != "" and ($v == "" or . == $v or . == ($v | split("-")[0])))' <<<"$SAID" ;;
    homeassistant) # in recovery mode it answers too, with nothing of the house loaded
      page_says "$4" 8123 /manifest.json -o /dev/null || return
      p="$(dock "$(within 20)" inspect -f '{{.State.StartedAt}} {{.State.Pid}}' "$3")"; ! hung $? "$3" || return 2
      [ -n "$p" ] || return 1
      pid="${p##* }" p="${p%% *}"
      # Is the clock set back after its start, the lines since then are older than the start, and Docker would leave them out.
      if lasts "$pid" && v="$(date -d "$p" +%s 2>/dev/null)" && [ $((EPOCHSECONDS - lasted - 1)) -lt "$v" ]; then p=$((EPOCHSECONDS - lasted - 1)); fi
      # Restarted from its own page it goes on in the same log.
      v="$(timeout "$(within 60)" docker logs --since "$p" "$3" 2>&1 </dev/null |
        awk '/Activating recovery mode/ { r = 1 } /finish process/ { r = 0 } END { print (r ? "recovery" : "house") }'; echo "${PIPESTATUS[0]}")"
      ! hung "${v##*$'\n'}" "$3" || return 2
      case "$v" in house$'\n'*|recovery$'\n'*) [ "$v" = house$'\n'0 ] ;; *) return 2 ;; esac ;;
    *) return 1 ;;
  esac || return 1
  echo "$n"
}
importing() { # APP: Calibre has files waiting in the folder it takes books from. 1: none; 2: jq has failed, or the folder cannot be looked through
  local from out
  [ "$(own_kind "$1")" = calibre ] && read_spec "$1" || return 1
  from="$(jq -r "$WORDS"'first(.services[].volumes[]? | select(.type == "bind" and (.target | said | clean) == "/cwa-book-ingest")) | .source | said' "$SPEC" 2>/dev/null)" || return 2
  [ -n "$from" ] || return 1
  out="$(set -o pipefail; timeout "$LOOK" find "$from" -type f ! -name '.*' 2>/dev/null | head -c 1)" || [ -n "$out" ] || return 2
  [ -n "$out" ]
}

# The containers for the shell: the lines "box" and "health" of an answer, and for each one that runs
#   ask  service, container, process, its private addresses with commas between them, image, folder with the library of Calibre, as in "box": role
BOXES=' def shown: if . == null or . == "" or (explode | any(.[]; . < 32 or . == 127)) then "-" else . end;
  def seconds($n; $usual): if ($n // 0) > 0 then $n / 1000000000 | ceil else $usual end;
  def check: .State.Health as $h | (.Config.Healthcheck // {}) as $c
    | if $h.Status == "starting" or ($h.Status == "unhealthy" and ($h.FailingStreak | type) == "number" and $h.FailingStreak < (if ($c.Retries // 0) > 0 then $c.Retries else 3 end))
      then "starting\t\(([seconds($c.Interval; 30), seconds($c.StartInterval; 0)] | max) + seconds($c.Timeout; 30) + 5)"
      else $h.Status | if shown == "-" then "none" else . end end;
  def role: if . == $main then "main" elif . as $n | any($moving | split("\n")[]; . == $n) then "moves" else "beside" end;
  $s[0] as $s | [.[] | select(if $place == "try" then labelled("project") == $trial else labelled("project.working_dir") == $dir and labelled("project") != $trial end)] as $mine
  | ($s.services | keys[] | . as $n | select(any($mine[]; labelled("service") == $n) | not) | "box\t\(.)\tmissing\t0\t-\t\(role)"),
    ($mine[] | (labelled("service") | shown) as $n | (.State.Status == "running") as $on
    | "box\t\($n)\t\(if $on then "runs" elif .State.Status == "restarting" then "restarts" else "stopped" end)\t\(.RestartCount // 0)\t\(.Id)@\(.State.StartedAt | shown)\t\($n | role)",
      "health\t\($n)\t\(check)",
      if $on then "ask\t\($n)\t\(.Id)\t\(.State.Pid // 0)\t\(if .HostConfig.NetworkMode == "host" then "127.0.0.1"
          else [.NetworkSettings.Networks // {} | to_entries[] | .value.IPAddress | shown] | join(",") | if . == "" then "-" else . end end)\t\(.Config.Image | shown)\t\(
          first((.Mounts[]? | select(.Type == "bind" and (.Destination | clean) == "/calibre-library") | .Source | shown), "-"))\t\($n | role)"
      else empty end)'
answer() { # APP PLACE [KNOWN [only]], see above
  local all list main moving line name id pid at image library role port said own i ports opened rc n=0
  local -a addresses
  read_spec "$1" || { cannot "$WHY"; return 2; }
  main="$(main_of "$1")" || { printf '%s\n' "$main"; return 2; }
  moving="$(movers "$1")" || moving="$main"
  own="$(own_kind "$1")"
  all="$(described container)" || { cannot "$SILENT"; return 2; }
  list="$(jq -r --arg dir "$APPS/$1" --arg place "$2" --arg trial "$TRIAL" --arg main "$main" --arg moving "$moving" --slurpfile s "$SPEC" "$WORDS$BOXES" <<<"$all" 2>/dev/null)" &&
    [ -n "$list" ] || { cannot "its containers cannot be told"; return 2; }
  said="$(set -o pipefail; {
    # All ports are asked at the same time, twenty at most. A line is written in one piece.
    while IFS= read -r line; do
      [[ "$line" = ask$'\t'* ]] || { printf '%s\n' "$line"; continue; }
      IFS=$'\t' read -r _ name id pid at image library role <<<"$line"
      # A container may be in more than one network, and not each of them can be reached from the server.
      addresses=()
      for i in ${at//,/ }; do [ "$i" != 127.0.0.1 ] && ! private "$i" || addresses+=("$i"); done
      if [ "$at" != 127.0.0.1 ] && [ -z "${4:-}" ] && [ "$2 $role" != "here beside" ]; then ports="$(open_ports "$pid")" || printf 'untold\t%s\n' "$name"; else ports="$(known_ports "$name" "${3:-}" "${4:-}")"; fi
      # On the network of the server another program may have taken the port of the app.
      opened=""; [ "$at" != 127.0.0.1 ] || [ -z "$ports" ] || { opened="$(open_ports "$pid" "$id")" || printf 'untold\t%s\n' "$name"; opened=" ${opened//$'\n'/ } "; }
      for port in $ports; do
        [ -z "$opened" ] || [[ "$opened" = *" $port "* ]] || continue
        ( for i in ${addresses[@]+"${addresses[@]}"}; do
            said="$(page_at "$i" "$port")" || { printf 'untold\t%s\n' "$name"; break; }
            [ -z "$said" ] || { printf 'page\t%s\t%s\t%s\n' "$name" "$port" "$said"; break; }
          done ) &
        n=$((n + 1)); [ $((n % 20)) != 0 ] || wait
      done
      [ -n "$own" ] && [ "$name" = "$main" ] || continue
      for i in "${addresses[@]:--}"; do
        rc=0; said="$(own_answer "$own" "$2" "$id" "$i" "$image" "$library")" || rc=$?
        case $rc in 0) break ;; 2) said=hangs; break ;; *) said=no ;; esac
      done
      printf 'own\t%s\t%s\n' "$own" "$said"
    done <<<"$list"
    wait
  } | LC_ALL=C sort)" && [[ $'\n'"$said" != *$'\n'untold$'\t'* ]] || { cannot "$UNCLEAR"; return 2; }
  line=$'\nown\t[^\t\n]*\thangs\n'
  [[ ! $'\n'"$said"$'\n' =~ $line ]] || { cannot "$SILENT"; return 2; }
  printf '%s\n' "$said"
}
known_ports() { # SERVICE ANSWER [only] -> the ports of its pages there; without "only" those too that did not answer well
  local kind name port _
  while IFS=$'\t' read -r kind name port _; do
    { [ "$kind" = page ] || { [ "$kind" = left ] && [ -z "${3:-}" ]; }; } && [ "$name" = "$1" ] && [[ "$port" =~ ^[1-9][0-9]{0,4}$ ]] && echo "$port"
  done <<<"$2"
}
not_asked() { # ANSWER -> "service port, service port", nothing of what the app says. Empty: all its pages are compared
  awk -F '\t' '$1 == "left" { printf "%s%s %s", between, $2, $3; between = ", " }' <<<"$1"
}

boxes_in() { # ANSWER -> its lines about the containers. They stay the same as long as nothing stops or is started again
  local line
  while IFS= read -r line; do [[ "$line" != box$'\t'* ]] || printf '%s\n' "$line"; done <<<"$1"
}
all_run() { # ANSWER: each of its containers does
  local kind now _
  while IFS=$'\t' read -r kind _ now _; do [ "$kind" != box ] || [ "$now" = runs ] || return 1; done <<<"$1"
}
unbroken() { # GOOD BEFORE ANSWER LATE: its containers have not fallen. GOOD are those of the first good answer: from then on nothing may change.
  # Without it an app may end when its database is not ready yet, and Docker starts it again, ten times in the first two minutes. LATE is
  # what the first look after them saw, until then nothing. From there on five ends since BEFORE are a fall, if it waits for its
  # next start at this moment or has ended once more since LATE. One that has run since then may only be busy with its data. 1: they have, 2: not known, and WHY says it
  WHY="$FELL"
  [ -z "$1" ] || { [ "$(boxes_in "$3")" = "$1" ]; return; }
  is_yes "$(printf '%s\nnow\n%s\nnow\n%s\n' "$2" "$4" "$3" | awk -F '\t' '$1 == "now" { now++ } $1 != "box" { next } { split($5, id, "@") }
    now == 0 { was[id[1]] = $4; next } now == 1 { late[id[1]] = $4; next }
    $3 != "runs" && $3 != "restarts" || (id[1] in late) && $4 - was[id[1]] >= 5 && ($3 == "restarts" || $4 > late[id[1]]) { fell = 1 } END { print (fell ? "no" : "yes") }')"
}
speaker() { # ANSWER -> who in it proves that the app works: "main", or "moves" if the main service has no way to do so; else nothing. Not 0: awk has failed
  awk -F '\t' '$1 == "box" { role[$2] = $6; if ($6 == "main") main = $2 }
    $1 == "page" && $5 !~ /^(5..|400|421)$/ || $1 == "health" && $3 == "healthy" { good[$2] = 1 }
    $1 == "own" && $3 ~ /^[0-9]/ { own = 1 }
    $1 == "page" && $5 ~ /^5/ || $1 == "left" && $4 ~ /^5/ { ill[$2] = 1 }   # it has a page, and that is broken
    END { if (main == "") exit; if (own || main in good) print "main"; else if (!(main in ill)) for (n in good) if (role[n] == "moves") { print "moves"; exit } }' <<<"$1"
}
in_order() { # ANSWER: what the app says of itself is good. 1: not, or not yet, and WHY says it
  local kind now _
  WHY="$FELL"; all_run "$1" || return 1
  while IFS=$'\t' read -r kind _ now _; do
    case "$kind $now" in
      "health starting"|"health unhealthy") WHY="its own health check does not pass"; return 1 ;;
      "own no") WHY="the check made for this app does not pass"; return 1 ;;
    esac
  done <<<"$1"
  WHY="$NO_PROOF"; [ -n "$(speaker "$1")" ] || return 1
  WHY=""
}
same_answer() { # OLD NEW: all that OLD has is there in NEW, and as good. A new port is no fault. 1: something differs, or OLD has nothing to go by
  local kind name a b c d e old
  local -A new=() lost=()
  while IFS=$'\t' read -r kind name a b c d e; do
    case "$kind" in
      box) [ "$a" = runs ] || return 1; new["box $name"]=1 ;;
      health) case "$a" in healthy|none) new["health $name"]="$a" ;; *) return 1 ;; esac ;;
      page) new["page $name $a"]="$b $c"$'\t'"$d"$'\t'"$e" ;;
      own) [[ "$a" =~ ^[0-9]+$ ]] || return 1; new["own $name"]="$a" ;;
    esac
  done <<<"$2"
  while IFS=$'\t' read -r kind name a b c d e; do
    case "$kind" in
      box) [ "$a" = runs ] && [ -n "${new["box $name"]:-}" ] || return 1 ;;
      health)
        case "$a ${new["health $name"]:-}" in
          "healthy healthy"|"none healthy"|"none none") ;;
          "healthy none") lost["$name"]=1 ;;   # the new version has no health check any more: then a page of the same service must speak for it
          *) return 1 ;;
        esac ;;
      page)
        old="${new["page $name $a"]:-}"
        [ -n "$old" ] && [ "${old%%$'\t'*}" = "$b $c" ] || return 1
        old="${old#*$'\t'}"
        [ "$d" = "~" ] || [ "$d" = "${old%%$'\t'*}" ] || return 1
        [ "$e" = "~" ] || [ "$e" = "${old#*$'\t'}" ] || return 1 ;;
      own) [[ "$a" =~ ^[0-9]+$ ]] && [ "${new["own $name"]:--1}" -ge "$a" ] || return 1 ;;   # never fewer books than before
    esac
  done <<<"$1"
  for name in ${lost[@]+"${!lost[@]}"}; do [ -n "$(known_ports "$name" "$1" only)" ] || return 1; done
  # All that was good is so still: then who spoke for the app before does so now.
  [ -n "$(speaker "$1")" ]
}
common() { # ANSWER LATER -> LATER with only those pages that have the same code in both, and "~" where the rest differs
  local line kind name a b c d e old
  local -A was=()
  while IFS=$'\t' read -r kind name a b c d e; do [ "$kind" != page ] || was["$name $a"]="$b $c"$'\t'"$d"$'\t'"$e"; done <<<"$1"
  while IFS= read -r line; do
    IFS=$'\t' read -r kind name a b c d e <<<"$line"
    [ "$kind" = page ] || { printf '%s\n' "$line"; continue; }
    old="${was["$name $a"]:-}"
    [ -n "$old" ] && [ "${old%%$'\t'*}" = "$b $c" ] || continue
    old="${old#*$'\t'}"
    [ "$d" = "${old%%$'\t'*}" ] || d="~"
    [ "$e" = "${old#*$'\t'}" ] || e="~"
    printf 'page\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$a" "$b" "$c" "$d" "$e"
  done <<<"$2"
}
lasting() { # ANSWER NOW -> ANSWER with "left" instead of each page that proves nothing, and one for each that is in NOW alone
  { printf '%s\nnow\n' "$1"; grep '^page' <<<"$2"; } | awk -F '\t' -v OFS='\t' '$0 == "now" { now = 1; next }
    { bad = $1 == "page" && $5 ~ /^(5..|400|421)$/ }
    $1 == "page" && (($2, $3) in seen) { next }
    $1 == "page" { seen[$2, $3] = 1 }
    bad || now { print "left", $2, $3, (bad ? $5 : "~"); next } 1' | LC_ALL=C sort
}
named_pages() { # APP, in its rehearsal -> "page<TAB>service<TAB>port" for each port that its file or its images name: such a one is there at each start.
  # The containers of a rehearsal have only the ports of their images, those of the file are left out there
  local all
  read_spec "$1" || return 2
  all="$(described container)" || return 2
  jq -r --arg trial "$TRIAL" --slurpfile s "$SPEC" "$WORDS"' (.[] | select(labelled("project") == $trial) | labelled("service") as $n | .Config.ExposedPorts // {} | keys[] | [$n, .]),
    ($s[0].services | to_entries[] | .key as $n | .value | (.ports[]? | [$n, (.target | tostring)]), (.expose[]? | [$n, tostring]))
    | .[1] |= split("/")[0] | "page\t\(.[0])\t\(.[1])"' <<<"$all" 2>/dev/null || return 2
}
by_chance() { # ANSWER KNOWN left|rest: Linux gives a program that names no port one from 32768 on, another one at each start. That is no duty.
  # In a rehearsal KNOWN are the ports that the app names; in place those the rehearsal had, "left" or not: with the same number in
  # both it was no chance. These pages as "left", or the rest of ANSWER without them
  printf '%s\nnow\n%s\n' "$2" "$1" | awk -F '\t' -v OFS='\t' -v want="$3" '!now && $0 == "now" { now = 1; next }
    !now { if ($1 == "page" || $1 == "left") known[$2, $3] = 1; next }
    $1 == "page" && $3 >= 32768 && !(($2, $3) in known) { if (want == "left") print "left", $2, $3, ($5 ~ /^5/ ? $5 : "~"); next } want == "rest"'
}
only_by_chance() { # ANSWER of a rehearsal in which another service speaks: the main one has a page of its own, but on a port by chance. It is the
  # one that people use, and whether it is as before nobody asks. 1: it has none; 2: not known
  is_yes "$(awk -F '\t' '$1 == "box" && $6 == "main" { main = $2 } $1 == "left" && $3 >= 32768 { left[$2] = 1 } END { print (main in left ? "yes" : "no") }' <<<"$1")"
}
waited_for() { # ANSWER KNOWN: a page in it has an error of the server (5xx), which may go away. Not one that had it in the rehearsal too
  printf '%s\nnow\n%s\n' "$2" "$1" | awk -F '\t' '$0 == "now" { now = 1 } $1 != "left" || $4 !~ /^5/ { next } !now { known[$2, $3] = 1; next }
    !(($2, $3) in known) { new = 1 } END { exit !new }'
}
check_ahead() { # ANSWER -> DUE: within how many seconds the last of the health checks that are still to come has ended, 0: none is. SOUND: ANSWER as if they had passed
  local line
  DUE=0 SOUND=""
  while IFS= read -r line; do
    if [[ "$line" =~ ^(health$'\t'[^$'\t']*$'\t')starting$'\t'([0-9]{1,9})$ ]]; then
      [ "${BASH_REMATCH[2]}" -le "$DUE" ] || DUE="${BASH_REMATCH[2]}"
      line="${BASH_REMATCH[1]}healthy"
    fi
    SOUND+="${SOUND:+$'\n'}$line"
  done <<<"$1"
}
more_time() { # SENTENCE [SECONDS after it]: that check is all that is missing, so "end" of the loop that asks is a later one, reckoned once. WHY is
  # the sentence, or UNCHECKED if the check comes too late even so ("due" is "cut"): then nothing is known
  local n
  [ "$due" = cut ] && WHY="$UNCHECKED" || WHY="$1"
  if [ -z "$due" ]; then
    n="$(left "$CHECK_WAIT")" due=waits
    [ "$DUE" -le "$n" ] || DUE="$n" due=cut WHY="$UNCHECKED"
    usual="$end" later=$(($(ticks) + DUE + ${2:-0}))
    [ "$later" -ge "$end" ] || later="$end"
  fi
  end="$later"
  [ -z "${UNTIL:-}" ] || UNTIL="$end"
}
no_more_time() { # something else is wrong with the app: from now on it has no more time than any other
  [ -z "$due" ] || end="$usual"
  [ -z "${UNTIL:-}" ] || UNTIL="$end"
}
first_check() { # CONTAINERS in JSON -> within how many seconds the first health check of each has ended, counted from its start. 0: none has one, or nobody knows
  local n
  n="$(jq -r 'def seconds($n; $usual): if ($n // 0) > 0 then $n / 1000000000 | ceil else $usual end;
    [.[].Config.Healthcheck // {} | select((.Test // [])[0] // "NONE" | . != "NONE") | seconds(.StartInterval; 5) as $soon
      | (if seconds(.StartPeriod; 0) > $soon then $soon else [seconds(.Interval; 30), seconds(.StartInterval; 0)] | max end) + seconds(.Timeout; 30) + 5] | max // 0' <<<"$1" 2>/dev/null)"
  [[ "$n" =~ ^[0-9]{1,9}$ ]] && echo "$n" || echo 0
}
settled_answer() { # APP PLACE [KNOWN]: of an app that works, for a page "starting" is no answer yet
  # Lasting is what two looks in a row, a minute apart, have in common to the letter; in a rehearsal three, for its containers are
  # new, and a page that only says "starting" may stay for a minute. If an app says something else each time, three looks must
  # differ in the same places, and those are left out. A page with an error of the server (5xx) is waited for till the end, and is
  # then no proof of anything. So is a main service with nothing to show: it may open its page later than the others.
  local end=$(($(ticks) + PATIENCE)) known="${3:-}" good="" before="" last="" both="" held="" agreed=0 need=1 first="" minute="" now new who fixed="${3:-}" why="$SILENT" rc chance="" due="" usual later DUE SOUND
  [ "$2" != try ] || need=2
  while :; do
    rc=0; now="$(answer "$@")" || rc=$?
    if [ $rc != 0 ]; then
      why="${now#*$'\t'}"
    elif [ "$2" = try ] && [ -z "$fixed" ] && ! fixed="$(named_pages "$1")"; then
      rc=2 why="$UNCLEAR" fixed=""
    else
      # In a rehearsal the containers are new, so all their starts count; in place only those since the first look.
      if [ -z "$first" ]; then first=$(ticks); [ "$2" = try ] || before="$(boxes_in "$now")"; fi
      [ -n "$minute" ] || [ $(($(ticks) - first)) -lt "$STARTING" ] || minute="$(boxes_in "$now")"
      unbroken "$good" "$before" "$now" "$minute" || { rc=$?; cannot "$WHY"; return $rc; }
      chance="$(by_chance "$now" "$fixed" left)" now="$(by_chance "$now" "$fixed" rest)"
      new=""
      if ! in_order "$now"; then
        last="" both="" held="" agreed=0 why="$WHY"
        check_ahead "$now"
        if [ "$DUE" != 0 ] && in_order "$SOUND"; then more_time "$why" $((3 * SECOND_LOOK)); why="$WHY"; else no_more_time; fi
      else
        [ -n "$good" ] || [ "$(speaker "$now")" != main ] || good="$(boxes_in "$now")"
        why="$NO_PROOF" held=""
        if [ -z "$last" ]; then :
        elif [ "$now" = "$last" ]; then new="$now" agreed=$((agreed + 1))
        else
          agreed=0
          if [ -n "$both" ] && [ "$(grep '^page' <<<"$now" | cut -f1-3)" = "$(grep '^page' <<<"$last" | cut -f1-3)" ] && [ "$(common "$both" "$now")" = "$both" ]; then
            new="$both" agreed=$need
          fi
        fi
        [ -z "$last" ] || both="$(common "$last" "$now")"
        last="$now"
      fi
      if [ -n "$new" ]; then
        new="$(lasting "$new" "$now")"
        held="$(printf '%s\n' "$new" ${chance:+"$chance"} | LC_ALL=C sort)" who="$(speaker "$held")"
        if [ "$2" = try ] && [ "$who" = moves ]; then only_by_chance "$held"; [ $? = 1 ] || who="" held=""; fi
        if [ $agreed -ge $need ] && [ -n "$who" ] && { [ "$who" = main ] || [ "$(speaker "$known")" = "$who" ]; } && ! waited_for "$new" "$known"; then   # a page by chance is not waited for: its port is never known
          printf '%s\n' "$held"; return 0
        fi
      fi
    fi
    if [ "$(ticks)" -ge "$end" ]; then
      [ $rc != 0 ] || [ -z "$held" ] || [ -z "$(speaker "$held")" ] || { printf '%s\n' "$held"; return 0; }
      cannot "$why"; [ $rc != 2 ] && [ "$why" != "$UNCHECKED" ] || return 2; return 1
    fi
    if [ -n "$last" ]; then sleep "$SECOND_LOOK"; else nap_short; fi
  done
}
works() { # APP PLACE OLD [still]: 0, or 1 and 2 with WHY. Its containers were made or started a moment ago.
  # "still": they have run for longer, after a power cut for instance. How often Docker had to start them before this look does not
  # count then, nor do the books: since OLD was written down, some may have been deleted on purpose.
  local want="$3" long="$PATIENCE" end now good="" before="" first="" minute="" rc due="" usual later steady="" odd="" open="" DUE SOUND UNTIL=""
  local sick=$'\nhealth\t[^\t\n]*\tunhealthy\n'
  WHY="$UNCLEAR"; now="$(speaker "$want")" || return 2
  WHY="$NO_PROOF"; [ -n "$now" ] || return 1
  if [ "${4:-}" = still ]; then WHY="$UNCLEAR"; want="$(awk -F '\t' '$1 == "own" { print $1 "\t" $2 "\t0"; next } 1' <<<"$want")" && [ -n "$want" ] || return 2; fi
  # The network of the house rests on these two.
  if [ "$2" = here ] && [[ $'\n'"$want" = *$'\nown\t'@(adguard|tailscale)$'\t'* ]] && [ "$long" -gt 90 ]; then long=90; fi
  end=$(($(ticks) + long)); UNTIL=$end
  while :; do
    rc=0; now="$(answer "$1" "$2" "$want" only)" || rc=$?
    if [ $rc = 0 ]; then
      if [ -z "$first" ]; then first=$(ticks); [ "${4:-}" != still ] || before="$(boxes_in "$now")"; fi
      [ -n "$minute" ] || [ $(($(ticks) - first)) -lt "$STARTING" ] || minute="$(boxes_in "$now")"
      unbroken "$steady" "$before" "$now" "$minute" || return
      ! same_answer "$want" "$now" || break
      WHY="$FELL"; ! all_run "$now" || WHY="$DIFFERS"
      check_ahead "$now"
      if [ "$DUE" != 0 ] && same_answer "$want" "$SOUND"; then
        more_time "$DIFFERS"; odd="" open=""
        # It is as before but for that check, and the minutes of its start are over: whatever stops now has fallen.
        [ -z "$minute" ] || [ -n "$steady" ] || steady="$(boxes_in "$now")"
      # While a check is waited for, many looks are taken, and one page that is slow or odd in a single one is no fault yet: it must be so
      # still SECOND_LOOK later. What has stopped is known at once, and so is the word of a health check itself.
      elif [ -z "$due" ] || [ "$WHY" = "$FELL" ] || [[ $'\n'"$now"$'\n' =~ $sick ]]; then no_more_time; open=""
      elif [ -z "$odd" ]; then
        odd="$(ticks)" open=1
        [ "$UNTIL" -ge $((odd + SECOND_LOOK + 10)) ] || UNTIL=$((odd + SECOND_LOOK + 10))   # a slow page needs its seconds in the second look too
      elif [ $(($(ticks) - odd)) -ge "$SECOND_LOOK" ]; then no_more_time; open=""; fi
    else
      WHY="${now#*$'\t'}"
    fi
    # "open": one odd look and no second one yet. Then the time is not over, but for a look that could not be made.
    if [ "$(ticks)" -ge "$end" ] && [ "$open $rc" != "1 0" ]; then [ $rc != 2 ] && [ "$WHY" != "$UNCHECKED" ] || return 2; return 1; fi
    nap_short
  done
  good="$(boxes_in "$now")" WORKED=""
  sleep "$SECOND_LOOK"
  # An app that is busy may be silent for a moment, so it is asked again for as long as that. But nothing may have fallen meanwhile.
  end=$(($(ticks) + SECOND_LOOK)); UNTIL=$((end + 10))
  while :; do
    rc=0; now="$(answer "$1" "$2" "$want" only)" || rc=$?
    if [ $rc = 0 ]; then
      unbroken "$good" "" "$now" "" || return
      WHY=""
      # shellcheck disable=SC2034  # read by src/tidy-move.sh
      if same_answer "$want" "$now"; then WORKED="$good"; return 0; fi
      WHY="$DIFFERS"
    else
      WHY="${now#*$'\t'}"
    fi
    if [ "$(ticks)" -ge "$end" ]; then [ $rc != 2 ] || return 2; return 1; fi
    nap_short
  done
}
