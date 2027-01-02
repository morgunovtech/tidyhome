#!/bin/bash
# How a new version takes the place of the old one, and how the old one comes back with its data.
# Read by src/tidy after src/tidy-update.sh, which has tried the new version on a copy before. Functions only. Whoever calls them holds the
# lock and has called finish_rest. All of them set WHY, a sentence without names, so none may run in a subshell.
#   move APP IMAGES       the change itself, after "passes". 0: the new version works. 1: the old one is back and works, the new one is refused
#                         for seven days. 2: not known yet, or a person has changed it in the last moment and the old one runs on: finish_all looks again. 3: not even the old one works, the copy stays. 4: nothing
#                         was changed. 5: nor here, for a person does not want it any more
#   finish_all [SECONDS]  what a night that was cut off, or could not tell, has left. The first thing of every night, whatever the settings say;
#                         it needs no network, no clock and no registry. 1: something is still not finished. SECONDS: after that nothing more is
#                         begun with an app. What has been begun with one, in this night or in an earlier one, is carried through however long its
#                         files take, for until then the app stands still. Docker that does not answer ends it, with or without SECONDS: each
#                         question to it has a limit of its own
#   still_works APP NUMBER before the night ends, for an app that "move" or finish_all has called good in it. NUMBER: that of the update, see
#                         "number_of": by the clock nobody can tell one night from another, for it may be set meanwhile. Has Docker had to start one of the containers that moved since "works" saw it, or has one ended by itself? Then
#                         the version before comes back, as after a "works" that said no. Did a person start it anew, "works" is asked once more.
#                         0: it works; 1: as for "move"; 2: not known, and "good" is taken away, so finish_all looks again; 3: as for "move",
#                         and the list of the apps says already that it is down; 4: it was not looked at and nothing was done: that is another
#                         update, its copy is damaged, or a person has changed or stopped it meanwhile. The caller tells it. After 2 too the
#                         journal and the list have it
#   fallen APP SENTENCE   app_down, and the list of the apps says why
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
#   boxes                service, restart policy, id, name and id of the image, for all of its containers
#   places               for each line of "folders": its number, d or f for a folder or a file, and which disk it lies on
#   amount               how many files and bytes "data" holds
#   binds                the folders in the file, to notice when a person has changed them
#   answer               what the app answered just before, to compare with
#   values               what Compose was given for the names in the file, $PUID or $TZ: the version before is made anew with these and no others
# and the marks, each of them on the disk before the next thing is done:
#   started      from now on the file, a tag or a container may be of the new version. Holds a number that no other copy has
#   begun        Compose was called: the new version may have run
#   back         the way back has begun: the folders of the app may be a mix of two moments, so nothing of it may start. Ends with "cut" if
#                the version is not to blame, but only the plug
#   halted       what "halt" has stopped: id, service, ran or stood, its restart policy before
#   set-aside    the folders in "aside" that this way back has made
#   data-back    the folders hold the old data, whole: they have come back, or it was proved that the new version had never run. Holds
#                which containers had last run when
#   good         the new version works. "ran" beside it has what "works" saw of its containers
# An update is unfinished exactly while "started" is there and "good" is not, or "back" is beside it: the plug was pulled between the two. A copy that is not needed any more leaves "kept" in one
# piece and is deleted in $COPIES/gone, so half a copy never stands there. $COPIES/aside/APP/DATE has what a way back has replaced.
# $COPIES/kept/.APP is the copy from the update before, until the new one is good. If nothing comes of that one it takes its place again.
# After a way back the copy goes in one place only, "let_out", and only if all of this is seen at that moment: the old images run, under
# their old names or those the file gives; Docker starts them as before; the file names them; every folder is where it was; the data are the old ones; the app works. Else it stays.
# What was written after an update and is not in the app any more after a way back stands in the state, for the status to show it: the
# file "set-aside", lines "APP<TAB>second of the copy<TAB>folder". A folder that is gone counts no more.
# Never here: "compose down", "docker volume rm", "prune", "docker rm" of a container that has ever run.
# shellcheck disable=SC2016  # $ in single quotes: variables of jq and awk
FORM=1
KEEP_KEPT=$((7 * 86400)) KEEP_ASIDE=$((30 * 86400))
PANEL="${TIDYHOME_PANEL:-/run/casaos/app-management.url}"   # where ZimaOS says at which port its panel is asked. Another place only for a test
SHARED_NAME="another app or container uses the same image name, and may get the older version too when it is made anew"
HAND="it was changed by hand meanwhile" HAND_FILE="its docker-compose.yml was changed by hand meanwhile" TORN="its copy is not as it was made" UNTOLD="Docker answers, but cannot tell its image" FOREIGN="another project on this server has the same name"
GONE_APPS="the folder of the apps is not there, or nothing is in it"
WAYS_OUT="connect the one from before, or if that is gone for good, remove the app in ZimaOS and install it anew"
KEPT="" ASIDE="" SIDE="" LOST="" MOVING=()

at_step() { :; }   # NAME: between two steps. A test pulls the plug here
in_time() { ! late || { WHY="the time for it was over"; return 1; }; }   # see finish_all

