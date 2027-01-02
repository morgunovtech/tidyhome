#!/bin/bash
# Which apps are updated in a night, one after the other, and what a person can ask for one of them: "tidyhome tidy finish", "try" and "back".
# Read by src/tidy after src/tidy-move.sh, which puts right what an update that was cut off has left, and before src/tidy-choose.sh, which looks for
# the new version of one app: should that one be missing, what was cut off is still finished. src/tidy calls these:
#   put_right, put_right_aloud    what an update that was cut off has left, first of all in a night; the second for a person who waits
#   cut_off, data_there           is there something of the kind, and can that be seen at all
#   update_apps, last_look        the updates, and a last look at the apps that got one
#   clean_fetched                 a step of the clean-up, see STEPS
#   dry_updates                   for "--dry-run": which apps a night would look at. It changes nothing
#   tidy_finish, tidy_leave, tidy_try, tidy_back    the commands; "leave" is for "tidyhome uninstall"
# How it went the night reads in LEFT, OPEN, NO_DATA, UNSEEN and UNABLE, which are of src/tidy, as are the lock, the settings, the clock, the list of
# the apps and WARM. One rule above all: what cannot be checked is left alone.
# shellcheck disable=SC2034,SC2153  # what is set here is read by src/tidy and by the files of the updates; CLOCK is of src/tidy, SYS of src/tidyhome
LONGEST=$((4 * 3600))   # seconds after which a night begins with no other app
declare -gA FRESH=()     # the apps with a new version of this night, and when they had been updated before; "-": not known
declare -gA FRESH_IS=()  # the number of that update, see "number_of"
UNTRIED_YET="it could not be tried on a copy a short time ago" NOT_HERE="a newer version did not work here"
# The programs that updates lean on. Each is asked first whether it works, see "does" in src/tidy. tests/rules.sh knows this line word for word.
NEEDED=("${WAY_BACK[@]}" curl date sha256sum wc)

