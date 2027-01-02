#!/bin/bash
# What is told of the health of the disks, to whom and when, for src/tidy, which reads this file: functions only. The disks are looked at
# once a night before anything else is done, and whenever somebody asks: "tidyhome tidy health", with --json for another program.
#   array   a disk is missing, it did not start, it is gone     disk    what the disk says of itself (SMART), and its own test
#   room    how full it is                                      write   it can only be read
#   btrfs   the errors that btrfs has counted                   there   it does not answer, is not open or is gone
#   mac     how old the last Time Machine copy of a Mac is      ups     its battery, if "zima-nut" measures it
#   scrub, check   how the last full check ended, see src/tidy-verify.sh          copy    the copy of the settings, see src/tidy-copy.sh
# How the disks are, and the words about a fault, are of src/tidy-disks.sh. What could not be looked at is "unknown", never "ok".
FORGOTTEN=30   # nights after which what is gone is no more waited for
CALM=7         # nights in which a disk that was full or hot has to be well, before the next time is told as a new one

weight() { # WORD -> how bad it is among the words of its aspect. 0: it is well
  case "$1" in
    rebuild|hot|filling|late|mended|unfinished|overdue|uncopied) echo 1 ;;
    worn|degraded|full|old|readonly|errors|silent|unmounted|damaged|differ|outdated|aging) echo 2 ;;
    sectors|stopped) echo 3 ;;
    failing|gone) echo 4 ;;
    *) echo 0 ;;
  esac
}

# --- the word that a fault is over
well_text() { # ASPECT NAME
  case "$1" in
    array) echo "$2: the array is whole again" ;;
    disk) echo "$2: it is well again" ;;
    room) echo "$2 has room again" ;;
    write) echo "$2 can be written to again" ;;
    btrfs) echo "$2: btrfs counts no errors any more" ;;
    there) echo "$2 is there again" ;;
    mac) echo "$2: Time Machine has made a copy again" ;;
    scrub|check) echo "$2: a new full check has found nothing wrong" ;;
    copy) echo "$2 was made again" ;;
  esac
}