# --- versions that are not to be taken: the file refused-APP, lines "second|always<TAB>tag"
off_the_clock() { # SECOND, of CLOCK: it lies before the last night, or too far behind it, and so nobody knows how old anything is. The file "clock": see read_clock
  local seen="" skipped=""
  [ "$1" -ge "$RELEASED" ] || return 0
  read -r seen skipped _ 2>/dev/null < <(cat "$(state clock)" 2>/dev/null)
  whole_numbers "$seen" "$skipped" || return 1
  seen=$((seen - skipped))
  [ "$1" -lt "$seen" ] || [ $(($1 - seen)) -gt "$JUMP" ]
}
refusals() { # APP -> those that hold now, a line each
  local at tag clock text="" early=0 sure=1
  [ -e "$(state "refused-$1")" ] || return 0
  clock="$(by_clock)"; ! off_the_clock "$clock" || sure=0
  while IFS=$'\t' read -r at tag; do
    [ -n "$tag" ] || continue
    # "early": the server did not know the time then, a board without a battery begins in 1970. The seven days begin when it does.
    if [ "$at" = early ] && [ $sure = 1 ]; then at=$clock early=1; fi
    text+="$at"$'\t'"$tag"$'\n'
    # A second that lies ahead: the clock was wrong then or is now. Not known is refused.
    [[ "$at" =~ ^[1-9][0-9]{0,15}$ ]] && [ $sure = 1 ] && [ "$at" -le "$clock" ] && [ $((clock - at)) -ge "$WEEK" ] || printf '%s\n' "$tag"
  done <"$(state "refused-$1")"
  [ $early = 0 ] || [ "$DRY" = 1 ] || keep_refused "$1" "${text%$'\n'}"
}
keep_refused() { # APP TEXT, as "keep" does, but on the disk at once, and by way of a name that no app can have: "refused-x.new" is the file of the app x.new
  local new; new="$(state ".refused-$1.half")"
  [ -d "$STATE" ] || mkdir -m 700 "$STATE" 2>/dev/null || return 1
  ( umask 077; printf '%s\n' "$2" >"$new" ) 2>/dev/null && sync "$new" 2>/dev/null && mv -f "$new" "$(state "refused-$1")" 2>/dev/null && sync "$STATE" 2>/dev/null && return
  rm -f "$new" 2>/dev/null; return 1
}
refused() { [ -n "$2" ] && [[ $'\n'"$(refusals "$1")"$'\n' = *$'\n'"$2"$'\n'* ]]; }   # APP TAG
refuse() { # APP TAG [always]. 1: it could not be written down
  local at tag now text=""
  named "$1" && [ -n "$2" ] || return 1
  now="$(by_clock)"; ! off_the_clock "$now" || now=early
  [ "${3:-}" != always ] || now=always
  if [ -e "$(state "refused-$1")" ]; then
    while IFS=$'\t' read -r at tag; do
      if [ "$tag" = "$2" ]; then [ "$at" != always ] || now=always; continue; fi
      ! refused "$1" "$tag" || text+="$at"$'\t'"$tag"$'\n'
    done <"$(state "refused-$1")"
  fi
  keep_refused "$1" "$text$now"$'\t'"$2"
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
older_back() { # APP: the copy from the update before takes its place again, for nothing has come of the later one
  [ -d "$COPIES/kept/.$1" ] && [ ! -e "$COPIES/kept/$1" ] || return 0
  copies_ready "$COPIES/kept/.$1" && mv -T -- "$COPIES/kept/.$1" "$COPIES/kept/$1" 2>/dev/null && sync "$COPIES/kept" 2>/dev/null
}
drop() { bury "kept/$1" && older_back "$1"; }   # APP: its copy goes. Only for "let_out", and where nothing of the app has been changed yet
mark() { # NAME TEXT: a mark in $KEPT, whole and on the disk, or not there
  copies_ready "$KEPT" && printf '%s\n' "$2" 2>/dev/null >"$KEPT/$1.new" && sync "$KEPT/$1.new" 2>/dev/null && mv -f "$KEPT/$1.new" "$KEPT/$1" && sync "$KEPT" 2>/dev/null && return
  WHY="its copy cannot be written to"; return 1
}
unmark() { copies_ready "$KEPT" && rm -f "${KEPT:?}/$1" 2>/dev/null && sync "$KEPT" 2>/dev/null && return; WHY="its copy cannot be written to"; return 1; }   # NAME
unfinished() { [ -e "$COPIES/kept/$1/started" ] && { [ ! -e "$COPIES/kept/$1/good" ] || [ -e "$COPIES/kept/$1/back" ]; }; }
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
  printf -v name '%(%Y-%m-%d-%H%M%S)T' -1   # Bash itself, here and for each mark: when "date" fails, no app stands still for it
  ASIDE="$COPIES/aside/$1/$name"
  while [ -e "$ASIDE" ] || [ -L "$ASIDE" ]; do n=$((n + 1)); ASIDE="$COPIES/aside/$1/$name-$n"; done
  folder_in "$COPIES/aside/$1"
}
lay_aside() { # APP: a person has changed the app. Its copy is not for this app any more, and stays for 30 days in case it is missed
  new_aside "$1" && copies_ready "$COPIES/kept/$1" && mv -T -- "$COPIES/kept/$1" "$ASIDE" 2>/dev/null && sync "$COPIES/kept" "${ASIDE%/*}" 2>/dev/null && { older_back "$1"; return 0; }
  WHY="the folder for the copies cannot be written to"; return 1
}
read_kept() { # APP -> KEPT and MOVING, the services that move. 1: that is no copy to go back to
  local service old was new now n kind from policy id name disk image
  KEPT="$COPIES/kept/$1" MOVING=()
  named "$1" && copies_ready "$KEPT" || return 1
  WHY="its copy was made by another version of TidyHome"
  n="$(cat "$KEPT/format" 2>/dev/null)" || [ ! -e "$KEPT/format" ] || { WHY="$UNCLEAR"; return 1; }
  [ "$n" = "$FORM" ] || return 1
  WHY="$TORN"
  [ -s "$KEPT/whole" ] && [ -f "$KEPT/docker-compose.yml" ] && [ -f "$KEPT/new.yml" ] && [ -f "$KEPT/folders" ] && [ -s "$KEPT/images" ] &&
    [ -s "$KEPT/boxes" ] && [ -s "$KEPT/binds" ] && [ -s "$KEPT/answer" ] && [ -s "$KEPT/values" ] && [ -f "$KEPT/places" ] && [ -s "$KEPT/amount" ] || return 1
  while IFS=$'\t' read -r service old was new now; do
    named "$service" && [ -n "$old" ] && [ -n "$new" ] && [[ "$was $now" =~ ^sha256:[0-9a-f]{64}\ sha256:[0-9a-f]{64}$ ]] || return 1
    MOVING+=("$service")
  done <"$KEPT/images"
  while IFS=$'\t' read -r service policy id name image; do
    [ -n "$policy" ] && [ -n "$name" ] && [[ "$id $image" =~ ^[0-9a-f]{64}\ sha256:[0-9a-f]{64}$ ]] || return 1
  done <"$KEPT/boxes"
  while IFS=$'\t' read -r n kind disk; do [[ "$n" =~ ^[1-9][0-9]*$ && "$kind" = [df] && -n "$disk" ]] || return 1; done <"$KEPT/places"
  [ "$(cut -f1 "$KEPT/places")" = "$(cut -f1 "$KEPT/folders")" ] || return 1
  while IFS=$'\t' read -r n kind from; do
    [[ "$n" =~ ^[1-9][0-9]*$ && "$from" = /*/* ]] || return 1
    [ "$kind" = out ] || { [ "$kind" = copy ] && [ ! -L "$KEPT/data/$n" ] && { [ -d "$KEPT/data/$n" ] || [ -f "$KEPT/data/$n" ]; }; } || return 1
  done <"$KEPT/folders"
  while IFS= read -r from; do [[ "$from" =~ ^[A-Za-z]+=[A-Za-z0-9_+/-]{1,64}$ ]] || return 1; done <"$KEPT/values"
  WHY="$UNCLEAR"; desk && ( umask 077; cat "$KEPT/values" >"$DESK/$1.values" ) || return 1
  WHY=""
}
amount() { # FOLDER with a copy -> how many files and bytes are in it
  local files size
  files="$(set -o pipefail; timeout "$(left 1800)" du -s --inodes -- "$1/data" 2>/dev/null | cut -f1)" && size="$(set -o pipefail; timeout "$(left 1800)" du -sb -- "$1/data" 2>/dev/null | cut -f1)" &&
    [[ "$files $size" =~ ^[0-9]+\ [0-9]+$ ]] && echo "$files $size"
}
disk_of() { # PATH -> by what its disk is known again. Of other file systems the number changes with each start
  local said
  said="$(stat -f -c '%T-%i' -- "$1" 2>/dev/null)" && [[ "$said" = ?*-?* ]] || return 1
  case "$said" in ext2/ext3-*|ext4-*|btrfs-*) echo "${said//[\/ ]/-}" ;; *) echo any ;; esac
}
of_kind() { if [ "$1" = d ]; then [ -d "$2" ]; else [ -f "$2" ]; fi; }   # d|f PATH
at_home() { # after read_kept: every folder and file of the app is there, where it was. If not, an app would start on an empty folder
  local n kind from it disk top now
  mounts || { WHY="which disks are there cannot be told"; return 1; }
  while IFS=$'\t' read -r -u 3 n kind from; do
    # A disk that does not come back would keep the app waiting for ever, so these two sentences name it, and what a person can do.
    top="${from#"$ROOT"}"
    if [[ "$top" = /media/* ]]; then top="${top#/media/}"; top="/media/${top%%/*}"; else top=/DATA; fi
    [ "$top" = /DATA ] || [ -n "${DEVICE[$top]:-}" ] || { WHY="the disk $top is not there: $WAYS_OUT"; return 1; }
    lies "$from" || return 1
    while IFS=$'\t' read -r -u 4 at it disk; do [ "$at" != "$n" ] || break; it="" disk=""; done 4<"$KEPT/places"
    WHY="one of its folders is not where it was"
    # shellcheck disable=SC2153  # "lies" sets it
    [ "$REAL" = "$from" ] && of_kind "$it" "$from" || return 1
    [ "$disk" = any ] || now="$(disk_of "$from")" || { WHY="$UNCLEAR"; return 1; }
    [ "$disk" = any ] || [ "$disk" = "$now" ] || { WHY="another disk than before the update is at $top: $WAYS_OUT"; return 1; }
    [ "$kind" != copy ] || of_kind "$it" "$KEPT/data/$n" || return 1
  done 3<"$KEPT/folders"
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
  local service old new _
  while IFS=$'\t' read -r -u 3 service old _ new _; do
    [[ "$new" != *@* ]] || continue
    if [ -n "${1:-}" ]; then printf '%s\t%s\t%s\n' "$service" "$new" "$old"; else printf '%s\t%s\t%s\n' "$service" "$old" "$new"; fi
  done 3<"$KEPT/images"
}
put() { # PATH TEXTFILE [WAS]: this text takes the place of what the file holds. All else of the file stays, and a power cut leaves the one or
  # the other. WAS: what it must hold until then. 3: somebody has written to it meanwhile, and nothing was changed
  [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %h -- "$1" 2>/dev/null)" = 1 ] || return 1   # a second name would keep the old text
  ! cmp -s "$1" "$2" || return 0
  if { rm -f "$1.tidyhome" && cp --preserve=all -- "$1" "$1.tidyhome" && cat "$2" >"$1.tidyhome" && cmp -s "$2" "$1.tidyhome" && sync "$1.tidyhome"; } 2>/dev/null; then
    [ -z "${3:-}" ] || cmp -s "$1" "$3" || { rm -f "$1.tidyhome"; return 3; }
    ! { mv -f -- "$1.tidyhome" "$1" && sync "${1%/*}"; } 2>/dev/null || return 0
  fi
  rm -f "$1.tidyhome" 2>/dev/null; return 1
}
BINDS='.services | map_values([.volumes[]? | [.type, .source, .target, (.read_only == true)]])'
only_images() { # APP FILE IMAGES, after read_spec: Compose reads the same in FILE as in the app's own, but for these: service, any image, image. 2: jq has failed; 3: Compose cannot read FILE
  local there
  there="$(by_compose "$(left 60)" "$1" -f "$2" --project-directory "$APPS/$1" config --format json 2>/dev/null)" || return 3
  is_true --arg images "$3" --slurpfile s "$SPEC" "$WORDS"' . as $new | [$images | split("\n")[] | split("\t")] as $all
    | all($all[]; . as $i | ($new.services[$i[0]].image | said) == $i[2])
      and (reduce $all[] as $i ($new; .services[$i[0]].image = $s[0].services[$i[0]].image)) == $s[0]' <<<"$there"
}
new_file() { # APP IMAGES FILE [TEXT]: FILE becomes its docker-compose.yml, or this copy of it, with the new images. 1: more than that would change, or less
  local file="${4:-$APPS/$1/docker-compose.yml}" back
  WHY="its docker-compose.yml has a second name"; [ "$(stat -c %h -- "$APPS/$1/docker-compose.yml")" = 1 ] || return 1
  WHY="its image is not written out in docker-compose.yml"
  back="$(awk -F '\t' '{ print $1 "\t" $3 "\t" $2 }' <<<"$2")"
  swapped "$file" "$2" >"$3" && swapped "$3" "$back" | cmp -s - "$file" && only_images "$1" "$3" "$2" || return 1
  WHY=""
}
old_file() { # APP, after as_kept: $DESK/.back.yml becomes its file with the images from before, and $DESK/.was.yml what it holds now. What a
  # person has changed in it beside them stays. 1: they are written in a way that this program cannot change
  WHY="its docker-compose.yml cannot be read"
  read_spec "$1" && cp -- "$APPS/$1/docker-compose.yml" "$DESK/.was.yml" || return 1
  local images
  WHY="$UNCLEAR"
  images="$(awk -F '\t' '{ print $1 "\t" $4 "\t" $2 }' "$KEPT/images")" && [ -n "$images" ] || return 1
  WHY="the image in its docker-compose.yml is written in a way that cannot be changed back"
  if cmp -s "$DESK/.was.yml" "$KEPT/new.yml"; then cp -- "$KEPT/docker-compose.yml" "$DESK/.back.yml"
  elif [ -n "$(pairs)" ]; then swapped "$DESK/.was.yml" "$(pairs back)" >"$DESK/.back.yml" || { WHY="$UNCLEAR"; return 1; }
  else cp -- "$DESK/.was.yml" "$DESK/.back.yml"; fi &&
    only_images "$1" "$DESK/.back.yml" "$images" || { [ $? != 2 ] || WHY="$UNCLEAR"; return 1; }
  WHY=""
}

# --- its containers
# id, service, "-" for one that stays or old, new, other by its image, never or ran, its state, when it was started last, restart policy, name, id of its image
POLICY='def policy: "\(.HostConfig.RestartPolicy.Name | if . == "" or . == null then "no" else . end)\(
    if .HostConfig.RestartPolicy.MaximumRetryCount // 0 | . > 0 then ":\(.HostConfig.RestartPolicy.MaximumRetryCount // 0)" else "" end)";'
STANDS='($images | split("\n") | map(split("\t") | {key: .[0], value: .}) | from_entries) as $moves
  | .[] | (labelled("service") // "-") as $n | $moves[$n] as $m
  | [.Id, $n, (if $m == null then "-"
      elif $m[3] | contains("@") then (if .Image == $m[2] then "old" elif .Image == $m[4] then "new" else "other" end)
      else (.Config.Image | image) as $i | if $i == ($m[1] | image) then "old" elif $i == ($m[3] | image) then "new" else "other" end end),
    (if .State.StartedAt | startswith("0001-") then "never" else "ran" end), .State.Status, .State.StartedAt, policy, (.Name // "/")[1:], .Image] | @tsv'
STAND=""
# The name Compose gives a container of the service $n, with the spec in $s
CALLED='def called($n; $s): ($s.services[$n].container_name // "" | said) | if . == "" then "\($s.name)-\($n)-1" else . end;'
called_right() { # APP, after read_spec: each of its containers bears the name that Compose gives it. One renamed by hand would have another name after an update
  local all
  all="$(own_boxes "$1")" || { WHY="$SILENT"; return 1; }
  holds "one of its containers has another name than its docker-compose.yml gives it" "$CALLED"' all($mine[]; labelled("service") as $n | .Name[1:] == called($n; $s))' "$all" "$1"
}
known_image() { # NAME -> the number of the image it stands for here. 1: Docker says that there is none; 2: that cannot be told
  local said
  said="$(timeout "$(left 60)" docker image inspect -f '{{.Id}}' -- "$1" </dev/null 2>&1)" && grep -xE -m 1 'sha256:[0-9a-f]{64}' <<<"$said" && return
  [[ "$said" = *"o such image"* ]] || return 2
  return 1
}
untold() { if dock "$(left 30)" version >/dev/null; then WHY="$UNTOLD"; else WHY="$SILENT"; fi; }   # after 2 of known_image: why it cannot be told
is_image() { # NAME ID: the name stands for this image. 1: it does not; 2: not known, and WHY says so
  local now rc=0
  now="$(known_image "$1")" || rc=$?
  [ $rc != 2 ] || { untold; return 2; }
  [ "$now" = "$2" ]
}
stands() { # APP, after read_kept -> STAND, a line for each of its containers. 1: that cannot be told, or there are some that are not of the app as it was
  local all known images
  STAND=""
  in_time && read_spec "$1" || return 1
  WHY="$SILENT"
  all="$(own_boxes "$1")" && [ -n "$all" ] || return 1
  # Another project may have the same name, and "own_boxes" shows its containers too: nothing of them is ours to stop or to start.
  WHY="$FOREIGN"
  is_true --arg dir "$APPS/$1" "$WORDS"' all(.[]; labelled("project.working_dir") == $dir)' <<<"$all" || { [ $? = 1 ] || WHY="$UNCLEAR"; return 1; }
  WHY="$UNCLEAR"; known="$(cut -f1 "$KEPT/boxes" 2>/dev/null)" && [ -n "$known" ] && images="$(cat "$KEPT/images" 2>/dev/null)" && [ -n "$images" ] || return 1
  WHY="it has a container now that it did not have before the update"
  is_true --arg known "$known" "$WORDS"' ($known | split("\n")) as $k | all(.[]; labelled("service") as $n | any($k[]; . == $n))' <<<"$all" || { [ $? = 1 ] || WHY="$UNCLEAR"; return 1; }
  WHY="$UNCLEAR"
  STAND="$(jq -r --arg images "$images" "$WORDS$POLICY$STANDS" <<<"$all" 2>/dev/null)" && [ -n "$STAND" ] || [ "$all" = "[]" ] || return 1
  WHY=""
}
these() { # SIDE [RAN [STATE]] -> the ids of those containers in STAND. Patterns of Bash, no other program: that none is there decides much, and one that fails would say so
  local id side ran now _
  while IFS=$'\t' read -r id _ side ran now _; do
    # shellcheck disable=SC2053  # they are patterns
    [ -z "$id" ] || [[ "$side" != $1 || "$ran" != ${2:-*} || "$now" != ${3:-*} ]] || printf '%s\n' "$id"
  done <<<"$STAND"
}
halt() { # APP: all of it stands still, and Docker does not start it by itself, not even after a power cut. 1: that is not proved
  local ids what
  stands "$1" || return 1
  mapfile -t ids < <(these '*')
  [ "${#ids[@]}" != 0 ] || return 0
  # What ran, and its policy, are written down first: only that is started again. A way back that was cut off has stopped some of it already.
  what="$({ cat "$KEPT/halted" 2>/dev/null; echo now; printf '%s\n' "$STAND"; } | awk -F '\t' -v OFS='\t' '$1 == "now" && NF == 1 { now = 1; next }
    !now { line[$1] = $0; ran[$1] = $3; policy[$1] = $4; next }
    { if ($5 ~ /^(running|restarting|paused)$/) ran[$1] = "ran"; else if (!($1 in ran)) ran[$1] = "stood"
      if (!($1 in policy) || $7 != "no") policy[$1] = $7
      print $1, $2, ran[$1], policy[$1] }')" && mark halted "$what" || return 1
  WHY="it cannot be stopped"
  # With "always" Docker would start a stopped container again when the server starts, on whatever its folders hold then.
  dock "$(left 60)" update --restart=no "${ids[@]}" >/dev/null || return 1
  for what in '!(-)' -; do   # the app before the database it writes to
    mapfile -t ids < <(these "$what")
    [ "${#ids[@]}" = 0 ] || dock "$(left 180)" stop -t 120 "${ids[@]}" >/dev/null
  done
  stands "$1" || return 1
  WHY="it cannot be stopped"
  mapfile -t ids < <(these '*')
  what="$(set -o pipefail; dock "$(left 60)" inspect -f '{{.State.Running}} {{.State.Paused}} {{.State.Restarting}} {{.HostConfig.RestartPolicy.Name}}' "${ids[@]}" | sort -u)" &&
    [ "$what" = "false false false no" ] || return 1
  WHY=""
}
unborn() { # APP: containers that were made and have never run, from a change that was cut off, go. They hold nothing. Those of the old version
  # too: Compose may have been killed before it gave them their name
  local ids
  stands "$1" || return 1
  mapfile -t ids < <(these '!(-)' never)
  [ "${#ids[@]}" = 0 ] || dock "$(left 60)" rm "${ids[@]}" >/dev/null || { WHY="$SILENT"; return 1; }
}
policies_now() { local all; all="$(described container)" && jq -r "$POLICY"' .[] | "\(.Id) \(policy)"' <<<"$all" 2>/dev/null; }   # -> "id policy" of all containers there are
policies() { # what "halt" has taken away comes back, to those containers it was taken from. 1: not known, or Docker does not do it
  local id policy now
  [ -e "$KEPT/halted" ] || return 0
  now="$(policies_now)" || { WHY="$SILENT"; return 1; }
  while IFS=$'\t' read -r -u 3 id _ _ policy; do
    # Another one than "no" is of a person, and stays. A container that is not in this list is gone.
    [ "$policy" != no ] && [[ $'\n'"$now"$'\n' = *$'\n'"$id no"$'\n'* ]] || continue
    dock "$(left 60)" update --restart="$policy" "$id" >/dev/null || { WHY="$SILENT"; return 1; }
  done 3<"$KEPT/halted"
}
policies_back() { # it is so, seen now. 1: it is not, or not known
  local id policy now
  [ -e "$KEPT/halted" ] || return 0
  now="$(policies_now)" || { WHY="$SILENT"; return 1; }
  while IFS=$'\t' read -r -u 3 id _ _ policy; do
    [ "$policy" = no ] || [[ $'\n'"$now"$'\n' != *$'\n'"$id no"$'\n'* ]] || { WHY="Docker does not start all of it with the server as before"; return 1; }
  done 3<"$KEPT/halted"
}
first_ones() { # after "stands": every container that would move is the very one from before the update. Not known is no: then Compose looks for itself
  awk -F '\t' 'FILENAME == ARGV[1] { moves[$1]; next } FILENAME == ARGV[2] { if ($1 in moves) want[$3] = $4; next } $3 != "-" { if (!($1 in want) || want[$1] != $8) bad = 1; delete want[$1] }
    END { for (id in want) bad = 1; exit bad }' "$KEPT/images" "$KEPT/boxes" - <<<"$STAND"
}
never_ran() { # after "stands": it is proved that the new version has never run. That none of its containers is there proves nothing, somebody may
  # have taken it away; but Compose takes the old one away before it starts the new one, and all the old ones are there. 1: it may have; 2: not known
  [ -z "$(these new ran)" ] && is_yes "$(awk -F '\t' 'FILENAME == ARGV[1] { moves[$1]; next } FILENAME == ARGV[2] { if ($1 in moves) want[$3]; next } { delete want[$1] }
    END { for (id in want) bad = 1; print (bad ? "no" : "yes") }' "$KEPT/images" "$KEPT/boxes" - <<<"$STAND")"
}
still_runs() { # APP, after read_kept: every container from before the update is there and runs. So the app is not down, whatever could not be put right. WHY stays
  local WHY
  stands "$1" && awk -F '\t' 'FILENAME == ARGV[1] { want[$3]; next } $5 == "running" { delete want[$1] } END { for (id in want) bad = 1; exit bad }' "$KEPT/boxes" - <<<"$STAND"
}
not_down() { # APP, after a way back that said 1: its containers from before have run all the time, and work, or nobody can tell. Then only its file waits
  # for a person. 1: it is down. WHY stays that of the way back
  local WHY rc=0
  still_runs "$1" || return 1
  # A service that a person has only written into the file has no container yet. "judged" would call that a fall, and nothing has fallen.
  is_true --arg known "$(cut -f1 "$KEPT/boxes")" '($known | split("\n")) as $k | all(.services | keys[]; . as $n | any($k[]; . == $n))' <"$SPEC" || return 0
  judged "$1" still || rc=$?
  [ $rc != 1 ]
}
spoken() { # APP FILE [SERVICE]: what Compose said, for the journal, and where a person finds more
  local where name
  name="$(awk -F '\t' -v s="${3:-${MOVING[0]}}" '$1 == s { print $4; exit }' "$KEPT/boxes")"
  where="See: docker logs $name"
  ! grep -q "port is already allocated" "$2" || where="If no other app has this port, Docker itself holds it after a power cut: then a restart of the server helps"
  read_spec "$1"   # without it SPEC is empty, and nothing is quoted
  echo "$(cleaned "$SPEC" "$2" "$1" "$name") $where"
}
up() { # APP [SERVICE…]: the services that move, or these, are made anew where the file says something else, and started. The others are not touched
  local rc=0 all=("${@:2}")
  [ "${#all[@]}" != 0 ] || all=("${MOVING[@]}")
  compose "$(left 600)" "$1" up -d --no-deps --pull never --no-build "${all[@]}" >/dev/null 2>"$DESK/.up.said" || rc=$?
  [ $rc = 0 ] || journal "$1: $(spoken "$1" "$DESK/.up.said" "${all[0]}")"
  WHY="it could not be started"
  ! grep -q "port is already allocated" "$DESK/.up.said" || WHY="its port is taken; if no other app has it, a restart of the server helps"
  return $rc
}
made_again() { # APP, after "stands": containers that stay and are gone, after a "compose down" for instance, are made again, if the image the copy
  # names is the one the file would get. LOST: a sentence, if one cannot be. 1: it could not be started, or not known
  local service image name rc want again=()
  LOST="" WHY="$UNCLEAR"
  want="$(awk -F '\t' 'FILENAME == ARGV[1] { moves[$1]; next } FILENAME == ARGV[2] { if (!($1 in moves)) want[$1] = $5; next } { delete want[$2] }
    END { for (i in want) print i "\t" want[i] }' "$KEPT/images" "$KEPT/boxes" - <<<"$STAND")" || return 1
  while IFS=$'\t' read -r -u 3 service image; do
    [ -n "$service" ] || continue
    WHY="$UNCLEAR"; name="$(jq -r --arg n "$service" "$WORDS"' .services[$n].image // "" | said' "$SPEC" 2>/dev/null)" || return 1
    rc=0
    is_image "${name:--}" "$image" || rc=$?
    case $rc in 0) again+=("$service") ;; 1) LOST="one of its containers is missing, and the image it was made from is not on this server any more" ;; *) return 1 ;; esac
  done 3<<<"$want"
  [ "${#again[@]}" = 0 ] || up "$1" "${again[@]}"
}
wake() { # APP: what "halt" has stopped starts again, first those that stay. What a person had stopped stays so
  local ids all text _
  stands "$1" && made_again "$1" && stands "$1" || return 1
  WHY="$UNCLEAR"
  text="$({ cat "$KEPT/halted" 2>/dev/null; echo now; printf '%s\n' "$STAND"; } | awk -F '\t' '$1 == "now" && NF == 1 { now = 1; next } !now { if ($3 == "ran") ran[$1]; next }
    $3 == "-" && $5 != "running" && ($1 in ran) { print $1 }')" || return 1
  ids=(); [ -z "$text" ] || mapfile -t ids <<<"$text"
  WHY="it could not be started"
  [ "${#ids[@]}" = 0 ] || dock "$(left 180)" start "${ids[@]}" >/dev/null || return 1
  mapfile -t ids < <(these -)
  if [ "${#ids[@]}" != 0 ]; then
    for _ in {1..60}; do   # two minutes for a database with a health check
      all="$(dock "$(left 60)" inspect "${ids[@]}")" || { WHY="$SILENT"; return 1; }
      is_true 'any(.[]; .State.Running and .State.Health.Status == "starting")' <<<"$all" || break
      sleep 2
    done
  fi
  # The very containers from before need not be made anew. If one of them does not start, its network may be another one by now.
  if first_ones && { mapfile -t ids < <(these '!(-)' '*' '!(running)'); [ "${#ids[@]}" = 0 ] || dock "$(left 180)" start "${ids[@]}" >/dev/null; }; then :
  else up "$1" || return 1; fi
  policies || return 1
  [ -z "$LOST" ] || { WHY="$LOST"; return 1; }
}
alone() { # APP: Compose would touch nothing but the services that move. It takes the network of an app away, when that was made by another program, and
  # makes it anew: whoever else is in it would stay without one, or it cannot go, and the app is down
  local said nets all
  WHY="Compose cannot make it anew"
  said="$(compose 120 "$1" --dry-run up -d --no-deps --pull never --no-build "${MOVING[@]}" 2>&1 >/dev/null)" || return 1
  all="$(described container)" || { WHY="$SILENT"; return 1; }
  WHY="$UNCLEAR"
  nets="$(set -o pipefail; awk '{ for (i = 1; i + 2 <= NF; i++) if ($i == "Network" && $(i + 2) ~ /^Remov/) print $(i + 1) }' <<<"$said" | sort -u)" || return 1
  [ -n "$nets" ] || { WHY=""; return 0; }
  WHY="its network would have to be made anew, and it is not alone in it"
  is_true --arg dir "$APPS/$1" --arg nets "$nets" --arg moving "$(printf '%s\n' "${MOVING[@]}")" "$WORDS"' ($nets | split("\n")) as $n | ($moving | split("\n")) as $m
    | all(.[] | select(.NetworkSettings.Networks // {} | keys | any(.[]; . as $k | any($n[]; . == $k)));
        labelled("project.working_dir") == $dir and (labelled("service") as $s | any($m[]; . == $s)))' <<<"$all" || return 1
  WHY=""
}
apps_there() { # the folder of the apps can be read, and there is an app in it. If not, its disk may only be missing, and no app was removed
  local dir
  WHY="$GONE_APPS"
  ls -A "$APPS" >/dev/null 2>&1 || return 1
  for dir in "$APPS"/*/; do [ ! -f "$dir/docker-compose.yml" ] || { WHY=""; return 0; }; done
  return 1
}
leftover() { # APP: 0: there are containers that were made in its folder; 1: none; 2: not known
  local all
  all="$(described container)" || { WHY="$SILENT"; return 2; }
  is_true --arg dir "$APPS/$1" "$WORDS"' any(.[]; labelled("project.working_dir") == $dir)' <<<"$all" || { [ $? = 1 ] && return 1; WHY="$UNCLEAR"; return 2; }
}
as_kept() { # APP, after read_kept -> SIDE: old, new, or other when a person has changed it since. 1: that cannot be told, and WHY says so
  local now was rc=0
  SIDE=other
  if [ ! -e "$APPS/$1/docker-compose.yml" ]; then
    apps_there || return 1
    leftover "$1" || rc=$?
    [ $rc != 0 ] || WHY="its docker-compose.yml is gone, and its containers are not"
    [ $rc = 1 ]; return
  fi
  read_spec "$1" || return 1
  # Anything else in the file is its owner's business and stays; other folders would not fit the copy.
  WHY="$UNCLEAR"
  now="$(jq -Sc "$BINDS" "$SPEC" 2>/dev/null)" && [ -n "$now" ] && was="$(cat "$KEPT/binds")" && [ -n "$was" ] || return 1
  [ "$now" = "$was" ] || { WHY=""; return 0; }
  was="$(cat "$KEPT/images")" && [ -n "$was" ] || return 1
  now="$(jq -r --arg images "$was" "$WORDS"' .services as $s | [$images | split("\n")[] | split("\t") | . as $i | ($s[$i[0]].image // "" | said) as $has
    | if $i[3] | contains("@") then (if $has == $i[1] then "same" else "other" end) elif $has == $i[1] then "old" elif $has == $i[3] then "new" else "other" end]
    | unique - ["same"] | if . == [] then "old" elif length == 1 then .[0] else "other" end' "$SPEC" 2>/dev/null)" && [ -n "$now" ] || return 1
  WHY=""
  [ "$now" != other ] || return 0
  stands "$1" || return 1
  [ -z "$(these other)" ] || now=other
  SIDE="$now"
}

# --- the change
packed() { # APP IMAGES FOLDER: what belongs into a kept copy beside the data. 1: the update is not one that could be taken back
  local moving boxes list service new was old id n kind from it rc
  # Its file first of all, and read anew after it: what a person writes from here on is in what is read, or is found by "put", which compares with this copy.
  WHY="its docker-compose.yml cannot be read"
  cp -p -- "$APPS/$1/docker-compose.yml" "$3/docker-compose.yml" 2>/dev/null && rm -f "$DESK/$1.is" || return 1
  read_spec "$1" && moving="$(movers "$1")" || { [ -n "$WHY" ] || WHY="${moving#*$'\t'}"; return 1; }
  WHY="its images cannot be told"
  ( umask 077; cat "$SPEC" >"$DESK/.packed.json" ) 2>/dev/null && [ "$(cut -f1 <<<"$2" | sort)" = "$(sort <<<"$moving")" ] && boxes="$(own_boxes "$1")" || return 1
  WHY="$FOREIGN"; is_true --arg dir "$APPS/$1" "$WORDS"' all(.[]; labelled("project.working_dir") == $dir)' <<<"$boxes" || return 1
  WHY="its images cannot be told"
  list="$(jq -r "$WORDS$POLICY"'.[] | [labelled("service"), policy, .Id, .Name[1:], .Image] | @tsv' <<<"$boxes" 2>/dev/null)" && [ -n "$list" ] || return 1
  printf '%s\n' "$list" >"$3/boxes" || return 1
  while IFS=$'\t' read -r -u 3 service new; do
    [[ "$new" =~ ^[A-Za-z0-9][A-Za-z0-9._/:@-]*$ ]] || return 1
    old="$(jq -r --arg n "$service" "$WORDS"'.services[$n].image | said' "$SPEC" 2>/dev/null)" &&
      was="$(jq -r --arg n "$service" "$WORDS"'first(.[] | select(labelled("service") == $n)).Image' <<<"$boxes" 2>/dev/null)" && [ -n "$old" ] || return 1
    WHY="the image it runs with is not on this server any more"; [ -n "$was" ] && is_image "$was" "$was" || return 1
    WHY="the new version is not on this server"; rc=0; id="$(known_image "$new")" || rc=$?
    [ $rc != 2 ] || untold
    [ $rc = 0 ] || return 1
    WHY="its images cannot be told"
    [ "$old" != "$new" ] || return 1
    printf '%s\t%s\t%s\t%s\t%s\n' "$service" "$old" "$was" "$new" "$id"
  done 3<<<"$2" >"$3/images" || return 1
  # What works on the copy is put in place, and nothing else. Without a rehearsal ("move" alone, in a test) there is nothing to compare.
  WHY="it was changed while its new version was tried"
  [ ! -e "$DESK/.tried" ] || [ "$(tried_of "$(cut -f1,4,5 "$3/images"; staying "$3/images" "$3/boxes" 5)")" = "$(cat "$DESK/.tried")" ] || return 1
  # Once more: the rehearsal has taken its time, and an app may have been installed meanwhile.
  rc=0; shares_tag "$1" "$(cut -f2 "$3/images")" || rc=$?
  [ $rc = 1 ] || return 1
  KEPT="$3"; mapfile -t MOVING <<<"$moving"
  if [ -n "$(pairs)" ]; then new_file "$1" "$(pairs)" "$3/new.yml" "$3/docker-compose.yml" || return 1; else cp -- "$3/docker-compose.yml" "$3/new.yml" || return 1; fi
  WHY="its data could not be copied"
  while IFS=$'\t' read -r n kind from; do
    it=d; [ -d "$from" ] || it=f
    was="$(disk_of "$from")" && printf '%s\t%s\t%s\n' "$n" "$it" "$was" || return 1
  done <"$3/folders" >"$3/places"
  amount "$3" >"$3/amount" || return 1
  jq -Sc "$BINDS" "$SPEC" >"$3/binds" && cat "$DESK/$1.values" >"$3/values" && echo "$FORM" >"$3/format" && alone "$1"
}
same_rest() { # APP, after packed: its parts that stay still run with the images that the new version was tried beside
  local boxes now
  WHY="its images cannot be told"
  boxes="$(own_boxes "$1")" && now="$(jq -r "$WORDS"'.[] | [labelled("service"), "", "", "", .Image] | @tsv' <<<"$boxes" 2>/dev/null)" && [ -n "$now" ] || return 1
  WHY="it was changed while its new version was tried"
  [ "$(staying "$KEPT/images" <(printf '%s\n' "$now") 5 | sort)" = "$(staying "$KEPT/images" "$KEPT/boxes" 5 | sort)" ] && WHY=""
}
as_packed() { # APP IMAGES, after packed: Compose reads in its files what it read then, but for these images. What a person has changed meanwhile was not tried
  local SPEC="$DESK/.packed.json" rc=0
  only_images "$1" "$APPS/$1/docker-compose.yml" "$2" || rc=$?
  case $rc in 0) WHY="" ;; 2) WHY="$UNCLEAR" ;; 3) WHY="its docker-compose.yml cannot be read" ;; *) WHY="$HAND" ;; esac
  return $rc
}
tags_to() { # 3|5: the tags that are fetched anew stand for the images in this column. 1: Docker does not do it, or a plain one stands for another image than the one that was tried
  local service old was new now to rc
  while IFS=$'\t' read -r -u 3 service old was new now; do
    to="$was"; [ "$1" = 3 ] || to="$now"
    # On the way back also a plain one, if somebody has taken it away or given it to another image.
    if [[ "$new" != *@* ]] && [ "$1" = 5 ]; then
      WHY="the tag of its new version stands for another image now"
      is_image "$new" "$now" || return 1
      continue
    fi
    WHY="the image of one of its versions is not on this server any more" rc=0
    is_image "$old" "$to" || rc=$?
    [ $rc != 1 ] || { dock "$(left 60)" tag "$to" "$old" >/dev/null; is_image "$old" "$to" && rc=0; }
    [ $rc = 0 ] || return 1
  done 3<"$KEPT/images"
  WHY=""
}
silent() { # after something failed: 2, it was Docker that said nothing, or could not tell an image; else 1. Who has seen it say nothing has said so, and that it answers again proves nothing
  [ "$WHY" != "$SILENT" ] && [ "$WHY" != "$UNTOLD" ] && [ "$WHY" != "$UNCLEAR" ] && in_time || return 2
  described container >/dev/null && return 1
  WHY="$SILENT"; return 2
}
judged() { # APP [still]: what "works" says. When the time that finish_all has is too short for a good answer, a bad one is none
  local rc=0 full="$PATIENCE" PATIENCE
  PATIENCE="$(left "$full")"
  in_time || return 2
  works "$1" here "$(cat "$KEPT/answer")" ${2:+"$2"} || rc=$?
  [ $rc != 1 ] || [ "$PATIENCE" = "$full" ] || { WHY="the time for it was over"; return 2; }
  return $rc
}
settled() { # APP: the new version works
  printf '%s\n' "$WORKED" >"$KEPT/ran" && sync "$KEPT/ran" 2>/dev/null && mark good "$(version_of "$(cut -f4 "$KEPT/images" | head -n 1)")" || return 1
  at_step good
  [ ! -e "$COPIES/kept/.$1" ] || bury "kept/.$1" || :   # finish_all tries again
  WHY=""
}
as_before() { # after "stands": the services that move run the images from before, by their number, one container for each. Its name is the one from
  # before, or the one that Compose gives it, or one a person has given it since. Only what Compose calls it for the time being, "0123456789ab_NAME", is none. 2: not known
  WHY="$UNCLEAR"
  { cut -f1,4 "$KEPT/boxes" && jq -r "$WORDS$CALLED"' . as $s | .services | keys[] | "\(.)\t\(called(.; $s))"' "$SPEC" 2>/dev/null; } >"$DESK/.names" || return 2
  is_yes "$(awk -F '\t' 'FILENAME == ARGV[1] { image[$1] = $3; next } FILENAME == ARGV[2] { name[$1 "\t" $2]; next }
    $3 == "-" { next } $5 != "running" || $9 != image[$2] || !(($2 "\t" $8) in name) && substr($8, 13, 1) == "_" && substr($8, 1, 12) !~ /[^0-9a-f]/ || seen[$2]++ { bad = 1 }
    END { for (i in image) if (!(i in seen)) bad = 1; print (bad ? "no" : "yes") }' "$KEPT/images" "$DESK/.names" - <<<"$STAND")"
}
let_out() { # APP [still]: is the version before back, and does it work? Then its copy goes. No other place may take away a copy that a way back
  # has used. So here nothing is concluded from what was done before: all of it is looked at. 0; 1: no; 2: not known. The copy stays then
  local rc=0
  judged "$1" "${2:-}" || return $?
  at_step judged
  as_kept "$1" || { silent; return; }
  WHY="$HAND"; [ "$SIDE" = old ] || return 1
  as_before || { [ $? = 1 ] || return 2; WHY="what runs is not the version before, as it was"; return 1; }
  at_home && policies_back || return 2
  [ -e "$KEPT/data-back" ] || { WHY="it is not known whether its data are the old ones"; return 1; }
  spoilt "$1" || rc=$?
  [ $rc != 0 ] || WHY="the new version has run on its data meanwhile"
  [ $rc = 1 ] || return 2
  panel "$1" back
  drop "$1" || return 2
  WHY=""
}
also_of_others() ( # APP, after read_kept -> a sentence, if a way back moves a tag that others use too, or if nobody knows. It is no reason not to go, but it is said
  # In a shell of its own: SPEC and WHY stay as they are.
  shares_tag "$1" "$(cut -f2 "$KEPT/images")" >/dev/null
  case $? in
    0) echo "$SHARED_NAME" ;;
    2) [[ "$WHY" = whether* ]] || WHY="whether another app uses the same tag of its image cannot be told: $WHY"
      echo "$WHY. Such an app may get the older version too when it is made anew" ;;
  esac
)
come_back() { # APP [still], after "data-back": its data are the old ones. Now the file, the tags and its start. 0; 1: it does not work, the copy
  # stays; 2: not known yet
  local rc=0 others
  in_time || return 2
  local GIVE_UP=""   # from here on it is carried through
  rm -f "$APPS/$1/docker-compose.yml.tidyhome"
  at_home || return 2
  old_file "$1" || { silent; return; }
  put "$APPS/$1/docker-compose.yml" "$DESK/.back.yml" "$DESK/.was.yml" || rc=$?
  [ $rc != 3 ] || { WHY="$HAND_FILE"; return 2; }
  [ $rc = 0 ] || { WHY="its docker-compose.yml could not be changed back"; return 1; }
  at_step file-back
  others="$(also_of_others "$1")"; [ -z "$others" ] || journal "$1: goes back to the version before; $others"
  tags_to 3 && unborn "$1" || { silent; return; }
  at_step tags-back
  wake "$1" || { silent; return; }
  at_step woken
  let_out "$1" "${2:-}"
}
undone() { in_time && mark data-back "$STAND" || return 2; come_back "$@"; }   # APP [still], after never_ran: its data have not been touched
move() { # APP IMAGES
  local at="$COPIES/try" known="$ANSWER" there rc=0 why new
  on_guard
  WHY="there is no new version for it"; [ -n "$2" ] || return 4
  WHY="its last update is not finished"; ! unfinished "$1" || return 4
  runs "$1" && faithful "$1" && called_right "$1" || return 4
  WHY="it is taking in new books"; importing "$1" || rc=$?
  case $rc in 1) rc=0 ;; 2) WHY="$UNCLEAR"; return 4 ;; *) return 4 ;; esac
  there="$(settled_answer "$1" here "$known")" || { WHY="${there#*$'\t'}"; return 4; }
  new="$(not_asked "$there")"; [ -z "$new" ] || journal "$1: these pages prove nothing and are not compared: $new"
  # The copy once more, over the one of the rehearsal: only what differs. Last of all, so that little is lost if the old version comes back.
  take "$1" "$at" || return 4
  printf '%s\n' "$FOLDERS" | grep . >"$at/folders"
  packed "$1" "$2" "$at" && printf '%s\n' "$there" >"$at/answer" && room_back || { wipe "$at"; return 4; }
  WHY="its data could not be copied"
  heard 600 sync -f -- "$at" && folder_in "$COPIES/kept" && { [ ! -e "$COPIES/kept/.$1" ] || bury "kept/.$1"; } && { [ ! -e "$COPIES/kept/$1" ] || mv -T -- "$COPIES/kept/$1" "$COPIES/kept/.$1" 2>/dev/null; } &&
    at_step older && mv -T -- "$at" "$COPIES/kept/$1" 2>/dev/null && sync "$COPIES" "$COPIES/kept" 2>/dev/null && read_kept "$1" || { wipe "$at"; older_back "$1"; return 4; }
  at_step copied
  # Minutes may have passed since it was packed: it may have been stopped, or changed.
  runs "$1" && as_packed "$1" "" && same_rest "$1" || { why="$WHY"; drop "$1"; WHY="$why"; return 4; }
  # And a person may have said in that time that it is to be left alone.
  still_wanted "$1" || { why="$WHY"; drop "$1"; WHY="$why"; return 5; }
  # On the disk before the file or a tag changes: without this mark the app is as it was.
  mark started "$EPOCHSECONDS-$RANDOM$RANDOM" || { drop "$1"; WHY="its copy cannot be written to"; return 4; }
  at_step started
  put "$APPS/$1/docker-compose.yml" "$KEPT/new.yml" "$KEPT/docker-compose.yml" || rc=$?
  [ $rc != 3 ] || { drop "$1"; WHY="$HAND"; return 4; }   # nothing of the app was changed yet
  WHY="its docker-compose.yml could not be changed"
  if ! { [ $rc = 0 ] && at_step filed && tags_to 5 && at_step changed && as_packed "$1" "$(pairs)" && mark begun "$EPOCHSECONDS"; }; then
    why="$WHY" rc=0
    stands "$1" || return 2
    never_ran || rc=$?
    # A person may have changed it just now in a way that cannot be taken for the version before. Nothing of it was stopped: the next night ends it.
    case $rc in 0) undone "$1" still || { rc=$?; [ $rc != 1 ] || ! not_down "$1" || { rc=2 WHY="$why"; }; } ;; 1) rc=0; back "$1" cut || rc=$? ;; esac
    case $rc in 0) WHY="$why"; return 4 ;; 2) return 2 ;; *) return 3 ;; esac
  fi
  at_step begun
  up "$1" || rc=$?
  at_step up
  stands "$1" || return 2
  if [ $rc = 0 ] && [ -z "$(these '@(old|other)')" ]; then
    is_yes "$(awk -F '\t' 'FILENAME == ARGV[1] { image[$1] = $5; next } $3 != "-" { if ($9 != image[$2]) bad = 1; delete image[$2] }
      END { for (i in image) bad = 1; print (bad ? "no" : "yes") }' "$KEPT/images" - <<<"$STAND")" || rc=$?
    [ $rc != 2 ] || return 2
  else rc=1; fi
  if [ $rc = 0 ]; then
    judged "$1" || rc=$?
    case $rc in
      0) settled "$1" || return 2
        panel "$1"
        WHY=""; return 0 ;;
      2) return 2 ;;
    esac
  else
    WHY="the new version could not be started"
  fi
  returns "$1"
}
returns() { # APP: WHY says what is wrong with its new version. That one is refused, and the one before comes back. 1, 2 or 3, as "move" says it
  local why="$WHY" rc=0
  refuse_new "$1"
  stands "$1" || return 2
  never_ran || rc=$?
  case $rc in 0) undone "$1" || rc=$? ;; 1) rc=0; back "$1" || rc=$? ;; esac
  case $rc in
    0) WHY="$why"; return 1 ;;
    2) return 2 ;;
    *) journal "$1: $why; the version before did not come back: $WHY. Its data from before are in $COPIES/kept/$1"; return 3 ;;
  esac
}
number_of() { # APP -> the number of its last update, which no other one has. 1: there is none, or it cannot be read
  local n=""
  { read -r n <"$COPIES/kept/$1/started"; } 2>/dev/null
  [ -n "$n" ] && echo "$n"
}
still_works() { # APP NUMBER, see the head of this file
  local number all now is rc=0 good="$COPIES/kept/$1/good"
  on_guard
  WHY="it was not called good in this night"; [ -e "$good" ] && [ -e "${good%/*}/started" ] || return 4
  number="$(number_of "$1")" || { KEPT="$COPIES/kept/$1" WHY="$UNCLEAR"; looked_again "$1"; return; }
  [ "$number" = "${2:-}" ] && ! unfinished "$1" || return 4
  read_kept "$1" || { [ "$WHY" = "$UNCLEAR" ] || return 4; looked_again "$1"; return; }
  WHY="$TORN"; [ -s "$KEPT/ran" ] || return 4
  as_kept "$1" || { looked_again "$1"; return; }
  [ "$SIDE" = new ] || [[ "$SIDE" = old && -z "$(pairs)" ]] || { WHY="$HAND"; return 4; }
  WHY="$SILENT"
  all="$(own_boxes "$1")" && now="$(jq -r "$WORDS$POLICY"' .[] | [labelled("service") // "-", .Id, .State.StartedAt, .RestartCount // 0, .State.Status, policy] | @tsv' <<<"$all" 2>/dev/null)" || { looked_again "$1"; return; }
  # fell: Docker had to start it, or it has ended by itself. off: a person has stopped it or taken it away; one that ends by itself is started
  # again by Docker with these two policies. anew: another start, of a person, the panel or the server
  is="$(awk -F '\t' 'FILENAME == ARGV[1] { if ($1 == "box" && $6 != "beside") { split($5, part, "@"); id[$2] = part[1]; start[$2] = part[2]; count[$2] = $4 } next }
    !($1 in id) { next }
    $2 != id[$1] { if ($5 == "running") other[$1]; next }
    { there[$1]
      if ($4 + 0 > count[$1] + 0 || $5 == "restarting" || $5 == "dead") fell = 1
      else if ($5 != "running") { if ($5 == "paused" || $6 ~ /^(always|unless-stopped)$/) off = 1; else fell = 1 }
      else if ($3 != start[$1] || $4 != count[$1]) anew = 1 }
    END { for (i in id) if (!(i in there)) { if (i in other) anew = 1; else off = 1 }
      print (fell ? "fell" : (off ? "off" : (anew ? "anew" : "same"))) }' "$KEPT/ran" - <<<"$now")" || is=""
  WHY=""
  case "$is" in
    same) return 0 ;;
    off) WHY="it was stopped by hand meanwhile"; return 4 ;;
    anew)
      judged "$1" still || rc=$?
      [ $rc != 0 ] || ! settled "$1" || return 0
      [ $rc = 1 ] || { looked_again "$1"; return; } ;;
    fell) WHY="$FELL" ;;
    *) WHY="whether it has fallen cannot be told"; looked_again "$1"; return ;;   # an awk that fails says nothing about the app
  esac
  all="$WHY"; journal "$1: after its update: $WHY"
  rm -f "${KEPT:?}/halted" "${KEPT:?}/set-aside" && mark back "$EPOCHSECONDS bad" && unmark good || { looked_again "$1"; return; }
  WHY="$all" rc=0
  while_moving "$1" returns "$1" || rc=$?
  case $rc in 2) unsure "$1" "$WHY" ;; 3) fallen "$1" "$WHY" ;; esac
  return $rc
}
looked_again() { # APP: whether it still works is not known, and WHY says why. Without "good" the next night asks
  local why="$WHY"
  unmark good || :
  unsure "$1" "$why"; WHY="$why"; return 2
}

