#!/bin/bash
# How a new version takes the place of the old one, and how the old one comes back with its data.
# Read by src/tidy after src/tidy-update.sh, which has tried the new version on a copy before. Functions only. Whoever calls them holds the
# lock and has called finish_rest. All of them set WHY, a sentence without names, so none may run in a subshell.
#   move APP IMAGES       the change itself, after "passes". 0: the new version works. 1: the old one is back and works, the new one is refused
#                         for seven days. 2: not known yet, finish_all looks again. 3: not even the old one works, the copy stays. 4: nothing
#                         was changed
#   finish_all            what a night that was cut off, or could not tell, has left. The first thing of every night, whatever the settings say;
#                         it needs no network, no clock and no registry. 1: something is still not finished
#   unfinished APP        0: it is in the middle of a change
#   back_app APP [--yes]  "tidyhome tidy back" for a person. 0: done; 1: it does not work now; 2: nothing was changed
#   refuse APP TAG [always], refused APP TAG, refusals APP     versions that are not to be taken: for seven days, or for good. An image
#                         that has no tag of its own goes by its digest, sha256:…
#   clean_copies          a step of the night: copies older than 7 days and set-aside data older than 30 go
#
# The copy of an app before its last update is $COPIES/kept/APP, a folder with what "take" makes (data, folders, whole), and
#   format               the number of this form: a version of TidyHome that does not know it leaves the copy alone
#   docker-compose.yml   the file as it was; new.yml: as the update makes it
#   images               service, image, its id, new image, its id: a line for each service that moves, with tabs
#   boxes                service and restart policy, for all of its containers
#   binds                the folders in the file, to notice when a person has changed them
#   answer               what the app answered just before, to compare with
# and the marks, each of them on the disk before the next thing is done:
#   started      from now on the file, a tag or a container may be of the new version. Holds a number that no other copy has
#   back         the way back has begun: the folders of the app may be a mix of two moments, so nothing of it may start
#   data-back    the folders are whole again and old. Holds which containers had last run when
#   good         the new version works
# An update is unfinished exactly while "started" is there and "good" is not. A copy that is not needed any more leaves "kept" in one
# piece and is deleted in $COPIES/gone, so half a copy never stands there. $COPIES/aside/APP/DATE has what a way back has replaced.
# Never here: "compose down", "docker volume rm", "prune", "docker rm" of a container that has ever run.
# shellcheck disable=SC2016  # $ in single quotes: variables of jq and awk
FORM=1
KEEP_KEPT=$((7 * 86400)) KEEP_ASIDE=$((30 * 86400))
PANEL="${TIDYHOME_PANEL:-/run/casaos/app-management.url}"   # where ZimaOS says at which port its panel is asked. Another place only for a test
HAND="it was changed by hand meanwhile" TORN="its copy is not as it was made"
KEPT="" ASIDE="" SIDE="" MOVING=()

at_step() { :; }   # NAME: between two steps. A test pulls the plug here

# --- versions that are not to be taken: the file refused-APP, lines "second|always<TAB>tag"
refusals() { # APP -> those that hold now, a line each
  local at tag clock
  [ -e "$(state "refused-$1")" ] || return 0
  clock="$(by_clock)"
  while IFS=$'\t' read -r at tag; do
    [ -n "$tag" ] || continue
    # A second that lies ahead: the clock was wrong then or is now. Not known is refused.
    [[ "$at" =~ ^[1-9][0-9]{0,15}$ ]] && [ "$at" -le "$clock" ] && [ $((clock - at)) -ge "$WEEK" ] || printf '%s\n' "$tag"
  done <"$(state "refused-$1")"
}
refused() { refusals "$1" | grep -qxF -- "$2"; }   # APP TAG
refuse() { # APP TAG [always]. 1: it could not be written down
  local at tag now text=""
  named "$1" && [ -n "$2" ] || return 1
  now="$(by_clock)"; [ "${3:-}" != always ] || now=always
  if [ -e "$(state "refused-$1")" ]; then
    while IFS=$'\t' read -r at tag; do
      if [ "$tag" = "$2" ]; then [ "$at" != always ] || now=always; continue; fi
      ! refused "$1" "$tag" || text+="$at"$'\t'"$tag"$'\n'
    done <"$(state "refused-$1")"
  fi
  keep "refused-$1" "$text$now"$'\t'"$2"
}
refuse_new() { # APP [always], after read_kept: the version its copy was made for, by its tag and by the number of its image. That may be had under another digest too
  local name id
  IFS=$'\t' read -r _ _ _ name id <"$KEPT/images"
  refuse "$1" "$(version_of "$name")" "${2:-}" && refuse "$1" "$id" "${2:-}" && return
  journal "$1: that a version is refused could not be written down"; return 1
}
version_of() { # IMAGE -> its digest, or else its tag
  local name="${1##*/}"
  if [[ "$1" = *@* ]]; then echo "${1#*@}"; elif [[ "$name" = *:* ]]; then echo "${name#*:}"; else echo latest; fi
}

