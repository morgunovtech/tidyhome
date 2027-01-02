#!/bin/bash
# Whether an app gets another version tonight, and which one: what must be so before it, the version, the waiting, the download.
# Read by src/tidy after src/tidy-registry.sh, the last of the updates; functions only. Whoever calls it holds the lock, has called finish_rest and read_clock,
# and keeps the WHY of the clock for itself.
#   update_app APP    0: it has the newest version it can have now; 1: it has not. WHY says in both cases what became of it, a sentence
#                     like all others here: no name, no full stop. The list of the apps has been told. MOVED is 1 if a new version was put
#                     in place by this very call and works, else empty
#   may_move APP      0: a new version of it may be looked for. 1: not, and WHY says why. It asks no registry and changes nothing in the app
# Of src/tidy-move.sh it needs
#   move APP IMAGES   0: the new version works; 1: the old one is back, the new one refused; 2: not known yet; 3: neither works;
#                     4: nothing was changed
#   unfinished APP    0: it is in the middle of a change (this one is of src/tidy-common.sh)
#   refuse APP VERSION [always], refused APP VERSION, refusals APP (those that hold now, a line each), and their file refused-APP, where "always<TAB>VERSION" is one a person has sent back
# VERSION is a tag. Where the tag moves it is what the tag pointed at, "sha256:…". The number of the image is refused as well, for the
# same image may be had under another digest: a registry gives a new one when only an image for another processor changes.
#
# What it remembers in the state:
#   seen-updated   "second<TAB>APP": when a new version was put in place
#   seen-steps     "second<TAB>APP STEP": when a big step was first seen, see "big_step"
#   old-lines      "APP<TAB>REPO:TAG": that tag, and all before it with its major number, are of an older line. For good. "APP<TAB>REPO@DIGEST":
#                  what a moving tag pointed at once, and it was no next version
#   fetched        "APP<TAB>IMAGE": fetched for that app and not in use yet; "APP<TAB>IMAGE<TAB>used": it has been since. No image without a line here
#                  is ever removed by this file
# The seconds are those of CLOCK. When the file of the clock is lost the first two go with it: then both waits begin anew.
# shellcheck disable=SC2016,SC2034,SC2154  # $ in single quotes: variables of jq; NEW is for src/tidy-common.sh, and CLOCK is of src/tidy
A_WEEK=$((7 * 86400 - 3600))   # a night may begin half an hour earlier than the one a week before
FETCHING=1200                  # seconds for all images of an app
DOWNLOADS=3                    # a night, for one app
AN_AGE=$((180 * 86400))         # publishers build all lines they support in one go, in any order: only one so much older is an older line
LOOKS=10                       # versions a night whose other parts are asked for
declare -gA WRITTEN=()         # the marks that this very night has written
declare -gA ASKED=()           # "APP IMAGE", the fetched ones that it has asked for already
NO_FETCH="its image could not be fetched"
NEWEST="it has the newest version" NEWEST_HERE="it has the newest version it can have" NOT_NEXT="what its tag points at now is not its next version"
NO_FETCH_ROOM="there is not enough free room to fetch its image"

