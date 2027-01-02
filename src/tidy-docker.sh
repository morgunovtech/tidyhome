#!/bin/bash
# What a night of TidyHome deletes in Docker: images nobody needs, old build cache, large logs of containers.
# Read by src/tidy, which calls clean_images, clean_builds and clean_logs one after another and gives them its clock and state.
# Each prints "bytes<TAB>kind<TAB>name" for what it deleted (with DRY=1: would delete, and then nothing is changed) and
# returns 1 when something could not be checked. It looks for nothing to delete in volumes or folders of apps: of the
# files there only the compose files of the apps are read, for the names of images.
# ROOT, APPS, WEEK, and what other parts of the night use too (what is left alone, the marks of "since when", the room, Docker)
# are of src/tidy-common.sh. Of src/tidy: own_docker, state, STATE, DRY, TAKEN and the clock.
# The jq of ZimaOS may be built without regular expressions.
# shellcheck disable=SC2154  # NOW, CLOCK: the clock of src/tidy

# --- Docker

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

# shellcheck disable=SC2034  # OLD and NEW are arrays by name, of src/tidy-common.sh, which reads NEW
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
    is_true 'any(.[]; (.Config.Labels["com.docker.compose.project.working_dir"] // "") | startswith("/var/lib/casaos/apps/")) | not' <<<"$containers"; } ||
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
  LC_ALL=C awk '{ n = $1 + 0; sub(/^[0-9.]+/, "", $1); p = $1 == "" ? 0 : index("bkmgt", tolower(substr($1, 1, 1))); if (p) { while (--p) n *= 1000; s += n } } END { printf "%.0f\n", s }'
}
clean_builds() { # what Docker keeps to build faster, unused for seven days
  # "builder prune" is done by a plugin of Docker, buildx, which makes a folder for itself in the home folder of root. On
  # ZimaOS that is read-only and the plugin gives up, so it gets the one that the night has for the programs of Docker.
  local days out sum
  days=$((7 + $(raised 7)))
  if [ "$DRY" = 1 ]; then
    out="$(dock 120 system df -v --format '{{json .BuildCache}}')" &&
      out="$(jq -r --argjson t $((NOW - days * 86400)) "$MOMENT"' (. // [])[] | select((.InUse | tostring) == "false")
        | select(((.LastUsedAt // "") | if . == "" then null else . end) // .CreatedAt | try (moment < $t) catch false) | .Size' <<<"$out" 2>/dev/null)" || return 1
  else
    # When Docker refuses, a line of what it says goes to the journal only, for it may name a folder: the first that is no
    # warning, in plain letters and cut.
    own_docker || return 1
    out="$(timeout 600 docker builder prune -af --filter "until=$((days * 24))h" </dev/null 2>"$DESK/.said" && exit
      LC_ALL=C tr -c '\n -~' ' ' <"$DESK/.said" | awk 'NF { $1 = $1; if (said == "" || !/^WARN/) said = $0; if (!/^WARN/) exit }
        END { if (said != "") print "Docker said: " substr(said, 1, 120) }' >&2; exit 1)" || return 1
    out="$(awk '/^Total/ { t = $NF } END { print t }' <<<"$out")"
  fi
  sum="$(bytes <<<"$out")"
  [ "$sum" = 0 ] || printf '%s\tbuild cache\tolder than 7 days\n' "$sum"
}

LOG_MAX=100000000 LOG_KEPT=10000000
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

: "${READ_TO_END:=1}"   # the last line: by it src/tidy knows that nothing of this file is missing
