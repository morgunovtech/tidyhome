#!/bin/bash
# How the disks of the server are, for src/tidy, which reads this file: functions only. Looked at once a night before anything else is done,
# and whenever somebody asks: "tidyhome tidy health", with --json for another program.
#   array   a disk is missing, it did not start, it is gone     disk    what the disk says of itself (SMART), and its own test
#   room    how full it is                                      write   it can only be read
#   btrfs   the errors that btrfs has counted                   there   it does not answer, is not open or is gone
#   mac     how old the last Time Machine copy of a Mac is      ups     its battery, if "zima-nut" measures it
#   scrub, check   how the last full check ended, see src/tidy-verify.sh          copy    the copy of the settings, see src/tidy-copy.sh
# The rules about arrays, disks and room are those of the page and stand in src/tidyhome. What could not be looked at is "unknown", never "ok".
# No sleeping disk is woken: of it counts what it said last. Nothing is changed on any disk.
HEALTH_RUN="${TIDYHOME_HEALTH_RUN:-/run/tidyhome-health}"   # the last answers of disks that sleep now: only until the server restarts
SMB="${TIDYHOME_SMB:-/etc/samba}"   # both: another place only for a test
LATE=$((7 * 86400)) OLD_COPY=$((30 * 86400))   # a Mac that is away for a weekend, or for a holiday
FORGOTTEN=30   # nights after which what is gone is no more waited for
CALM=7         # nights in which a disk that was full or hot has to be well, before the next time is told as a new one

ITEMS="" FOUND="" NOT_SEEN=""   # JSON for who asks; a line for each thing looked at, "KEY ASPECT WORD FIGURE NAME"; what could not even be listed
HERE_NOW=""   # a line for each thing that would be missed, "KEY ASPECT NAME"
ON_USB=""     # a line for each disk on USB, its name
health_key() { printf '%s %s' "$1" "$2" | sha256sum | cut -c1-16; }   # ASPECT LASTING: no serial number is kept, only a sum of it
lasting_id() { # DEVICE -> what stays the same when the next start of the server gives the disk another letter
  local f v=""
  for f in device/wwid wwid device/cid md/uuid; do { read -r v <"$SYS/block/$1/$f"; } 2>/dev/null && [ -n "$v" ] && break; done
  echo "${v:-$1}"
}
found() { # ASPECT LASTING WORD FIGURE NAME
  FOUND+="$(health_key "$1" "$2")"$'\t'"$1"$'\t'"$3"$'\t'"${4:--}"$'\t'"$5"$'\n'
}
weight() { # WORD -> how bad it is among the words of its aspect. 0: it is well
  case "$1" in
    rebuild|hot|filling|late|mended|unfinished|overdue|uncopied) echo 1 ;;
    worn|degraded|full|old|readonly|errors|silent|unmounted|damaged|differ|outdated|aging) echo 2 ;;
    sectors|stopped) echo 3 ;;
    failing|gone) echo 4 ;;
    *) echo 0 ;;
  esac
}
level() { # WORD KIND -> ok, unknown, warn or bad. Of a USB disk that is not there or cannot be written the page says "warn" too: it may be meant so
  case "$1" in
    ok|first) echo ok ;;
    rebuild|hot|worn|sectors|filling|late|mended|unfinished|overdue|uncopied|aging) echo warn ;;
    silent|readonly) [ "$2" = usb ] && echo warn || echo bad ;;
    unknown) echo unknown ;;
    *) echo bad ;;
  esac
}
item() { # KIND ID NAME LEVELS WORDS MORE: a thing in the JSON. The worst level counts; MORE is JSON that begins with a comma
  local l state=ok w words=""
  for l in ok unknown warn bad; do [[ " $4 " != *" $l "* ]] || state=$l; done
  for w in $5; do words+="${words:+,}\"$w\""; done
  ITEMS+="${ITEMS:+,}{\"kind\":\"$1\",\"id\":\"$(quote "$2" "")\",\"name\":\"$(quote "$3" "")\",\"state\":\"$state\",\"words\":[$words]$6}"
}

