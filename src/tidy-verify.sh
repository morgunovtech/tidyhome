#!/bin/bash
# The check of the disks that reads everything, for src/tidy, which reads this file: functions only. Off unless settings.conf says VERIFY=1,
# for it reads the disks from one end to the other and takes hours. tidyhome-verify.timer calls it on the 8th and the 22nd of a month:
#   scrub   from the 8th on: btrfs reads all files of a disk and compares them with their checksums
#   check   from the 22nd on: an array reads all its disks and compares the copies with each other
# One thing after the other, never two at once, and behind everything else the disks have to do. What did not end well the last time is done on
# either day. btrfs puts right what it has a second good copy of, by itself; an array is only compared. Nothing else is changed.
# How each ended stands in the file "verify" of the state, and src/tidy-health.sh tells it like any other fault of a disk. A check that was broken
# off proves nothing: it is never called well.
VERIFY_SERVICE=tidyhome-verify.service VERIFY_TIMER=tidyhome-verify.timer
# shellcheck disable=SC2034  # for "tidy_off"
VERIFY_STAMP="${TIDYHOME_VERIFY_STAMP:-/var/lib/systemd/timers/stamp-tidyhome-verify.timer}"   # these two: another place only for a test
VERIFY_LOCK="${TIDYHOME_VERIFY_LOCK:-/run/tidyhome-verify.lock}"   # not the lock of the night: that one cannot wait for hours
VERIFY_PACE="${TIDYHOME_VERIFY_PACE:-5}"   # seconds between two looks at the work of the kernel. Fewer only for a test
VERIFY_LATE=$((40 * 86400))   # an older check was left out once

# The file "verify", a line for each thing: KEY ASPECT AT WORD FIGURE [CUT], parted by tabs. KEY is the one of src/tidy-health.sh.
# WORD  ok; mended, btrfs has put right all FIGURE errors; damaged, FIGURE errors are left; differ, in FIGURE sectors the copies are not the
#       same; unfinished, it says nothing
# CUT   when a newer check did not come to its end. That proves nothing, so a fault that was found before stays until a whole check says otherwise
# The file "verify-now" names what is at work: KEY ASPECT DEVICE FOLDER. Who finds it and nobody at work knows that a check was cut off.
verified() { # scrub|check LASTING DEVICE NAME, for "health_look": how its last check ended
  local key now at=0 word=unknown figure=- running=false line="" aspect when said much cut missed="" since=""
  [ "$VERIFY" = 1 ] || return 0
  key="$(health_key "$1" "$2")" now="$(now)"
  while IFS=$'\t' read -r line aspect when said much cut; do
    [ "$line" != "$key" ] || ! whole_numbers "$when" 0 || [[ "$said" != @(ok|mended|damaged|differ|unfinished) ]] || at=$when word=$said figure="${much:--}" missed="$cut"
  done 2>/dev/null <"$STATE/verify"
  line=""; { IFS=$'\t' read -r line _ <"$STATE/verify-now"; } 2>/dev/null
  if [ "$line" = "$key" ]; then if verify_works; then running=true; elif proven "$word"; then missed=1; else word=unfinished figure=-; fi; fi
  # Of one that was never done it is not known how it is. That is nobody's fault until both days of a month have gone by.
  since=$at; [ "$at" != 0 ] || since="$(number verify-since)"
  if [ "$at" -gt $((now + 3600)) ]; then word=unknown   # the clock was wrong then, or is now
  elif [[ "$word" = @(ok|unknown) ]] && [ $running = false ] && [ -n "$since" ] && [ $((now - since)) -gt $VERIFY_LATE ]; then word=overdue; fi
  [[ "$word" != @(ok|overdue) ]] || { figure=never; [ "$at" = 0 ] || figure=$(((now - at) / 86400)); }
  proven "$word" || missed=""
  found "$1" "$2" "$word" "$figure${missed:+ cut}" "$4"
  case "$word" in ok) much=0 ;; mended|damaged|differ) much=$figure ;; *) much=null ;; esac
  item "$1" "$3" "$4" "$(level "$word" "")" "$([[ "$word" = @(ok|unknown) ]] || echo "$word${missed:+ unfinished}")" ",\"last\":$at,\"found\":$much,\"running\":$running"
}
proven() { [[ "$1" = @(mended|damaged|differ) ]]; }   # WORD: a fault that a check has found
verify_works() { # is a check at work? Its lock tells, and that goes with the program, however it ended
  [ -e "$VERIFY_LOCK" ] && ! ( { exec 7<"$VERIFY_LOCK"; } 2>/dev/null && flock -n 7 )
}
verify_since() { # for the night: since when the checks are wanted. By it one that never comes is overdue some day
  if [ "$VERIFY" != 1 ]; then [ ! -e "$STATE/verify-since" ] || [ -n "$DOUBT" ] || rm -f "${STATE:?}/verify-since"
  elif [ -z "$(number verify-since)" ]; then keep verify-since "$(now)"; fi
}
keep_verified() { # KEY ASPECT WORD FIGURE
  local key aspect at word figure cut now mine text=""
  now="$(now)"; mine="$1"$'\t'"$2"$'\t'"$now"$'\t'"$3"$'\t'"$4"
  while IFS=$'\t' read -r key aspect at word figure cut; do
    [[ "$key" =~ ^[0-9a-f]{16}$ ]] && whole_numbers "$at" 0 || continue
    whole_numbers "$cut" 0 || cut=""
    if [ "$key" = "$1" ]; then
      [ "$3" != unfinished ] || ! proven "$word" || mine="$key"$'\t'"$aspect"$'\t'"$at"$'\t'"$word"$'\t'"$figure"$'\t'"$now"
    # A disk that does not come back is forgotten after half a year.
    elif [ $((now - ${cut:-$at})) -lt $((180 * 86400)) ]; then text+=$'\n'"$key"$'\t'"$aspect"$'\t'"$at"$'\t'"$word"$'\t'"$figure${cut:+$'\t'$cut}"; fi
  done 2>/dev/null <"$STATE/verify"
  keep verify "$mine$text" && sync "$STATE/verify" "$STATE" 2>/dev/null
}