# --- what was told, the file "health", a line for each fault:
#   KEY ASPECT WORD NOW FIGURE WELL OWED TRIES NAME, parted by tabs
# WORD    the worst one that was told. NOW: how it is, "ok" when it is over
# FIGURE  how many errors were told, or what stands in the text
# WELL    for how many nights it has been over or was not seen. OWED: "fault" or "well", the word that did not go out yet, "unheard", the fault was given up after seven nights, else "-". TRIES: in how many nights
# A fault is told once, and again only when its word gets worse or the errors have doubled. "unknown" begins nothing and ends nothing.
declare -gA HEALTH_OF=()
read_health() {
  local key rest
  HEALTH_OF=()
  while IFS=$'\t' read -r key rest; do [[ "$key" =~ ^[0-9a-f]{16}$ ]] && [[ "$rest" =~ ^[a-z]+($'\t'[^$'\t']+){7}$ ]] && HEALTH_OF[$key]="$rest"; done 2>/dev/null <"$STATE/health"
}
keep_health() {
  local key text=""
  for key in ${HEALTH_OF[@]+"${!HEALTH_OF[@]}"}; do text+="$key"$'\t'"${HEALTH_OF[$key]}"$'\n'; done
  keep health "${text%$'\n'}" && sync "$STATE/health" "$STATE" 2>/dev/null
}
set_health() { local key="$1" IFS=$'\t'; shift; HEALTH_OF[$key]="$*"; }   # KEY ASPECT WORD NOW FIGURE WELL OWED TRIES NAME
health_night() { # never ends the night: what goes wrong here is a line in the journal
  local WHY="" key aspect word figure name faults=0 unknown=0 cards=() gone
  [ "$HEALTH" = 1 ] || { health_off; return 0; }
  able "${CLEANING[@]}" date sha256sum || { journal "The health of the disks was not looked at: $WHY"; return 0; }
  health_look
  # Just after a start of the server a disk may come late.
  if [ "$(ticks)" -lt "$WARM" ] && grep -qE $'\t(gone|unmounted|stopped|silent)\t' <<<"$FOUND"; then while [ "$(ticks)" -lt "$WARM" ] && sleep 10; do :; done; health_look; fi
  read_health
  while IFS=$'\t' read -r key aspect word figure name; do
    [ -n "$key" ] || continue
    case "$word" in unknown) unknown=$((unknown + 1)) ;; ok) ;; *) faults=$((faults + 1)) ;; esac
    weigh "$key" "$aspect" "$word" "$figure" "$name"
  done <<<"$FOUND"
  unseen
  remember_places
  due_cards
  # First on the disk, then told: a power cut may repeat a word, not lose it.
  keep_health || { journal "What was found out about the health of the disks could not be written down"; }
  show_cards
  tell_health
  gone="${NOT_SEEN//[^ ]/}"
  keep health-last "$(now) $faults $((unknown + ${#gone}))"
}
weigh() { # KEY ASPECT WORD FIGURE NAME, in "health_night": what follows from it -> HEALTH_OF and "cards"
  local aspect worst was figure well owed tries name worse=0
  IFS=$'\t' read -r aspect worst was figure well owed tries name <<<"${HEALTH_OF[$1]:-}"
  [ "$3" != unknown ] || return 0
  if [ -z "$worst" ]; then
    # A spare copy that is being made is no fault by itself: so it goes after a power cut, and after a new disk. Nor is a disk that fills up:
    # the home screen shows it amber, and a word is for the one that is almost full.
    [[ "$3" != @(ok|rebuild|filling) ]] || return 0
    set_health "$1" "$2" "$3" "$3" "$4" 0 fault 0 "$5"; cards+=("$1"); return
  fi
  if [ "$3" = ok ]; then
    if [ "$was" != ok ]; then
      # Who never heard of it needs no word that it is over.
      if [[ "$owed" = @(fault|unheard) ]]; then owed=-; else owed=well; fi
      cards+=("$1") well=0 tries=0
    fi
    set_health "$1" "$2" "$worst" ok "$figure" $((well + 1)) "$owed" "$tries" "$5"; return
  fi
  [ "$(weight "$3")" -le "$(weight "$worst")" ] || worse=1
  [ "$3" != errors ] || { [ "$figure" -gt 0 ] && [ "$4" -ge $((2 * figure)) ]; } 2>/dev/null && [ "$3" = errors ] && worse=1
  # It is back. What only goes up and down around a limit is not told each time.
  [ "$was" != ok ] || [[ "$worst" = @(hot|full) ]] || worse=1
  if [[ "$3" = @(rebuild|filling) ]]; then worse=0; fi
  [ $worse = 0 ] && [ "$3" = "$was" ] || cards+=("$1")
  [ $worse = 0 ] || owed=fault tries=0 worst="$3"
  [ "$owed" != well ] || owed=-
  # The number that was told stays, or a few errors each night would never be twice as many.
  [ "$3" = errors ] && [ $worse = 0 ] || figure="$4"
  set_health "$1" "$2" "$worst" "$3" "$figure" 0 "$owed" "$tries" "$5"
}
unseen() { # what was told and is not there tonight (a USB disk that was unplugged, the image of a Mac that was deleted), and what has been over for long enough
  local key aspect worst was figure well owed tries name limit
  for key in ${HEALTH_OF[@]+"${!HEALTH_OF[@]}"}; do
    IFS=$'\t' read -r aspect worst was figure well owed tries name <<<"${HEALTH_OF[$key]}"
    if [[ $'\n'"$FOUND" = *$'\n'"$key"$'\t'* ]]; then
      limit=1; [[ "$worst" != @(hot|full) ]] || limit=$CALM
    else
      # Could they not be looked at, nothing is known.
      [ "$aspect" != mac ] || [[ "$NOT_SEEN" != *macs* ]] || continue
      [[ "$aspect" = @(mac|disk) ]] || [[ "$NOT_SEEN" != *files* ]] || continue
      [ "$aspect" != disk ] || [[ "$NOT_SEEN" != *disks* ]] || continue
      [[ "$aspect" != @(scrub|check) ]] || [[ "$NOT_SEEN" != *checks* ]] || continue
      [ "$aspect" != copy ] || [[ "$NOT_SEEN" != *copy* ]] || continue
      limit=$FORGOTTEN owed=-
      [ "$was" = ok ] || { cards+=("$key"); was=ok well=0; }
      well=$((well + 1)); set_health "$key" "$aspect" "$worst" ok "$figure" "$well" - 0 "$name"
    fi
    [ "$was" != ok ] || [ "$owed" != - ] || [ "$well" -lt "$limit" ] || unset "HEALTH_OF[$key]"
  done
}
remember_places() { # the arrays and the disks inside the server: a later night misses them. What is gone is waited for only so long
  local key aspect nights name text=""
  [[ "$NOT_SEEN" != *files* ]] || return 0
  while IFS=$'\t' read -r key aspect name; do [ -z "$key" ] || text+="$key"$'\t'"$aspect"$'\t0\t'"$name"$'\n'; done <<<"$HERE_NOW"
  while IFS=$'\t' read -r key aspect nights name; do
    [[ "$text" != *"$key"* ]] && [[ "$nights" =~ ^[0-9]{1,3}$ ]] && [ "$nights" -lt $FORGOTTEN ] && [[ $'\n'"$FOUND" = *$'\n'"$key"$'\t'"$aspect"$'\t'gone$'\t'* ]] || continue
    text+="$key"$'\t'"$aspect"$'\t'"$((nights + 1))"$'\t'"$name"$'\n'
  done 2>/dev/null <"$STATE/health-seen"
  keep health-seen "${text%$'\n'}"
}
# The notices that ZimaOS has not taken yet, the file "health-cards": "KEY again" was never shown and comes by all means, "KEY follow" is another word for
# one that is there. Written before the first is put, so a power cut loses none.
declare -gA DUE=()
due_cards() { # those of earlier nights, and "cards" of this one
  local key how text=""
  DUE=()
  while read -r key how; do [[ "$key $how" =~ ^[0-9a-f]{16}\ (again|follow)$ ]] && DUE[$key]=$how; done 2>/dev/null <"$STATE/health-cards"
  for key in ${cards[@]+"${cards[@]}"}; do
    [ "$(cut -f6 <<<"${HEALTH_OF[$key]:-}")" != fault ] || DUE[$key]=again
    DUE[$key]=${DUE[$key]:-follow}
  done
  for key in ${DUE[@]+"${!DUE[@]}"}; do text+="$key ${DUE[$key]}"$'\n'; done
  keep health-cards "${text%$'\n'}" || journal "Which notices about the health of the disks are to be put could not be written down"
}
show_cards() {
  local key left=""
  for key in ${DUE[@]+"${!DUE[@]}"}; do health_card "$key" "${DUE[$key]}" || left+="$key ${DUE[$key]}"$'\n'; done
  keep health-cards "${left%$'\n'}"
}
health_card() { # KEY again|follow: the notice of ZimaOS follows how it is now. One that a person has closed comes back only with something worse. 1: ZimaOS did not take it
  local aspect worst was figure name id="tidyhome:health:$1"
  IFS=$'\t' read -r aspect worst was figure _ _ _ name <<<"${HEALTH_OF[$1]:-$'-\t-\tok\t-\t0\t-\t0\t-'}"
  if [ "$was" = ok ]; then bus DELETE "/ysk/$id" >/dev/null && return 0; [ ! -e "$BUS" ] || journal "ZimaOS did not take a notice away"; return 1; fi
  if [ "$2" = follow ] && [[ "$worst" != @(hot|full) ]]; then
    card_there "$id" || case $? in 1) return 0 ;; *) [ ! -e "$BUS" ] || journal "ZimaOS did not tell which notices it shows"; return 1 ;; esac
  fi
  card_put "$id" "$(fault_text "$aspect" "$was" "$figure" "$name")" || { journal "ZimaOS did not keep a notice about the health of a disk"; return 1; }
}
tell_health() { # the words that are owed. An address that does not answer for the first one is not asked for the next
  local key aspect worst was figure well owed tries name text silent=0
  for key in ${HEALTH_OF[@]+"${!HEALTH_OF[@]}"}; do
    IFS=$'\t' read -r aspect worst was figure well owed tries name <<<"${HEALTH_OF[$key]}"
    [[ "$owed" != @(-|unheard) ]] || continue
    if [ "$owed" = well ]; then text="$(well_text "$aspect" "$name")"; else text="$(fault_text "$aspect" "$was" "$figure" "$name")"; fi
    if [ $silent = 0 ] && send_word "$text" $((tries == 0 ? 2 : 1)); then owed=- tries=0
    else
      silent=1 tries=$((tries + 1))
      [ $tries -lt 7 ] || { journal "For seven nights no message about the health of a disk went out, and none is tried any more"; [ "$owed" = fault ] && owed=unheard || owed=-; tries=0; }
    fi
    set_health "$key" "$aspect" "$worst" "$was" "$figure" "$well" "$owed" "$tries" "$name"
  done
  keep_health || journal "Which messages about the health of the disks went out could not be written down"
}
health_off() { # switched off: what was told may be wrong by tomorrow
  [ -e "$STATE/health" ] || [ -e "$STATE/health-last" ] || return 0
  [ ! -s "$STATE/health" ] || bus DELETE /ysk/tidyhome:health: >/dev/null || [ ! -e "$BUS" ] || { journal "ZimaOS did not take a notice away"; return 0; }   # the files stay: the next time it is tried again
  rm -f "${STATE:?}"/{health,health-last,health-seen,health-cards,verify-since}
}

