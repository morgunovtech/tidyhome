#!/bin/bash
# Whether an app gets another version tonight, and which one: what must be so before it, the version, the waiting, the download.
# Read by src/tidy after src/tidy-update.sh; functions only. Whoever calls it holds the lock, has called finish_rest and read_clock,
# and keeps the WHY of the clock for itself.
#   update_app APP    0: it has the newest version it can have now; 1: it has not. WHY says in both cases what became of it, a sentence
#                     like all others here: no name, no full stop. The list of the apps has been told
# Of src/tidy-move.sh it needs
#   move APP IMAGES   0: the new version works; 1: the old one is back, the new one refused; 2: not known yet; 3: neither works;
#                     4: nothing was changed
#   unfinished APP    0: it is in the middle of a change
#   refuse APP VERSION, refused APP VERSION, and their file refused-APP, where "always<TAB>VERSION" is one a person has sent back
# VERSION is a tag. Where the tag moves it is what the tag pointed at, "sha256:…". The number of the image is refused as well, for the
# same image may be had under another digest: a registry gives a new one when only an image for another processor changes.
#
# What it remembers in the state:
#   seen-updated   "second<TAB>APP": when a new version was put in place
#   seen-steps     "second<TAB>APP STEP": when a big step was first seen, see "big_step"
#   old-lines      "APP<TAB>REPO:TAG": that tag, and all before it with its major number, are of an older line. For good
# The seconds are those of CLOCK. When the file of the clock is lost the first two go with it: then both waits begin anew.
# shellcheck disable=SC2016,SC2034,SC2154  # $ in single quotes: variables of jq; NEW is for src/tidy-clean.sh, and CLOCK is of src/tidy
A_WEEK=$((7 * 86400 - 3600))   # a night may begin half an hour earlier than the one a week before
FETCHING=1200                  # seconds for all images of an app
DOWNLOADS=3                    # a night, for one app
NO_FETCH="its image could not be fetched" NOT_HERE="a newer version did not work here"

# --- what is remembered
since_when() { # NAME KEY [SECOND]: the mark KEY of seen-NAME -> SEEN. A new one is of now. SECOND: that one instead; empty: it goes. 1: not written
  local key
  recall "$1"
  for key in ${OLD[@]+"${!OLD[@]}"}; do [ -d "$APPS" ] && [ ! -d "$APPS/${key%% *}" ] || seen "$key"; done
  seen "$2"
  if [ $# -gt 2 ]; then
    if [ -n "$3" ]; then NEW[$2]=$3; else unset "NEW[$2]"; fi
  fi
  remember "$1" && { [ "$DRY" != 0 ] || sync "$(state "seen-$1")" 2>/dev/null; }
}
lately() { # APP: it was updated within a week. One copy is kept of each app, and it is worth something for a week
  recall updated
  # A copy without a mark: the mark was lost, or it is of an update that a power cut has interrupted. The week begins now.
  if [ -z "${OLD[$1]:-}" ]; then [ -e "$COPIES/kept/$1" ] || return 1; since_when updated "$1"; return 0; fi
  [ $((CLOCK - OLD[$1])) -lt "$A_WEEK" ]
}
too_soon() { # APP IMAGE OLD NEW: a big step that was first seen less than a week ago. Where that cannot be written down it was always just now
  big_step "$2" "$3" "$4" || return 1
  since_when steps "$1 $STEP"
  [ $((CLOCK - SEEN)) -lt "$A_WEEK" ]
}
old_lines() { # APP REPO -> what next_tag is to pass over
  local app name
  [ -e "$(state old-lines)" ] || return 0
  while IFS=$'\t' read -r app name; do [ "$app" != "$1" ] || [ "${name%:*}" != "$2" ] || echo "<=$name"; done <"$(state old-lines)"
}
old_line() { # APP REPO:TAG. 1: it could not be written down
  local text=""
  [ ! -e "$(state old-lines)" ] || text="$(cat "$(state old-lines)" 2>/dev/null)" || return 1
  keep old-lines "${text:+$text$'\n'}$1"$'\t'"$2"
}
failed_here() { # APP VERSION, one that is refused: by a night, and not by a person. The app was well when that one sent it back
  ! grep -qxF -- "always"$'\t'"$2" "$(state "refused-$1")" 2>/dev/null
}

# --- how a look at an app ends. Each tells the list
goes_on() { app_done "$1"; return 0; }   # APP: there is nothing for it now, and that is well
fails() { app_failed "$1" "$WHY" "${2:-0}"; return 1; }   # APP [UNREACHED]: WHY may be another one tomorrow. Who fails for long is shown
stays() { # APP: WHY lasts, or a person has to do something. Docker that is silent says nothing about the app
  [ "$WHY" != "$SILENT" ] || { fails "$1"; return; }
  app_skipped "$1" "$WHY"; return 1
}
unanswered() { # APP, after tags or digest_of
  case "$WHY" in "$ELSEWHERE"|"$CLOSED"|"$UNKNOWN") stays "$1" ;; *) fails "$1" "$UNREACHED" ;; esac
}
nothing_new() { # APP FAILED(1|0) SENTENCE. FAILED: a newer one did not work here, so the app goes on failing, or nobody would ever hear of it
  if [ "$2" = 1 ]; then WHY="$NOT_HERE"; fails "$1"; else WHY="$3"; goes_on "$1"; fi
}