tidy_verify() { # for the unit
  local WHY="" places usbs_dev="" half=check day d kind type at name of CHECKED="" FIGURE="" HOW="" _
  ! orphan && [ "$TIDY$HEALTH$VERIFY" = 111 ] || return 0
  { exec 7>"$VERIFY_LOCK"; } 2>/dev/null || { journal "The check of the disks cannot write $VERIFY_LOCK"; return 1; }
  flock -n 7 || { journal "Another check of the disks is still at work: this one does nothing"; return 0; }
  able "${CLEANING[@]}" date journalctl sha256sum || { journal "The disks were not checked: $WHY"; return 1; }
  # Told to stop, it breaks off what the kernel is doing: that would go on without this program.
  trap 'tidy_verify_rest; exit 143' TERM HUP; trap 'tidy_verify_rest; exit 130' INT
  tidy_verify_rest   # the server went out in the middle of one
  day="$(date -d "@$(now)" +%d)"; day="${day#0}"
  [ "$day" -lt 8 ] || [ "$day" -ge 22 ] || half=scrub
  # shellcheck disable=SC2034  # "storage" reads usbs_dev
  ! places="$(usb_disks)" || usbs_dev="$(cut -d' ' -f1 <<<"$places" | tr '\n' ' ')"
  places="$(storage)"
  [ -n "$places" ] || { journal "The disks were not checked: which ones are in use could not be seen"; return 1; }
  while IFS=$'\t' read -r d kind type _ at name <&6; do
    [ -n "$d" ] || continue
    of="$(quote "$name" Disk)"; [ "$kind" != sys ] || of="The built-in disk"
    [ "$type" != btrfs ] || verify_one scrub "$(on_it "$d")" "$d" "$(plain "$at")" "$of" $half
    [ "$kind" != raid ] || [ -z "$(array "$d")" ] || verify_one check "$(lasting_id "$d")" "$d" "" "$of" $half
  done 6<<<"$places"
  trap - TERM HUP INT
}
tidy_verify_rest() { # a check that was cut off: what it has left at work in the kernel is ended, and it counts as none. Only for who has the lock:
  # what "verify-now" names is ours then
  local key="" aspect="" d="" at="" sync="" _
  { IFS=$'\t' read -r key aspect d at <"$STATE/verify-now"; } 2>/dev/null || return 0
  case "$aspect" in
    scrub) [ -z "$at" ] || timeout 60 btrfs scrub cancel "$at" </dev/null >/dev/null 2>&1 ;;
    check)   # a rebuild goes on
      if [[ "$d" =~ ^md[A-Za-z0-9_]+$ ]]; then
        { read -r sync <"$SYS/block/$d/md/sync_action"; } 2>/dev/null
        if [ "$sync" = check ]; then
          { echo idle >"$SYS/block/$d/md/sync_action"; } 2>/dev/null
          # It leaves how far it came, and the next check, whoever asks for it, would begin there.
          for _ in 1 2 3 4 5 6 7 8 9 10; do { read -r sync <"$SYS/block/$d/md/sync_action"; } 2>/dev/null; [ "$sync" = check ] || break; sleep 1 7>&-; done
          { echo 0 >"$SYS/block/$d/md/sync_min"; } 2>/dev/null
        fi
      fi ;;
  esac
  [[ ! "$key" =~ ^[0-9a-f]{16}$ ]] || [[ "$aspect" != @(scrub|check) ]] || keep_verified "$key" "$aspect" unfinished -
  rm -f "${STATE:?}/verify-now"
}
verify_one() { # scrub|check LASTING DEVICE FOLDER NAME HALF: is it its turn, and how did it end
  local key at="" word="" line aspect when said i
  key="$(health_key "$1" "$2")"
  while IFS=$'\t' read -r line aspect when said _; do [ "$line" != "$key" ] || at="$when" word="$said"; done 2>/dev/null <"$STATE/verify"
  # One that was never done waits for its own day: else the two would come in the same night for good.
  [ "$1" = "$6" ] || { [ -n "$word" ] && [ "$word" != ok ]; } || { whole_numbers "$at" 0 && [ $(($(now) - at)) -gt $VERIFY_LATE ]; } || return 0
  CHECKED=unfinished FIGURE=- HOW=""
  if ! at_peace "$3"; then HOW="its array did not come to rest"
  # Not before: what this file names is ended when we are told to stop, and the work that we have waited for is somebody else's.
  elif ! keep verify-now "$key"$'\t'"$1"$'\t'"$3"$'\t'"$4"; then HOW="what is at work could not be written down"
  elif [ "$1" = scrub ]; then read_files "$4"; else compare_copies "$3"; fi
  # First on the disk, then told. And once more with the lock of the night: an installation that is at work now takes a copy of the state with it.
  keep_verified "$key" "$1" "$CHECKED" "$FIGURE" || journal "How the check of $5 ended could not be written down"
  rm -f "${STATE:?}/verify-now"
  case "$CHECKED" in
    ok) journal "$5: the full check ended, and nothing is wrong" ;;
    unfinished) journal "$5: the full check did not come to its end, ${HOW:-it was broken off}" ;;
    *) journal "$(fault_text "$1" "$CHECKED" "$FIGURE" "$5")" ;;
  esac
  # Told now and not in the next night. Second by second: the word to stop is heard in between. Is a night at work all the time, the next one tells it.
  for ((i = 0; i < ${TIDYHOME_WAIT:-600}; i++)); do
    take_lock 1 || continue
    keep_verified "$key" "$1" "$CHECKED" "$FIGURE"; health_night; break
  done
  exec 9>&-
}
at_peace() { # DEVICE: waits until its array is neither rebuilt nor checked by somebody else, for half a day. What is no array is at peace. 1: it did not come to rest
  local sync="" n=0
  while { read -r sync <"$SYS/block/$1/md/sync_action"; } 2>/dev/null && [ "$sync" != idle ]; do
    [ $((n += 1)) -le 8640 ] && sleep "$VERIFY_PACE" 7>&- || return 1
  done
}
read_files() { # FOLDER -> CHECKED, FIGURE and HOW
  local run="$HEALTH_RUN" rc="" line word n=0 mended pid
  [ -d "$run" ] || mkdir -m 700 "$run" 2>/dev/null
  rm -f "${run:?}"/scrub{,.end}
  # Beside this program, so that the word to stop is heard. It writes down itself how it ended: Bash now and then gets that wrong.
  ( LC_ALL=C timeout 172800 btrfs scrub start -B -c3 "$1" </dev/null >"$run/scrub" 2>&1; echo $? >"$run/scrub.end" ) 7>&- &
  pid=$!
  while [ ! -s "$run/scrub.end" ] && kill -0 $pid 2>/dev/null; do sleep "$VERIFY_PACE" 7>&-; done
  { read -r rc <"$run/scrub.end"; } 2>/dev/null
  # For two days at work, or killed: the kernel would go on.
  [[ "$rc" != @(|124|137) ]] || timeout 60 btrfs scrub cancel "$1" </dev/null >/dev/null 2>&1
  # "btrfs scrub status" is not asked: after a start of the server it says "no errors found" of a check that it knows nothing of.
  line="$(sed -n 's/^Error summary: *//p' "$run/scrub" 2>/dev/null | head -n 1)" mended="$(sed -n 's/^ *Corrected: *\([0-9]*\)$/\1/p' "$run/scrub" 2>/dev/null | head -n 1)"
  if ! grep -q '^Status: *finished$' "$run/scrub" 2>/dev/null; then
    HOW="$(grep -iE 'error|cancel|abort' "$run/scrub" 2>/dev/null | head -n 1)"; HOW="${HOW:+btrfs: ${HOW//[[:cntrl:]]/ }}"; HOW="${HOW:-and btrfs does not say why}"
  elif [ "$rc" = 0 ] && [ "$line" = "no errors found" ]; then CHECKED=ok FIGURE=0
  elif [[ "$line" =~ ^[a-z_]+=[0-9]+(\ +[a-z_]+=[0-9]+)*$ ]]; then
    for word in $line; do word="${word#*=}"; n=$((n + 10#${word:0:15})); done
    CHECKED=damaged FIGURE=$n; [ "$rc" != 0 ] || [ "$mended" != "$n" ] || CHECKED=mended
  else HOW="and what btrfs said of it is not understood"; fi
  rm -f "${run:?}"/scrub{,.end}
}
compare_copies() { # DEVICE -> CHECKED, FIGURE and HOW
  local md="$SYS/block/$1/md" since=$EPOCHSECONDS sync="" said="" n="" from="" to="" _
  [ "$(array "$1")" = ok ] || { HOW="for a disk of the array is missing"; return; }
  # A check that was broken off leaves in sync_min how far it came. The next one begins there, and says "done" and "0" of an array whose first half
  # it has not read.
  { echo max >"$md/sync_max" && echo 0 >"$md/sync_min" && read -r from <"$md/sync_min" && read -r to <"$md/sync_max"; } 2>/dev/null
  [ "$from $to" = "0 max" ] || { HOW="for the array could not be told to begin at its start"; return; }
  { echo check >"$md/sync_action"; } 2>/dev/null || { HOW="the array did not begin"; return; }
  sleep "$VERIFY_PACE" 7>&-
  while { read -r sync <"$md/sync_action"; } 2>/dev/null && [ "$sync" = check ]; do sleep "$VERIFY_PACE" 7>&-; done
  # At rest is an array after a whole check and after one that was broken off. Only the kernel says which it was, and its word may take a moment.
  for _ in 1 2 3 4 5; do
    said="$(timeout 60 journalctl -k --since "@$since" -o cat 2>/dev/null | grep -oE "md: $1: (data-)?check (done|interrupted)" | tail -n 1)"
    [ -z "$said" ] || break
    sleep "$VERIFY_PACE" 7>&-
  done
  { read -r n <"$md/mismatch_cnt"; } 2>/dev/null
  if [ "$(array "$1")" != ok ]; then HOW="for a disk of the array went missing"
  elif [ -z "$said" ]; then HOW="or the kernel does not say that it did"
  elif [[ "$said" != *done ]]; then HOW="it was broken off"
  elif [[ ! "$n" =~ ^[0-9]{1,15}$ ]]; then HOW="for what it found cannot be read"
  elif [ "$n" = 0 ]; then CHECKED=ok FIGURE=0
  else CHECKED=differ FIGURE=$n; fi
}
verify_line() { # for "status"
  local next
  [ "$VERIFY" = 1 ] && on_duty || return 0
  [ "$HEALTH" = 1 ] || { echo "The full check of the disks (VERIFY) does nothing: settings.conf says HEALTH=0."; return; }
  if verify_works; then echo "The full check of the disks is at work. To break it off: sudo systemctl stop $VERIFY_SERVICE"; return; fi
  next="$(systemctl show -p NextElapseUSecRealtime --value "$VERIFY_TIMER" 2>/dev/null)"
  if [ -n "$next" ]; then echo "The next full check of the disks: $next"; else echo "The full check of the disks: its timer does not run. Try: $AGAIN on"; fi
}