# --- for who asks
tidy_health() { # [--json]. Needs no lock, changes nothing and tells nobody. 1: something is bad (never with --json: there only an answer counts)
  local WHY="" aspect word figure name _ bad=0 line
  able "${CLEANING[@]}" date sha256sum || { echo "The health of the disks could not be looked at: $WHY." >&2; return 2; }
  health_look
  if [ "${1:-}" = --json ]; then
    line="$(for name in $NOT_SEEN; do echo "$name"; done | sort -u | sed 's/.*/"&"/' | paste -sd , -)"
    line="{\"version\":\"$VERSION\",\"at\":$(now),\"items\":[$ITEMS],\"unknown\":[$line]}"
    jq -ce . <<<"$line" || { echo "The health of the disks could not be told as JSON." >&2; return 2; }
    return 0
  fi
  while IFS=$'\t' read -r _ aspect word figure name; do
    [ -n "$aspect" ] || continue
    case "$word" in
      ok) line="$name: $(well_part "$aspect" "$figure")"; printf '  ok  %s\n' "$line" ;;
      unknown) printf '  ?   %s\n' "$(unknown_text "$aspect" "$name")" ;;
      *) bad=1; printf '  !   %s\n' "$(fault_text "$aspect" "$word" "$figure" "$name")" ;;
    esac
  done <<<"$FOUND"
  for name in $(tr ' ' '\n' <<<"$NOT_SEEN" | sort -u); do
    echo "  ?   $(unseen_text "$name")"
  done
  return $bad
}
health_faults() { # for "status": a line for each fault that was told and is not over
  local line at was said name
  read_health
  for line in ${HEALTH_OF[@]+"${!HEALTH_OF[@]}"}; do
    IFS=$'\t' read -r at _ was said _ _ _ name <<<"${HEALTH_OF[$line]}"
    [ "$was" = ok ] || ! on_duty || echo "  $(fault_text "$at" "$was" "$said" "$name")"
  done
}
health_line() { # for "check" and "status": without names, people paste it into public issues
  local at="" faults="" unknown="" say
  [ -f "$UNITS/$TIDY_TIMER" ] && { [ ! -d "$STATE" ] || [ -r "$STATE" ]; } && on_duty || return 0   # "tidy_line" says it
  [ "$HEALTH" = 1 ] || { echo "Health of the disks: not looked at, settings.conf says so (HEALTH)."; return; }
  { read -r at faults unknown <"$STATE/health-last"; } 2>/dev/null
  [[ "$at $faults $unknown" =~ ^[1-9][0-9]*\ [0-9]+\ [0-9]+$ ]] || { echo "Health of the disks: no night has looked at it yet."; return; }
  if [ "$faults" = 0 ]; then say="nothing wrong"; else say="$(many "$faults" "thing is" "things are") not well"; fi
  [ "$unknown" = 0 ] || say+=", $(many "$unknown" "thing" "things") could not be looked at"
  say+=" ($(ago $(($(now) - at))))"
  if [ "$faults$unknown" = 00 ]; then echo "Health of the disks: $say."; else echo "Health of the disks: $say. Which: $AGAIN health"; fi
}

: "${READ_TO_END:=1}"   # the last line: by it src/tidy knows that nothing of this file is missing