# --- images
about() { # IMAGE -> BUILT, the second it was made, and SAYS, the version its label names; "-" for what it does not say. Before 2010 there was no Docker
  local said
  BUILT=- SAYS=-
  said="$(dock 60 image inspect -- "$1" | jq -r "$MOMENT"'.[0] | (try (.Created | moment | if . >= 1262304000 then . else "-" end) catch "-"),
    (.Config.Labels["org.opencontainers.image.version"] | if type == "string" then split("\n")[0] else "-" end)' 2>/dev/null)"
  [[ ! "${said%%$'\n'*}" =~ ^[0-9]+$ ]] || BUILT="${said%%$'\n'*}"
  ! registry_tag "${said#*$'\n'}" || SAYS="${said#*$'\n'}"
}
of_old_line() { # BUILT VERSION of now, BUILT VERSION of the new one: that is older than what runs. Where a day is missing a long way is not gone
  if [ "$1" != - ] && [ "$3" != - ]; then [ "$3" -lt "$1" ]; else far_apart "$2" "$4"; fi
}
fetch() { # APP IMAGES: they are on this server. What is there already is not fetched again: another app may be using that name
  local name has free end=$(($(ticks) + FETCHING))
  enough_memory "$1" || return 1   # else the download is for nothing
  while IFS=$'\t' read -r -u 3 _ name; do
    if has="$(dock 60 image inspect -f '{{len .RepoDigests}}' -- "$name")" && [ -n "$has" ]; then
      [ "$has" != 0 ] || { WHY="an image with the name of its new version was made on this server"; return 1; }
      continue
    fi
    WHY="there is not enough free room to fetch its image"
    free="$(free_at "$ROOT/DATA")" && [ "$free" -gt "$SPARE" ] || return 1
    WHY="$NO_FETCH"
    free=$((end - $(ticks))); [ "$free" -gt 0 ] && dock "$free" pull -q "$name" >/dev/null || return 1   # 0 is no limit to timeout
  done 3<<<"$2"
  WHY=""
}
needed() { # IMAGE, by name: something uses it, or may, or a copy that is kept or set aside names it. What cannot be told is needed
  local id all text f rc called=()
  id="$(image_id "$1")" && [ -n "$id" ] && all="$(described container)" && text="$(set -o pipefail; words)" && [ -n "$text" ] || return 0
  is_true --arg id "$id" 'all(.[]; .Image != $id)' <<<"$all" || return 0
  mapfile -t called < <(dock 60 image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$id" | sed -n 's/^.*@//p')
  called+=("$id"); [[ "$1" == *@* ]] || called+=("${1##*/}")
  for f in "${called[@]}"; do [[ "$text" != *"$f"* ]] || return 0; done
  # An image named by a variable may be any.
  ! LC_ALL=C awk '(last == "image:" || last == ":" && before == "image") && /\$/ { hit = 1 } { before = last; last = $0 } END { exit !hit }' <<<"$text" || return 0
  called=("${called[@]/#/-e}")
  for f in "$COPIES"/kept/*/* "$COPIES"/aside/*/*/*; do
    [ -f "$f" ] || continue
    rc=0; grep -qF "${called[@]}" -- "$f" 2>/dev/null || rc=$?
    [ $rc = 1 ] || return 0
  done
  return 1
}
drop_images() { # IMAGES that were refused go, if nobody needs them. By name and without -f: Docker refuses once more what is in use. WHY stays as it is
  local name WHY
  while IFS=$'\t' read -r -u 3 _ name; do needed "$name" || dock 300 rmi "$name" >/dev/null; done 3<<<"$1"
}
runs_on() { # APP MOVERS, after read_spec -> "service<TAB>image" for each of them, by the numbers of the images
  own_boxes "$1" | jq -r --arg m "$2" "$WORDS"'($m | split("\n")) as $m | [.[] | labelled("service") as $n | select(any($m[]; . == $n)) | "\($n)\t\(.Image)"] | sort[]' 2>/dev/null
}
named_image() { jq -r --arg m "$1" "$WORDS"'.services[$m].image | said' "$SPEC" 2>/dev/null; }   # SERVICE, after read_spec -> its image as the file has it

# --- which version. 0 with IMAGES, for "move", VERSION and ID. Else the look is over: 1 is a 0 of update_app, and 2 its 1
newer_tag() { # APP IMAGE RUNNING: a tag with a version in it
  local repo="${2%:*}" tag="${2##*:}" new failed=0 tries=0 was no=()
  desk && tags "$2" >"$DESK/.tags" || { unanswered "$1"; return 2; }
  mapfile -t no < <(old_lines "$1" "$repo")
  about "$3"; was=$BUILT
  while :; do
    new="$(next_tag "$2" ${no[@]+"${no[@]}"} <"$DESK/.tags")"
    [ -n "$new" ] || { nothing_new "$1" $failed "it has the newest version"; return $(($? + 1)); }
    if refused "$1" "$new"; then no+=("$new"); ! failed_here "$1" "$new" || failed=1; continue; fi
    # Whether that one is of an older line could not be told afterwards.
    if [ "$was" = - ] && far_apart "$tag" "$new"; then nothing_new "$1" $failed "the next version there is lies too far ahead"; return $(($? + 1)); fi
    if too_soon "$1" "$repo" "$tag" "$new"; then nothing_new "$1" $failed "a big step waits for a week"; return $(($? + 1)); fi
    [ $((tries += 1)) -le "$DOWNLOADS" ] || { nothing_new "$1" $failed "its registry has versions of older lines, the rest is looked at tomorrow"; return $(($? + 1)); }
    IMAGES="$(next_images "$1" "$repo:$new")" || { WHY="${IMAGES#*$'\t'}"; stays "$1"; return 2; }
    fetch "$1" "$IMAGES" && ID="$(image_id "$repo:$new")" && [ -n "$ID" ] || { unfetched "$1"; return 2; }
    about "$ID"
    if of_old_line "$was" "$tag" "$BUILT" "$new"; then
      old_line "$1" "$repo:$new" || { WHY="which versions are of an older line could not be written down"; fails "$1"; return 2; }
      drop_images "$IMAGES"; no+=("<=$repo:$new"); continue
    fi
    if refused "$1" "$ID"; then refuse "$1" "$new"; drop_images "$IMAGES"; no+=("$new") failed=1; continue; fi
    VERSION="$new"; return 0
  done
}
newer_digest() { # APP IMAGE RUNNING ALL-RUNNING: a tag that moves
  local repo="${2%:*}" was says failed=0 ids
  desk && digest_of "$2" >"$DESK/.digest" || { unanswered "$1"; return 2; }
  VERSION="$(cat "$DESK/.digest")"
  mapfile -t ids < <(cut -f2 <<<"$4" | sort -u)
  if dock 60 image inspect "${ids[@]}" | is_true --arg d "@$VERSION" --argjson n "${#ids[@]}" 'length == $n and all(.[]; any(.RepoDigests[]?; endswith($d)))'; then
    nothing_new "$1" 0 "it has the newest version"; return 1
  fi
  if refused "$1" "$VERSION"; then ! failed_here "$1" "$VERSION" || failed=1; nothing_new "$1" $failed "it has the newest version"; return $(($? + 1)); fi
  # By its digest: no tag moves on this server before the new version has proved itself.
  IMAGES="$(next_images "$1" "$repo@$VERSION")" || { WHY="${IMAGES#*$'\t'}"; stays "$1"; return 2; }
  fetch "$1" "$IMAGES" && ID="$(image_id "$repo@$VERSION")" && [ -n "$ID" ] || { unfetched "$1"; return 2; }
  [ "${ids[*]}" != "$ID" ] || { nothing_new "$1" 0 "it has the newest version"; return 1; }
  if refused "$1" "$ID"; then refuse "$1" "$VERSION"; drop_images "$IMAGES"; nothing_new "$1" 1 ""; return 2; fi
  # From here on the image stays, or it would be fetched every night anew.
  about "$3"; was=$BUILT says=$SAYS
  about "$ID"
  if of_old_line "$was" "$says" "$BUILT" "$SAYS"; then nothing_new "$1" 0 "its tag points at an older version now"; return 1; fi
  if too_soon "$1" "$repo" "$says" "$SAYS"; then nothing_new "$1" 0 "a big step waits for a week"; return 1; fi
}
unfetched() { [ -n "$WHY" ] || WHY="$SILENT"; if [ "$WHY" = "$NO_MEMORY" ]; then stays "$1"; else fails "$1"; fi; }   # APP, after "fetch": memory does not grow by itself

# --- the whole of it
update_app() { # APP
  local list moving image tag running id was rc=0 IMAGES="" VERSION="" ID="" BUILT="" SAYS=""
  WHY="" UNREACHED=0
  # Who is down is looked after by finish_all and by a person.
  ! is_down "$1" || { WHY="it is down after an update"; return 1; }
  ! unfinished "$1" || { WHY="its last update is not finished yet"; fails "$1"; return; }
  runs "$1" && faithful "$1" || { stays "$1"; return; }
  list="$(data_of "$1")" && moving="$(movers "$1")" || { list="${moving:-$list}"; WHY="${list#*$'\t'}"; stays "$1"; return; }
  if lately "$1"; then WHY="it was updated less than a week ago"; goes_on "$1"; return; fi
  if importing "$1"; then WHY="it is taking in books just now"; fails "$1"; return; fi

  image="$(named_image "${moving%%$'\n'*}")" && running="$(runs_on "$1" "$moving")" && [ -n "$image" ] && [ -n "$running" ] || { WHY="$SILENT"; fails "$1"; return; }
  id="$(awk -F '\t' -v m="${moving%%$'\n'*}" '$1 == m { print $2 }' <<<"$running")"
  tag=latest; if [[ "${image##*/}" == *:* ]]; then tag="${image##*:}"; fi
  if floating "$tag"; then newer_digest "$1" "${image%":$tag"}:$tag" "$id" "$running" || rc=$?
  else newer_tag "$1" "$image" "$id" || rc=$?; fi
  [ $rc = 0 ] || return $((rc - 1))

  passes "$1" "$IMAGES" || rc=$?
  case $rc in
    0) ;;
    1) turned_down "$1"; return ;;
    *) case "$WHY" in "$NO_ROOM"|"$NO_PROOF"|"$NO_MEMORY"|"$NOTHING_TO_COMPARE") stays "$1" ;; *) fails "$1" ;; esac; return 1 ;;
  esac
  # All that has taken its time. "move" looks once more whether the app runs as its files say; but if a person has given it another version
  # meanwhile, it does, and this one may be older than that.
  if ! { read_spec "$1" && [ "$(named_image "${moving%%$'\n'*}")" = "$image" ] && [ "$(runs_on "$1" "$moving")" = "$running" ]; }; then
    wipe "$COPIES/try"; WHY="it was changed while its new version was tried"; fails "$1"; return
  fi
  # The mark first: after a power cut a week without an update is better than a copy that is written over.
  recall updated; was="${OLD[$1]:-}"
  since_when updated "$1" "$CLOCK" || { wipe "$COPIES/try"; WHY="when it was updated could not be written down"; fails "$1"; return; }
  app_moving "$1"
  WHY=""
  move "$1" "$IMAGES" || rc=$?
  case $rc in
    0) app_done "$1"; WHY="it has a new version" ;;
    1) since_when updated "$1" "$was"; turned_down "$1" ;;
    3) app_down "$1"; WHY="${WHY:-it does not work, and the version before does not either}" ;;
    4) since_when updated "$1" "$was"; wipe "$COPIES/try"; fails "$1" ;;
    *) WHY="${WHY:-whether its new version works is not known yet}"; fails "$1" ;;
  esac
  list="$WHY"; app_moving; WHY="$list"
  [ $rc = 0 ]
}
turned_down() { # APP: its new version does not work here
  local said="${WHY:-$NOT_HERE}"
  refuse "$1" "$VERSION" && refuse "$1" "$ID" || journal "$1: that a version is refused could not be written down"
  drop_images "$IMAGES"
  WHY="$said"; fails "$1"
}