app_said() { # APP SENTENCE: a line in the journal, and one for the person who waits. In a unit both are the same place
  journal "$1: $2"
  [ -n "$OUT" ] || printf '  %s: %s\n' "$1" "$2"
}
cut_off() { # 0: an update was, and something of it is still to be done
  local dir
  [ ! -e "$(state frozen)" ] || return 0
  for dir in "$COPIES"/kept/*; do ! unfinished "${dir##*/}" || return 0; done
  return 1
}
docker_answers() { timeout 15 docker ps -q >/dev/null 2>&1; }
left_a_trace() { # 0: something of an update is there. As far as it can be seen without Docker
  local at
  for at in "$(state frozen)" "$COPIES"/{kept,aside}/* "$COPIES"/kept/.[A-Za-z0-9]* "$COPIES/try"; do [ ! -e "$at" ] && [ ! -L "$at" ] || return 0; done
  wall_left
}
wall_left() { # the network of a rehearsal, and the wall around it. Both are gone after a restart of the server
  [ ! -e "$SYS/class/net/$BRIDGE" ] || return 0
  timeout 20 iptables -w 10 -S 2>/dev/null | grep -F "$BRIDGE" >/dev/null
}
data_there() { WHY="the folder /DATA is not there, or nothing is in it"; [ -n "$(ls -A "$ROOT/DATA" 2>/dev/null)" ] && WHY=""; }
something_left() { cut_off || [ -e "$COPIES/try" ] || [ -L "$COPIES/try" ]; }   # that, or the copy of a rehearsal that was killed
put_right() { # [SECONDS for what comes before the apps]: what an update that was cut off has left. First of all and whatever the settings say; it needs no network, and no clock that is right
  local WHY="" UNREACHED=0 dir open=()
  LEFT=0 OPEN=0 NO_DATA=""
  data_there || NO_DATA="$WHY"   # whether something was cut off cannot be seen then
  finish_rest "$@" || { LEFT=1; journal "Of an update that was cut off: $WHY"; }
  for dir in "$COPIES"/kept/*; do ! unfinished "${dir##*/}" || open+=("${dir##*/}"); done
  # shellcheck disable=SC2119  # without a limit: neither unit has one either, and by hand a person waits
  if ! able "${WAY_BACK[@]}"; then [ ${#open[@]} = 0 ] || { OPEN=1; journal "$STILL_OPEN: $WHY"; }
  elif [ $LEFT = 1 ] && [ -n "${1:-}" ] && ! docker_answers; then finish_all 10 || OPEN=1   # it would wait for Docker once more
  else finish_all || OPEN=1; fi   # it tells the list and the journal of each app
  for dir in ${open[@]+"${open[@]}"}; do [ ! -e "$COPIES/kept/$dir/good" ] || unfinished "$dir" || { FRESH[$dir]=- FRESH_IS[$dir]="$(number_of "$dir")"; }; done
}
for_a_person() { # as "begin_work", for what changes an app: a lost connection ends nothing, and who breaks it off is told what that leaves
  begin_work
  trap '' HUP
  trap '! cut_off || echo "Broken off in the middle. $(who_finishes), or now: $AGAIN finish"; exit 130' INT
}
who_finishes() { # an update that was cut off, if nobody does it by hand. A night does it with TIDY=0 too
  if [ "$(systemctl is-enabled "$TIDY_TIMER" 2>/dev/null)" = enabled ]; then echo "The next night or the next start of the server finishes it"
  else echo "The next start of the server finishes it"; fi
}
put_right_aloud() { # the same for a person who waits. 1: something of it is still to be done
  local dir app open=() READER=1 SAID=""
  cut_off || return 0
  echo "An update of an app was cut off. It is finished first, and that may take many minutes."
  for_a_person
  for dir in "$COPIES"/kept/*; do ! unfinished "${dir##*/}" || open+=("${dir##*/}"); done
  put_right 180   # Docker that is silent is not waited for longer: the one who waits would think it hangs
  # "finish" has said what became of each: whether TidyHome or a person changed it, and what lies where. Only one it did not speak of is left.
  for app in ${open[@]+"${open[@]}"}; do
    if unfinished "$app"; then [[ "$SAID" = *"$COPIES/kept/$app"* ]] || echo "  $app: its last update is not finished. Its data from before are in $COPIES/kept/$app"
    else [[ $'\n'"$SAID" = *$'\n'"$app: "* ]] || echo "  $app: its last update is finished"; fi
  done
  [ ! -e "$(state frozen)" ] || echo "  $(still_paused)"
  ! cut_off
}
in_turn() { # the names of the apps, first the one whose last look is the longest ago
  local dir app
  marks_of looked
  for dir in "$APPS"/*/; do
    dir="${dir%/}" app="${dir##*/}"
    ! named "$app" || [ ! -f "$dir/docker-compose.yml" ] || printf '%s\t%s\n' "${OLD[$app]:-0}" "$app"
  done | LC_ALL=C sort -n | cut -f2
}
untried() { # APP: within the last week its present version could not be proved on a copy, or there was no whole copy. Else it would be fetched and paused each night
  marks_of untried
  [ -n "${OLD[$1]:-}" ] && [ $((CLOCK - OLD[$1])) -lt "$A_WEEK" ]
}
can_try() { since_when untried "$1" ""; }   # APP: that week is over, for it was tried
waits_too_long() { # APP: its health check is waited for up to three times, twice on the copy and once in place, and that could go beyond the end of the night
  local wait remain=$((LONGEST - $(ticks) + BEGAN))
  [ $remain -gt 0 ] && [ $remain -lt $((3 * CHECK_WAIT)) ] || return 1
  wait="$(read_spec "$1" && first_check "$(own_boxes "$1")")"
  [ "${wait:-0}" -gt "$PATIENCE" ] && [ "$wait" -le "$CHECK_WAIT" ] && [ $((3 * wait)) -gt $remain ]   # later than that it is not waited for at all
}
update_apps() { # on a night with a clock that is right. All of it has a WHY of its own: that of the clock decides about the clean-up
  local WHY="" UNREACHED=0 UNTRIED="" MOVED="" since app was rc list=()
  UNABLE=""
  [ "$UPDATE" != 1 ] || able "${NEEDED[@]}" || { UNABLE="$WHY, so no app was updated"; echo "No app is updated: $WHY."; return 0; }   # first of all: what follows reads files with them
  since="$(number updates-since)"
  # Written with UPDATE=0 too. One that lies ahead is of a clock that was wrong: the day begins anew.
  if [ -z "$since" ] || [ "$since" -gt "$CLOCK" ]; then keep updates-since "$CLOCK"; since=$CLOCK; fi
  [ "$UPDATE" = 1 ] || return 0
  [ $((CLOCK - since)) -ge "$BEFORE_FIRST" ] || { echo "No app is updated yet: that begins a day after the first night of this version. To switch it off: UPDATE=0 in settings.conf."; return 0; }
  [ -z "$DOUBT$NO_DATA" ] || { echo "No app is updated: ${DOUBT:-$NO_DATA}."; return 0; }
  [ "$LEFT" = 0 ] || { echo "No app is updated: what an update has left could not be put right."; return 0; }
  read_skips   # once with a line in the journal about names that are no app
  [ -z "$UNREAD" ] || { UNABLE="$UNREAD, so no app was updated"; echo "No app is updated: $UNREAD."; return 0; }
  mapfile -t list < <(in_turn)
  [ ${#list[@]} = 0 ] || wait_warm
  for app in ${list[@]+"${list[@]}"}; do
    tidy_settings again
    [ -z "$DOUBT" ] || { echo "No other app is updated: $DOUBT."; break; }
    [ "$TIDY$UPDATE" = 11 ] || { echo "No other app is updated: switched off in settings.conf."; break; }
    if waits_too_long "$app"; then app_said "$app" "it waits for the next night, for its own health check comes so late that this one could last for more than four hours"; continue; fi
    if [ $(($(ticks) - BEGAN)) -ge "$LONGEST" ]; then app_said "$app" "it waits for the next night, this one has lasted for four hours"; continue; fi
    read_skips quiet   # hours may have passed, and a person may have left it out meanwhile
    [ -z "$UNREAD" ] || { UNABLE="$UNREAD, so from then on no app was updated"; echo "No other app is updated: $UNREAD."; break; }
    if left_out "$app"; then app_skipped "$app" "$WHY"; app_said "$app" "$WHY"; continue; fi
    if untried "$app"; then
      recorded "$app"; [ -n "$WORD" ] || app_skipped "$app" "$UNTRIED_YET"
      app_said "$app" "$UNTRIED_YET"; continue
    fi
    # Before the look: an app that ends the night each time must not be the first one each time.
    since_when looked "$app" "$CLOCK" || { app_said "$app" "that it is looked at could not be written down"; continue; }
    marks_of updated; was="${OLD[$app]:-}"
    rc=0 UNTRIED="" MOVED=""
    update_app "$app" || rc=$?
    app_said "$app" "${WHY:-nothing is known of it}"
    if [ "$UNTRIED" = 1 ]; then since_when untried "$app" "$CLOCK"; elif [ "$UNTRIED" = 0 ]; then can_try "$app"; fi
    # Only "update_app" knows it. The mark of its update tells nothing: one that was lost begins anew without any update.
    [ "$MOVED" != 1 ] || { FRESH[$app]="$was" FRESH_IS[$app]="$(number_of "$app")"; }
  done
}
wait_warm() { # a night that makes up for a missed one begins with the server, while its apps still come up: they would look like broken ones
  [ "$(ticks)" -lt "$WARM" ] || return 0
  echo "The updates wait until the server has been up for $((WARM / 60)) minutes."
  while [ "$(ticks)" -lt "$WARM" ]; do sleep 10 || return; done   # in small pieces: a signal is heard after each
}
last_look() { # a new version that has fallen since it was found good: its old one comes back while the night is still here to do it
  local WHY="" UNREACHED=0 app rc
  for app in ${FRESH[@]+"${!FRESH[@]}"}; do
    rc=0 WHY=""
    still_works "$app" "${FRESH_IS[$app]:-}" || rc=$?
    [ $rc != 2 ] || OPEN=1
    [ $rc != 4 ] || { UNSEEN="an app with a new version could not be looked at once more"; app_said "$app" "it was not looked at once more after its update: ${WHY:-$UNCLEAR}"; }
    [ $rc = 1 ] || continue
    WHY="${WHY:-$NOT_HERE}"
    app_said "$app" "$WHY"
    ! is_down "$app" || continue
    app_failed "$app" "$WHY"
    [ "${FRESH[$app]}" = - ] || since_when updated "$app" "${FRESH[$app]}"   # as after a change that did not work: the next version need not wait
  done
}
clean_fetched() { # a step: images that were fetched for an update and that nobody wants any more. Also on a night in which no app was looked at
  [ "$DRY" = 1 ] || unused ""
  return 0
}

# --- an update that was cut off, outside of a night
tidy_finish() { # by hand too. Soon after the start of the server, by tidyhome-finish.service: an app that stands still in the middle of an update does not wait for the night
  local WHY="" end
  end=$(($(ticks) + 1800))
  # In the unit it tries again for half an hour: Docker may take its time, and the disk with /DATA may come late. Before it is there nobody
  # can see whether something was cut off.
  until can_finish; do
    if [ -n "$OUT" ] && [ "$(ticks)" -lt "$end" ]; then sleep 60 && continue; fi
    journal "Whether an update was cut off, and what it has left: not looked after, $WHY"
    [ -n "$OUT" ] || echo "Nothing was done: $WHY."
    if take_lock 0; then not_finished; else [ -n "$OUT" ]; fi; return   # who has the lock writes the status itself
  done
  something_left || return 0
  take_lock "${TIDYHOME_WAIT:-3600}" || { echo "Another night or an installation is still at work: nothing was done."; return 0; }
  something_left || return 0   # who had the lock has done it
  begin_work
  forget_gone
  if [ -n "$OUT" ]; then put_right   # in the unit the journal has it already
  elif cut_off; then put_right_aloud
  elif finish_rest 180; then echo "What a trial of an update had left is cleared away."
  else echo "What a trial of an update has left could not be cleared away: $WHY." >&2; return 1; fi
  if cut_off; then not_finished; else write_status again; fi
}
can_finish() { # 1: not yet, and WHY says why
  data_there || return 1
  WHY="Docker does not answer"; ! something_left || timeout 30 docker ps -q >/dev/null 2>&1 || return 1
  WHY=""
}
not_finished() { # the screen and "check" say it, unless all is switched off. The return code is for a person: in the unit it is no failure
  local word said="$STILL_OPEN"
  cut_off || said="whether an update of an app was cut off could not be seen"
  read -r _ word < <(last_word)
  if [ "${word:-}" = off ]; then write_status again; else keep why "$said" && write_status unknown; fi
  [ -n "$OUT" ]
}

# --- what a night would do
why_not() { # APP: a night would not look for a new version of it, and WHY says why. As "update_apps" asks it, but for all that needs a registry
  local MOVERS ENDS
  if left_out "$1"; then return 0; fi
  if untried "$1"; then WHY="$UNTRIED_YET"; return 0; fi
  ! may_move "$1"
}
dry_updates() { # asks no registry: whether there is a new version only the night finds out
  local WHY="" app since list=()
  # All for which a night updates none, in its order
  [ "$TIDY" = 1 ] || { echo "No app would be updated: switched off in settings.conf (TIDY)."; return 0; }
  ! orphan || { echo "No app would be updated: the module of TidyHome was removed."; return 0; }
  [ "$UPDATE" = 1 ] || { echo "No app would be updated: switched off in settings.conf (UPDATE)."; return 0; }
  [ "$(systemctl is-enabled "$TIDY_TIMER" 2>/dev/null)" = enabled ] || { echo "No app would be updated: the night service is off."; return 0; }
  able "${NEEDED[@]}" && data_there || { echo "No app would be updated: $WHY."; return 0; }
  # A desk of its own: without the lock a night may be at work, and that one is not to be touched.
  local LOCK="$LOCK-dry-$$"
  trap clear_desk EXIT; trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
  read_skips quiet
  [ -z "$UNREAD" ] || { echo "No app would be updated: $UNREAD."; clear_desk; trap - EXIT HUP INT TERM; return 0; }
  echo "Updates of apps:"
  since="$(number updates-since)"
  [ -n "$since" ] && [ "$since" -le "$CLOCK" ] && [ $((CLOCK - since)) -ge "$BEFORE_FIRST" ] || echo "  They begin a day after the first night of this version. After that:"
  mapfile -t list < <(in_turn)
  [ ${#list[@]} != 0 ] || echo "  There is no app here."
  for app in ${list[@]+"${list[@]}"}; do
    if why_not "$app"; then echo "  $app is left alone: $WHY"; else echo "  $app: a new version would be looked for"; fi
  done
  clear_desk
  trap - EXIT HUP INT TERM   # from here on LOCK is the real one again, and its desk may be that of a night
}

# --- before TidyHome is removed
without_docker() { # for who wants to remove TidyHome. A server whose Docker is gone must be able to get rid of it, and what that leaves behind is said
  echo "  Docker does not answer$1. Start it, or restart the server, then run this again." >&2
  [ ! -e "$COPIES" ] || echo "  If Docker is gone for good: move $COPIES to another place, then run this again. Do not delete it: the newest data of an app may lie only there, and an app that an update has stopped stays stopped until Docker is back." >&2
}
gone_for_good() { # Docker is silent, an app is still marked as paused, and a person has moved the copies away, as "without_docker" says: then nothing is
  # left to do here. "tidy_leave" has asked before whether /DATA itself is only out of sight
  [ -e "$(state frozen)" ] && [ ! -e "$COPIES" ] && [ ! -L "$COPIES" ] && ! wall_left && ! docker_answers
}
tidy_leave() { # [--data-is-lost], for "uninstall", which holds the lock as its number 9 and hands it on. 1: something of an update is left, and nothing may
  # be removed; 2: that cannot be seen, for the disk with /DATA is not there, and nobody has said that it will not come back
  local dir WHY=""
  [ "/proc/self/fd/9" -ef "$LOCK" ] && flock -n 9 || { echo "This is a part of: sudo /etc/tidyhome/tidyhome uninstall" >&2; return 1; }
  data_there || [ "${1:-}" = --data-is-lost ] || {
    echo "  Whether an update of an app was cut off cannot be seen: $WHY. Bring that disk back, or restart the server, then run this again." >&2
    echo "  If its data are lost for good: sudo /etc/tidyhome/tidyhome uninstall --data-is-lost" >&2
    return 2; }
  if gone_for_good; then
    echo "  Docker does not answer, and $COPIES is not there any more: TidyHome goes without finishing that update."
    echo "  $(still_paused)"
    return 0
  fi
  if cut_off; then
    put_right_aloud || {
      docker_answers || { without_docker ""; return 1; }
      for dir in "$COPIES"/kept/*; do ! unfinished "${dir##*/}" || { echo "  Put that app right, or move the folder named above out of $COPIES." >&2; break; }; done
      return 1; }
  else   # a rehearsal, or the rest of a copy that was being deleted
    begin_work
    # Afterwards nobody would be there to take away its containers and the rules of the firewall.
    if docker_answers; then
      finish_rest 180 || { echo "  What a trial of an update has left could not be cleared away: $WHY." >&2; return 1; }
      # shellcheck disable=SC2119
      finish_all
    elif left_a_trace; then   # without one a broken Docker is no reason to stay
      without_docker ", so what updates of apps have left here cannot be looked after"
      return 1
    fi
  fi
  # What was kept or set aside are data of apps: they stay. Only empty folders go.
  { [ -d "$COPIES" ] && copies_ready; } || return 0
  for dir in "$COPIES"/aside/* "$COPIES"/{aside,kept,gone} "$COPIES"; do [ ! -d "$dir" ] || [ -L "$dir" ] || rmdir -- "$dir" 2>/dev/null; done
  return 0
}

# --- by hand, for one app
known_app() { # APP: it is here. Else its right name can be read
  local list
  ! named "$1" || [ ! -f "$APPS/$1/docker-compose.yml" ] || return 0
  list="$(in_turn | LC_ALL=C sort | paste -sd ' ' -)"
  echo "There is no app \"${1//[[:cntrl:]]/}\" here. The apps: ${list:-none}" >&2
  return 1
}
at_once() { # the lock, without waiting for it: a night may take hours
  take_lock 0 || { echo "A night is at work, or an installation, or somebody tries an app or takes one back. Nothing was done; try again later. How it is: $AGAIN" >&2; return 1; }
}
choice() { # APP -> IMAGE, the one a night would take for it now. What it needs is fetched. 1: there is none, and WHY says why. The list of the apps is not told
  local moving tag running id rc=0 ONLY_ASKED=1 SPENT="" IMAGES="" VERSION="" ID="" BUILT="" SAYS="" AWAY="" KEYS=()
  IMAGE=""
  read_clock; [ -z "$WHY" ] || return 1   # it decides what is refused and what has to wait
  runs "$1" && faithful "$1" && called_right "$1" || return 1
  moving="$(movers "$1")" || { WHY="${moving#*$'\t'}"; return 1; }
  moving="${moving%%$'\n'*}"
  IMAGE="$(named_image "$moving")" && running="$(runs_on "$1" "$(movers "$1")")" && [ -n "$IMAGE" ] && [ -n "$running" ] || { WHY="$SILENT"; return 1; }
  id="$(awk -F '\t' -v m="$moving" '$1 == m { print $2 }' <<<"$running")"
  tag=latest; if [[ "${IMAGE##*/}" == *:* ]]; then tag="${IMAGE##*:}"; fi
  if floating "$tag"; then newer_digest "$1" "${IMAGE%":$tag"}:$tag" "$id" "$running" || rc=$?
  else newer_tag "$1" "$IMAGE" "$id" || rc=$?; fi
  # The image that was chosen stays: the night will want it.
  [ $rc = 0 ] || { tag="$WHY"; unused "${SPENT:+$1}"; WHY="$tag"; return 1; }
  IMAGE="$(awk -F '\t' -v m="$moving" '$1 == m { print $2 }' <<<"$IMAGES")"
}
stop_try() { # Ctrl+C or a signal: else the copy would lie there until the next night, and nobody would be told what became of the app
  trap : HUP INT TERM
  echo "Stopped. What was tried is cleared away; the app itself stays as it was."
  let_go
  finish_rest 60 || echo "Not all of it could be cleared away: $WHY. Once more: $AGAIN finish"
}
tidy_try() { # APP [IMAGE]: the return codes of "try_app". 2 also if there is nothing to try
  local WHY="" UNREACHED=0 IMAGE="${2:-}" images service name rc=0
  known_app "$1" && at_once || return 2
  begin_work
  trap 'stop_try >/dev/null 2>&1; exit 129' HUP; trap 'stop_try; exit 130' INT; trap 'stop_try; exit 143' TERM
  finish_rest || { echo "It could not be tried: $WHY."; return 2; }
  ! unfinished "$1" || { echo "It could not be tried: its last update was cut off and is not finished. To finish it now: $AGAIN finish"; return 2; }
  able "${NEEDED[@]}" || { echo "Nothing was tried: $WHY. The app was not touched."; return 2; }
  if [ -z "$IMAGE" ]; then
    echo "Looking for the version that a night would take."
    choice "$1" || { echo "Nothing was tried: ${WHY:-$SILENT}. The app was not touched. To try a version of your choice: $AGAIN try $1 IMAGE"; return 2; }
  fi
  images="$(next_images "$1" "$IMAGE")" && read_spec "$1" || { images="${images#*$'\t'}"; echo "Nothing was tried: ${images:-$SILENT}. The app was not touched."; return 2; }
  echo "What would be updated:"
  while IFS=$'\t' read -r service name; do echo "  $service: from $(named_image "$service") to $name"; done <<<"$images"
  echo "It is tried on a copy of the app's data. For that the app is paused for a moment; nothing of it is changed. This may take half an hour."
  UNTRIED=""
  try_app "$1" "$IMAGE" || rc=$?
  # Its present version has proved itself on a copy: the nights need not wait for the end of the week.
  [ "$UNTRIED" != 0 ] || { read_clock; ! untried "$1" || can_try "$1"; }
  return $rc
}
tidy_back() { # APP [--yes]: the return codes of "back_app"
  local WHY="" UNREACHED=0 rc=0
  known_app "$1" && at_once || return 2
  for_a_person
  finish_rest && able "${WAY_BACK[@]}" || { echo "It is not possible to go back: $WHY. Nothing was changed."; return 2; }
  back_app "$1" "${2:-}" || rc=$?
  [ $rc = 2 ] || write_status again
  return $rc
}