# --- the way back
kb() { local n; n="$(set -o pipefail; timeout "$(left 1800)" du -sk -- "$1" 2>/dev/null | cut -f1)" && [[ "$n" =~ ^[0-9]{1,15}$ ]] && echo "$n"; }   # PATH -> how much is in it
room_back() { # with a copy in KEPT: there is room to bring the data back and to set aside what is there now. Both lie on the disk together. Asked
  # before an update as well, for then its data are as large as they were, and an app whose way back is closed is not moved
  local n kind from size has here disk free margin=$((SPARE / 30)) need=0 sum short=0 both=()
  WHY="its folders cannot be measured"
  here="$(stat -c %d -- "$COPIES")" || return 1
  local -A asked=() at=() large=()   # by disk: two folders on one disk share its room. "large": while a file comes back it is there twice
  at["$here"]="$COPIES"
  while IFS=$'\t' read -r -u 3 n kind from; do
    [ "$kind" = copy ] || continue
    size="$(kb "$KEPT/data/$n")" && has="$(kb "$from")" && disk="$(stat -c %d -- "$from")" &&
      sum="$(set -o pipefail; timeout "$(left 1800)" find "$KEPT/data/$n" -type f -exec stat -c %b {} + 2>/dev/null | awk '$1 + 0 > max { max = $1 + 0 } END { printf "%.0f\n", max / 2 + 1 }')" || return 1
    [ "$sum" -le "${large["$disk"]:-0}" ] || large["$disk"]=$sum
    # On the disk of the copies the old files only change their place; from another disk they are copied there.
    if [ "$disk" = "$here" ]; then asked["$here"]=$((${asked["$here"]:-0} + size))
    else asked["$here"]=$((${asked["$here"]:-0} + has)) asked["$disk"]=$((${asked["$disk"]:-0} + size)) at["$disk"]="$from"; fi
  done 3<"$KEPT/folders"
  for disk in ${asked[@]+"${!asked[@]}"}; do
    free="$(free_at "${at["$disk"]}")" || return 1
    free=$((asked["$disk"] + ${large["$disk"]:-0} + margin - free)); [ "$free" -le "$short" ] || short=$free
  done
  [ "$short" != 0 ] || { WHY=""; return 0; }
  WHY="there is not enough free room to bring its data back, $((short / 1024 + 1)) MB more are needed"
  # Not for all of it. Mostly little has changed since, so it is looked at more closely. Before an update nobody knows how much will.
  [ -e "$KEPT/started" ] || return 1
  while IFS=$'\t' read -r -u 3 n kind from; do
    [ "$kind" = copy ] || continue
    [ "$(stat -c %d -- "$from")" = "$here" ] || return 1
    both=("$KEPT/data/$n" "$from"); [ ! -d "$from" ] || both=("$KEPT/data/$n/" "$from/")
    sum="$(set -o pipefail; LC_ALL=C timeout "$(left 1800)" rsync -naHAXS --numeric-ids --checksum --stats --no-human-readable -- "${both[@]}" </dev/null 2>/dev/null |
      awk -F ': ' '/^Total transferred file size/ { gsub(/[^0-9]/, "", $2); print $2 }')" && [ -n "$sum" ] || return 1
    need=$((need + sum / 1024 + 1))
  done 3<"$KEPT/folders"
  free="$(free_at "$COPIES")" || return 1
  short=$((need + margin - free))
  [ "$short" -gt 0 ] || { WHY=""; return 0; }
  WHY="there is not enough free room to bring its data back, $((short / 1024 + 1)) MB more are needed"; return 1
}
way_open() { # APP: everything the way back needs is there, but for the room. Asked before the first byte changes, for "rsync --delete" to a wrong place would empty it
  local n kind from all service old was new now binds others=() real=()
  in_time && read_kept "$1" || return 1
  now="$(amount "$KEPT")" || { WHY="its copy cannot be read"; return 1; }
  [ "$now" = "$(cat "$KEPT/amount")" ] || { WHY="$TORN"; return 1; }
  as_kept "$1" || return 1
  [ "$SIDE" != other ] || { WHY="$HAND"; return 1; }
  while IFS=$'\t' read -r -u 3 service old was new now; do
    WHY="the image of the version before is not on this server any more"; is_image "$was" "$was" || return 1
  done 3<"$KEPT/images"
  old_file "$1" && at_home || return 1
  all="$(described container)" || { WHY="$SILENT"; return 1; }
  binds="$(jq -r --arg dir "$APPS/$1" "$WORDS"'.[] | select(labelled("project.working_dir") != $dir) | .Mounts[]? | select(.Type == "bind" and .RW != false) | .Source' <<<"$all" 2>/dev/null)" || return 1
  if [ -n "$binds" ]; then   # one answer for each of them, or some folder of another app would not be seen
    mapfile -t others <<<"$binds"; mapfile -d '' -t real < <(realpath -mz -- "${others[@]}" 2>/dev/null)
    [ "${#real[@]}" = "${#others[@]}" ] || { WHY="the folders of the other apps cannot be told"; return 1; }
  fi
  while IFS=$'\t' read -r -u 3 n kind from; do
    [ "$kind" = copy ] || continue
    WHY="another app uses one of its folders now"
    for now in ${real[@]+"${real[@]}"}; do
      # As data_of has it: a file manager sees the folders of all apps and shares nothing with this one.
      ! inside "$from" "$ROOT/DATA/AppData" || ! window "$now" || continue
      ! inside "$now" "$from" && ! inside "$from" "$now" || return 1
    done
  done 3<"$KEPT/folders"
  WHY=""
}
data_back() { # APP, all of it stands still: its folders become what they were. What is there now goes to ASIDE, by the number of its folder
  local n kind from rc=0 to there half keep_old=()
  new_aside "$1" && folder_in "$ASIDE/data" && cp -- "$KEPT/folders" "$ASIDE/folders" &&
    mark set-aside "$({ cat "$KEPT/set-aside" 2>/dev/null; echo "$ASIDE"; })" || return 1
  while IFS=$'\t' read -r -u 3 n kind from; do
    [ "$kind" = copy ] || continue
    to="$ASIDE/data/$n" there="$KEPT/data/$n"
    WHY="its data could not be brought back"
    if [ -f "$from" ]; then   # rsync would leave half a file beside it if it were killed. This one has a name we know, and the next try takes it away
      half="${from%/*}/.${from##*/}.tidyhome"
      cmp -s "$from" "$there" || { mkdir -m 700 -- "$to" && heard "$(left 7200)" cp --preserve=all --sparse=always -- "$from" "$to/" && sync -f -- "$to"; } || return 1
      rm -f -- "$half" && heard "$(left 7200)" cp --preserve=all --sparse=always -- "$there" "$half" && sync "$half" && mv -f -- "$half" "$from" || return 1
    else
      keep_old=(--backup --backup-dir="$to")
      if [ "$(stat -c %d -- "$from")" != "$(stat -c %d -- "$COPIES")" ]; then
        # From another disk rsync would copy to ASIDE and delete here at once: a power cut could take both. So first all that differs, and its sync.
        keep_old=()
        heard "$(left 7200)" rsync -aHAXSm --numeric-ids --checksum --compare-dest="$there/" -- "$from/" "$to/" && heard "$(left 600)" sync -f -- "$COPIES" || return 1
        find "$to" -depth -type d -exec rmdir {} + 2>/dev/null   # the empty ones; BusyBox has no -empty
      fi
      # By content: a file may have been changed without its time or its size telling of it.
      heard "$(left 7200)" rsync -aHAXS --numeric-ids --delete-before --checksum ${keep_old[@]+"${keep_old[@]}"} -- "$there/" "$from/" || rc=$?
    fi
    [ $rc = 0 ] && heard "$(left 600)" sync -f -- "$from" || return 1
    at_step one-back
  done 3<"$KEPT/folders"
  heard "$(left 600)" sync -f -- "$COPIES" || return 1
  [ -n "$(ls -A "$ASIDE/data")" ] || { rm -f "$ASIDE/folders"; rmdir "$ASIDE/data" "$ASIDE" 2>/dev/null; ASIDE=""; }   # nothing had changed
  WHY=""
}
tell_aside() { # APP -> ASIDE, all folders this way back has filled, "A and B". The journal and the state name them
  local path began="" line list="" name
  ASIDE=""; read -r began 2>/dev/null <"$KEPT/started"; began="${began%%-*}"; whole_numbers "$began" 0 || began=0
  while IFS= read -r path; do
    [ -d "$path" ] && [ -n "$(ls -A "$path/data" 2>/dev/null)" ] || continue
    ASIDE+="${ASIDE:+ and }$path" list+="$1"$'\t'"$began"$'\t'"$path"$'\n'
  done < <(cat "$KEPT/set-aside" 2>/dev/null)
  [ -n "$ASIDE" ] || return 0
  while IFS= read -r line; do
    IFS=$'\t' read -r name _ path <<<"$line"
    [ -n "$name" ] && [ -d "$path" ] && [[ $'\n'"$list" != *$'\n'"$line"$'\n'* ]] && list+="$line"$'\n'
  done < <(cat "$(state set-aside)" 2>/dev/null)
  printf -v name '%(%Y-%m-%d %H:%M)T' "$began"
  journal "$1: what was written since $name is in $ASIDE, for 30 days"
  keep set-aside "${list%$'\n'}" || journal "$1: that something was set aside could not be written down"
}
back() { # APP [cut]: the version before with its data. 0: it is there and works, and the copy is gone. 1: it is not, the copy stays. 2: not known yet.
  # cut: only the plug was pulled, and the new version may be tried again
  local before calm=0 _
  on_guard; ASIDE=""
  way_open "$1" || { silent; return; }
  in_time || return 2
  local GIVE_UP=""   # from here on it is carried through: an app that stands still would do so every night if its files take longer than there is time
  unmark data-back && mark back "$EPOCHSECONDS ${2:-bad}" || return 1
  at_step back
  for _ in 1 2 3; do
    halt "$1" || { silent; return; }
    before="$STAND"
    at_step halted
    # Too little room: it stands still until there is some. What runs is a version that does not work.
    room_back || { silent; return; }
    data_back "$1" || { silent; return; }
    at_step copied-back
    # Somebody may have started it meanwhile: then it has written into the middle of this.
    stands "$1" || return 2
    [ "$STAND" != "$before" ] || { calm=1; break; }   # it may be empty: somebody has taken its containers away
  done
  [ $calm = 1 ] || { halt "$1"; WHY="somebody starts it again and again while its data come back"; return 1; }
  tell_aside "$1"
  mark data-back "$before" || return 1
  at_step data-back
  come_back "$1"
}
turned() { # after as_kept: the file and the tags are of the old version again. Until then only somebody else can have taken a container away. 2: not known
  local old was
  [ "$SIDE" = old ] || return 1
  while IFS=$'\t' read -r -u 3 _ old was _; do is_image "$old" "$was" || return; done 3<"$KEPT/images"
}
spoilt() { # APP, after "data-back" and as_kept: 0: the new version has run since then, or may have, and its data are not the old ones any more. 1: it has
  # not. 2: not known
  local rc=0
  stands "$1" || return 2
  is_yes "$(awk -F '\t' 'FILENAME == ARGV[1] { seen[$1, $6]; next } $3 == "new" && $4 == "ran" && !(($1, $6) in seen) { bad = 1 } END { print (bad ? "no" : "yes") }' "$KEPT/data-back" - <<<"$STAND")" || { [ $? = 1 ] && return 0; return 2; }
  is_yes "$(awk -F '\t' 'FILENAME == ARGV[1] { if ($3 != "-" && $4 == "ran") want[$1]; next } { delete want[$1] } END { for (i in want) bad = 1; print (bad ? "yes" : "no") }' "$KEPT/data-back" - <<<"$STAND")" || return
  turned || rc=$?
  case $rc in 0) return 1 ;; 1) return 0 ;; *) return 2 ;; esac
}