# --- what is remembered
marks_of() { # NAME -> OLD. Without a clock to trust nothing old counts, but what this night has written does
  local COUNTED="$COUNTED"
  [ -z "${WRITTEN[$1]:-}" ] || COUNTED=1
  recall "$1"
}
since_when() { # NAME KEY [SECOND]: the mark KEY of seen-NAME -> SEEN. A new one is of now. SECOND: that one instead; empty: it goes. 1: not written
  local key
  marks_of "$1"
  for key in ${OLD[@]+"${!OLD[@]}"}; do [ -d "$APPS" ] && [ ! -d "$APPS/${key%% *}" ] || seen "$key"; done
  seen "$2"
  if [ $# -gt 2 ]; then
    if [ -n "$3" ]; then NEW[$2]=$3; else unset "NEW[$2]"; fi
  fi
  remember "$1" && WRITTEN[$1]=1 && { [ "$DRY" != 0 ] || sync "$(state "seen-$1")" 2>/dev/null; }
}
lately() { # APP: it was updated within a week. One copy is kept of each app, and it is worth something for a week
  marks_of updated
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
of_the_past() { # APP REPO@DIGEST: it is written down as no next version. 2: the list is there and cannot be read
  local text=""
  [ ! -e "$(state old-lines)" ] || text="$(cat "$(state old-lines)" 2>/dev/null)" || return 2
  [[ $'\n'"$text"$'\n' = *$'\n'"$1"$'\t'"$2"$'\n'* ]]
}
old_line() { # APP REPO:TAG. 1: it could not be written down
  local text=""
  [ ! -e "$(state old-lines)" ] || text="$(cat "$(state old-lines)" 2>/dev/null)" || return 1
  keep old-lines "${text:+$text$'\n'}$1"$'\t'"$2"
}
turned_away() { # APP, after KEYS: one of these names of the image is refused -> AWAY, "always" or "week". Then all of them are, or it would come back under another
  local key
  AWAY=""
  for key in "${KEYS[@]}"; do ! refused "$1" "$key" || { failed_here "$1" "$key" && AWAY="${AWAY:-week}" || AWAY=always; }; done
  [ -n "$AWAY" ] || return 1
  for key in "${KEYS[@]}"; do
    if refused "$1" "$key" && { [ "$AWAY" = week ] || ! failed_here "$1" "$key"; }; then continue; fi
    refuse "$1" "$key" "${AWAY#week}" || journal "$1: that a version is refused could not be written down"
  done
}
failed_here() { # APP VERSION, one that is refused: by a night, and not by a person. The app was well when that one sent it back
  local text
  text="$(cat "$(state "refused-$1")" 2>/dev/null)" && [[ $'\n'"$text"$'\n' != *$'\n'"always"$'\t'"$2"$'\n'* ]]
}

# --- how a look at an app ends. Each tells the list
goes_on() { app_done "$1"; return 0; }   # APP: there is nothing for it now, and that is well
fails() { app_failed "$1" "$WHY" "${2:-0}"; return 1; }   # APP [UNREACHED]: WHY may be another one tomorrow. Who fails for long is shown
stays() { # APP: WHY lasts, or a person has to do something. Docker that is silent says nothing about the app, nor does a tool that has failed
  [[ "$WHY" != "$SILENT" && "$WHY" != "$UNCLEAR" ]] || { fails "$1"; return; }
  app_skipped "$1" "$WHY"; return 1
}
unanswered() { # APP, after tags or digest_of
  case "$WHY" in "$ELSEWHERE"|"$CLOSED"|"$UNKNOWN") stays "$1" ;; *) fails "$1" "$UNREACHED" ;; esac
}
nothing_new() { # APP FAILED(1|0) SENTENCE. FAILED: a newer one did not work here, so the app goes on failing, or nobody would ever hear of it
  SPENT=1
  if [ "$2" = 1 ]; then WHY="$NOT_HERE"; fails "$1"; else WHY="$3"; goes_on "$1"; fi
}