health_look() { # fills ITEMS, FOUND and NOT_SEEN
  # "examine" and "health" of src/tidyhome keep the answers of the disks in $RUN. Here in a folder of its own: that of the screen goes with the screen.
  local RUN="$HEALTH_RUN" usbs_dev="" usb_known=1 places HOLDS=""
  ITEMS="" FOUND="" NOT_SEEN="" HERE_NOW="" ON_USB=""
  [ -d "$RUN" ] || mkdir -m 700 "$RUN" 2>/dev/null
  # shellcheck disable=SC2034  # "storage" reads usbs_dev
  if places="$(usb_disks)"; then usbs_dev="$(cut -d' ' -f1 <<<"$places" | tr '\n' ' ')"; else usb_known=0; fi
  places=""; [ ! -r "$PROC/mounts" ] || places="$(storage)"
  # Not one place, and ZimaOS has at least /DATA: then nothing is gone, it was only not seen.
  if [ -n "$places" ]; then look_at_places "$places"; look_at_gone; else NOT_SEEN+=" files"; fi
  look_at_disks
  look_at_macs
  look_at_copy
  look_at_battery
}
look_at_places() { # LINES of "storage": arrays and what is on them, and the other disks
  local d kind type opts at name of id words levels used free all bs room n more
  while IFS=$'\t' read -r d kind type opts at name; do
    [ -n "$d" ] || continue
    name="$(quote "$name" Disk)"; of="$name"; [ "$kind" != sys ] || of="The built-in disk"
    while read -r n; do HOLDS+="$n"$'\t'"$([ -n "$(array "$d")" ] && echo array || echo -)"$'\t'"$of"$'\n'; done < <(members "$d")
    [ "$kind" != usb ] || ON_USB+="$of"$'\n'
    [ "$kind" != raid ] || look_at_array "$d" "$of"
    id="$(on_it "$d")" words="" levels=ok n=""
    if [ "$type" = - ]; then
      # Something else may lie on it, as an encrypted volume: then ZimaOS opens that one.
      if [ -z "$(ls "$SYS/block/$d/holders" 2>/dev/null)" ] && ! unstarted "$SYS/block/$d/md"; then
        found there "$(lasting_id "$d")" unmounted "" "$of"; item files "$d" "$of" bad unmounted ',"type":"","used":null,"free":0,"errors":null'
      fi
      continue
    fi
    used=null free=0
    if read -r all free bs < <(timeout 3 stat -f -c '%b %a %S' "$(plain "$at")" 2>/dev/null) && [ "${all:-0}" -gt 0 ]; then
      used=$(((all - free) * 100 / all)) free=$((free * bs)) room="$(fullness $used $free)"
      found there "$id" ok "" "$of"; found room "$id" "${room:-ok}" "$free" "$of"
      [ -z "$room" ] || { words+=" $room" levels+=" $(level "$room" "$kind")"; }
    else free=0; found there "$id" silent "" "$of"; words+=" silent" levels+=" $(level silent "$kind")"; fi
    if shut_off "$d" "$kind" "$type" "$opts"; then
      found write "$id" readonly "" "$of"; words+=" readonly" levels+=" $(level readonly "$kind")"
    else found write "$id" ok "" "$of"; fi
    if [ "$type" = btrfs ]; then
      n="$(btrfs_errors "$d")"
      if [ -z "$n" ]; then found btrfs "$id" unknown "" "$of"; levels+=" unknown"
      elif [ "$n" != 0 ]; then found btrfs "$id" errors "$n" "$of"; words+=" errors" levels+=" bad"
      else found btrfs "$id" ok 0 "$of"; fi
      verified scrub "$id" "$d" "$of"
    fi
    more=",\"type\":\"$(quote "$type" "")\",\"used\":$used,\"free\":$free,\"errors\":${n:-null}"
    item files "$d" "$of" "$levels" "$words" "$more"
    # What can be pulled out is not missed: USB disks and memory cards. And if the system did not tell which these are, nothing is noted.
    [ "$kind" = disk ] && [ "$usb_known" = 1 ] && [[ "$d" != mmcblk* ]] && [ "$(cat "$SYS/block/$(members "$d" | head -1)/removable" 2>/dev/null)" != 1 ] || continue
    HERE_NOW+="$(health_key there "$id")"$'\t'there$'\t'"$of"$'\n'
  done <<<"$1"
}
on_it() { # DEVICE -> the number of the filesystem on it: another one in the same place is another one
  local n; n="$(uuid "/dev/$1")"; echo "${n:-$1}"
}
shut_off() { # DEVICE KIND TYPE OPTIONS: nothing can be written. After an error the system itself shuts a disk so; newer ext4 says it in a word of its own
  local shut=""
  case "$3" in iso9660|udf|squashfs|erofs) return 1 ;; esac   # made so
  { read -r shut <"$SYS/class/block/$1/ro"; } 2>/dev/null
  [ "$2" != usb ] || [ "$shut" != 1 ] || return 1   # a stick or a card with its switch on
  [ "$shut" = 1 ] || [[ ",$4," = *,@(ro|emergency_ro|shutdown),* ]]
}
btrfs_errors() { # DEVICE -> how many errors btrfs has counted on all its disks since somebody set the count back; nothing: not known. From memory, no disk is asked
  local dir f k v n=0 seen=0
  for dir in "$SYS"/fs/btrfs/*/; do
    [ -e "${dir}devices/$1" ] || continue
    for f in "$dir"devinfo/*/error_stats; do
      while read -r k v; do [ -n "$k" ] && [[ "$v" =~ ^[0-9]{1,15}$ ]] || return 0; n=$((n + v)) seen=1; done 2>/dev/null <"$f" || return 0
    done
  done
  [ $seen = 0 ] || echo $n
}
look_at_array() { # DEVICE NAME
  local md="$SYS/block/$1/md" word lost="" sync="" did=0 total=0 pct=null job="" key list
  word="$(array "$1")"
  [ -n "$word" ] || return 0   # without a spare copy there is nothing to lose
  ! unstarted "$md" || word=stopped
  { read -r lost <"$md/degraded"; read -r sync <"$md/sync_action"; } 2>/dev/null
  case "$sync" in check|repair) job=check ;; recover|resync|reshape) job=rebuild ;; esac
  if [ -n "$job" ]; then { read -r did _ total <"$md/sync_completed"; } 2>/dev/null; { [ "$((total + 0))" -gt 0 ] && pct=$((did * 100 / total)); } 2>/dev/null || pct=null; fi
  key="$(lasting_id "$1")"
  found array "$key" "$word" "" "$2"
  HERE_NOW+="$(health_key array "$key")"$'\t'array$'\t'"$2"$'\n'
  list="$(members "$1" | sed 's/.*/"&"/' | paste -sd , -)"
  [[ "$lost" =~ ^[0-9]{1,3}$ ]] || lost=null
  item array "$1" "$2" "$(level "$word" raid)" "$([[ "$word" = @(ok|unknown) ]] || echo "$word")" ",\"missing\":$lost,\"disks\":[$list],\"job\":\"$job\",\"done\":$pct"
  verified check "$key" "$1" "$2"
}
look_at_gone() { # an array or a disk inside the server that a night has seen and that is not there now
  local key aspect nights name anew="" seen=""
  # shellcheck disable=SC2153  # STATE is of src/tidy
  { seen="$(<"$STATE/health-seen")"; } 2>/dev/null
  # Made anew it has another number and the same name: so each newcomer stands for one that is gone, and a disk that was there before for none.
  while IFS=$'\t' read -r key aspect name; do [ -z "$key" ] || [[ "$seen" = *"$key"* ]] || anew+="$aspect"$'\t'"$name"$'\n'; done <<<"$HERE_NOW"
  while IFS=$'\t' read -r key aspect nights name; do
    [[ "$key" =~ ^[0-9a-f]{16}$ ]] && [[ "$aspect" = @(array|there) ]] && [ -n "$name" ] || continue
    [[ $'\n'"$FOUND" != *$'\n'"$key"$'\t'* ]] || continue
    if [[ $'\n'"$anew" = *$'\n'"$aspect"$'\t'"$name"$'\n'* ]]; then anew=$'\n'"$anew"; anew="${anew/$'\n'"$aspect"$'\t'"$name"$'\n'/$'\n'}"; continue; fi
    FOUND+="$key"$'\t'"$aspect"$'\t'gone$'\t-\t'"$name"$'\n'
    if [ "$aspect" = array ]; then item array "" "$name" bad gone ',"missing":null,"disks":[],"job":"","done":null'
    else item files "" "$name" bad gone ',"type":"","used":null,"free":0,"errors":null'; fi
  done <<<"$seen"
}
look_at_disks() { # what each disk says of itself. One that is part of no place of ZimaOS too
  local d word temp asked hours moved unread test name="" of figure line _
  examine
  [ -f "$RUN/health" ] || { NOT_SEEN+=" disks"; return; }
  while read -r d word temp asked hours moved unread test _; do
    [ -n "$d" ] && [ "$(cat "$SYS/block/$d/size" 2>/dev/null)" != 0 ] || continue   # a reader without a card
    of="" name="Disk $d"
    while IFS=$'\t' read -r line figure name; do [ "$line" != "$d" ] || { of="$figure"; break; }; done <<<"$HOLDS"
    if [ -z "$of" ]; then name="Disk $d"; elif [ "$name" = "The built-in disk" ]; then name="$name, $d"; else name="$name, disk $d"; fi
    [ "$asked" != 0 ] || word=unknown   # asleep since the server was started
    figure=-; [ "$word" != hot ] || figure=$temp; [ "$word" != failing ] || figure=$of
    found disk "$(lasting_id "$d")" "$word" "$figure" "$name"
    item disk "$d" "$name" "$(level "$word" "")" "$([[ "$word" = @(ok|unknown) ]] || echo "$word")" \
      ",\"temp\":${temp:-0},\"hours\":${hours:-0},\"moved\":${moved:-0},\"unread\":${unread:-0},\"test\":\"${test:-none}\",\"asked\":${asked:-0}"
  done <"$RUN/health"
}

