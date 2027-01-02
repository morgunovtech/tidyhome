#!/bin/bash
# An hourly report of how this server is, for src/tidy, which reads this file: functions only. Off unless settings.conf names where it goes,
# REPORT_URL, the address of a job of TofsDevOps (https://github.com/morgunovtech/TofsDevOps). That bot shows it beside other servers, and tells
# when no report comes any more: so a server that is down is told of too, which no message from the server itself can do.
# Not the same as NOTIFY_URL: to the bot any plain text that comes to this address means "all is well", a message about a fault too.
# It holds the names of disks, arrays, Macs and apps, and the name of this server; no address, no serial number, no path.
declare -A PART_LEVEL=() PART_TEXT=() PART_GOOD=() PART_COUNT=()
PARTS=("Night service" Apps Arrays Disks "Room on the disks" "Files on btrfs" "Time Machine" "Copy of the settings" "UPS battery")   # no more than the 16 lines the bot takes
worse_of() { # LEVEL LEVEL
  local l
  for l in bad warn unknown ok; do [ "$1" != $l ] && [ "$2" != $l ] || { echo $l; return; }; done
}
part() { # NAME LEVEL SENTENCE: to what is said of this part already. The worst comes first
  local was="${PART_LEVEL[$1]:-ok}"
  PART_COUNT[$1]=$((${PART_COUNT[$1]:-0} + 1))
  if [ "$2" = ok ]; then PART_GOOD[$1]="$3"
  elif [ "$(worse_of "$2" "$was")" = "$2" ] && [ "$2" != "$was" ]; then PART_TEXT[$1]="$3${PART_TEXT[$1]:+; ${PART_TEXT[$1]}}"
  else PART_TEXT[$1]+="${PART_TEXT[$1]:+; }$3"; fi
  PART_LEVEL[$1]="$(worse_of "$2" "$was")"
}
report_made() { # the JSON of the report
  local aspect word figure name of kind line at rc=0 lines=() host="" l
  PART_LEVEL=() PART_TEXT=() PART_GOOD=() PART_COUNT=()
  # The night
  line="$(tidy_line)"; line="${line%%$'\n'*}"; line="${line%%. Back:*}"; line="${line%%. Why:*}"; line="${line%.}"
  read -r at word < <(last_word)
  if [ "$(systemctl is-failed "$TIDY_SERVICE" 2>/dev/null)" = failed ] || ! on_duty; then part "Night service" warn "$line"
  # From its first step a night is "unknown" until it has come to its end: as long as it works that is no fault.
  elif [ "$(told state)" = busy ] && at_work $(($(now) - $(told at) + 0)); then part "Night service" ok "at work now"
  elif [ "$word" = unknown ]; then part "Night service" warn "$line"
  elif [ -n "$at" ] && [ $(($(now) - at)) -gt $((2 * 86400 + 43200)) ]; then part "Night service" warn "no night came for $(many $((($(now) - at) / 86400)) day days)"
  else part "Night service" ok "$line"; fi
  line="$(updates_told)" || rc=1
  if [ $rc = 1 ]; then
    line="" RECORDS=(); read_records
    for l in ${RECORDS[@]+"${RECORDS[@]}"}; do IFS=$'\t' read -r name word _ <<<"$l"; [[ "$word" != @(fell|down) ]] || line+="${line:+, }$(title_of "$name")"; done
    part Apps bad "down after an update: $line"
  elif [ -n "$line" ]; then line="${line%%$'\n'*}"; line="${line%%. Which*}"; line="${line#Updates of apps: }"; part Apps ok "${line%.}"; fi
  if [ "$UPDATE" = 1 ] && on_duty; then
    line="" RECORDS=(); read_records
    for l in ${RECORDS[@]+"${RECORDS[@]}"}; do IFS=$'\t' read -r name word _ <<<"$l"; [ "$word" != stale ] || line+="${line:+, }$(title_of "$name")"; done
    [ -z "$line" ] || part Apps warn "not updated for a long time: $line"
  fi
  # The disks. Without them the copy of the settings is still looked at: nothing else would tell that there is none
  if [ "$HEALTH" = 1 ] || [ -n "$SETTINGS_COPY" ] || [ "$COPY_WRONG" = 1 ]; then
    # shellcheck disable=SC2034  # ITEMS is read by "look_at_copy" and what it calls, of src/tidy-disks.sh and src/tidy-copy.sh
    if [ "$HEALTH" = 1 ]; then health_look; else ITEMS="" FOUND="" NOT_SEEN="" ON_USB=""; if_there look_at_copy; fi
    while IFS=$'\t' read -r _ aspect word figure name; do
      case "$aspect" in
        array|check) of=Arrays ;; disk|there|write) of=Disks ;; room) of="Room on the disks" ;; btrfs|scrub) of="Files on btrfs" ;;
        mac) of="Time Machine" ;; copy) of="Copy of the settings" ;; ups) of="UPS battery" ;; *) continue ;;
      esac
      kind=""; [[ $'\n'"$ON_USB" != *$'\n'"$name"$'\n'* ]] || kind=usb
      case "$word" in
        ok) part "$of" ok "$name: $(well_part "$aspect" "$figure")" ;;
        unknown) part "$of" unknown "$(unknown_text "$aspect" "$name")" ;;
        *) part "$of" "$(level "$word" "$kind")" "$(fault_text "$aspect" "$word" "$figure" "$name")" ;;
      esac
    done <<<"$FOUND"
    for name in $(tr ' ' '\n' <<<"$NOT_SEEN" | sort -u); do
      of=Disks; [ "$name" != macs ] || of="Time Machine"; part "$of" unknown "$(unseen_text "$name")"
    done
  fi
  for name in "${PARTS[@]}"; do
    l="${PART_LEVEL[$name]:-}"
    [ -n "$l" ] || continue
    if [ "$l" != ok ]; then line="${PART_TEXT[$name]}"; elif [ "${PART_COUNT[$name]}" = 1 ]; then line="${PART_GOOD[$name]}"; else line="nothing wrong"; fi
    case "$l" in bad) l=critical ;; warn) l=warning ;; esac
    lines+=("$name" "$l" "$line")
  done
  { read -r host <"$PROC/sys/kernel/hostname"; } 2>/dev/null
  jq -cn --arg host "$(quote "$host" ZimaOS)" '$ARGS.positional as $a
    | [range(0; $a | length; 3) | {name: $a[.], level: $a[. + 1], text: ($a[. + 2] | if length > 120 then .[0:119] + "…" else . end)}
        | if .name == "Time Machine" or .name == "Copy of the settings" then .topic = "backup" else . end] as $items
    | {title: ("TidyHome, " + $host)[0:40], kind: "server", items: $items, heartbeat: ($items | all(.level != "critical"))}' --args "${lines[@]}"
}
tidy_report() { # [--show], for the unit; and for a person who wants to read it: then it is printed and not sent
  local WHY="" text
  if [ "${1:-}" != --show ]; then
    ! orphan && [ "$TIDY" = 1 ] && [ -n "$REPORT_URL" ] || return 0
  fi
  able "${CLEANING[@]}" date sha256sum || { journal "No report was made: $WHY"; return 1; }
  # The name of an app stands in its compose file, and that is read at a desk where passwords lie. So at one of its own: a night may be at work at the
  # other. Not "local" in "report_made": at the end of this shell LOCK would be the real one again, and the desk of that night would go.
  text="$(LOCK="$LOCK-report-$$"; trap clear_desk EXIT; trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM; report_made)" && [ -n "$text" ] || { journal "No report was made: it could not be written as JSON"; return 1; }
  if [ "${1:-}" = --show ]; then jq . <<<"$text"; return; fi
  [ -d "$HEALTH_RUN" ] || mkdir -m 700 "$HEALTH_RUN" 2>/dev/null
  if post_out "$REPORT_URL" application/json "$text" 3; then echo "$(now) ok" >"$HEALTH_RUN/reported"; return; fi
  echo "$(now) ${SENT:-000}" >"$HEALTH_RUN/reported"
  # No fault of this service: the bot itself notices that none comes.
  journal "The report to REPORT_URL did not go out: $(report_why "$SENT")"
}
report_why() { # the answer of the bot
  case "$1" in
    000|"") echo "no answer" ;;
    400) echo "the bot did not understand it (400)" ;;
    403) echo "the bot does not know this address (403)" ;;
    404) echo "the bot has no such job (404)" ;;
    *) echo "the answer was $1" ;;
  esac
}
report_line() { # for "status"
  local at="" said=""
  [ "$REPORT_WRONG" = 0 ] || { echo "REPORT_URL in settings.conf is not the address of a job of TofsDevOps (…/api/heartbeat/…): no report goes out."; return; }
  [ -n "$REPORT_URL" ] && on_duty || return 0
  { read -r at said <"$HEALTH_RUN/reported"; } 2>/dev/null
  echo "Each hour a report goes to $(cut -d/ -f1-3 <<<"$REPORT_URL")$(
    if ! whole_numbers "$at" 0; then echo ", none since the server was started"
    elif [ "$said" = ok ]; then echo ", the last one $(ago $(($(now) - at)))"
    else echo ". The last one did not go out: $(report_why "$said")"; fi)"
}