# --- the copy that is kept
mark() { # NAME TEXT: a mark in $KEPT, whole and on the disk, or not there
  copies_ready "$KEPT" && printf '%s\n' "$2" 2>/dev/null >"$KEPT/$1.new" && sync "$KEPT/$1.new" 2>/dev/null && mv -f "$KEPT/$1.new" "$KEPT/$1" && sync "$KEPT" 2>/dev/null && return
  WHY="its copy cannot be written to"; return 1
}
unmark() { copies_ready "$KEPT" && rm -f "${KEPT:?}/$1" 2>/dev/null && sync "$KEPT" 2>/dev/null && return; WHY="its copy cannot be written to"; return 1; }   # NAME
unfinished() { [ -e "$COPIES/kept/$1/started" ] && [ ! -e "$COPIES/kept/$1/good" ]; }
folder_in() { # PATH in $COPIES: is made, with those above it
  local at="$COPIES" part parts
  IFS=/ read -ra parts <<<"${1#"$COPIES/"}"
  for part in "${parts[@]}"; do
    copies_ready "$at" || return 1
    at+="/$part"
    [ -d "$at" ] || mkdir -m 700 -- "$at" 2>/dev/null || { WHY="the folder for the copies cannot be written to"; return 1; }
  done
  copies_ready "$1"
}
bury() { # NAME in $COPIES, "kept/APP" for instance: it goes. First in one piece out of its place, or a power cut would leave half of it there
  local to="$COPIES/gone/${1##*/}" from="$COPIES/$1"
  folder_in "$COPIES/gone" && copies_ready "$from" || return 1
  { [ ! -e "$to" ] && [ ! -L "$to" ]; } || wipe "$to" || return 1
  mv -T -- "$from" "$to" 2>/dev/null && sync "${from%/*}" "$COPIES/gone" 2>/dev/null || { WHY="the folder for the copies cannot be written to"; return 1; }
  at_step buried
  ! wipe "$to" || rmdir "$COPIES/gone" 2>/dev/null || :   # what stays there is no copy any more, and finish_all tries again
}
new_aside() { # APP -> ASIDE, a new folder for what is set aside now
  local name n=1
  name="$(date +%Y-%m-%d-%H%M%S)" ASIDE="$COPIES/aside/$1/$name"
  while [ -e "$ASIDE" ] || [ -L "$ASIDE" ]; do n=$((n + 1)); ASIDE="$COPIES/aside/$1/$name-$n"; done
  folder_in "$COPIES/aside/$1"
}
lay_aside() { # APP: a person has changed the app. Its copy is not for this app any more, and stays for 30 days in case it is missed
  new_aside "$1" && copies_ready "$COPIES/kept/$1" && mv -T -- "$COPIES/kept/$1" "$ASIDE" 2>/dev/null && sync "$COPIES/kept" "${ASIDE%/*}" 2>/dev/null && return
  WHY="the folder for the copies cannot be written to"; return 1
}
read_kept() { # APP -> KEPT and MOVING, the services that move. 1: that is no copy to go back to
  local service old was new now n kind from
  KEPT="$COPIES/kept/$1" MOVING=()
  named "$1" && copies_ready "$KEPT" || return 1
  WHY="its copy was made by another version of TidyHome"
  [ "$(cat "$KEPT/format" 2>/dev/null)" = "$FORM" ] || return 1
  WHY="$TORN"
  [ -s "$KEPT/whole" ] && [ -f "$KEPT/docker-compose.yml" ] && [ -f "$KEPT/new.yml" ] && [ -f "$KEPT/folders" ] && [ -s "$KEPT/images" ] &&
    [ -s "$KEPT/boxes" ] && [ -s "$KEPT/binds" ] && [ -s "$KEPT/answer" ] || return 1
  while IFS=$'\t' read -r service old was new now; do
    named "$service" && [ -n "$old" ] && [ -n "$new" ] && [[ "$was $now" =~ ^sha256:[0-9a-f]{64}\ sha256:[0-9a-f]{64}$ ]] || return 1
    MOVING+=("$service")
  done <"$KEPT/images"
  while IFS=$'\t' read -r n kind from; do
    [[ "$n" =~ ^[1-9][0-9]*$ && "$from" = /*/* ]] || return 1
    [ "$kind" = out ] || { [ "$kind" = copy ] && [ ! -L "$KEPT/data/$n" ] && { [ -d "$KEPT/data/$n" ] || [ -f "$KEPT/data/$n" ]; }; } || return 1
  done <"$KEPT/folders"
  WHY=""
}

# --- docker-compose.yml: only the images change, and only of the services that move
# Reads IMAGES (service, image, new image) and the file. A line counts where Compose would read it: directly below a service. The same
# words in a comment, in a label or in another part of the file stay. any=1: whatever version of that image stands there.
SWAP='function repo(n) { sub(/@.*/, "", n); sub(/:[^\/]*$/, "", n); return n }
  FNR == NR { old[$1] = $2; new[$1] = $3; next }
  { bare = $0; sub(/\r$/, "", bare) }
  bare ~ /^[ \t]*(#.*)?$/ { print; next }
  { match(bare, /[^ ]/); depth = RSTART }
  depth == 1 { on = (bare ~ /^services:[ \t]*(#.*)?$/); level = 0; inner = 0; name = ""; print; next }
  !on { print; next }
  !level { level = depth }
  depth == level { name = substr(bare, depth); sub(/[ \t]*:([ \t].*)?$/, "", name); gsub(/^["\047]|["\047]$/, "", name); inner = 0; print; next }
  !inner { inner = depth }
  depth == inner && (name in new) && bare ~ /^ *image:[ \t]/ {
    match($0, /^ *image:[ \t]+["\047]?/); head = substr($0, 1, RLENGTH); rest = substr($0, RLENGTH + 1)
    match(rest, /^[^ \t\r"\047]*/); word = substr(rest, 1, RLENGTH); rest = substr(rest, RLENGTH + 1)
    if ((word == old[name] || (any && repo(word) == repo(new[name]))) && rest ~ /^["\047]?([ \t]+#.*|[ \t]*)\r?$/) { print head new[name] rest; next }
  }
  { print }'
swapped() { # FILE IMAGES [any]: the file with the new images. What it prints ends as the file does, with or without a line end
  local text
  text="$(LC_ALL=C awk -F '\t' -v any="${3:+1}" "$SWAP" <(printf '%s\n' "$2") "$1" 2>/dev/null && echo x)" && [ -n "$text" ] || return 1
  text="${text%x}"
  [ -z "$(tail -c 1 "$1")" ] || text="${text%$'\n'}"
  printf %s "$text"
}
pairs() { # [back]: from the copy, "service<TAB>image<TAB>new image" of those whose line in the file changes; back: the other way round
  awk -F '\t' -v back="${1:-}" 'index($4, "@") == 0 { print $1 "\t" (back ? $4 "\t" $2 : $2 "\t" $4) }' "$KEPT/images"
}
put() { # PATH TEXTFILE: this text takes the place of what the file holds. Owner and rights stay, and a power cut leaves the one or the other
  [ -f "$1" ] && [ ! -L "$1" ] || return 1
  ! cmp -s "$1" "$2" || return 0
  { rm -f "$1.tidyhome" && cp -p -- "$1" "$1.tidyhome" && cat "$2" >"$1.tidyhome" && cmp -s "$2" "$1.tidyhome" && sync "$1.tidyhome" && mv -f -- "$1.tidyhome" "$1" && sync "${1%/*}"; } 2>/dev/null && return
  rm -f "$1.tidyhome" 2>/dev/null; return 1
}
BINDS='.services | map_values([.volumes[]? | [.type, .source, .target, (.read_only == true)]])'
new_file() { # APP IMAGES FILE: FILE becomes its docker-compose.yml with the new images. 1: more than that would change, or less
  local file="$APPS/$1/docker-compose.yml" there docker back
  WHY="its image is not written out in docker-compose.yml"
  back="$(awk -F '\t' '{ print $1 "\t" $3 "\t" $2 }' <<<"$2")"
  swapped "$file" "$2" >"$3" && swapped "$3" "$back" | cmp -s - "$file" || return 1
  # Read by Compose both files must be the same, but for these images.
  docker="$(type -P docker)" && there="$(cd "$APPS/$1" && timeout 60 env -i AppID="$1" DOCKER_CONFIG="$DESK/docker" \
    "$docker" compose -f "$3" --project-directory "$APPS/$1" config --format json 2>/dev/null </dev/null)" || return 1
  is_true --arg images "$2" --slurpfile s "$SPEC" "$WORDS"' . as $new | [$images | split("\n")[] | split("\t")] as $all
    | all($all[]; . as $i | ($new.services[$i[0]].image | said) == $i[2])
      and (reduce $all[] as $i ($new; .services[$i[0]].image = $s[0].services[$i[0]].image)) == $s[0]' <<<"$there" || return 1
  WHY=""
}

# --- its containers
# id, service, "-" for one that stays or old, new, other by its image, never or ran, its state, when it was started last
STANDS='($images | split("\n") | map(split("\t") | {key: .[0], value: .}) | from_entries) as $moves
  | .[] | (labelled("service") // "-") as $n | $moves[$n] as $m
  | [.Id, $n, (if $m == null then "-"
      elif $m[3] | contains("@") then (if .Image == $m[2] then "old" elif .Image == $m[4] then "new" else "other" end)
      else (.Config.Image | image) as $i | if $i == ($m[1] | image) then "old" elif $i == ($m[3] | image) then "new" else "other" end end),
    (if .State.StartedAt | startswith("0001-") then "never" else "ran" end), .State.Status, .State.StartedAt] | @tsv'
STAND=""
stands() { # APP, after read_kept -> STAND, a line for each of its containers. 1: that cannot be told
  local all
  STAND=""
  read_spec "$1" || return 1
  WHY="$SILENT"
  all="$(own_boxes "$1")" && [ -n "$all" ] && STAND="$(jq -r --arg images "$(cat "$KEPT/images")" "$WORDS$STANDS" <<<"$all" 2>/dev/null)" || return 1
  WHY=""
}
these() { awk -F '\t' "$1 { print \$1 }" <<<"$STAND"; }   # CONDITION of awk -> the ids of those containers
halt() { # APP: all of it stands still, and Docker does not start it by itself, not even after a power cut. 1: that is not proved
  local ids what
  stands "$1" || return 1
  # With "always" Docker would start a stopped container again when the server starts, on whatever its folders hold then.
  mapfile -t ids < <(these '$1 != ""')
  [ "${#ids[@]}" != 0 ] || return 0
  WHY="it cannot be stopped"
  dock 60 update --restart=no "${ids[@]}" >/dev/null || return 1
  for what in '$3 != "-"' '$3 == "-"'; do   # the app before the database it writes to
    mapfile -t ids < <(these "$what")
    [ "${#ids[@]}" = 0 ] || dock 180 stop -t 120 "${ids[@]}" >/dev/null
  done
  stands "$1" || return 1
  WHY="it cannot be stopped"
  mapfile -t ids < <(these '$1 != ""')
  what="$(dock 60 inspect -f '{{.State.Running}} {{.State.Paused}} {{.State.Restarting}} {{.HostConfig.RestartPolicy.Name}}' "${ids[@]}" | sort -u)" &&
    [ "$what" = "false false false no" ] || return 1
  WHY=""
}
unborn() { # APP: containers of the new version that have never run, from a change that was cut off, go. They hold nothing
  local ids
  stands "$1" || return 1
  mapfile -t ids < <(these '$3 == "new" && $4 == "never"')
  [ "${#ids[@]}" = 0 ] || dock 60 rm "${ids[@]}" >/dev/null || { WHY="$SILENT"; return 1; }
}
policies() { # APP: what "halt" has taken away comes back
  local service policy ids
  stands "$1" || return 1
  while IFS=$'\t' read -r service policy; do
    mapfile -t ids < <(awk -F '\t' -v n="$service" '$2 == n { print $1 }' <<<"$STAND")
    [ "${#ids[@]}" = 0 ] || dock 60 update --restart="$policy" "${ids[@]}" >/dev/null || { WHY="$SILENT"; return 1; }
  done <"$KEPT/boxes"
}
up() { # APP: the services that move are made anew where the file says something else, and started. The others are not touched
  local rc=0
  compose 600 "$1" up -d --no-deps --pull never --no-build "${MOVING[@]}" >/dev/null 2>"$DESK/.up.said" || rc=$?
  [ $rc = 0 ] || journal "$1: Compose said: $(tail -n 1 "$DESK/.up.said" | LC_ALL=C tr -c ' -~' ' ')"
  WHY="it could not be started"
  return $rc
}
wake() { # APP: it starts again as its file says, first those that stay
  local ids all _
  stands "$1" || return 1
  mapfile -t ids < <(these '$3 == "-" && $5 != "running"')
  WHY="it could not be started"
  if [ "${#ids[@]}" != 0 ]; then
    dock 180 start "${ids[@]}" >/dev/null || return 1
    for _ in {1..60}; do   # two minutes for a database with a health check
      all="$(dock 60 inspect "${ids[@]}")" && is_true 'any(.[]; .State.Health.Status == "starting")' <<<"$all" || break
      sleep 2
    done
  fi
  up "$1" && policies "$1"
}
alone() { # APP: Compose would touch nothing but the services that move. It takes the network of an app away, when that was made by another program, and
  # makes it anew: whoever else is in it would stay without one, or it cannot go, and the app is down
  local said nets all
  WHY="Compose cannot make it anew"
  said="$(compose 120 "$1" --dry-run up -d --no-deps --pull never --no-build "${MOVING[@]}" 2>&1 >/dev/null)" && all="$(described container)" || return 1
  nets="$(awk '{ for (i = 1; i + 2 <= NF; i++) if ($i == "Network" && $(i + 2) ~ /^Remov/) print $(i + 1) }' <<<"$said" | sort -u)"
  [ -n "$nets" ] || { WHY=""; return 0; }
  WHY="its network would have to be made anew, and it is not alone in it"
  is_true --arg dir "$APPS/$1" --arg nets "$nets" --arg moving "$(printf '%s\n' "${MOVING[@]}")" "$WORDS"' ($nets | split("\n")) as $n | ($moving | split("\n")) as $m
    | all(.[] | select(.NetworkSettings.Networks // {} | keys | any(.[]; . as $k | any($n[]; . == $k)));
        labelled("project.working_dir") == $dir and (labelled("service") as $s | any($m[]; . == $s)))' <<<"$all" || return 1
  WHY=""
}
as_kept() { # APP, after read_kept -> SIDE: old, new, or other when a person has changed it since. 1: that cannot be told, and WHY says so
  local now
  SIDE=other
  [ -d "$APPS/$1" ] && [ -e "$APPS/$1/docker-compose.yml" ] || return 0
  read_spec "$1" || return 1
  # Anything else in the file is its owner's business and stays; other folders would not fit the copy.
  [ "$(jq -Sc "$BINDS" "$SPEC" 2>/dev/null)" = "$(cat "$KEPT/binds")" ] || return 0
  now="$(jq -r --arg images "$(cat "$KEPT/images")" "$WORDS"' .services as $s | [$images | split("\n")[] | split("\t") | . as $i | ($s[$i[0]].image // "" | said) as $has
    | if $i[3] | contains("@") then (if $has == $i[1] then "same" else "other" end) elif $has == $i[1] then "old" elif $has == $i[3] then "new" else "other" end]
    | unique - ["same"] | if . == [] then "old" elif length == 1 then .[0] else "other" end' "$SPEC" 2>/dev/null)" || { WHY="its docker-compose.yml cannot be read"; return 1; }
  stands "$1" || return 1
  [ -z "$(these '$3 == "other"')" ] || now=other
  SIDE="$now"
}

# --- the change
packed() { # APP IMAGES FOLDER: what belongs into a kept copy beside the data. 1: the update is not one that could be taken back
  local moving boxes list service new was old id
  read_spec "$1" && moving="$(movers "$1")" || { [ -n "$WHY" ] || WHY="${moving#*$'\t'}"; return 1; }
  WHY="its images cannot be told"
  [ "$(cut -f1 <<<"$2" | sort)" = "$(sort <<<"$moving")" ] && boxes="$(own_boxes "$1")" || return 1
  list="$(jq -r "$WORDS"'.[] | [labelled("service"), "\(.HostConfig.RestartPolicy.Name | if . == "" or . == null then "no" else . end)\(
    if .HostConfig.RestartPolicy.MaximumRetryCount // 0 | . > 0 then ":\(.HostConfig.RestartPolicy.MaximumRetryCount // 0)" else "" end)"] | @tsv' <<<"$boxes" 2>/dev/null)" && [ -n "$list" ] || return 1
  printf '%s\n' "$list" >"$3/boxes" || return 1
  while IFS=$'\t' read -r -u 3 service new; do
    [[ "$new" =~ ^[A-Za-z0-9][A-Za-z0-9._/:@-]*$ ]] || return 1
    old="$(jq -r --arg n "$service" "$WORDS"'.services[$n].image | said' "$SPEC" 2>/dev/null)" &&
      was="$(jq -r --arg n "$service" "$WORDS"'first(.[] | select(labelled("service") == $n)).Image' <<<"$boxes" 2>/dev/null)" && [ -n "$old" ] || return 1
    WHY="the image it runs with is not on this server any more"; [ "$(image_id "$was")" = "$was" ] && [ -n "$was" ] || return 1
    WHY="the new version is not on this server"; id="$(image_id "$new")" && [ -n "$id" ] || return 1
    WHY="its images cannot be told"
    [ "$old" != "$new" ] || return 1
    printf '%s\t%s\t%s\t%s\t%s\n' "$service" "$old" "$was" "$new" "$id"
  done 3<<<"$2" >"$3/images" || return 1
  KEPT="$3"; mapfile -t MOVING <<<"$moving"
  if [ -n "$(pairs)" ]; then new_file "$1" "$(pairs)" "$3/new.yml" || return 1; else cp -- "$APPS/$1/docker-compose.yml" "$3/new.yml" || return 1; fi
  WHY="its data could not be copied"
  cp -p -- "$APPS/$1/docker-compose.yml" "$3/docker-compose.yml" 2>/dev/null && jq -Sc "$BINDS" "$SPEC" >"$3/binds" && echo "$FORM" >"$3/format" && alone "$1"
}
tags_to() { # 3|5: the tags that are fetched anew stand for the images in this column. 1: Docker does not do it
  local service old was new now to
  while IFS=$'\t' read -r -u 3 service old was new now; do
    to="$was"; [ "$1" = 3 ] || to="$now"
    # On the way back also a plain one, if somebody has taken it away or given it to another image.
    [[ "$new" = *@* ]] || [ "$1" = 3 ] || continue
    [ "$(image_id "$old")" = "$to" ] || { dock 60 tag "$to" "$old" >/dev/null; [ "$(image_id "$old")" = "$to" ]; } || { WHY="the image of one of its versions is not on this server any more"; return 1; }
  done 3<"$KEPT/images"
}
back_file() { # APP: its docker-compose.yml names the images from before. What a person has changed in it beside them stays
  local file="$APPS/$1/docker-compose.yml"
  WHY="its docker-compose.yml could not be changed back"
  if cmp -s "$file" "$KEPT/new.yml"; then put "$file" "$KEPT/docker-compose.yml"; return; fi
  ! cmp -s "$file" "$KEPT/docker-compose.yml" || return 0
  [ -n "$(pairs)" ] || return 0
  swapped "$file" "$(pairs back)" >"$DESK/.back.yml" && put "$file" "$DESK/.back.yml"
}
silent() { described container >/dev/null && return 1; WHY="$SILENT"; return 2; }   # after something failed: 2, it was Docker that said nothing; else 1
come_back() { # APP [still]: its data are the old ones, because they have come back or the new version has never run. Now the file, the tags and
  # its start; when it works the copy goes. 0; 1: it does not work, the copy stays; 2: not known yet
  local rc=0
  rm -f "$APPS/$1/docker-compose.yml.tidyhome"
  back_file "$1" || return 1
  at_step file-back
  tags_to 3 && unborn "$1" || { silent; return; }
  at_step tags-back
  wake "$1" || { silent; return; }
  at_step woken
  works "$1" here "$(cat "$KEPT/answer")" ${2:+"$2"} || rc=$?
  [ $rc = 0 ] || return $rc
  panel "$1" back
  bury "kept/$1" || return 2
  WHY=""
}
move() { # APP IMAGES
  local at="$COPIES/try" known="$ANSWER" there rc=0 why new
  on_guard
  WHY="there is no new version for it"; [ -n "$2" ] || return 4
  WHY="its last update is not finished"; ! unfinished "$1" || return 4
  runs "$1" && faithful "$1" || return 4
  WHY="it is taking in new books"; ! importing "$1" || return 4
  there="$(settled_answer "$1" here "$known")" || { WHY="${there#*$'\t'}"; return 4; }
  new="$(not_asked "$there")"; [ -z "$new" ] || journal "$1: these pages prove nothing and are not compared: $new"
  # The copy once more, over the one of the rehearsal: only what differs. Last of all, so that little is lost if the old version comes back.
  take "$1" "$at" || return 4
  printf '%s\n' "$FOLDERS" | grep . >"$at/folders"
  packed "$1" "$2" "$at" && printf '%s\n' "$there" >"$at/answer" || { wipe "$at"; return 4; }
  WHY="its data could not be copied"
  heard 600 sync -f -- "$at" && folder_in "$COPIES/kept" && { [ ! -e "$COPIES/kept/$1" ] || bury "kept/$1"; } &&
    mv -T -- "$at" "$COPIES/kept/$1" 2>/dev/null && sync "$COPIES" "$COPIES/kept" 2>/dev/null && read_kept "$1" || { wipe "$at"; return 4; }
  at_step copied
  # On the disk before the file or a tag changes: without this mark the new version has never run.
  mark started "$(date +%s)-$RANDOM$RANDOM" || { bury "kept/$1"; WHY="its copy cannot be written to"; return 4; }
  at_step started
  new="$(version_of "$(cut -f4 "$KEPT/images" | head -n 1)")"
  WHY="its docker-compose.yml could not be changed"
  if ! { put "$APPS/$1/docker-compose.yml" "$KEPT/new.yml" && at_step filed && tags_to 5; }; then
    why="$WHY"
    come_back "$1" still || rc=$?
    case $rc in 0) WHY="$why"; return 4 ;; 2) return 2 ;; *) return 3 ;; esac
  fi
  at_step changed
  up "$1" || rc=$?
  at_step up
  if [ $rc = 0 ] && stands "$1" && [ "$(these '$3 == "new"' | wc -l)" = "${#MOVING[@]}" ] && [ -z "$(these '$3 == "old" || $3 == "other"')" ]; then
    works "$1" here "$there" || rc=$?
    case $rc in
      0) mark good "$new" || return 2
        at_step good
        panel "$1"
        WHY=""; return 0 ;;
      2) return 2 ;;
    esac
  else
    stands "$1" || return 2
    WHY="the new version could not be started"
  fi
  why="$WHY" rc=0
  refuse_new "$1"
  if [ -z "$(these '$3 == "new" && $4 == "ran"')" ]; then come_back "$1" || rc=$?; else back "$1" || rc=$?; fi
  case $rc in
    0) WHY="$why"; return 1 ;;
    2) return 2 ;;
    *) journal "$1: $why; the version before did not come back: $WHY. Its data from before are in $COPIES/kept/$1"; return 3 ;;
  esac
}

# --- the way back
kb() { local n; n="$(set -o pipefail; timeout 1800 du -sk -- "$1" 2>/dev/null | cut -f1)" && [[ "$n" =~ ^[0-9]{1,15}$ ]] && echo "$n"; }   # PATH -> how much is in it
room_back() { # after read_kept: there is room to bring the data back and to set aside what is there now. Both lie on the disk together
  local n kind from size has here="" free margin=$((SPARE / 30)) need=0 sum rc=0 both=()
  here="$(stat -c %d -- "$COPIES")" || return 1
  local -A asked=()
  while IFS=$'\t' read -r -u 3 n kind from; do
    [ "$kind" = copy ] || continue
    size="$(kb "$KEPT/data/$n")" && has="$(kb "$from")" || return 1
    # On the disk of the copies the old files only change their place; from another disk they are copied there.
    if [ "$(stat -c %d -- "$from")" = "$here" ]; then asked["$COPIES"]=$((${asked["$COPIES"]:-0} + size))
    else asked["$COPIES"]=$((${asked["$COPIES"]:-0} + has)) asked["$from"]=$size; fi
  done 3<"$KEPT/folders"
  for from in ${asked[@]+"${!asked[@]}"}; do free="$(free_at "$from")" || return 1; [ "$free" -ge $((asked["$from"] + margin)) ] || rc=1; done
  [ $rc != 0 ] || return 0
  # Not for all of it. Mostly little has changed since, so it is looked at more closely.
  while IFS=$'\t' read -r -u 3 n kind from; do
    [ "$kind" = copy ] || continue
    [ "$(stat -c %d -- "$from")" = "$here" ] || return 1
    both=("$KEPT/data/$n" "$from"); [ ! -d "$from" ] || both=("$KEPT/data/$n/" "$from/")
    sum="$(set -o pipefail; LC_ALL=C timeout 1800 rsync -naHAXS --numeric-ids --checksum --stats --no-human-readable -- "${both[@]}" </dev/null 2>/dev/null |
      awk -F ': ' '/^Total transferred file size/ { gsub(/[^0-9]/, "", $2); print $2 }')" && [ -n "$sum" ] || return 1
    need=$((need + sum / 1024 + 1))
  done 3<"$KEPT/folders"
  free="$(free_at "$COPIES")" && [ "$free" -ge $((need + margin)) ]
}
way_open() { # APP: everything the way back needs is there. Asked before the first byte changes, for "rsync --delete" to a wrong place would empty it
  local n kind from all service old was new now binds
  read_kept "$1" && as_kept "$1" || return 1
  [ "$SIDE" != other ] || { WHY="$HAND"; return 1; }
  while IFS=$'\t' read -r -u 3 service old was new now; do
    [ "$(image_id "$was")" = "$was" ] || { WHY="the image of the version before is not on this server any more"; return 1; }
  done 3<"$KEPT/images"
  mounts && all="$(described container)" || { WHY="$SILENT"; return 1; }
  binds="$(jq -r --arg dir "$APPS/$1" "$WORDS"'.[] | select(labelled("project.working_dir") != $dir) | .Mounts[]? | select(.Type == "bind" and .RW != false) | .Source' <<<"$all" 2>/dev/null)" || return 1
  [ -z "$binds" ] || binds="$(tr '\n' '\0' <<<"$binds" | xargs -0 realpath -m -- 2>/dev/null)" || { WHY="the folders of the other apps cannot be told"; return 1; }
  while IFS=$'\t' read -r -u 3 n kind from; do
    [ "$kind" = copy ] || continue
    lies "$from" || return 1
    WHY="one of its folders is not where it was"
    [ "$REAL" = "$from" ] && { { [ -d "$from" ] && [ -d "$KEPT/data/$n" ]; } || { [ -f "$from" ] && [ -f "$KEPT/data/$n" ]; }; } || return 1
    WHY="another app uses one of its folders now"
    while IFS= read -r now; do
      [ -n "$now" ] || continue
      # As data_of has it: a file manager sees the folders of all apps and shares nothing with this one.
      ! inside "$from" "$ROOT/DATA/AppData" || ! window "$now" || continue
      ! inside "$now" "$from" && ! inside "$from" "$now" || return 1
    done <<<"$binds"
  done 3<"$KEPT/folders"
  WHY="there is not enough free room to bring its data back"
  room_back || return 1
  WHY=""
}
data_back() { # APP, all of it stands still: its folders become what they were. What is there now goes to ASIDE, by the number of its folder
  local n kind from rc=0 to both
  new_aside "$1" && folder_in "$ASIDE/data" && cp -- "$KEPT/folders" "$ASIDE/folders" || return 1
  while IFS=$'\t' read -r -u 3 n kind from; do
    [ "$kind" = copy ] || continue
    both=("$KEPT/data/$n" "$from"); [ ! -d "$from" ] || both=("$KEPT/data/$n/" "$from/")
    to="$ASIDE/data/$n"
    WHY="its data could not be brought back"
    # By content: a file may have been changed without its time or its size telling of it.
    heard 7200 rsync -aHAXS --numeric-ids --delete-before --checksum --backup --backup-dir="$to" -- "${both[@]}" || rc=$?
    [ $rc = 0 ] && heard 600 sync -f -- "$from" || return 1
    at_step one-back
  done 3<"$KEPT/folders"
  heard 600 sync -f -- "$COPIES" || return 1
  [ -n "$(ls -A "$ASIDE/data")" ] || { rm -f "$ASIDE/folders"; rmdir "$ASIDE/data" "$ASIDE" 2>/dev/null; ASIDE=""; }   # nothing had changed
  WHY=""
}
back() { # APP: the version before with its data. 0: it is there and works, and the copy is gone. 1: it is not, the copy stays. 2: not known yet
  local before _
  on_guard
  way_open "$1" || { silent; return; }
  unmark data-back && mark back "$(date +%s)" || return 1
  at_step back
  for _ in 1 2 3; do
    halt "$1" || { silent; return; }
    before="$STAND"
    at_step halted
    data_back "$1" || return 1
    at_step copied-back
    # Somebody may have started it meanwhile: then it has written into the middle of this.
    stands "$1" || return 2
    [ "$STAND" != "$before" ] || break
    before=""
  done
  [ -n "$before" ] || { halt "$1"; WHY="somebody starts it again and again while its data come back"; return 1; }
  mark data-back "$before" || return 1
  at_step data-back
  come_back "$1"
}
spoilt() { # APP, after "data-back": has the new version run since then? Its data are not the old ones any more then
  local id what ran at _
  stands "$1" || return 0
  while IFS=$'\t' read -r id _ what ran _ at; do
    [ "$what" = new ] && [ "$ran" = ran ] || continue
    awk -F '\t' -v id="$id" -v at="$at" '$1 == id && $6 == at { found = 1 } END { exit !found }' "$KEPT/data-back" || return 0
  done <<<"$STAND"
  return 1
}

# --- what was broken off
finish_all() {
  local dir app rc=0
  on_guard
  [ -e "$COPIES" ] || [ -L "$COPIES" ] || return 0
  desk && copies_ready || { journal "The copies of the apps: $WHY"; return 1; }
  [ ! -e "$COPIES/gone" ] || wipe "$COPIES/gone" || :
  for dir in "$COPIES"/kept/*; do
    app="${dir##*/}"
    [ -d "$dir" ] && [ ! -L "$dir" ] && named "$app" || continue
    finish "$app" || rc=1
  done
  ask_panel
  return $rc
}
finish() { # APP: 0: nothing is left to do
  local rc=0 how new
  KEPT="$COPIES/kept/$1"
  [ ! -e "$KEPT/good" ] || return 0
  [ -e "$KEPT/started" ] || { bury "kept/$1"; return; }   # nothing of the app had been changed yet
  if [ ! -d "$APPS/$1" ]; then
    lay_aside "$1" || { journal "$1: $WHY"; return 1; }
    journal "$1: it was removed in the middle of an update. Its data from before are in $ASIDE"; return 0
  fi
  read_kept "$1" && as_kept "$1" || { unsure "$1" "$WHY"; return 1; }
  if [ "$SIDE" = other ]; then
    how=""; [ ! -e "$KEPT/back" ] || [ -e "$KEPT/data-back" ] || how=" Its folders were just being changed back, and may hold files of two versions."
    lay_aside "$1" || { journal "$1: $WHY"; return 1; }
    journal "$1: $HAND, in the middle of an update, and is left as it is.$how Its data from before are in $ASIDE"; return 0
  fi
  new="$(version_of "$(cut -f4 "$KEPT/images" | head -n 1)")"
  [ ! -e "$KEPT/back" ] || refuse_new "$1"
  if [ -e "$KEPT/data-back" ] && ! spoilt "$1"; then
    come_back "$1" still || rc=$?
  elif [ -e "$KEPT/back" ]; then back "$1" || rc=$?
  elif [ -z "$(these '$3 == "new" && $4 == "ran"')" ]; then come_back "$1" still || rc=$?; new=""
  else
    works "$1" here "$(cat "$KEPT/answer")" still || rc=$?
    case $rc in
      0) mark good "$new" || return 1
        at_step good
        journal "$1: its last update was cut off, and is finished now"; panel "$1"; app_done "$1"; WHY=""; return 0 ;;
      1) journal "$1: after its last update: $WHY"
        rc=0; refuse_new "$1"; back "$1" || rc=$? ;;
    esac
  fi
  case $rc in
    0) how="its last update did not work, and the version before is back with its data"; [ -n "$new" ] || how="its last update was cut off before it began"
      journal "$1: $how"; app_up "$1"; app_failed "$1" "$how"; WHY=""; return 0 ;;
    2) unsure "$1" "$WHY" ;;
    *) journal "$1: the version before did not come back: $WHY. Its data from before are in $COPIES/kept/$1"; app_down "$1" ;;
  esac
  return 1
}
unsure() { # APP SENTENCE: it is looked at again in the next night
  journal "$1: its last update is not finished: $2. Its data from before are in $COPIES/kept/$1"
  app_failed "$1" "its last update is not finished: $2"
}