# --- Time Machine. A Mac writes the time of each finished copy into a file of its image, and the image lies in a folder that Samba offers for it
mac_folders() { # a line for each of those folders: NAME<TAB>PATH. Each user has a file of their own in ZimaOS, so all files are read and not only what "testparm" shows
  local f files=()
  for f in "$SMB"/*.conf; do [ ! -f "$f" ] || files+=("$f"); done
  [ ${#files[@]} != 0 ] || return 0
  awk 'function out() { if (on && !off && path != "") print name "\t" path; on = off = 0; path = "" }
    FNR == 1 { out(); name = "" }
    { sub(/\r$/, ""); gsub(/^[ \t]+|[ \t]+$/, "") }
    /^[#;]/ || $0 == "" { next }
    /^\[/ { out(); name = substr($0, 2); sub(/\].*$/, "", name); next }
    { i = index($0, "="); if (!i) next
      k = tolower(substr($0, 1, i - 1)); gsub(/[ \t]/, "", k); v = substr($0, i + 1); sub(/^[ \t]+/, "", v); yes = tolower(v) ~ /^(yes|true|1|on)$/
      if (k == "path" || k == "directory") path = v
      if (k == "fruit:timemachine") on = yes
      if (k == "available") off = !yes }
    END { out() }' "${files[@]}" | sort -u
}
look_at_macs() {
  local list share path at best seen=" " said known="" new="" open="" line rc wrote_now old=""
  # shellcheck disable=SC2034  # "mounts" fills them
  local -A DEVICE=() READONLY=()
  # shellcheck disable=SC2034
  local PLACES=()
  list="$(mac_folders)" || { NOT_SEEN+=" macs"; return; }
  [ -n "$list" ] || return 0
  mounts || { NOT_SEEN+=" macs"; return; }
  open="$(open_images)"
  known="$(cat "$RUN/macs" 2>/dev/null)"   # KEY<TAB>PATH OF THE FOLDER<TAB>LAST<TAB>WRITTEN<TAB>WRITES<TAB>SHARE<TAB>NAME
  while IFS=$'\t' read -r share path; do
    best="$(place_of "$path")"
    # Asked before the folder is looked for: that alone would wake the disk. The second time for a link that leads to another one.
    if ! sleeps "$best"; then
      at="$(timeout 5 readlink -f "$ROOT$path" 2>/dev/null)"; at="${at#"$ROOT"}"
      [ -n "$at" ] && [[ "$at" != *[$'\t\n']* ]] || { NOT_SEEN+=" macs"; continue; }
      [[ "$seen" != *" $at "* ]] || continue   # two users, one folder
      seen+="$at " best="$(place_of "$at")"
    fi
    if sleeps "$best"; then
      [[ "$seen" != *" $path "* ]] || continue
      seen+="$path " said="" wrote_now="$(writes "$best")"
      while IFS= read -r line; do
        [[ "$line" = *$'\t'"$path"$'\t'* ]] || continue
        said+="$line"$'\n'
        # It may have taken a copy since it was looked at, and gone to sleep again.
        [ -n "$wrote_now" ] && [ "$(cut -f5 <<<"$line")" = "$wrote_now" ] || old+="${line%%$'\t'*} "
      done <<<"$known"
      [ -n "$said" ] || NOT_SEEN+=" macs"
    else
      said="$(images_in "$at" "$share" "$path")"; rc=$?; [ $rc = 0 ] || NOT_SEEN+=" macs"
      # To read the folder has written to the disk too, when it was read: that comes first, or it would look like a copy.
      if [ -n "$said" ]; then timeout 10 sync -f "$ROOT$at" 2>/dev/null; wrote_now="$(writes "$best")"; said="${said//$'\t'@$'\t'/$'\t'"${wrote_now:--}"$'\t'}"; fi
    fi
    [ -z "$said" ] || new+="${said%$'\n'}"$'\n'
  done <<<"$list"
  { printf '%s' "$new" >"$RUN/macs.new" && mv -f "$RUN/macs.new" "$RUN/macs"; } 2>/dev/null
  while IFS= read -r line; do [ -z "$line" ] || judge_mac "$line" "$open" "$old"; done <<<"$new"
}
place_of() { # PATH -> the folder of the disk it lies on, by its name alone
  local b best=""
  for b in ${PLACES[@]+"${PLACES[@]}"}; do [[ "$1/" != "${b%/}/"* ]] || [ ${#b} -le ${#best} ] || best="$b"; done
  echo "$best"
}
sleeps() { [ -n "$1" ] && [[ "${DEVICE[$1]:-}" = /dev/* ]] && asleep "${DEVICE[$1]}"; }   # PLACE
writes() { # PLACE -> how much was written to its disk since the start of the server; nothing: not known. From memory, no disk is asked
  local d="" n=""
  [ -z "$1" ] || d="${DEVICE[$1]:-}"
  [ -z "$d" ] || { read -r _ _ _ _ _ _ n _ <"$SYS/class/block/${d##*/}/stat"; } 2>/dev/null
  [[ ! "$n" =~ ^[0-9]+$ ]] || echo "$n"
}
images_in() { # FOLDER SHARE PATH_OF_THE_SHARE -> a line for each Mac, as above, with "@" for WRITES. LAST: 0, no copy was finished; null, not known. 1: the folder gave no answer
  local all b name last wrote plist
  all="$(timeout 10 find "$ROOT$1" -maxdepth 1 -type d '(' -name '*.sparsebundle' -o -name '*.backupbundle' ')' 2>/dev/null)" || return 1
  while IFS= read -r b; do
    [ -d "$b" ] && [[ "$b" != *$'\t'* ]] || continue
    name="${b##*/}" plist="$b/com.apple.TimeMachine.SnapshotHistory.plist" last=null
    wrote="$(age "$b/bands")"
    case "$(age "$plist")" in
      0) last=0 ;;
      null) ;;
      *) last="$(last_copy "$plist")" ;;
    esac
    printf '%s\t%s\t%s\t%s\t@\t%s\t%s\n' "$(health_key mac "$1/$name")" "$3" "${last:-null}" "$wrote" "$(quote "$2" Share)" "$(quote "${name%.*}" Mac)"
  done <<<"$all"
}
last_copy() { # FILE -> when the newest copy was finished; 0: none was; nothing: it cannot be read. The Mac has written it, so only what looks like a time is taken out of it
  local text when
  text="$(set -o pipefail; timeout 10 head -c 8000000 "$1" 2>/dev/null | tr '\n\r\t\0' '    ')" || return 0
  [[ "$text" = *"</plist>"* ]] || return 0   # another form, or only half of it
  when="$(grep -oE 'SnapshotCompletionDate</key> *<date>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z' <<<"$text" | sed 's/.*>//' | sort | tail -n 1)"
  [ -n "$when" ] || { echo 0; return; }
  date -d "$when" +%s 2>/dev/null
}
judge_mac() { # LINE IMAGES_THAT_ARE_OPEN KEYS_WHOSE_DISK_WAS_WRITTEN_TO_SINCE
  local key at last wrote share name word=ok since figure now open=false
  IFS=$'\t' read -r key at last wrote _ share name <<<"$1"
  now="$(now)" since="$last"
  # None was finished yet: as long as it writes, the first one is on its way, and that may take days.
  [ "$last" != 0 ] || since="$wrote"
  if [ "$since" = null ] || [ "$since" = 0 ] || [ "$since" -gt $((now + 3600)) ]; then word=unknown
  elif [ $((now - since)) -gt $OLD_COPY ]; then word=old
  elif [ $((now - since)) -gt $LATE ]; then word=late
  elif [ "$last" = 0 ]; then word=first; fi
  # Late by what was seen then, and nobody knows what came after it.
  [[ "$word" != @(late|old) ]] || [[ " $3" != *" $key "* ]] || word=unknown
  figure=never; [ "$last" = 0 ] || [ "$word" = unknown ] || figure=$(((now - last) / 86400))
  while IFS= read -r at; do [ -z "$at" ] || [ "$(health_key mac "$(readlink -f "${at%/*}" 2>/dev/null)/${at##*/}")" != "$key" ] || open=true; done <<<"$2"
  FOUND+="$key"$'\t'mac$'\t'"${word/first/ok}"$'\t'"$figure"$'\t'"$name"$'\n'
  item mac "$key" "$name" "$(level "$word" "")" "$([[ "$word" = @(ok|unknown) ]] || echo "$word")" ",\"share\":\"$share\",\"last\":$last,\"wrote\":$wrote,\"open\":$open"
}

# --- the battery of a UPS. "zima-nut" (https://github.com/morgunovtech/zima-nut) measures in each long power cut how fast it runs down, and its own
# program says when that got much faster. It says nothing of a battery that is well, and nothing of one it cannot judge: so nothing is claimed then.
look_at_battery() {
  local script said at="$ROOT"
  script="$(awk '$1 == "CMDSCRIPT" { gsub(/"/, "", $2); print $2; exit }' "$ROOT/etc/upssched.conf" 2>/dev/null)"
  [[ "$script" = /*/zima-nut/upssched-cmd.sh ]] || return 0   # without it nobody measures
  # It runs as root here, as the UPS service runs it: so nobody but root may have written it or the settings it reads, or be able to put others there.
  if only_root "$script" && { [ ! -e "$ROOT${script%/*}/settings.env" ] || only_root "${script%/*}/settings.env"; } && said="$(timeout 20 bash "$ROOT$script" battery </dev/null 2>/dev/null)"; then
    [[ "$said" =~ ^([1-9][0-9]{0,2}\.[0-9])\ ([1-9][0-9]{8,10})$ ]] || { [ -z "$said" ] && return 0; said=""; }
  else said=""; fi
  if [ -z "$said" ]; then found ups battery unknown "" UPS; item ups battery UPS unknown "" ',"times":null,"since":null'
  else found ups battery aging "$said" UPS; item ups battery UPS warn aging ",\"times\":${said% *},\"since\":${said#* }"; fi
}
only_root() { # PATH: it and every folder above it are of root, and nobody else may write there. A folder where everybody makes things of their own (sticky) is no way in
  local at="$1" mode
  [[ "$1/" != */../* ]] || return 1
  while :; do
    mode="$(LC_ALL=C stat -c '%u %a %F' -- "$ROOT$at" 2>/dev/null)"
    [[ "$mode" =~ ^0\ ([0-7]*)([0-7])([0-7])([0-7])\ (directory|regular file)$ ]] || return 1
    (( (BASH_REMATCH[3] & 2) == 0 && (BASH_REMATCH[4] & 2) == 0 )) || { [ "$at" != "$1" ] && (( BASH_REMATCH[1] & 1 )); } || return 1
    [ "$at" != / ] || return 0
    at="${at%/*}"; at="${at:-/}"
  done
}

# --- the words. They hold the name of a disk, an array or a Mac, as the page shows it, and a figure: no serial number, no path
fault_text() { # ASPECT WORD FIGURE NAME. Of a full check FIGURE may end with "cut": a newer one did not come to its end
  local newer=""
  [[ "$1 $3" != @(scrub|check)\ *\ cut ]] || { newer=". A newer check did not come to its end"; set -- "$1" "$2" "${3% cut}" "$4"; }
  case "$1 $2" in
    "array degraded") echo "$4: a disk of the array is missing, so there is no spare copy now" ;;
    "array rebuild") echo "$4: the array is making its spare copy again" ;;
    "array stopped") echo "$4: the array did not start" ;;
    "array gone") echo "$4: the array is not there any more" ;;
    "disk failing") echo "$4: it fails its own test. Copy what you cannot lose, then replace it" ;;
    "disk sectors") echo "$4: some places on it cannot be read. Plan to replace it" ;;
    "disk worn") echo "$4: it has written as much as it was made for. Plan to replace it" ;;
    "disk hot") echo "$4: it is hot, $3 °C" ;;
    "room full") echo "$4 is almost full: $(size "$3") left" ;;
    "room filling") echo "$4 is filling up: $(size "$3") left" ;;
    "write readonly") echo "$4 can only be read now: nothing can be written to it" ;;
    "btrfs errors") echo "$4: btrfs has counted $(many "$3" "error" "errors") on it" ;;
    "there silent") echo "$4 does not answer. Look at its cable and its power" ;;
    "there unmounted") echo "$4: the array is there, but ZimaOS does not have it open" ;;
    "there gone") echo "$4 is not there any more" ;;
    "scrub mended") echo "$4: the full check found $(many "$3" "error" "errors") in its files, and btrfs has put all of them right. Keep an eye on this disk$newer" ;;
    "scrub damaged") echo "$4: the full check found $(many "$3" "error" "errors") in its files that btrfs could not put right$newer. Which files: sudo journalctl -k | grep -i checksum" ;;
    "check differ") echo "$4: the copies in the array are not the same in $(many "$3" "sector" "sectors"). Which of them is right the array cannot tell$newer" ;;
    scrub\ unfinished|check\ unfinished) echo "$4: its last full check did not come to its end, so how the disk is nobody knows. It is tried again on the next of its two days" ;;
    scrub\ overdue|check\ overdue) if [ "$3" = never ]; then echo "$4: no full check of it was ever finished"; else echo "$4: its last full check is $(many "$3" day days) old"; fi ;;
    "copy uncopied") echo "$4 could not be made$([ "$3" = never ] && echo ", and there is none yet" || echo ", the last one is $(many "$3" day days) old"). Why: $AGAIN status" ;;
    "copy outdated") echo "$4 is $(many "$3" day days) old. Why: $AGAIN status" ;;
    "ups aging") echo "$4: its battery runs down ${3% *} times as fast as in the power cut of $(date -d "@${3#* }" +%F). Plan to replace it" ;;
    mac\ *) if [ "$3" = never ]; then echo "$4: no Time Machine copy of it was ever finished"; else echo "$4: its last Time Machine copy is $(many "$3" day days) old"; fi ;;
  esac
}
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
unknown_text() { # ASPECT NAME
  case "$1" in
    array) echo "$2: the array gives no answer" ;;
    disk) echo "$2: it does not tell how it is, or it sleeps and is not woken" ;;
    btrfs) echo "$2: the errors that btrfs has counted cannot be read" ;;
    mac) echo "$2: when its last Time Machine copy was finished cannot be seen" ;;
    scrub) echo "$2: its files had no full check yet" ;;
    check) echo "$2: the copies in the array had no full check yet" ;;
    copy) echo "$2: none was made yet, the next night makes one" ;;
    ups) echo "$2: how its battery ages could not be asked" ;;
  esac
}

# --- what was told, the file "health", a line for each fault:
#   KEY ASPECT WORD NOW FIGURE WELL OWED TRIES NAME, parted by tabs
# WORD    the worst one that was told. NOW: how it is, "ok" when it is over
# FIGURE  how many errors were told, or what stands in the text
# WELL    for how many nights it has been over or was not seen. OWED: "fault" or "well", the word that did not go out yet, "unheard", the fault was given up after seven nights, else "-". TRIES: in how many nights
# A fault is told once, and again only when its word gets worse or the errors have doubled. "unknown" begins nothing and ends nothing.
declare -A HEALTH_OF=()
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
  verify_since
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
declare -A DUE=()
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
unseen_text() { # WORD of NOT_SEEN
  case "$1" in
    files) echo "Which disks are in use could not be seen" ;;
    disks) echo "The disks could not be asked how they are" ;;
    macs) echo "A folder for Time Machine could not be looked at: it is not there, or its disk sleeps and is not woken" ;;
  esac
}
well_part() { # ASPECT FIGURE
  case "$1" in
    array) echo "the array is whole" ;;
    disk) echo "says that it is well" ;;
    room) echo "$(size "$2") free" ;;
    write) echo "can be written to" ;;
    btrfs) echo "btrfs has counted no errors" ;;
    there) echo "answers" ;;
    scrub) echo "its last full check found all files well, $([ "$2" = 0 ] && echo "less than a day ago" || echo "$(many "$2" day days) ago")" ;;
    check) echo "its last full check found the copies the same, $([ "$2" = 0 ] && echo "less than a day ago" || echo "$(many "$2" day days) ago")" ;;
    copy) if [ "$2" = 0 ]; then echo "less than a day old"; else echo "$(many "$2" day days) old"; fi ;;
    mac) if [ "$2" = never ]; then echo "its first Time Machine copy is being made"; elif [ "$2" = 0 ]; then echo "its last Time Machine copy is less than a day old"; else echo "its last Time Machine copy is $(many "$2" day days) old"; fi ;;
  esac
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