# --- what was broken off
finish_all() { # [SECONDS]
  # shellcheck disable=SC2034  # read by "left" of src/tidy-common.sh and "late" of src/tidy-update.sh
  local dir app rc=0 GIVE_UP="${1:+$(($(ticks) + ${1:-0}))}"
  on_guard
  [ -e "$COPIES" ] || [ -L "$COPIES" ] || return 0
  desk && copies_ready || { journal "The copies of the apps: $WHY"; return 1; }
  [ ! -e "$COPIES/gone" ] || wipe "$COPIES/gone" || :
  for dir in "$COPIES"/kept/.[A-Za-z0-9]*; do   # cut off just when the new copy was to take the place of this one
    app="${dir##*/.}"
    [ ! -d "$dir" ] || [ -L "$dir" ] || ! named "$app" || older_back "$app" || rc=1
  done
  for dir in "$COPIES"/kept/*; do
    app="${dir##*/}"
    [ -d "$dir" ] && [ ! -L "$dir" ] && named "$app" || continue
    # One that is on its way back stands still. It waits for nothing but a Docker that answers.
    if late && { [ ! -e "$dir/good" ] || [ -e "$dir/back" ]; } && { ! on_its_way "$app" || ! dock 30 version >/dev/null; }; then journal "$app: its last update is not finished: the time for it was over"; rc=1; continue; fi
    if unfinished "$app"; then while_moving "$app" finish "$app" || rc=1; else finish "$app" || rc=1; fi
  done
  late || ask_panel
  return $rc
}
on_its_way() { [ -e "$COPIES/kept/$1/back" ] || [ -e "$COPIES/kept/$1/data-back" ]; }   # APP: a way back has been begun with it
finish() { # APP: 0: nothing is left to do
  local rc=0 how="" cut=1 began=" before it began" GIVE_UP="$GIVE_UP"
  KEPT="$COPIES/kept/$1" ASIDE=""
  if [ -e "$KEPT/good" ] && [ ! -e "$KEPT/back" ]; then [ ! -e "$COPIES/kept/.$1" ] || bury "kept/.$1"; return; fi
  [ -e "$KEPT/started" ] || { drop "$1"; return; }   # nothing of the app had been changed yet
  # When the folder of the apps is not there, no app was removed. The list of the apps is left alone too: it would lose all of them.
  apps_there || { journal "$1: its last update is not finished: $WHY. Its data from before are in $KEPT"; return 1; }
  if [ ! -d "$APPS/$1" ]; then
    leftover "$1" || rc=$?
    [ $rc != 0 ] || WHY="its folder is gone, and its containers are not"
    [ $rc = 1 ] || { journal "$1: its last update is not finished: $WHY. Its data from before are in $KEPT"; return 1; }
    lay_aside "$1" || { journal "$1: $WHY"; return 1; }
    journal "$1: it was removed in the middle of an update. Its data from before are in $ASIDE"; return 0
  fi
  # Asked first, for each of the many questions below would wait for a Docker that hangs.
  dock "$(left 30)" version >/dev/null || { WHY="$SILENT"; unsure "$1" "$WHY"; return 1; }
  ! on_its_way "$1" || GIVE_UP=""
  [ ! -e "$KEPT/good" ] || unmark good || { unsure "$1" "$WHY"; return 1; }   # the plug was pulled just when "back" had been written
  read_kept "$1" && as_kept "$1" || { unsure "$1" "$WHY"; return 1; }
  if [ "$SIDE" = other ]; then
    [ ! -e "$KEPT/back" ] || [ -e "$KEPT/data-back" ] || how=" Its folders were just being changed back, and may hold files of two versions."
    # It stays as the person has left it. But that Docker does not start it with the server is our doing.
    policies || { unsure "$1" "$WHY"; return 1; }
    [ ! -e "$KEPT/halted" ] || how+=" It had been stopped for that, and is not started again."
    lay_aside "$1" || { journal "$1: $WHY"; return 1; }
    journal "$1: $HAND, in the middle of an update, and is left as it is.$how Its data from before are in $ASIDE"
    # Or the list would go on saying that its update is not finished.
    app_failed "$1" "$HAND, in the middle of an update, and is left as it is. Its data from before are set aside"; return 0
  fi
  [ ! -e "$KEPT/begun" ] || began=""
  if [ -e "$KEPT/back" ]; then
    [[ "$(cat "$KEPT/back")" = *cut ]] || { cut=0; refuse_new "$1"; }
  fi
  if [ -e "$KEPT/data-back" ]; then
    spoilt "$1" || rc=$?
    case $rc in
      0) back "$1" "$([ $cut = 0 ] || echo cut)" || rc=$? ;;
      1) rc=0; come_back "$1" still || rc=$? ;;
    esac
  elif [ -e "$KEPT/back" ]; then back "$1" "$([ $cut = 0 ] || echo cut)" || rc=$?
  elif never_ran || { rc=$?; [ $rc = 2 ]; }; then [ $rc != 0 ] || undone "$1" still || rc=$?   # 2: not known, and WHY says so
  elif rc=0; [ -z "$(these new ran)" ]; then back "$1" cut || rc=$?   # neither the old containers are there nor new ones: what has run is not known
  else
    at_home || { unsure "$1" "$WHY"; return 1; }
    judged "$1" still || rc=$?
    case $rc in
      0) settled "$1" || return 1
        journal "$1: its last update was cut off, and is finished now"; panel "$1"; app_done "$1"; WHY=""; return 0 ;;
      1) journal "$1: after its last update: $WHY"
        rc=0 cut=0; refuse_new "$1"; back "$1" || rc=$? ;;
    esac
  fi
  [ $rc != 1 ] || ! not_down "$1" || rc=2
  case $rc in
    0) how="its last update did not work, and the version before is back with its data"; [ $cut = 0 ] || how="its last update was cut off$began, and the version before is there"
      journal "$1: $how"; app_up "$1"; app_failed "$1" "$how${ASIDE:+. What was written since is set aside}"; WHY=""; return 0 ;;
    2) unsure "$1" "$WHY" ;;
    *) journal "$1: the version before did not come back: $WHY. Its data from before are in $COPIES/kept/$1"; fallen "$1" "$WHY" ;;
  esac
  return 1
}
fallen() { # APP SENTENCE, see the head of this file
  local WHY
  app_down "$1"
  recorded "$1"
  [[ "$WORD" != @(fell|down) ]] || { record "$1" "$WORD" "$SINCE" "$CUT" "it did not come back after an update: $2" && write_status again; }
}
unsure() { # APP SENTENCE: it is looked at again in the next night
  journal "$1: its last update is not finished: $2. Its data from before are in $COPIES/kept/$1"
  app_failed "$1" "its last update is not finished: $2"
}