# --- the panel of ZimaOS
# It looks for updates by copies of its own of the file, and goes on offering what is there already if they stay as they were. It also keeps
# its last answer, so it is told to look again, as its own button does. That installs nothing. The mark "panel-stale" is for the next night.
panel() { # APP [back], after read_kept
  local file images changed=0
  images="$(pairs "${2:-}")"
  [ -n "$images" ] || return 0
  for file in "$APPS/$1/.zimaapp/package/docker-compose.override.yml" "$APPS/$1/.zimaapp/relocated/docker-compose.yml"; do
    [ -f "$file" ] && [ "$(realpath -e -- "$file" 2>/dev/null)" = "$(realpath -e -- "$APPS")${file#"$APPS"}" ] || continue
    swapped "$file" "$images" any >"$DESK/.panel.yml" && ! cmp -s "$file" "$DESK/.panel.yml" || continue
    if put "$file" "$DESK/.panel.yml"; then changed=1; else journal "$1: the note of ZimaOS about its version could not be corrected"; fi
  done
  [ $changed = 0 ] || { keep panel-stale 1; ask_panel; }
}
ask_panel() {
  local at=""
  [ -e "$(state panel-stale)" ] || return 0
  read -r at 2>/dev/null < <(head -c 100 "$PANEL" 2>/dev/null)
  [[ "$at" = http://127.0.0.1:* && "${at#http://127.0.0.1:}" =~ ^([1-9][0-9]{0,4})/?$ ]] &&
    curl -q -s -f -g --noproxy '*' --proto =http -m 60 -o /dev/null -X POST -H "Content-Type: application/json" --data-raw '{}' "http://127.0.0.1:${BASH_REMATCH[1]}/v2/app_management/zimaapp/v2app/images/drift/list" 2>/dev/null &&
    { rm -f "$(state panel-stale)"; return 0; }
  journal "ZimaOS did not look again for updates of its apps; it is asked in the next night"
}

# --- for a person
back_app() { # APP [--yes]
  local rc=0 said="" old new
  on_guard; clear_desk
  desk && [ -e "$COPIES/kept/$1/started" ] || { echo "There is no version of $1 to go back to: a copy is kept for seven days after an update."; return 2; }
  way_open "$1" || { echo "It is not possible to go back: $WHY. Nothing was changed. The copy is in $COPIES/kept/$1."; return 2; }
  old="$(version_of "$(cut -f2 "$KEPT/images" | head -n 1)")" new="$(version_of "$(cut -f4 "$KEPT/images" | head -n 1)")"
  echo "$1 goes back from $new to $old, with its data as they were before that update ($(date -r "$KEPT/started" '+%Y-%m-%d %H:%M'))."
  echo "What was written since then is not in it any more. It is set aside in $COPIES/aside/$1 for 30 days."
  ! grep -q $'\tout\t' "$KEPT/folders" || echo "One of its folders is large or shared and was not copied: it stays as it is now."
  echo "This version will not be offered again, only the one after it."
  if [ "${2:-}" != --yes ]; then
    [ -t 0 ] || { echo "Nothing was changed. To go back without this question: --yes"; return 2; }
    read -r -p "Go back? [y/N] " said
    [[ "$said" = [yY] || "$said" = [yY][eE][sS] ]] || { echo "Nothing was changed."; return 2; }
  fi
  refuse_new "$1" always || { echo "Cannot write to $STATE: nothing was changed."; return 2; }
  # First the new mark, then the old one goes: from then on finish_all brings this to its end.
  mark back "$(date +%s)" && unmark good || { echo "It is not possible to go back: $WHY. Nothing was changed."; return 2; }
  echo "This takes some minutes."
  ASIDE=""
  back "$1" || rc=$?
  case $rc in
    0) echo "$1 works again with $old.${ASIDE:+ What was written since is in $ASIDE.}"; journal "$1: went back to $old by hand"; app_done "$1"; return 0 ;;
    2) echo "It is not known yet whether it works: $WHY. The next night looks again." ;;
    *) echo "It does not work: $WHY. Its data from before are in $COPIES/kept/$1."; app_down "$1" ;;
  esac
  return 1
}

