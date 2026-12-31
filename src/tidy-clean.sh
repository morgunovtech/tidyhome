#!/bin/bash
# What a night of TidyHome deletes: old images and build cache of Docker, large logs of containers, the network trash.
# Read by src/tidy, which calls the four clean_… functions one after another and gives them its settings, clock and state.
# Each prints "bytes<TAB>kind<TAB>name" for what it deleted (with DRY=1: would delete, and then nothing is changed) and
# returns 1 when something could not be checked. It looks for nothing in volumes, folders of apps or anywhere outside .trash/smb;
# what somebody moves out of there while it works is spoken of at "sweep".
# On ZimaOS find is the one of BusyBox: no -printf, no -newermt. Its jq may be built without regular expressions.
# shellcheck disable=SC2154  # NOW, CLOCK, SKIPPED, JUMPED, COUNTED: the clock of src/tidy
ROOT="${TIDYHOME_ROOT:-}"   # another place only for a test
APPS="$ROOT/var/lib/casaos/apps"
WEEK=$((7 * 86400))         # how long nobody must need an image; the build cache has the same week

note() { echo "$1" >&2; }
leave() { # images|logs|trash SENTENCE: what this night leaves alone, and why. It is repeated in public issues: no names, no full stop
  note "$2."
  [ "$DRY" = 0 ] || return 0
  local text=""
  [ ! -e "$(state left-alone)" ] || text="$(cat "$(state left-alone)" 2>/dev/null)" || return 1
  [[ $'\n'"$text"$'\n' = *$'\n'"$1"$'\t'"$2"$'\n'* ]] || keep left-alone "${text:+$text$'\n'}$1"$'\t'"$2"
}
dock() { timeout "$1" docker "${@:2}" </dev/null 2>/dev/null; }   # SECONDS ARGUMENTS…: Docker that hangs must not hold the night

# --- since when something is so. Files seen-NAME, a line "second<TAB>key" for each thing.
# Those of the network trash, one for each file there, are packed: seen-files-NUMBER.gz.
# The seconds are those of CLOCK, which leaves out the days the clock of the server jumped over: a jump makes nothing old.
declare -gA OLD=() NEW=()
SEEN=0
# How a program ended whose output is read in a loop: what it prints is followed by "end" and its code. Nothing else begins so:
# a mark and a size begin with a digit, a path with "/", and a name cannot begin a new entry. Empty: it was cut off.
# Why not by waiting for it: "steps" in src/tidy.
ENDED=""
read_marks() { # from stdin -> OLD. A mark that cannot be right is no mark: the thing is new again, and that only delays
  local at key
  while IFS=$'\t' read -r at key; do
    [ "$at" != end ] || ENDED="$key"
    [[ "$at" =~ ^[1-9][0-9]{0,15}$ ]] && [ -n "$key" ] && [ "$at" -ge "$RELEASED" ] && [ "$at" -le "$CLOCK" ] || continue
    [ "${OLD[$key]:-0}" -ge "$at" ] || OLD[$key]=$at
  done
}
recall() { # NAME -> OLD
  OLD=() NEW=()
  [ "$COUNTED" = 1 ] && [ -f "$(state "seen-$1")" ] || return 0
  read_marks <"$(state "seen-$1")"
}
recall_packed() { # NAME -> OLD. A list that is damaged or cut short is no list, not even its good lines: gzip knows only at its end
  OLD=() NEW=()
  [ "$COUNTED" = 1 ] && [ -f "$(state "seen-$1.gz")" ] || return 0
  ENDED=""
  read_marks < <(gzip -dc <"$(state "seen-$1.gz")" 2>/dev/null; printf 'end\t%s\n' $?)
  [ "$ENDED" = 0 ] || OLD=()
}
seen() { SEEN="${OLD[$1]:-$CLOCK}"; NEW[$1]=$SEEN; }   # KEY -> SEEN, the second it was first seen. A variable: a subshell could not remember
marks() { local key; for key in "${!NEW[@]}"; do printf '%s\t%s\n' "${NEW[$key]}" "$key"; done; }
remember() { # NAME: what was seen this time takes the place of the marks before; always before anything is deleted
  [ "$DRY" = 0 ] || return 0
  local text
  text="$(marks)" && keep "seen-$1" "$text"
}
blocks() { echo $((($1 + 4095) / 4096 * 4096)); }   # BYTES -> what a file of this size takes on the disk
LOST=""
remember_packed() { # NAME: the same for a list that may be long. 1: it was not written, the old one is as it was, and LOST says why
  local list size room old
  list="$(state "seen-$1.gz")" LOST="since when its files lie there could not be written down"
  type -P gzip sync >/dev/null || return 1
  # Packed once only to learn the size: the old list stays until the new one is in its place, so for a moment both are there.
  size="$(set -o pipefail; marks | gzip -c 2>/dev/null | wc -c)" || return 1
  room="$(free_room)" || { LOST="how much room is free in /etc/tidyhome/state could not be read"; return 1; }
  [ $((room - TAKEN - $(blocks "$size"))) -ge "$STATE_ROOM" ] ||
    { LOST="there is not enough free room in /etc/tidyhome/state to remember since when its files lie there"; return 1; }
  if [ "$DRY" = 1 ]; then
    old="$(stat -c %s "$list" 2>/dev/null)" || old=0
    TAKEN=$((TAKEN + $(blocks "$size") - $(blocks "$old")))
    return 0
  fi
  # Read back before it takes the place of the old one, as in packed_end.
  ( set -o pipefail; umask 077
    marks | gzip -c >"$list.new" && gzip -t <"$list.new" && [ "$(wc -c <"$list.new")" -eq "$size" ] &&
      sync "$list.new" && mv -f "$list.new" "$list" ) 2>/dev/null || { rm -f "$list.new" 2>/dev/null; return 1; }
}
raised() { # DAYS -> how many more to ask for where an age is told by dates and not by marks: after a jump dates look older than they are
  if [ "$JUMPED" -gt 0 ] && [ $((NOW - JUMPED)) -lt $(($1 * 86400)) ]; then echo $(((SKIPPED + 86399) / 86400)); else echo 0; fi
}