# --- the panel of ZimaOS
# It looks for updates by copies of its own of the file, and goes on offering what is there already if they stay as they were. It also keeps
# its last answer, so it is told to look again, as its own button does. That installs nothing. The mark "panel-stale" is for the next night.
panel() { # APP [back], after read_kept
  local file images rc changed=0
  images="$(pairs "${2:-}")"
  [ -n "$images" ] || return 0
  for file in "$APPS/$1/.zimaapp/package/docker-compose.override.yml" "$APPS/$1/.zimaapp/relocated/docker-compose.yml"; do
    [ -f "$file" ] && [ "$(realpath -e -- "$file" 2>/dev/null)" = "$(realpath -e -- "$APPS")${file#"$APPS"}" ] || continue
    # Written by the panel too: what it writes meanwhile stays, and is corrected in a second try.
    for _ in 1 2; do
      rc=0
      cp -- "$file" "$DESK/.panel.was" 2>/dev/null && swapped "$DESK/.panel.was" "$images" any >"$DESK/.panel.yml" && ! cmp -s "$DESK/.panel.was" "$DESK/.panel.yml" || continue 2
      put "$file" "$DESK/.panel.yml" "$DESK/.panel.was" || rc=$?
      [ $rc = 3 ] || break
    done
    if [ $rc = 0 ]; then changed=1; else journal "$1: the note of ZimaOS about its version could not be corrected"; fi
  done
  [ $changed = 0 ] || { keep panel-stale 1; ask_panel; }
}
ask_panel() {
  local address=""
  [ -e "$(state panel-stale)" ] || return 0
  read -r address 2>/dev/null < <(head -c 100 "$PANEL" 2>/dev/null)
  [[ "$address" = http://127.0.0.1:* && "${address#http://127.0.0.1:}" =~ ^([1-9][0-9]{0,4})/?$ ]] &&
    curl -q -s -f -g --noproxy '*' --proto =http -m 60 -o /dev/null -X POST -H "Content-Type: application/json" --data-raw '{}' "http://127.0.0.1:${BASH_REMATCH[1]}/v2/app_management/zimaapp/v2app/images/drift/list" 2>/dev/null &&
    { rm -f "$(state panel-stale)"; return 0; }
  journal "ZimaOS did not look again for updates of its apps; it is asked in the next night"
}

# --- for a person
back_app() { # APP [--yes]
  local rc=0 said="" old new half=0 others
  on_guard; clear_desk
  desk && [ -e "$COPIES/kept/$1/started" ] || { echo "There is no version of $1 to go back to: a copy is kept for seven days after an update."; return 2; }
  can_go_back "$1" || return 2
  old="$(version_of "$(cut -f2 "$KEPT/images" | head -n 1)")" new="$(version_of "$(cut -f4 "$KEPT/images" | head -n 1)")"
  # A way back that was cut off after the data had come back: what was written since then is new, and must not go once more.
  if [ -e "$KEPT/data-back" ]; then
    spoilt "$1" || rc=$?
    case $rc in 1) half=1 ;; 2) echo "It is not possible to go back: $WHY. Nothing was changed."; return 2 ;; esac
    rc=0
  fi
  if [ $half = 1 ]; then echo "$1 is on its way back to $old already, and its data are the old ones. Only the rest of it is done now."
  else
    echo "$1 goes back from $new to $old, with its data as they were before that update ($(date -r "$KEPT/started" '+%Y-%m-%d %H:%M'))."
    echo "What was written since then is not in it any more. It is set aside in $COPIES/aside/$1 for 30 days."
    ! grep -q $'\tout\t' "$KEPT/folders" || echo "One of its folders is large or shared and was not copied: it stays as it is now."
  fi
  others="$(also_of_others "$1")"; [ -z "$others" ] || echo "Mind: $others."
  echo "This version will not be offered again, only the one after it."
  if [ "${2:-}" != --yes ]; then
    [ -t 0 ] || { echo "Nothing was changed. To go back without this question: --yes"; return 2; }
    read -r -p "Go back? [y/N] " said
    [[ "$said" = [yY] || "$said" = [yY][eE][sS] ]] || { echo "Nothing was changed."; return 2; }
    can_go_back "$1" || return 2   # the question may have stood there for an hour
    if [ $half = 1 ]; then
      spoilt "$1" || rc=$?
      case $rc in
        0) echo "Something has changed since the question was asked. Nothing was done: give the command once more."; return 2 ;;
        2) echo "It is not possible to go back: $WHY. Nothing was changed."; return 2 ;;
      esac
      rc=0
    fi
  fi
  refuse_new "$1" always || { echo "Cannot write to $STATE: nothing was changed."; return 2; }
  if [ $half = 0 ]; then
    # First the new mark, then the old one goes: from then on finish_all brings this to its end.
    if [ -e "$KEPT/good" ]; then rm -f "${KEPT:?}/halted" "${KEPT:?}/set-aside"; fi
    mark back "$EPOCHSECONDS bad" && unmark good || { echo "It is not possible to go back: $WHY. Nothing was changed."; return 2; }
  fi
  echo "This takes some minutes."
  ASIDE=""
  if [ $half = 1 ]; then while_moving "$1" come_back "$1" still || rc=$?; else while_moving "$1" back "$1" || rc=$?; fi
  case $rc in
    0) echo "$1 works again with $old.${ASIDE:+ What was written since is in $ASIDE.}"; journal "$1: went back to $old by hand"; app_done "$1"; return 0 ;;
    2) echo "It is not known yet whether it works: $WHY. The next night looks again."; unsure "$1" "$WHY" ;;
    *)
      echo "It does not work: $WHY. Its data from before are in $COPIES/kept/$1."
      [ ! -e "$KEPT/halted" ] || fallen "$1" "$WHY" ;;   # nothing was stopped: it runs as before
  esac
  return 1
}
can_go_back() { # APP: says why, if it is not possible now
  way_open "$1" && { [ -e "$KEPT/data-back" ] || room_back; } && return
  echo "It is not possible to go back: $WHY. Nothing was changed. The copy is in $COPIES/kept/$1."; return 1
}

# --- old copies
clean_copies() {
  local path name age key size go=()
  [ -e "$COPIES" ] || [ -L "$COPIES" ] || return 0
  copies_ready || { printf 'why\t%s\n' "$WHY"; return 1; }
  recall copies
  for path in "$COPIES"/kept/* "$COPIES"/aside/*/*; do
    name="${path#"$COPIES/"}" key=""
    [ -d "$path" ] && [ ! -L "$path" ] && [ ! -L "${path%/*}" ] || continue
    if [[ "$name" = kept/* ]]; then
      # Only of an update that has ended well. By its number, for the next copy of the app has the same name.
      named "${name#kept/}" && [ -e "$path/good" ] && [ -e "$path/started" ] && [ ! -e "$path/back" ] || continue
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