# --- images
about() { # IMAGE -> BUILT, the second it was made, and SAYS, the version its label names; "-" for what it does not say. Before 2010 there was no Docker
  local said
  BUILT=- SAYS=-
  said="$(dock 60 image inspect -- "$1" | jq -r "$MOMENT"'.[0] | (try (.Created | moment | if . >= 1262304000 then . else "-" end) catch "-"),
    (.Config.Labels["org.opencontainers.image.version"] | if type == "string" then split("\n")[0] else "-" end)' 2>/dev/null)"
  [[ ! "${said%%$'\n'*}" =~ ^[0-9]+$ ]] || BUILT="${said%%$'\n'*}"
  said="${said#*$'\n'}" said="${said%%+*}"   # 2.0.0+ds1 is 2.0.0, built in another way
  ! registry_tag "$said" || SAYS="$said"
}
of_old_line() { # BUILT VERSION of now, BUILT VERSION of the new one: that is much older than what runs. Where a day is missing a long way is not gone
  if [ "$1" != - ] && [ "$3" != - ]; then [ $(($1 - $3)) -ge "$AN_AGE" ]; else far_apart "$2" "$4"; fi
}
keys_of() { # ID -> all names under which it may be refused, beside its tag
  echo "$1"; dock 60 image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$1" | sed -n 's/^.*@//p'
}
to_fetch() { # APP NAMES… -> KB they will take, by the registry. Packed layers grow to two or three times their size. What it does not tell counts nothing
  local name
  { while read -r name; do
      name="$(dock 60 image inspect -f '{{if .RepoDigests}}{{index .RepoDigests 0}}{{end}}' "$name")"
      [ -z "$name" ] || layers_of "$name" | sed 's/^/- /'
    done < <(runs_on "$1" "$(movers "$1")" | cut -f2 | sort -u)
    for name in "${@:2}"; do layers_of "$name" | sed 's/^/+ /'; done
  } | LC_ALL=C awk '$1 == "-" { here[$2]; next } !($2 in here) && !seen[$2]++ { sum += $3 } END { printf "%.0f\n", sum * 3 / 1024 }'
}
fetch() { # APP IMAGES: they are on this server. What is there already is not fetched again: another app may be using that name
  local name has free need text missing=() end LOW="$SPARE" LOW_ON="$ROOT/DATA"
  SPENT=1
  enough_memory "$1" || return 1   # else the download is for nothing
  unused "$1" "$2"
  while IFS=$'\t' read -r -u 3 _ name; do
    if has="$(dock 60 image inspect -f '{{len .RepoDigests}}' -- "$name")" && [ -n "$has" ]; then
      [ "$has" != 0 ] || { WHY="an image with the name of its new version was made on this server"; return 1; }
    elif [[ " ${missing[*]} " != *" $name "* ]]; then missing+=("$name"); fi
  done 3<<<"$2"
  WHY=""
  [ ${#missing[@]} -gt 0 ] || return 0
  need="$(to_fetch "$1" "${missing[@]}")"; [[ "$need" =~ ^[0-9]{1,15}$ ]] || need=0
  WHY="$NO_FETCH_ROOM"
  free="$(free_at "$LOW_ON")" && [ "$free" -gt $((SPARE + need)) ] || return 1
  # Before the download, so that the next night finds what this one leaves when it is cut off.
  WHY="what is fetched could not be written down"
  text="$(cat "$(state fetched)" 2>/dev/null)"
  keep fetched "${text:+$text$'\n'}$(printf '%s\n' "${missing[@]/#/$1$'\t'}")" && desk || return 1
  WHY="$NO_FETCH" end=$(($(ticks) + FETCHING))
  on_guard; watch
  for name in "${missing[@]}"; do
    heard $((end - $(ticks))) docker pull -q "$name" && [ ! -e "$DESK/.full" ] || break
    name=""
  done
  unwatch
  # It may have become short in the last second.
  if [ -e "$DESK/.full" ] || short_of_room; then WHY="$NO_FETCH_ROOM"; return 1; fi
  [ -z "$name" ] && WHY=""
}
unused() { # APP [IMAGES]: what was fetched for APP and is not of IMAGES goes, and so does what was fetched for an app that is gone, or used and sent back since.
  # But only if nobody needs it. What cannot go or cannot be told tonight keeps its line, and is asked again the next night. APP may be empty
  local all app name how i other lines=()
  all="$(cat "$(state fetched)" 2>/dev/null)"
  [ -n "$all" ] || return 0
  mapfile -t lines <<<"$all"
  for i in "${!lines[@]}"; do
    IFS=$'\t' read -r app name how <<<"${lines[i]}"
    if refused "$app" "$(version_of "$name")"; then how="${how:+back}"
    elif [ "$how" = used ]; then
      # How long a former image stays is a matter for "clean_images".
      if [ ! -d "$APPS/$app" ] || { [ "$app" = "$1" ] && gone "$name"; }; then unset "lines[i]"; fi
      continue
    fi
    if [ "$app" = "$1" ]; then ! grep -qxF -- "$name" < <(cut -f2 <<<"${2:-}") || continue
    elif [ -d "$APPS/$app" ] && [ "$how" != back ]; then continue
    elif [ -n "${ASKED[$app $name]:-}" ]; then continue; fi   # once a night is enough
    ASKED[$app $name]=1
    for other in "${lines[@]}"; do   # another app may be waiting with it
      if [ "${other%%$'\t'*}" != "$app" ] && [ "$(cut -f2 <<<"$other")" = "$name" ]; then unset "lines[i]"; continue 2; fi
    done
    use_of "$name"
    case $? in
      0) lines[i]="$app"$'\t'"$name"$'\t'used; continue ;;
      3) refused "$app" "$(version_of "$name")" || { lines[i]="$app"$'\t'"$name"$'\t'used; continue; } ;;
      2) journal "$app: an image that was fetched for it stays, for something names it or that cannot be told: $name" ;;
      1) dock 300 rmi "$name" >/dev/null ;;   # by name and without -f: Docker refuses once more what is in use
    esac
    ! gone "$name" || unset "lines[i]"
  done
  other="$(printf '%s\n' ${lines[@]+"${lines[@]}"})"
  [ "$other" = "$all" ] || keep fetched "$other"
}
gone() { ! image_id "$1" >/dev/null && dock 60 image ls -q >/dev/null && ! image_id "$1" >/dev/null; }   # IMAGE: it is not here, and it is not Docker that was silent
lacks_a_part() { # IMAGE IMAGES: a registry does not know one of the others by that tag. The parts of a version may come one after another
  local name WHY="" UNREACHED=0
  while IFS=$'\t' read -r -u 3 _ name; do
    [ "$name" = "$1" ] || digest_of "$name" >/dev/null || [ "$WHY" != "$UNKNOWN" ] || return 0
  done 3<<<"$2"
  return 1
}
use_of() { # IMAGE, by name. 0: a container has it, or the file of an app as its image. 1: nobody needs it. 3: a kept copy holds it.
  # 2: something names it, or may, or that cannot be told
  local id all text f rc said WHY called=()
  id="$(image_id "$1")" && [ -n "$id" ] && all="$(described container)" && text="$(set -o pipefail; words)" && [ -n "$text" ] || return 2
  is_true --arg id "$id" 'all(.[]; .Image != $id)' <<<"$all" || { is_true --arg id "$id" 'any(.[]; .Image == $id)' <<<"$all" && return 0; return 2; }
  said="$(cat "$APPS"/*/docker-compose.yml 2>/dev/null | LC_ALL=C tr -cs 'A-Za-z0-9._/:@$-' '\n' |
    awk -v n="$1" '(last == "image:" || last == ":" && before == "image") && $0 == n { hit = 1 } { before = last; last = $0 } END { print (hit ? "yes" : "no") }')"
  is_yes "$said" && return 0 || [ $? = 1 ] || return 2
  for f in "$COPIES"/kept/{,.}[!.]*/images; do   # .APP: the copy before that one
    [ -f "$f" ] || continue
    said="$(cat "$f" 2>/dev/null)" || return 2
    [[ "$said" != *"$id"* ]] || return 3
  done
  said="$(set -o pipefail; dock 60 image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$id" | sed -n 's/^.*@//p')" || return 2
  [ -z "$said" ] || mapfile -t called <<<"$said"
  called+=("$id"); [[ "$1" == *@* ]] || called+=("${1##*/}")
  for f in "${called[@]}"; do [[ "$text" != *"$f"* ]] || return 2; done
  is_yes "$(by_variable "$1" <<<"$text")"; [ $? = 1 ] || return 2
  called=("${called[@]/#/-e}")
  for f in "$COPIES"/kept/{,.}[!.]*/* "$COPIES"/aside/*/*/*; do
    [ -f "$f" ] || continue
    rc=0; grep -qF "${called[@]}" -- "$f" 2>/dev/null || rc=$?
    [ $rc = 1 ] || return 2
  done
  return 1
}
by_variable() { # IMAGE, words on stdin -> "yes" or "no": one with a variable may mean it, for it begins like that one. An image that is nothing but a variable may be any
  LC_ALL=C awk -v name="$1" '
    BEGIN {
      sub(/^(docker\.io|index\.docker\.io|registry-1\.docker\.io|registry\.hub\.docker\.com)\//, "", name); sub(/^library\//, "", name)
      repo = name; digest = sub(/@.*/, "", repo); sub(/:[^\/]*$/, "", repo)
      n = split(" docker.io/ index.docker.io/ registry-1.docker.io/ registry.hub.docker.com/", host, " "); host[++n] = ""
    }
    $0 == "-" { next }
    i = index($0, "$") {
      head = substr($0, 1, i - 1)
      if (head == "") { if (last == "image:" || last == ":" && before == "image") hit = 1 }
      else for (i = 1; i <= 2 * n; i++) {
        full = host[i > n ? i - n : i] (i > n ? "library/" : "")
        # Its tag says nothing of a digest, nor its digest of a tag.
        if (index(full name, head) == 1 || index(head, full repo "@") == 1 || digest && index(head, full repo ":") == 1) hit = 1
      }
    }
    # An anchor may stand between: "image: &name ${X}". Its "&" is no word here, so what follows "image:" and comes before a variable is one.
    /^[$]/ { anchor[last] = 1 }
    last == "image:" || last == ":" && before == "image" { called[$0] = 1 }
    { before = last; last = $0 }
    END { for (i in anchor) if (i in called) hit = 1; print (hit ? "yes" : "no") }'
}
runs_on() { # APP MOVERS, after read_spec -> "service<TAB>image" for each of them, by the numbers of the images
  own_boxes "$1" | jq -r --arg m "$2" "$WORDS"'($m | split("\n")) as $m | [.[] | labelled("service") as $n | select(any($m[]; . == $n)) | "\($n)\t\(.Image)"] | sort[]' 2>/dev/null
}
named_image() { jq -r --arg m "$1" "$WORDS"'.services[$m].image | said' "$SPEC" 2>/dev/null; }   # SERVICE, after read_spec -> its image as the file has it