# --- Docker
described() { # container|image -> all of them in JSON. One may go away between the two questions: then both are asked once more
  local ids out list _
  for _ in 1 2; do
    if [ "$1" = image ]; then ids="$(dock 60 image ls -aq --no-trunc)"; else ids="$(dock 60 ps -aq --no-trunc)"; fi || return 1
    [ -n "$ids" ] || { echo '[]'; return 0; }
    mapfile -t list < <(sort -u <<<"$ids")
    out="$(dock 120 "$1" inspect "${list[@]}")" && [ "$(jq --argjson n "${#list[@]}" 'length == $n' <<<"$out" 2>/dev/null)" = true ] &&
      { printf '%s\n' "$out"; return 0; }
  done
  return 1
}
# A date of Docker in seconds: "2026-05-02T00:00:00.5+05:00", "2026-12-30 10:42:33.4 +0000 UTC". No zone: an error, not a guess.
# shellcheck disable=SC2016  # $t is a variable of jq
MOMENT='def moment: (.[0:10] + "T" + .[11:19] + "Z" | fromdateiso8601) as $t | .[19:]
  | (index("+") // index("-")) as $i
  | if $i then .[$i:] | split(":") | join("") | (.[1:3] | tonumber) * 3600 + (.[3:5] | tonumber) * 60
      | if . == 0 then $t else . as $o | $t - $o end
    elif endswith("Z") or endswith("UTC") then $t else error("no zone") end;'

words() { # everything in the files of the apps that may be the name of an image, a word a line; 1: they cannot be read
  local f kept="${COPIES:-$ROOT/DATA/.tidyhome}/kept"
  shopt -s nullglob dotglob
  for f in "$APPS" "$APPS"/*/; do ls -A "$f" >/dev/null 2>&1 || return 1; done
  # The copies beside docker-compose.yml count too: they are what an app goes back to.
  # So do the images of the copies that are kept from before an update (src/tidy-move.sh): each by its name and by its number.
  [ ! -e "$kept" ] || ls -A "$kept" >/dev/null 2>&1 || return 1
  for f in "$APPS"/*/docker-compose.yml* "$kept"/*/images; do cat "$f" 2>/dev/null || return 1; echo; done | LC_ALL=C tr -cs 'A-Za-z0-9._/:@$-' '\n'
}

# Reads words, then images as "id size made tags digests pulled" with tabs; "-" for nothing. Prints "id size tags name" for the
# images that nobody needs, or the one word "untold". A word too many only keeps an image, so all words of a file count.
# shellcheck disable=SC2016
NEEDLESS='
function plain(n) { sub(/^(docker\.io|index\.docker\.io|registry-1\.docker\.io|registry\.hub\.docker\.com)\//, "", n); sub(/^library\//, "", n); return n }
function full(n) { n = plain(n); return n ~ /:[^\/]*$/ ? n : n ":latest" }
# Without the tag, and without the port of the registry: a newer Docker leaves it out where it says what was pulled.
function repo(n) { n = plain(n); sub(/@.*/, "", n); sub(/:[^\/]*$/, "", n); sub(/:[0-9]+\//, "/", n); return n }
function begun(n,  h) { for (h in HEAD) if (index(n, h) == 1) return 1; return 0 }
BEGIN { FS = "\t" }
NF < 2 {
  w = $1
  if (w == "" || w == "-") next
  after = (last == "image:" || (last == ":" && before == "image")); before = last; last = w
  if (w ~ /^sha256:/) { ID[w]; next }
  if (i = index(w, "$")) {   # a variable: whatever begins like this may be meant
    h = plain(substr(w, 1, i - 1))
    if (h == "") { if (after) untold = 1; next }
    if (h ~ /:[^\/]*$/) REPO[repo(h)]
    HEAD[h]; next
  }
  if (i = index(w, "@")) { ID[substr(w, i + 1)]; w = substr(w, 1, i - 1) }
  if (w != "") { NAME[full(w)]; REPO[repo(w)] }
  next
}
{
  n++; id[n] = $1; size[n] = $2; made[n] = $3; tags[n] = $4; name[n] = $4
  need = ($1 in ID); bought = 0; repos = ""
  if ($4 != "-") { k = split($4, a, " "); for (i = 1; i <= k; i++) { need = need || (full(a[i]) in NAME) || begun(full(a[i])); repos = repos " " repo(a[i]) } }
  if ($5 != "-") { k = split($5, a, " "); for (i = 1; i <= k; i++) {
    d = a[i]; sub(/^[^@]*@/, "", d); need = need || (d in ID); repos = repos " " repo(a[i])
    if (d != $1) bought = 1 } }   # in a newer Docker an image built by hand has a digest too, its own id
  if ($6 != "-") { bought = 1; k = split($6, a, " "); for (i = 1; i <= k; i++) repos = repos " " repo(a[i]) }
  k = split(repos, a, " "); for (i = 1; i <= k; i++) need = need || begun(a[i])
  if (name[n] == "-") name[n] = k ? a[1] : $1
  free[n] = !need && bought && k; from[n] = repos
}
END {
  if (untold) { print "untold"; exit }
  # The way back: of every repository in use the newest image (by its build date) that is not needed now stays, and so does one without a date.
  for (i = 1; i <= n; i++) if (free[i]) { k = split(from[i], a, " "); for (j = 1; j <= k; j++) if (a[j] in REPO) {
    if (made[i] == "-") free[i] = 0; else if (made[i] + 0 > best[a[j]] + 0) best[a[j]] = made[i] } }
  for (i = 1; i <= n; i++) if (free[i]) { k = split(from[i], a, " "); for (j = 1; j <= k; j++) if (a[j] in REPO && made[i] + 0 == best[a[j]] + 0) free[i] = 0 }
  for (i = 1; i <= n; i++) if (free[i]) print id[i] "\t" size[i] "\t" tags[i] "\t" name[i]
}'

spare_images() { # WHY: none goes this night, and the other steps go on. The marks go: a night that could not judge breaks the seven days in a row
  OLD=() NEW=()
  remember images && leave images "Old images are left alone: $1"
}
# Images that no container (a stopped one counts) and no app has needed for seven days in a row.
# Left alone: what was built by hand and is in no registry, for nobody could bring it back, and one former image of every repository in use.
clean_images() {
  local containers images words list id size tags name out rc go=()
  containers="$(described container)" && images="$(described image)" || return 1
  # No words at all are right only if no app runs from there: else this is not the folder it should be.
  words="$(set -o pipefail; words)" && { [ -n "${words//[[:space:]]/}" ] ||
    jq -e 'any(.[]; (.Config.Labels["com.docker.compose.project.working_dir"] // "") | startswith("/var/lib/casaos/apps/")) | not' \
      <<<"$containers" >/dev/null 2>&1; } ||
    { spare_images "the folder of the apps, /var/lib/casaos/apps, could not be checked"; return; }
  containers="$(jq -r '.[] | if (.Image | type) == "string" then .Image, (.Config.Image // "-") else error("no image") end' <<<"$containers" 2>/dev/null)" &&
    images="$(jq -r "$MOMENT"' def some: if length == 0 then "-" else join(" ") end;
      .[] | if (.Id | type) == "string" then . else error("no id") end
      | [.Id, (.Size // 0 | floor), (try (.Created | moment | if . > 0 then . else "-" end) catch "-"),
         (.RepoTags // [] | some), (.RepoDigests // [] | some), ([.Identity.Pull[]?.Repository // empty] | some)] | @tsv' <<<"$images" 2>/dev/null)" &&
    list="$(printf '%s\n' "$words" "$containers" "$images" | LC_ALL=C awk "$NEEDLESS")" || return 1
  if [ "$list" = untold ]; then spare_images "an app names its image only by a variable"; return; fi
  recall images
  while IFS=$'\t' read -r id size tags name; do
    [ -n "$id" ] || continue
    seen "$id"
    [ $((CLOCK - SEEN)) -lt "$WEEK" ] || go+=("$id"$'\t'"$size"$'\t'"$tags"$'\t'"$name")
  done <<<"$list"
  remember images || return 1
  for list in ${go[@]+"${go[@]}"}; do
    IFS=$'\t' read -r id size tags name <<<"$list"
    if [ "$DRY" = 0 ]; then
      # Without -f: Docker itself refuses what a container needs by now. That is no error, the image just stays.
      if [[ "$tags" = *" "* ]]; then   # by its id Docker deletes no image with several names; by its names, if they are still its own
        read -ra list <<<"$tags"
        # Not by "jq -e": when Docker says nothing at all, version 1.6 says yes.
        [ "$(dock 60 image inspect "${list[@]}" | jq --arg i "$id" --argjson n "${#list[@]}" 'length == $n and all(.[]; .Id == $i)' 2>/dev/null)" = true ] || continue
      else list=("$id"); fi
      out="$(dock 300 rmi "${list[@]}")"; rc=$?
      [ "$rc" != 124 ] || return 1
      [[ $'\n'"$out" = *$'\n'"Deleted: "* ]] || continue
    fi
    # Layers that other images share are counted here and stay on the disk: Docker does not tell the difference.
    printf '%s\timage\t%s\n' "$size" "$name"
  done
}

bytes() { # words like 1.5MB, one a line -> their sum in bytes
  LC_ALL=C awk '{ n = $1 + 0; sub(/^[0-9.]+/, "", $1); p = index("bkmgt", tolower(substr($1, 1, 1))); if (p) s += n * 1000 ^ (p - 1) } END { printf "%.0f\n", s }'
}
clean_builds() { # what Docker keeps to build faster, unused for seven days
  # "builder prune" is done by a plugin of Docker, buildx, which makes a folder for itself in the home folder of root. On
  # ZimaOS that is read-only and the plugin gives up, so it gets one of its own beside the lock: the night can write there.
  local days out sum
  days=$((7 + $(raised 7)))
  if [ "$DRY" = 1 ]; then
    out="$(dock 120 system df -v --format '{{json .BuildCache}}')" &&
      out="$(jq -r --argjson t $((NOW - days * 86400)) "$MOMENT"' (. // [])[] | select((.InUse | tostring) == "false")
        | select(((.LastUsedAt // "") | if . == "" then null else . end) // .CreatedAt | try (moment < $t) catch false) | .Size' <<<"$out" 2>/dev/null)" || return 1
  else
    # The folder goes also when Docker fails, hangs or the night is stopped, even while it is being made. systemd then sends its
    # signal twice: the first one waits for Docker to end, the second must not stop the "rm". When Docker refuses, a line
    # of what it says goes to the journal only, for it may name a folder: the first that is no warning, in plain letters and cut.
    out="$(own=""; trap 'trap "" TERM INT HUP; [ -z "$own" ] || rm -rf "$own"' EXIT; trap 'exit 1' TERM INT HUP
      own="$(mktemp -d "${LOCK%.lock}-buildx.XXXXXX" 2>/dev/null)" || exit 1
      BUILDX_CONFIG="$own" timeout 600 docker builder prune -af --filter "until=$((days * 24))h" </dev/null 2>"$own/.said" && exit
      LC_ALL=C tr -c '\n -~' ' ' <"$own/.said" | awk 'NF { $1 = $1; if (said == "" || !/^WARN/) said = $0; if (!/^WARN/) exit }
        END { if (said != "") print "Docker said: " substr(said, 1, 120) }' >&2; exit 1)" || return 1
    out="$(awk '/^Total/ { t = $NF } END { print t }' <<<"$out")"
  fi
  sum="$(bytes <<<"$out")"
  [ "$sum" = 0 ] || printf '%s\tbuild cache\tolder than 7 days\n' "$sum"
}

LOG_MAX=100000000 LOG_KEPT=10000000
# What must stay free where the state lies, after a copy of a log, the marks of the trash and an update (install.sh):
# the settings of the whole system are written to the same place.
STATE_ROOM=50000000
free_room() { # bytes that are free where the state lies, or will lie; 1: not known. "df -P -k" is the form that BusyBox has too
  local where="$STATE" said
  [ -d "$where" ] || where="${where%/*}"
  said="$(timeout 10 df -P -k "$where" 2>/dev/null)" && [[ "$said" =~ \ ([0-9]{1,15})\ +[0-9]+%\ +/[^$'\n']*$ ]] && echo $((10#${BASH_REMATCH[1]} * 1024))
}
packed_end() { # PATH NAME: the last 10 MB of the log become log-NAME.gz; 1 if it is not proved that they lie there
  local copy; copy="$(state "log-$2.gz")"
  [ -d "$STATE" ] || mkdir -m 700 "$STATE" 2>/dev/null || return 1
  # Read back before it takes its name: the log is emptied on the strength of it. On stdin, because gzip wants no file named .new.
  # And a power cut must not take both: first the copy goes to the disk, then its name and that of its folder. "sync FILE" is the form of
  # ZimaOS (GNU) that waits for just these and says when it failed. A BusyBox built without it writes the whole disk instead.
  ( set -o pipefail; umask 077
    tail -c "$LOG_KEPT" "$1" | gzip -c >"$copy.new" && gzip -t <"$copy.new" && [ "$(gzip -dc <"$copy.new" | wc -c)" = "$LOG_KEPT" ] &&
      sync "$copy.new" && mv -f "$copy.new" "$copy" && sync "$copy" "$STATE" "${STATE%/*}" ) 2>/dev/null || { rm -f "$copy.new" 2>/dev/null; return 1; }
}
clean_logs() { # a log over 100 MB is emptied; its last 10 MB stay beside the state, in log-NAME.gz (gzip -dc shows them)
  local list id name path size room old new told=0
  local left="Large container logs are left alone" its=their one="At least one large container log is left alone"
  local lost="$one: a packed copy of its last 10 MB could not be made"   # told before it is known how the next ones fare
  list="$(described container)" &&
    list="$(jq -r '.[] | select(.HostConfig.LogConfig.Type == "json-file") | [.Id, .Name, .LogPath] | @tsv' <<<"$list" 2>/dev/null)" || return 1
  while IFS=$'\t' read -r id name path; do
    # Only a file with the name Docker gives to a log: the path comes from an answer, and the file will be emptied.
    [[ "$id" =~ ^[0-9a-f]{64}$ && "$path" = /*/"$id/$id-json.log" && -f "$path" && ! -L "$path" ]] || continue
    size="$(stat -c %s "$path")" || return 1
    [ "$size" -gt "$LOG_MAX" ] || continue
    type -P gzip sync >/dev/null || { leave logs "$lost"; return; }
    name="${name#/}"; [[ "$name" =~ ^[A-Za-z0-9_.-]+$ ]] || name="$id"
    # Asked anew before every log. Without room for this one there is none for the next: a log
    # may be of a kind that cannot be packed, so before each one a whole 10 MB is asked for, whatever the copies before it took.
    room="$(free_room)" || { leave logs "$left: how much room is free in /etc/tidyhome/state could not be read"; return; }
    [ $((room - TAKEN)) -ge $((LOG_KEPT + STATE_ROOM)) ] ||
      { leave logs "$left: there is not enough free room in /etc/tidyhome/state to keep $its last 10 MB"; return; }
    old="$(stat -c %s "$(state "log-$name.gz")" 2>/dev/null)" || old=0
    if [ "$DRY" = 0 ]; then packed_end "$path" "$name" && new="$(stat -c %s "$(state "log-$name.gz")")"
    else new="$(set -o pipefail; tail -c "$LOG_KEPT" "$path" 2>/dev/null | gzip -c 2>/dev/null | wc -c)"; fi ||
      { # The cause may lie in this one log, so the next one is tried. The reason is told once.
        [ "$told" = 1 ] || leave logs "$lost" || return 1
        told=1; continue; }
    # A dry run writes no copy, so it counts what the copies would take, less the older ones they replace. The line "room" tells it to the next step.
    if [ "$DRY" = 1 ]; then old=$(($(blocks "$new") - $(blocks "$old"))) TAKEN=$((TAKEN + old)); printf 'room\t%s\n' "$old"
    # Emptied and not deleted: Docker holds it open and writes on at its end.
    else truncate -s 0 "$path" || return 1; fi
    printf '%s\tlog\t%s\n' $((size - new)) "$name"
    left="$one" its=its   # from here on not all of them stay
  done <<<"$list"
}

# --- the network trash: .trash/smb on /DATA and on the disks in /media, where Samba puts what was deleted over the network
asleep() { # DEVICE: it sleeps, and the night must not wake it. The question itself wakes no disk
  local d out rc
  command -v smartctl >/dev/null || return 1
  while read -r d; do
    out="$(timeout 20 smartctl -n standby -H -A -j "/dev/$d" </dev/null 2>/dev/null)"; rc=$?
    [ "$rc" != 124 ] && [[ "$out" != *STANDBY* && "$out" != *SLEEP* ]] || return 0
  done < <(members "${1#/dev/}")
  return 1
}
uuid() { # DEVICE -> the number of what is on it: another disk in the same place is another disk
  local l
  for l in "$ROOT"/dev/disk/by-uuid/*; do
    [ "$(readlink -f "$l")" != "$1" ] || { l="${l##*/}"; [[ ! "$l" =~ ^[A-Za-z0-9-]+$ ]] || echo "$l"; return; }
  done
}
declare -gA DEVICE=() READONLY=() SKIP=()
PLACES=() WRONG="" BAD=""
mounts() { # what is mounted where -> PLACES and by place DEVICE and READONLY. Of two in one place the later one is seen
  local dev at options _
  DEVICE=() READONLY=() PLACES=()
  [ -r "$PROC/mounts" ] || return 1
  while read -r dev at _ options _; do
    at="$(plain "$at")"
    [ -n "$at" ] || continue
    [ -n "${DEVICE[$at]:-}" ] || if [ "$at" = /DATA ]; then PLACES=("$at" ${PLACES[@]+"${PLACES[@]}"}); else PLACES+=("$at"); fi
    [[ "$dev" != /dev/* ]] || dev="$(readlink -f "$dev")"
    DEVICE[$at]="${dev:-none}" READONLY[$at]=0
    [[ ",$options," != *,ro,* ]] || READONLY[$at]=1
  done <"$PROC/mounts"
}
skips() { # TRASH_SKIP -> SKIP by device; a folder stands for its whole disk. 1: one of the paths is a mistake, and WRONG says which
  local s top at best list part found
  SKIP=() WRONG=""
  IFS=, read -ra list <<<"$TRASH_SKIP"
  for s in ${list[@]+"${list[@]}"}; do
    s="${s#"${s%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"
    [ -n "$s" ] || continue
    BAD="$s"
    [[ "$s" = /* && "$s/" != */../* && "$s/" != */./* && "$s" != *//* ]] || {
      WRONG="something in TRASH_SKIP is not a whole path. Write whole paths, without quotes, separated by commas"; return 1; }
    s="${s%/}" best="" found=0
    if [[ "$s" =~ ^/media/[^/]+ ]]; then   # /media/ZimaOS-HD is a link to /DATA
      top="${BASH_REMATCH[0]}"
      [ ! -L "$ROOT$top" ] || { at="$(readlink -f "$ROOT$top")"; s="${at#"$ROOT"}${s#"$top"}"; }
    fi
    for at in ${PLACES[@]+"${PLACES[@]}"}; do
      # Only the places where a trash is emptied: "/" is mounted too, and a name with a typo would be found on it.
      [[ "${DEVICE[$at]}" = /dev/* ]] && [[ "$at" = /DATA || "$at" = /DATA/* || "$at" = /media || "$at" = /media/* ]] || continue
      [[ "$at/" != "$s/"* ]] || SKIP[${DEVICE[$at]}]=1 found=1
      [[ "$s/" != "$at/"* ]] || [ "${#at}" -le "${#best}" ] || best="$at"
    done
    [ "$found" = 0 ] || continue
    # ZimaOS shows /DATA as /media as well: what is found only there is the name of a disk that is not plugged in.
    [ -n "$best" ] && [ "$best" != /media ] || {
      WRONG="a path in TRASH_SKIP is on no disk that is plugged in now. Correct it, plug the disk in, or take the path out"; return 1; }
    SKIP[${DEVICE[$best]}]=1
    ! asleep "${DEVICE[$best]}" || continue   # to look for the folder would wake it
    # Step by step, and not through a link: it may lead to another disk, and then that one was meant.
    at="$ROOT$best"
    IFS=/ read -ra part <<<"${s#"$best/"}"
    for top in ${part[@]+"${part[@]}"}; do
      at+="/$top"
      [ ! -L "$at" ] && [ -d "$at" ] || {
        WRONG="a folder in TRASH_SKIP does not exist or is a link. Correct it, or name only its disk"; return 1; }
    done
  done
}

mounted_in() { # PLACE: is something mounted in its trash? Then it is told, and that trash is left alone. 2: it could not be told
  local i
  for i in "${PLACES[@]}"; do
    [[ "$i/" = "$1/.trash/"* ]] || continue
    note "Something is mounted in the trash on ${1//[[:cntrl:]]/?}."
    leave trash "The network trash of a disk is left alone: something is mounted in it" || return 2
    return 0
  done
  return 1
}
only_read() { # PLACE: can its disk only be read now? Linux does that to a disk with errors. Then it is told. The answers of mounted_in
  [ "${READONLY[$1]:-0}" != 0 ] || return 1
  note "The disk at ${1//[[:cntrl:]]/?} can only be read now."
  leave trash "The network trash of a disk is left alone: the disk can only be read now" || return 2
}
changed() { # PLACE DEVICE ID NUMBER: is this no longer the disk that was looked at, or not its trash? The answers of mounted_in
  local rc=0
  mounts || return 2
  if [ "${DEVICE[$1]:-}" != "$2" ] || [ "$(uuid "$2")" != "$3" ] || [ "$(stat -c %d "$ROOT$1" 2>/dev/null)" != "$4" ]; then
    note "Another disk is at ${1//[[:cntrl:]]/?} now, or none."
    leave trash "The network trash of a disk is left alone: it is not the same disk any more" || return 2
    return 0
  fi
  only_read "$1" || rc=$?
  [ "$rc" = 1 ] || return "$rc"
  rc=0
  mounted_in "$1" || rc=$?
  return "$rc"
}
here() { # FOLDER NUMBER: does one stand in this folder now, on the disk of this number? The kernel is asked, and not by the name of the folder:
  # Bash only remembers where it went, and "cd" or "-ef" would follow a link that has the name by now.
  [ "$(stat -c %d .; readlink -n /proc/self/cwd; echo .)" = "$2"$'\n'"$1." ]
}
absent() { # NAME...: is none of them there? 1: one is, or the disk does not say
  local line said
  said="$(LC_ALL=C "$stat" -- "$@" 2>&1 >/dev/null)"
  [ "$(grep -c . <<<"$said")" = $# ] || return 1
  while IFS= read -r line; do [[ "$line" = *": No such file or directory" || "$line" = *": Not a directory" ]] || return 1; done <<<"$said"
}
vanished() { # NAME...: find failed on them. Is it only because some are gone by now? 1: no, or it is not known
  local name gone=1
  for name; do
    if absent "$name"; then gone=0; else "$stat" -- "$name" >/dev/null 2>&1 || return 1; fi
  done
  return "$gone"
}
# Everybody in the house may write to the trash. While it is looked through, a folder may become a link that leads elsewhere, or be taken out
# of the trash, and who stands in it goes with it. So nothing is deleted by its path: first into the folder, then a look at the bare names, and
# before every single rm the question where that is. If the folder has moved away, it is somebody's again: the night leaves it and goes on with the others.
# That it was left is said, without its name.
# What stays open: if a folder is moved at the very moment of an rm, the names given to this one rm may still go, so it gets few of them.
sweep() { # f|d HOME NUMBER PATH...: the files or empty folders with these paths below HOME go -> sum and number of what is gone. Runs in a subshell
  # Returns 1 if something could not be looked at, 2 if something is still there, 3 if both
  local kind="$1" home="$2" number="$3" key file i k all mine names lost found sizes tests remove batch=100 sum=0 n=0 blind=0 stuck=0 away=0 failed
  local -A in=()
  shift 3; all=("$@")
  # Not a folder made within the hour: a file may be on its way into it.
  if [ "$kind" = f ]; then tests=(-type f -ctime "$limit") remove=(rm -f); else tests=(-type d -empty -cmin +60) remove=(rmdir); fi
  for i in "${!all[@]}"; do key="$home${all[i]%/*}"; in[$key]+=" $i"; done
  for key in "${!in[@]}"; do
    if cd -P "$key" 2>/dev/null; then [ "$PWD" = "$key" ] || { away=1; continue; }
    elif absent "$key" || { { [ -e "$key" ] || [ -L "$key" ]; } && [ ! -d "$key" ]; }; then away=1; continue
    else blind=1; continue; fi
    read -ra mine <<<"${in[$key]}"
    for ((k = 0; k < ${#mine[@]}; k += batch)); do
      names=() lost=() found=() sizes=()
      for i in "${mine[@]:k:batch}"; do file="./${all[i]##*/}"; if [ -e "$file" ] || [ -L "$file" ]; then names+=("$file"); else lost+=("$file"); fi; done
      # What somebody took away meanwhile is no trouble. What a disk that does not answer hides looks the same to Bash.
      [ "${#lost[@]}" = 0 ] || absent "${lost[@]}" || blind=1
      [ "${#names[@]}" != 0 ] || continue
      ENDED=""
      while IFS= read -r -d '' file; do
        case "$file" in "end "*) ENDED="${file#end }" ;; *) sizes+=("${file%% *}") found+=("${file#* }") ;; esac
      done < <(find "${names[@]}" -maxdepth 0 "${tests[@]}" -exec "$stat" --printf '%s %n\0' {} +; printf 'end %s\0' $?)
      [ -n "$ENDED" ] || found=()   # the last one may be half a name
      [ "$ENDED" = 0 ] || vanished "${names[@]}" || blind=1
      [ "${#found[@]}" != 0 ] || continue
      here "$key" "$number" || { if stat -c %d . >/dev/null 2>&1; then away=1; else blind=1; fi; break; }
      failed=0; [ "$DRY" = 1 ] || "${remove[@]}" -- "${found[@]}" 2>/dev/null || failed=1
      for i in "${!found[@]}"; do   # freed is only what is gone, and only what is still there is a failure
        if [ "$DRY" != 1 ] && { [ -e "${found[i]}" ] || [ -L "${found[i]}" ]; }; then stuck=2
        elif [ "$failed" = 1 ] && ! absent "${found[i]}"; then blind=1   # the disk may have died: then Bash sees no file either
        else sum=$((sum + sizes[i])) n=$((n + 1)); fi
      done
    done
  done
  [ "$away" = 0 ] || note "Something in the trash on ${at//[[:cntrl:]]/?} is left alone: its folder is no longer where it was."
  echo "$sum $n"
  return $((blind + stuck))
}
swept() { # CODE WHAT: tells what "sweep" could not do in the trash that clean_trash is at
  [ $(($1 & 1)) = 0 ] || { rc=1; note "Not all $2 in the trash on ${at//[[:cntrl:]]/?} could be looked at."; }
  [ $(($1 & 2)) = 0 ] || { stuck=1; note "Not all $2 in the trash on ${at//[[:cntrl:]]/?} could be deleted."; }
  look_anew
}
look_anew() { # Often it is the clean-up itself that meets the error for which Linux makes the disk read-only. This looks only for the words, and once.
  [ "${READONLY[$at]:-1}" != 0 ] || { mounts && [ "${DEVICE[$at]:-}" = "${devs[i]}" ] && only_read "$at"; }
}

# A file goes when the clean-up has seen it in the trash for TRASH_DAYS days, and its ctime is as old. The ctime is the day of the move,
# but not every file system keeps it (docs/MEASUREMENTS.md), and what was seen may have been changed since: so both, everywhere.
# And nothing goes in the first month after the installation, or of a disk that is new here, however short TRASH_DAYS is:
# whoever installs this must have the time to look.
clean_trash() {
  local at dev trash id key days since out sum n file limit stat home number rc=0 stuck=0 i old seconds=$((TRASH_DAYS * 86400)) month=$((30 * 86400))
  local known=() devs=() ids=() numbers=() homes=() due=()
  local LC_ALL=C
  local -A had=()
  [ "$TRASH_DAYS" != 0 ] || return 0
  [ "$month" -ge "$seconds" ] || month="$seconds"
  stat="$(type -P stat)" || return 1   # with its path: by the bare name BusyBox may run a stat of its own, which has no --printf
  mounts || return 1
  # Which disk was meant to be left alone? Nobody can tell, so all are. The other steps go on, and "check" repeats it without the path.
  skips || { note "In TRASH_SKIP it is about: ${BAD//[[:cntrl:]]/?}"; leave trash "The network trash is left alone: $WRONG"; return; }
  since="$(number since)" days="$(raised "$TRASH_DAYS")"
  limit="+$((TRASH_DAYS - 1 + days))"   # find counts whole days, and + is "more than"
  recall disks
  for key in "${!OLD[@]}"; do NEW[$key]="${OLD[$key]}"; done   # a disk that is not here today is not forgotten
  for at in ${PLACES[@]+"${PLACES[@]}"}; do
    dev="${DEVICE[$at]}" trash="$ROOT$at/.trash/smb"
    # Only what is on a disk of this server: clouds are mounted beside them. One disk once, though it is in two places.
    [[ "$dev" = /dev/* ]] && [[ "$at" = /DATA || "$at" = /media/* ]] || continue
    [ -z "${had[$dev]:-}" ] && [ -z "${SKIP[$dev]:-}" ] && [ "${READONLY[$at]}" = 0 ] || continue
    had[$dev]=1
    ! asleep "$dev" || continue
    # Something mounted in the trash is not trash. The list of mounts tells it, and not -xdev alone:
    # a folder of the same disk mounted there no find can tell from the rest.
    mounted_in "$at" && continue
    [ $? = 1 ] || return 1
    # A link in its place, or another disk, is not the trash.
    [ -d "$ROOT$at/.trash" ] && [ ! -L "$ROOT$at/.trash" ] && [ -d "$trash" ] && [ ! -L "$trash" ] || continue
    number="$(stat -c %d "$ROOT$at")" && [ "$number" = "$(stat -c %d "$trash")" ] || continue
    home="$(cd -P "$ROOT$at" && pwd)" || { rc=1; continue; }
    home="${home%/}/.trash/smb"   # where the trash really is. Not asked of the trash itself: that may be a link by now
    id="$(uuid "$dev")"
    [ -n "$id" ] || { note "The trash on $at is left alone: the disk has no number to know it by."; rc=1; continue; }
    seen "$id $at"
    known+=("$at") devs+=("$dev") ids+=("$id") numbers+=("$number") homes+=("$home")
    if [ -n "$since" ] && [ $((CLOCK - SEEN)) -ge "$month" ] && [ $((CLOCK - since)) -ge "$month" ]; then due+=(1); else due+=(0); fi
  done
  remember disks || return 1
  for i in "${!known[@]}"; do
    at="${known[i]}" trash="$ROOT${known[i]}/.trash/smb" old=()
    changed "$at" "${devs[i]}" "${ids[i]}" "${numbers[i]}" && continue
    [ $? = 1 ] || { rc=1; break; }
    recall_packed "files-${ids[i]}"
    ENDED=""
    while IFS= read -r -d '' file; do
      case "$file" in "end "*) ENDED="${file#end }"; continue ;; esac
      seen "${file@Q}"   # size, date and path: another file under the same name is a new one
      file="${file#* }"
      [ $((CLOCK - SEEN)) -lt "$seconds" ] || old+=("${file#"$trash"}")
    done < <(find "$trash" -xdev -type f -exec "$stat" --printf '%s/%Y %n\0' {} +; printf 'end %s\0' $?)
    [ "$ENDED" = 0 ] || { rc=1; note "The trash on ${at//[[:cntrl:]]/?} could not be looked through."; look_anew; continue; }
    # Without these marks nobody would know tomorrow what is new: this trash waits for a night with room, the others do not.
    remember_packed "files-${ids[i]}" || { leave trash "The network trash of a disk is left alone: $LOST" || { rc=1; break; }; continue; }
    [ "${due[i]}" = 1 ] || continue
    # To look through a big trash takes time. So the disk is looked at anew right before something is deleted.
    changed "$at" "${devs[i]}" "${ids[i]}" "${numbers[i]}" && continue
    [ $? = 1 ] || { rc=1; break; }
    out="$(sweep f "${homes[i]}" "${numbers[i]}" ${old[@]+"${old[@]}"})" || swept $? "old files"
    read -r sum n <<<"$out"
    if [ "${n:-0}" != 0 ]; then
      [ "$n" = 1 ] && file="file" || file="files"
      printf '%s\ttrash\t%s (%s %s)\n' "$sum" "${at//[[:cntrl:]]/?}" "$n" "$file"
    fi
    [ -d "$trash" ] || continue   # somebody may have taken the whole trash away meanwhile
    old=() ENDED=""
    while IFS= read -r -d '' file; do
      case "$file" in "end "*) ENDED="${file#end }" ;; *) old+=("${file#"$trash"}") ;; esac
    done < <(find "$trash" -mindepth 1 -xdev -type d -empty -cmin +60 -print0; printf 'end %s\0' $?)
    [ -n "$ENDED" ] || old=()
    [ "$ENDED" = 0 ] || swept 1 "folders left empty"
    [ "${READONLY[$at]:-1}" = 0 ] || continue   # "swept" has looked anew: the disk can only be read now, or is gone
    out="$(sweep d "${homes[i]}" "${numbers[i]}" ${old[@]+"${old[@]}"})" || swept $? "folders left empty"
    read -r _ n <<<"$out"   # a folder has a size of its own, but that is no file of anybody: it counts as nothing
    if [ "${n:-0}" != 0 ]; then
      [ "$n" = 1 ] && file="folder" || file="folders"
      printf '0\ttrash\t%s (%s empty %s)\n' "${at//[[:cntrl:]]/?}" "$n" "$file"
    fi
  done
  case "$rc$stuck" in
    01) printf 'why\tsomething could not be deleted there\n' ;;
    11) printf 'why\tsomething could not be checked and something could not be deleted there\n' ;;
  esac
  return $((rc | stuck))
}