# --- old copies
clean_copies() {
  local path name age key size go=()
  [ -e "$COPIES" ] || [ -L "$COPIES" ] || return 0
  copies_ready || { printf 'why\t%s\n' "$WHY"; return 1; }
  recall copies
  for path in "$COPIES"/kept/* "$COPIES"/aside/*/*; do
    name="${path#"$COPIES/"}" key=""
    [ -d "$path" ] && [ ! -L "$path" ] || continue
    if [[ "$name" = kept/* ]]; then
      # Only of an update that has ended well. By its number, for the next copy of the app has the same name.
      named "${name#kept/}" && [ -e "$path/good" ] && [ -e "$path/started" ] || continue
      age=$KEEP_KEPT key="$name $(head -c 100 "$path/started" | tr -cd '0-9-')"
    else
      size="${name#aside/}"
      named "${size%%/*}" && [[ "${name##*/}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}(-[0-9]+)?$ ]] || continue
      age=$KEEP_ASIDE key="$name"
    fi
    seen "$key"
    # shellcheck disable=SC2153  # the clock of the night, from read_clock
    [ $((CLOCK - SEEN)) -lt "$age" ] || go+=("$name")
  done
  remember copies || return 1
  for name in ${go[@]+"${go[@]}"}; do
    copies_ready "$COPIES/$name" && size="$(kb "$COPIES/$name")" || return 1
    [ "$DRY" = 1 ] || { bury "$name" && [ ! -e "$COPIES/gone/${name##*/}" ]; } || return 1
    [ "$DRY" = 1 ] || [[ "$name" != aside/* ]] || rmdir "$COPIES/${name%/*}" 2>/dev/null
    printf '%s\tcopy\t%s\n' $((size * 1024)) "$name"
  done
}