# --- which version. 0 with IMAGES, for "move", VERSION and ID. Else the look is over: 1 is a 0 of update_app, and 2 its 1
newer_tag() { # APP IMAGE RUNNING: a tag with a version in it
  local repo="${2%:*}" tag="${2##*:}" new one next failed=0 tries=0 looks=0 was no=() nights=() said="$NEWEST"
  desk && tags "$2" >"$DESK/.tags" || { unanswered "$1"; return 2; }
  mapfile -t no < <(old_lines "$1" "$repo")
  about "$3"; was=$BUILT
  while read -r one; do
    if failed_here "$1" "$one"; then nights+=("$one"); continue; fi
    no+=("$one"); next="$(next_tag "$2" <<<"$one")" || { WHY="$UNCLEAR"; fails "$1"; return 2; }
    [ "$next" != "$one" ] || said="$NEWEST_HERE"
  done < <(refusals "$1")
  # One that lies behind what runs by now, or behind one that a person has sent back, says nothing any more.
  for one in ${nights[@]+"${nights[@]}"}; do
    next="$(next_tag "$2" ${no[@]+"${no[@]}"} <<<"$one")" || { WHY="$UNCLEAR"; fails "$1"; return 2; }
    [ "$next" != "$one" ] || failed=1
  done
  no+=(${nights[@]+"${nights[@]}"})
  while :; do
    new="$(next_tag "$2" ${no[@]+"${no[@]}"} <"$DESK/.tags")" || { WHY="$UNCLEAR"; fails "$1"; return 2; }
    [ -n "$new" ] || { nothing_new "$1" $failed "$said"; return $(($? + 1)); }
    # Whether that one is of an older line could not be told afterwards.
    if [ "$was" = - ] && far_apart "$tag" "$new"; then nothing_new "$1" $failed "the next version there is lies too far ahead"; return $(($? + 1)); fi
    if too_soon "$1" "$repo" "$tag" "$new"; then nothing_new "$1" $failed "a big step waits for a week"; return $(($? + 1)); fi
    IMAGES="$(next_images "$1" "$repo:$new")" || { WHY="${IMAGES#*$'\t'}"; stays "$1"; return 2; }
    if lacks_a_part "$repo:$new" "$IMAGES"; then
      said="a newer version is not there with all its parts yet"
      [ $((looks += 1)) -lt "$LOOKS" ] || { nothing_new "$1" $failed "$said"; return $(($? + 1)); }
      no+=("=$new"); continue
    fi
    [ $((tries += 1)) -le "$DOWNLOADS" ] || { nothing_new "$1" $failed "its registry has versions of older lines, the rest is looked at tomorrow"; return $(($? + 1)); }
    fetch "$1" "$IMAGES" && ID="$(image_id "$repo:$new")" && [ -n "$ID" ] || { unfetched "$1"; return 2; }
    about "$ID"
    if of_old_line "$was" "$tag" "$BUILT" "$new"; then
      old_line "$1" "$repo:$new" || { WHY="which versions are of an older line could not be written down"; fails "$1"; return 2; }
      no+=("<=$repo:$new"); continue   # its image goes with the next "fetch", or at the end
    fi
    VERSION="$new"; mapfile -t KEYS < <(echo "$new"; keys_of "$ID")
    if turned_away "$1"; then
      no+=("$new")
      if [ "$AWAY" = always ]; then said="$NEWEST_HERE"; else failed=1; fi
      continue
    fi
    return 0
  done
}
newer_digest() { # APP IMAGE RUNNING ALL-RUNNING: a tag that moves
  local repo="${2%:*}" was says ids one
  desk && digest_of "$2" >"$DESK/.digest" || { unanswered "$1"; return 2; }
  VERSION="$(cat "$DESK/.digest")"
  mapfile -t ids < <(cut -f2 <<<"$4" | sort -u)
  if dock 60 image inspect "${ids[@]}" | is_true --arg d "@$VERSION" --argjson n "${#ids[@]}" 'length == $n and all(.[]; any(.RepoDigests[]?; endswith($d)))'; then
    nothing_new "$1" 0 "$NEWEST"; return 1
  fi
  if refused "$1" "$VERSION" && ! failed_here "$1" "$VERSION"; then nothing_new "$1" 0 "$NEWEST_HERE"; return 1; fi
  # A night has refused one: whether this one is newer only the image itself could say. So the tag is left alone until that week is over,
  # or an app whose tag moves every day would be fetched and paused every night.
  while read -r one; do
    if [[ "$one" = sha256:* ]] && failed_here "$1" "$one"; then nothing_new "$1" 1 ""; return 2; fi
  done < <(refusals "$1")
  one=0; of_the_past "$1" "$repo@$VERSION" || one=$?
  case $one in 0) nothing_new "$1" 0 "$NOT_NEXT"; return 1 ;; 2) WHY="$UNCLEAR"; fails "$1"; return 2 ;; esac
  # By its digest: no tag moves on this server before the new version has proved itself.
  IMAGES="$(next_images "$1" "$repo@$VERSION")" || { WHY="${IMAGES#*$'\t'}"; stays "$1"; return 2; }
  fetch "$1" "$IMAGES" && ID="$(image_id "$repo@$VERSION")" && [ -n "$ID" ] || { unfetched "$1"; return 2; }
  [ "${ids[*]}" != "$ID" ] || { nothing_new "$1" 0 "$NEWEST"; return 1; }
  mapfile -t KEYS < <(echo "$VERSION"; keys_of "$ID")
  if turned_away "$1"; then
    if [ "$AWAY" = always ]; then nothing_new "$1" 0 "$NEWEST_HERE"; return 1; fi
    nothing_new "$1" 1 ""; return 2
  fi
  about "$3"; was=$BUILT says=$SAYS
  about "$ID"
  one=""; [ "$SAYS" = - ] || one="$(next_tag "$SAYS" <<<"$says")" || { WHY="$UNCLEAR"; fails "$1"; return 2; }
  # What runs may be the next version of that one: then the tag was set back, be it by a day.
  if of_old_line "$was" "$says" "$BUILT" "$SAYS" || [ "$one" = "$says" ]; then
    old_line "$1" "$repo@$VERSION" || { WHY="that its tag points at no next version could not be written down"; fails "$1"; return 2; }
    nothing_new "$1" 0 "$NOT_NEXT"; return 1
  fi
  # The image of a big step stays while it waits, or it would be fetched every night anew. One: "fetch" takes away the one before.
  if too_soon "$1" "$repo" "$says" "$SAYS"; then nothing_new "$1" 0 "a big step waits for a week"; SPENT=""; return 1; fi
}
unfetched() { [ -n "$WHY" ] || WHY="$SILENT"; if [ "$WHY" = "$NO_MEMORY" ]; then stays "$1"; else fails "$1"; fi; }   # APP, after "fetch": memory does not grow by itself

# --- the whole of it
update_app() { # APP
  local rc=0 SPENT=""   # 1: what was fetched for it is used by now, or not wanted
  WHY="" UNREACHED=0 MOVED=""
  attempt "$1" || rc=1
  unused "${SPENT:+$1}"
  return $rc
}
may_move() { # APP. Also for a dry run: the one place that knows the order. 0: MOVERS has the services; 1: ENDS says how a real look ends, the
  # name of a function from above, or empty: nothing is told
  local list one names="" rc=0
  MOVERS="" ENDS=""
  # Who is down is looked after by finish_all and by a person.
  ! is_down "$1" || { WHY="it is down after an update"; return 1; }
  ENDS=fails; ! unfinished "$1" || { WHY="its last update is not finished yet"; return 1; }
  # "called_right" before anything is fetched: "move" would refuse such an app only after its rehearsal, every night.
  ENDS=stays; runs "$1" && faithful "$1" && called_right "$1" || return 1
  list="$(data_of "$1")" && MOVERS="$(movers "$1")" || { list="${MOVERS:-$list}"; WHY="${list#*$'\t'}"; return 1; }
  while read -r one; do names+="${names:+$'\n'}$(named_image "$one")"; done <<<"$MOVERS"
  shares_tag "$1" "$names" || rc=$?
  [ $rc = 1 ] || return 1
  rc=0
  ENDS=goes_on; ! lately "$1" || { WHY="less than a week has passed since its last update was begun"; return 1; }
  ENDS=fails; importing "$1" || rc=$?
  case $rc in 1) ;; 2) WHY="$UNCLEAR"; return 1 ;; *) WHY="it is taking in books just now"; return 1 ;; esac
}
attempt() { # APP
  local list moving image tag running id was rc=0 MOVERS ENDS IMAGES="" VERSION="" ID="" BUILT="" SAYS="" AWAY="" KEYS=()
  may_move "$1" || { [ -n "$ENDS" ] && "$ENDS" "$1"; return; }
  moving="$MOVERS"

  image="$(named_image "${moving%%$'\n'*}")" && running="$(runs_on "$1" "$moving")" && [ -n "$image" ] && [ -n "$running" ] || { WHY="$SILENT"; fails "$1"; return; }
  id="$(awk -F '\t' -v m="${moving%%$'\n'*}" '$1 == m { print $2 }' <<<"$running")" && [ -n "$id" ] || { WHY="$UNCLEAR"; fails "$1"; return; }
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
  if ! still_wanted "$1"; then wipe "$COPIES/try"; [ -z "${LEFT_OUT["${1,,}"]:-}" ] || app_skipped "$1" "$WHY"; return 1; fi
  # The mark first: after a power cut a week without an update is better than a copy that is written over.
  marks_of updated; was="${OLD[$1]:-}"
  since_when updated "$1" "$CLOCK" || { wipe "$COPIES/try"; WHY="when it was updated could not be written down"; fails "$1"; return; }
  app_moving "$1"
  WHY=""
  move "$1" "$IMAGES" || rc=$?
  case $rc in
    0) MOVED=1; app_done "$1"; renewed "$1"; WHY="it has a new version" ;;
    1) since_when updated "$1" "$was"; turned_down "$1" ;;
    3) app_down "$1"; WHY="${WHY:-it does not work, and the version before does not either}" ;;
    4) since_when updated "$1" "$was"; wipe "$COPIES/try"; fails "$1" ;;
    5) since_when updated "$1" "$was"; wipe "$COPIES/try"; [ -z "${LEFT_OUT["${1,,}"]:-}" ] || app_skipped "$1" "$WHY" ;;
    *) WHY="${WHY:-whether its new version works is not known yet}"; fails "$1" ;;
  esac
  app_moving
  [ $rc = 0 ]
}
turned_down() { # APP: its new version does not work here
  local said="${WHY:-$NOT_HERE}" key
  for key in "${KEYS[@]}"; do refuse "$1" "$key" || journal "$1: that a version is refused could not be written down"; done
  WHY="$said"; fails "$1"
}

: "${READ_TO_END:=1}"   # the last line: by it src/tidy knows that nothing of this file is missing
