#!/bin/bash
# Runs inside the virtual ZimaOS of tests/vm.sh, once at each of its two starts. Never on a server you need.
set -u
S=/mnt/overlay/vm-state G=/etc/tidyhome/tidyhome WWW=/usr/share/casaos/www FROM=http://10.0.2.2:8099
exec >/dev/ttyS0 2>&1 </dev/null
mkdir -p $S; bad="$(cat $S/bad 2>/dev/null || echo 0)"
ok() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAIL  $2"; bad=1; echo 1 >$S/bad; fi; }
sum() { cat $WWW/index.html $WWW/images/bg-ota-default.jpg | sha256sum; }
native() { [ "$(sum)" = "$(cat $S/before)" ]; }
served() { curl -s -m 5 http://127.0.0.1/ | grep -q '<style id="tidyhome">'; }
on() { $G check >/dev/null 2>&1 && served; }
version() { [ "$($G version)" = "$1" ] && on; }
left() {
  ls -d /etc/tidyhome* /etc/systemd/system/tidyhome* /etc/systemd/system/*.wants/tidyhome* /var/lib/systemd/timers/stamp-tidyhome* \
    /usr/share/tidyhome /var/lib/casaos/*/tidyhome*.json /run/tidyhome* 2>/dev/null
  grep tidyhome /proc/self/mountinfo
}
clean() { [ -z "$(left)" ]; }
clean_but_night() { ! left | grep -v 'tidyhome-\(tidy\|finish\|verify\|report\)\.[a-z]*$\|^/run/tidyhome-health$'; }   # what is left is shown. That folder is memory: gone with the next start
within() { # $1 seconds, $2 what, the rest: what must become true
  local s=$1 what="$2" t0=$SECONDS; shift 2
  while [ $((SECONDS - t0)) -lt "$s" ]; do if "$@"; then ok 0 "$what (after $((SECONDS - t0)) s)"; return; fi; sleep 1; done
  ok 1 "$what (not in $s s)"; $G check; systemctl --no-pager status tidyhome tidyhome-module | head -30; journalctl --no-pager -n 25 -u tidyhome -u tidyhome-module
}
z() { # zpkg; just after a start the part of ZimaOS that keeps modules is not up yet, and zpkg says 404
  local t0=$SECONDS said rc
  while said="$(zpkg "$@" 2>&1)"; rc=$?; [ $rc != 0 ] && [[ $said == *'status code:'*404* ]] && [ $((SECONDS - t0)) -lt 90 ]; do sleep 2; done
  echo "      # zpkg $* (after $((SECONDS - t0)) s)"; tr '\r' '\n' <<<"$said" | grep -v '^ *$' | tail -6 | sed 's/^/      /'; return $rc
}
browser() { # tests/vm-page.mjs looks at the page from outside; when it says so, four hours pass here
  local moved=0   # turns are counted, not SECONDS: the shell takes those from the clock
  timedatectl set-ntp false   # else ZimaOS puts the clock right at once
  echo; echo "READY FOR A BROWSER"
  for _ in $(seq 250); do
    ! curl -sf -m 5 -o /dev/null $FROM/page.done || break
    [[ $moved = 1 ]] || ! curl -sf -m 5 -o /dev/null $FROM/clock || { date -s "@$((EPOCHSECONDS + 14400))"; moved=1; }
    sleep 1
  done
  [[ $moved = 0 ]] || date -s "@$((EPOCHSECONDS - 14400))"
  timedatectl set-ntp true
}
layout() { grep -q '"kept":"by the test"' /var/lib/casaos/*/tidyhome.json; }
# Asked by its address in the network: ZimaOS may take a question from 127.0.0.1 for its own.
guest() { [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' "$(ip -4 route get 10.0.2.2 | sed -n 's/.* src \([0-9.]*\).*/\1/p')/v1/users/current/custom/tidyhome-now")" = 401 ]; }

# --- the night service. It deletes on people's servers. So here lies, beside the one thing it may delete in a first night,
# what it must never touch; and what was not looked at is said in words, never with an "ok".
DUMB="NOT LOOKED AT: a volume, images, a log. Docker does not answer in this ZimaOS"
T=tidyhome-test N=tidyhome-tidy STATE=/etc/tidyhome/state LOG=""
says() { sed 's/^/      # /'; }
tools() { # BusyBox or GNU: the night service has to stand what is here
  local t
  for t in find stat tar bash docker gzip tail truncate df sync; do
    echo "$t: $(readlink -f "$(command -v $t)"), $($t --version 2>&1 | grep -m1 -E 'BusyBox|[0-9]\.[0-9]')"
  done | says
  df -h /etc /DATA | says
}
night_on() { [ "$(systemctl is-enabled $N.timer)" = enabled ] && [ "$(systemctl is-active $N.timer)" = active ]; }
settings() { cmp /etc/tidyhome/settings.conf $S/settings; }
failed() { systemctl list-units --all --state=failed --no-legend --plain 'tidyhome*'; }
image() { # TAG. Nothing can be fetched here: the bash of this system with its libraries is the image
  local libs dirs; mapfile -t libs < <(LD_TRACE_LOADED_OBJECTS=1 /bin/bash | grep -oE '/[^ ]+' | sort -u)
  # On ZimaOS /lib64 is a link to /lib, in the image they are two folders. The loader looks only where it was built to look:
  # so it is told every folder a library was copied to, whichever they are.
  dirs="$(printf '%s\n' "${libs[@]%/*}" | sort -u | paste -sd:)"
  tar -chf - -C / bin/bash "${libs[@]#/}" | docker import -c "LABEL test=$1" -c "ENV LD_LIBRARY_PATH=$dirs" - "$T:$1" >/dev/null
}
runs() { # still, a moment later: a program that does not find its libraries is started, and ends at once
  sleep 3; [ "$(docker inspect -f '{{.State.Running}}' $T 2>&1)" != true ] || return 0
  echo "It ended, exit code $(docker inspect -f '{{.State.ExitCode}}' $T 2>&1). The end of its log:"; docker logs --tail 5 $T 2>&1; return 1
}
# shellcheck disable=SC2016  # for the bash in the container. It writes 115 MB, waits for the file "go" and writes one line more
FLOOD='echo "a file in a volume" >/keep/file; printf -v l %01000d 0; for ((i = 0; i < 115000; i++)); do echo "$l"; done; echo "the last line"
  until [ -e /keep/go ]; do read -r -t 1; done; echo "after the cut"; read -r'
plant() { # sets LOG, if there is a log to cut
  local volume="" said="" files=("/DATA/AppData/$T/file" "/DATA/$T/file" "/DATA/.trash/smb/$T/fresh" "/DATA/.trash/smb/$T/old")
  mkdir -p /DATA/AppData/$T /DATA/$T /DATA/.trash/smb/$T
  echo "the data of an app" >"${files[0]}"; echo "a file of the user" >"${files[1]}"
  echo "deleted over the network today" >"${files[2]}"
  echo "deleted long ago, but the night sees it for the first time" >"${files[3]}"; touch -d '2025-01-01 00:00' "${files[3]}"
  for _ in $(seq 45); do ! timeout 20 docker ps -q >/dev/null 2>&1 || break; sleep 2; done
  if ! timeout 20 docker ps -q >/dev/null; then echo "$DUMB" | tee $S/dumb | says
  else
    # The size of a log is set here, in case this ZimaOS limits it by itself.
    image used && image unused && docker run -di --name $T --network none --log-driver json-file --log-opt max-size=1g \
      -v $T:/keep $T:used /bin/bash -c "$FLOOD" >/dev/null && said="$(runs)"; ok $? "a container of the test runs"
    [ -z "$said" ] || says <<<"$said"
    LOG="$(docker inspect -f '{{.LogPath}}' $T)" volume="$(docker volume inspect -f '{{.Mountpoint}}' $T)"
    files+=("$volume/file")
    within 150 "it has written its log" flooded
    [ "$(stat -c %s "$LOG")" -gt 100000000 ]; ok $? "the log is over 100 MB: $(stat -c %s "$LOG")"
  fi
  sha256sum "${files[@]}" >$S/planted; ok $? "${#files[@]} files are planted that must stay"
}
flooded() { tail -c 300 "$LOG" | grep -q 'the last line'; }
goes_on() { grep -q 'after the cut' "$LOG"; }
planted() { sha256sum -c $S/planted >$S/said 2>&1; local rc=$?; ok $rc "$1: $(wc -l <$S/planted) planted files are there to the byte"; [ $rc = 0 ] || says <$S/said; }
# The home folder of root as on the server of a user: read-only and without .docker, where the plugin of Docker for the build
# cache wants to write. The nights of 1.3.0 ended there on real servers, and here they passed: so it is made so, and proved.
# Docker must fail there for this one reason: a Docker that is down or has no such plugin fails too, and proves nothing.
shut_home() {
  local said rc
  echo "HOME=${HOME:-}, /root: $(findmnt -no FSTYPE,OPTIONS -T /root 2>&1 | cut -c1-60), $(ls -d /root/.docker 2>&1)" | says
  said="$(timeout 20 docker buildx version 2>&1)"; rc=$?; head -1 <<<"$said" | says
  mount -t tmpfs -o ro tmpfs /root && ! mkdir /root/.docker 2>/dev/null; ok $? "nothing can be written to the home folder of root"
  [ -n "$LOG" ] || return 0
  [ $rc = 0 ]; ok $? "Docker has buildx, its plugin for the build cache: else nothing is proved here"; [ $rc = 0 ] || return
  timeout 20 docker ps -q >/dev/null; rc=$?; ok $rc "Docker answers: else nothing is proved here"; [ $rc = 0 ] || return
  said="$(HOME=/root timeout 60 docker builder prune -af --filter until=168h 2>&1)"; rc=$?; says <<<"$said"
  [ $rc != 0 ] && grep -qi 'read-only file system' <<<"$said"; ok $? "so Docker by itself cannot clean its build cache, and says why: a read-only file system (exit code $rc)"
}
told() { sed -n 's/^{"at":\([0-9]*\),"state":"\([a-z]*\)".*/\1 \2/p' $STATE/status.json; }
unit_night() { # $1: the state it must end with. As the timer starts it: with what systemd gives it, and no HOME among that
  local rc at="" state="" t0=$EPOCHSECONDS
  rm -f $STATE/status.json   # so that the word of the night before cannot pass for this one
  timeout 180 systemctl start $N.service; rc=$?; ok $rc "a night started by systemd ends, and without an error"
  [ $rc = 0 ] || timeout 120 systemctl stop $N.service
  journalctl --no-pager -o cat -n 12 -u $N.service | says
  read -r at state < <(told)
  [ "${at:-0}" -ge "$t0" ] && [ "$state" = "$1" ]; ok $? "its status.json is new and says \"$1\": ${state:-nothing}"
}
night() {
  local out rc t0=$EPOCHSECONDS at="" state="" size="" end="" room need=58594 want=ok home   # KB: LOG_KEPT of tidy-docker.sh and STATE_ROOM of tidy-common.sh
  [ -z "$LOG" ] || { size="$(stat -c %s "$LOG")"; end="$(tail -c 10000000 "$LOG" | sha256sum)"; }
  # The last 10 MB of a log are kept only where 50 MB stay free after that. ZimaOS has 77 MB free there. If one has less, no log
  # is ever emptied on it, and that must be known: a failure.
  room="$(df -P -k /etc/tidyhome | sed -nE '2s/.* ([0-9]+) +[0-9]+% .*/\1/p')"
  [ "${room:-0}" -ge $need ]; ok $? "room for the end of a log in /etc/tidyhome: ${room:-not known} KB are free, $need are needed"
  home="$(findmnt -T /root)"
  shut_home
  out="$(HOME=/root timeout 120 $G tidy --dry-run 2>&1)"; rc=$?; says <<<"$out"; ok $rc "tidy --dry-run"
  [ ! -e $STATE/status.json ] && { [ -z "$LOG" ] || [ "$(stat -c %s "$LOG")" = "$size" ]; }; ok $? "it changes nothing"
  [ -z "$LOG" ] || { grep -q " log  $T\$" <<<"$out"; ok $? "it names the log that would go"; }
  out="$(HOME=/root timeout 180 $G tidy run 2>&1)"; rc=$?; says <<<"$out"; ok $rc "tidy run"
  says <$STATE/status.json
  # "tidy run" ends with 0 also when it did nothing: only the state tells whether it came to its end.
  read -r at state < <(told)
  [ -n "$LOG" ] || want=unknown
  unit_night $want
  umount /root; [ "$(findmnt -T /root)" = "$home" ]; ok $? "the home folder of root is as before"
  # A night that ends before the build cache or at it leaves nothing there either: with Docker only one that got past it counts.
  { [ -z "$LOG" ] || [ "$state" = ok ]; } && ! ls -d /run/$N-* 2>/dev/null; ok $? "nothing of the plugin is left in /run, after the build cache too"
  [ "${at:-0}" -ge "$t0" ]; ok $? "status.json is of this night"
  if [ -z "$LOG" ]; then [ "$state" = unknown ]; ok $? "without Docker the night does not say that all is well"
  else
    [ "$state" = ok ]; ok $? "the night came to its end"
    [ "$(stat -c %s "$LOG")" = 0 ]; ok $? "the log over 100 MB is emptied"
    [ "$(gzip -dc $STATE/log-$T.gz | wc -c)" = 10000000 ] && [ "$(gzip -dc $STATE/log-$T.gz | sha256sum)" = "$end" ]; ok $? "its last 10 MB are kept to the byte"
    : >"$(docker volume inspect -f '{{.Mountpoint}}' $T)/go"
    within 20 "Docker writes on into the log" goes_on
    [ "$(docker inspect -f '{{.State.Running}}' $T)" = true ]; ok $? "the container still runs"
    docker image inspect $T:used $T:unused >/dev/null; ok $? "the images are there, also the one nobody uses: they are of today"
    docker rm -f $T >/dev/null; ok $? "the container of the test is taken away, its volume stays"
  fi
  planted "after the night"
  echo "NOT LOOKED AT: whether old images, old build cache and old files of the trash go. That needs days, here is one night" | says
}
idle() { # $1: a release from before the night service. The way back to it leaves the two units, and they must start nothing
  local major minor; IFS=. read -r major minor _ <<<"$1"
  if [ "$major" -gt 1 ] || { [ "$major" = 1 ] && [ "$minor" -ge 3 ]; }; then echo "NOT LOOKED AT: idle units. $1 has a night service itself" | says; return; fi
  [ ! -e /etc/tidyhome/tidy ]; ok $? "$2: the program of the night service is gone, $1 has none"
  if [ ! -e /etc/systemd/system/$N.service ]; then echo "$2: no unit of the night service lies there" | says; return; fi
  systemctl start $N.service
  # The time too: a condition nobody asked for says "no" as well.
  [ "$(systemctl show -p ConditionTimestampMonotonic --value $N.service)" != 0 ] && [ "$(systemctl show -p ConditionResult --value $N.service)" = no ]
  ok $? "$2: the unit of the night service finds nothing to start"
  planted "$2"
}

# ZimaOS's own notices: that it takes one from TidyHome, keeps it and gives it back. Its interface is not a promised one: this is where
# a new version of ZimaOS shows that it changed. With the very functions of the night service.
# shellcheck disable=SC1091  # it lies there once TidyHome is installed
bell() { (. /etc/tidyhome/tidy; "$@"); }
# How many of ours; nothing, which is no number, if ZimaOS gave no list. A list without any notice may come as null.
cards() { bell bus GET /ysk | jq -r 'if has("data") and (.data | . == null or type == "array") then [.data[]?.id | strings | select(startswith("tidyhome:"))] | length else empty end' 2>/dev/null; }
# shellcheck disable=SC2329  # "within" calls it
rings() { [ "$(cards)" = 0 ]; }
# shellcheck disable=SC2329  # "within" calls it
single() { [ "$(cards)" = 1 ]; }
# shellcheck disable=SC2329  # "within" calls it
other() { ! bell card_there "$1" && single; }   # ID: it is gone, and one is there
# shellcheck disable=SC2329  # "within" calls it
kept() { bell card_up $T "An app"; bell card_there "$1" || { lost=$((lost + 1)); return 1; }; }   # ID
notices() {
  local id lost=0
  within 60 "ZimaOS answers for its notices, and there is none of ours" rings
  echo "$(cat /run/casaos/message-bus.url 2>&1), $(bell bus GET /ysk | head -c 300)" | says
  id="$(bell card_id $T)"
  # Once in five runs ZimaOS had said yes and kept none for some seconds. "card_up" asks up to three times; how often that was not enough is said here.
  within 60 "a notice about an app that is down: ZimaOS keeps it" kept "$id"; echo "notices that ZimaOS had not kept after it was asked three times: $lost" | says
  bell bus GET /ysk | jq -c --arg i "$id" '.data[] | select(.id == $i)' | head -c 700 | says
  [ "$(bell bus GET /ysk | jq -r --arg i "$id" '.data[] | select(.id == $i) | .content.bodyIconWithText.description')" = "An app is down after an update" ]; ok $? "with its words"
  bell card_up $T "An app"; within 10 "twice the same is one notice" single
  bell card_up $T-2 "Another app"; bell card_away $T; sleep 1
  within 10 "it is taken away, and no other with it" other "$id"
  bell cards_away; within 10 "none is left" rings
}

# --- the health of the disks, on real ones: an array with btrfs and a disk with ext4, made and broken here.
ills() { $G tidy health --json | jq -c "[.items[] | select(.kind == \"$1\" and .name == \"$2\") | .state, .words[]]"; }   # KIND NAME
# shellcheck disable=SC2329  # "within" calls it
is_so() { [ "$(ills "$1" "$2")" = "$3" ]; }
card_says() { bell bus GET /ysk | jq -r '.data[]? | select(.id | startswith("tidyhome:health:")) | .content.bodyIconWithText.description'; }
zimaos_says() { echo "the notices of ZimaOS itself: $(bell bus GET /ysk | jq -c '[.data[]? | select(.id | startswith("tidyhome:") | not) | [.id, .content.bodyIconWithText.description, .content.titleText]]' | head -c 900)" | says; }
# The two full checks of a month, by their own unit, on the array above: what is sound, what is damaged, and one that is broken off. Then the copy of the settings on it, and the report.
V=tidyhome-verify
on_the() { # DAY of a month: the unit believes that it is the last one of these
  local at; at="$(date -d "$(date +%Y-%m)-$1 02:10" +%s)"; [ "$at" -le $EPOCHSECONDS ] || at="$(date -d "$(date -d "$(date +%Y-%m)-01 -1 day" +%Y-%m)-$1 02:10" +%s)"
  mkdir -p /run/systemd/system/$V.service.d; printf '[Service]\nEnvironment=TIDYHOME_NOW=%s\n' "$at" >/run/systemd/system/$V.service.d/day.conf; systemctl daemon-reload
}
verified() { # DAY KIND WANTED WHAT
  local t0=$SECONDS rc
  on_the "$1"; timeout 150 systemctl start $V.service; rc=$?
  [ $rc = 0 ] && is_so "$2" Pair "$3"; ok $? "$4: $(ills "$2" Pair), exit code $rc, $((SECONDS - t0)) s"
  [ "$bad" = 0 ] || journalctl --no-pager -o cat -n 6 -u $V | says
}
harm() { # DISK…: the same 4 KB of rubbish every 10 MB, past the file system
  local i d; head -c 4096 /dev/urandom >/run/rubbish
  for d; do for ((i = 60; i < 300; i += 10)); do dd if=/run/rubbish of="$d" bs=4096 seek=$((i * 256)) oflag=direct conv=notrunc status=none; done; done
}
# shellcheck disable=SC2329  # "within" calls it
beyond() { local n=""; read -r n _ <"$2"; [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -gt "$1" ]; }   # SECTORS FILE: so many are read
whole() { # ARRAY DISK DISK, open at /media/Pair
  local md="/sys/block/${1##*/}/md" c=/media/Pair/.tidyhome/settings out
  printf 'VERIFY=1\nSETTINGS_COPY=/media/Pair\nREPORT_URL=%s/api/heartbeat/very-secret/vm\n' "$FROM" >>/etc/tidyhome/settings.conf
  systemctl -q is-active $V.timer && systemctl -q is-active tidyhome-report.timer; ok $? "the timers of the full check and of the report are on: $(systemctl show -p NextElapseUSecRealtime --value $V.timer)"
  head -c 250M /dev/urandom >/media/Pair/film; sync
  is_so scrub Pair '["unknown"]' && is_so check Pair '["unknown"]'; ok $? "no full check yet: it is not said that all is well"
  verified 08 scrub '["ok"]' "the 8th: every file is read"
  is_so check Pair '["unknown"]'; ok $? "and the array is not compared that day"
  verified 22 check '["ok"]' "the 22nd: the copies are compared"
  harm "$2"; verified 22 check '["bad","differ"]' "one copy is changed past the array"
  harm "$3"; verified 08 scrub '["bad","damaged"]' "both copies are changed past btrfs"
  card_says | says
  # Broken off behind all that is damaged. The kernel remembers how far it came: a check that began there would find nothing.
  echo 40000 >"$md/sync_speed_min"; echo 40000 >"$md/sync_speed_max"; on_the 22; systemctl start --no-block $V.service
  within 60 "a check has read what is damaged, and is still at work" beyond 819200 "$md/sync_completed"
  timeout 100 systemctl stop $V.service; [ "$(ills check Pair)" = '["bad","differ","unfinished"]' ]; ok $? "broken off there: what was found before stays: $(ills check Pair), sync_min $(cat "$md/sync_min")"
  echo system >"$md/sync_speed_min"; echo system >"$md/sync_speed_max"
  echo 1638400 >"$md/sync_min"; verified 22 check '["bad","differ"]' "the next one begins at the start all the same"
  # Put right again
  rm /media/Pair/film; sync; echo repair >"$md/sync_action"; within 60 "the array is put right" grep -qx idle "$md/sync_action"
  btrfs scrub start -B /media/Pair 2>&1 | says; btrfs device stats -z /media/Pair >/dev/null
  head -c 250M /dev/urandom >/media/Pair/film; sync
  verified 08 scrub '["ok"]' "put right: the files"; verified 22 check '["ok"]' "put right: the array"
  # Broken off in the middle
  says <"$md/sync_speed_max"; echo 1000 >"$md/sync_speed_min"; echo 1000 >"$md/sync_speed_max"; on_the 22; systemctl start --no-block $V.service
  within 30 "a slow one is at work" grep -qx check "$md/sync_action"
  [ "$($G tidy health --json | jq -c '[.items[] | select(.kind == "check") | .running]')" = '[true]' ]; ok $? "and it says so"
  timeout 100 systemctl stop $V.service; [ "$(cat "$md/sync_action") $(ills check Pair) $(systemctl is-failed $V.service)" = 'idle ["warn","unfinished"] inactive' ]
  ok $? "told to stop: the kernel stops too, and it counts as none: $(cat "$md/sync_action") $(ills check Pair) $(systemctl is-failed $V.service)"
  echo system >"$md/sync_speed_min"; echo system >"$md/sync_speed_max"
  verified 08 check '["ok"]' "it is made up for on the other day"
  rm /media/Pair/film; sync

  $G tidy copy 2>&1 | says
  [ -s $c/SHA256SUMS ] && (cd $c && sha256sum -c --quiet SHA256SUMS) 2>&1 | says; (cd $c && sha256sum -c --status SHA256SUMS); ok $? "the copy of the settings is whole: $(wc -l <$c/SHA256SUMS) files, $(du -sk $c | cut -f1) KB"
  out=0; for d in "$c"/casaos/db/*.db; do [ "$(sqlite3 -readonly "$d" 'pragma integrity_check')" = ok ] || { echo "$d" | says; out=1; }; done; ok $out "its databases can be opened"
  [ "$(stat -c '%a %u' /media/Pair/.tidyhome)" = "700 0" ] && [ ! -e $c/etc/shadow ]; ok $? "nobody else can look in, and the passwords of the accounts are not there"
  is_so copy "The copy of the settings" '["ok"]'; ok $? "and it is said that it is there: $(ills copy "The copy of the settings")"

  out="$($G tidy report --show)"; says <<<"$out"
  jq -e '.kind == "server" and (.items | length > 4 and length <= 16 and all(.[]; (.text | length) <= 120 and (.level | IN("ok", "warning", "critical", "unknown"))))' <<<"$out" >/dev/null; ok $? "the report, as TofsDevOps takes it"
  systemctl start tidyhome-report.service; ok $? "sent where nobody takes it: no fault of the unit"
  out="$($G tidy status)"; says <<<"$out"; grep -q 'did not go out: the answer was 501' <<<"$out" && ! grep -q very-secret <<<"$out"; ok $? "but it is told, and without the address"
  rm -r /run/systemd/system/$V.service.d; systemctl daemon-reload; cp $S/settings /etc/tidyhome/settings.conf
}
ill() {
  local a b c d md=/dev/md77 out
  for d in /sys/block/sd*; do case "$(smartctl -i -j "/dev/${d##*/}" | jq -r .serial_number)" in extra1) a=/dev/${d##*/} ;; extra2) b=/dev/${d##*/} ;; extra3) c=/dev/${d##*/} ;; esac; done
  [ -n "${a:-}" ] && [ -n "${b:-}" ] && [ -n "${c:-}" ]; ok $? "three more disks: ${a:-none} ${b:-none} ${c:-none}"; [ -n "${c:-}" ] || return
  { mdadm --create $md --run --metadata=1.2 --level=1 --raid-devices=2 "$a" "$b" </dev/null && mkfs.btrfs -q -f $md && mkfs.ext4 -q -F "$c" &&
    mkdir -p /media/Pair /media/Single && mount $md /media/Pair && mount -o errors=remount-ro "$c" /media/Single; } 2>&1 | says
  grep -q ' /media/Pair btrfs ' /proc/mounts && grep -q ' /media/Single ext4 ' /proc/mounts; ok $? "an array with btrfs and a disk with ext4 are open"
  within 60 "the array is whole" is_so array Pair '["ok"]'
  out="$($G tidy health --json)"; echo "$out" | says
  jq -e '.items[] | select(.kind == "files" and .name == "Pair") | .type == "btrfs" and .errors == 0 and .state == "ok"' <<<"$out" >/dev/null; ok $? "the errors that btrfs counts can be read, and there are none"
  jq -e '[.items[] | select(.kind == "disk")] | length >= 4 and all(.[]; .state == "ok" or .state == "unknown")' <<<"$out" >/dev/null; ok $? "every disk is asked"
  jq -e '.unknown == []' <<<"$out" >/dev/null; ok $? "nothing is left unseen"
  whole $md "$a" "$b"
  mdadm $md --fail "$b" 2>&1 | says
  within 10 "a disk of the array has failed" is_so array Pair '["bad","degraded"]'
  echo 1 >"/sys/fs/ext4/${c##*/}/trigger_fs_error"; sleep 1; grep ' /media/Single ' /proc/mounts | says
  is_so files Single '["bad","readonly"]'; ok $? "ext4 after an error: it can only be read, $(ills files Single)"
  sleep 12; zimaos_says   # it looks every few seconds
  $G tidy run 2>&1 | says; card_says | says
  card_says | grep -qx 'Single can only be read now: nothing can be written to it'; ok $? "after a night: a notice about the disk"
  card_says | grep -qx 'Pair: a disk of the array is missing, so there is no spare copy now'; ok $? "and one about the array"
  mdadm $md --remove "$b" 2>&1 | says; sleep 12; zimaos_says
  is_so array Pair '["bad","degraded"]'; ok $? "the disk is taken out: $(ills array Pair)"
  mdadm --zero-superblock "$b" && mdadm $md --add "$b" 2>&1 | says
  umount /media/Single; e2fsck -fy "$c" >/dev/null 2>&1; mount "$c" /media/Single
  within 60 "the array is whole again" is_so array Pair '["ok"]'
  ! grep -q ' /media/Pair btrfs ro' /proc/mounts || mount -o remount,rw /media/Pair
  echo "$(ills files Pair) $(ills files Single)" | says
  $G tidy run 2>&1 | says
  [ -z "$(card_says)" ]; ok $? "the next night takes the notices away: $(card_says | paste -sd '|' -)"
  umount /media/Pair /media/Single; mdadm --stop $md 2>&1 | says; mdadm --zero-superblock "$a" "$b"; rmdir /media/Pair /media/Single
  zimaos_says
}

page() { curl -s -m 5 -o /dev/null -w '%{http_code}' http://127.0.0.1/ | grep -q 200; }

echo; echo "== $(sed -n 's/^PRETTY_NAME=//p' /etc/os-release), start $(cat $S/start 2>/dev/null || echo 1), $(cut -d' ' -f1 /proc/uptime) s after the kernel"
if [ ! -f $S/start ]; then
  echo 2 >$S/start
  within 120 "ZimaOS shows its own page" page
  sum >$S/before
  curl -s $FROM/versions >$S/versions; read -r this last <$S/versions
  z install $FROM/last/tidyhome.raw; ok $? "zpkg install of the last release, $last"
  within 100 "$last is on" version "$last"
  # Twelve hours from now: no night begins by itself while this test runs, and four hours pass in it.
  printf 'FULL_WARN=77\nTIDY_AT=%(%H:%M)T\n' $((EPOCHSECONDS + 43200)) >/etc/tidyhome/settings.conf; cp /etc/tidyhome/settings.conf $S/settings
  mkdir /var/lib/casaos/$T; echo '{"kept":"over the update"}' >/var/lib/casaos/$T/tidyhome.json   # nobody has signed in yet
  z install --force $FROM/tidyhome.raw; ok $? "zpkg install --force of this version, $this"
  within 130 "$this is on" version "$this"
  ls /etc/tidyhome/from-module >/dev/null; ok $? "it knows that it came as a module"
  settings; ok $? "the settings are as before"
  grep -q '"kept":"over the update"' /var/lib/casaos/$T/tidyhome.json; ok $? "a saved layout is as before"
  rm -rf /var/lib/casaos/$T
  within 10 "the timer of the night service is on" night_on
  grep -qx "OnCalendar=\*-\*-\* $(sed -n 's/^TIDY_AT=//p' $S/settings):00" /etc/systemd/system/$N.timer; ok $? "at the hour of the settings"
  tools
  plant
  night
  notices
  ill
  $G check | says
  browser
  z install --force $FROM/next/tidyhome.raw; ok $? "zpkg install --force of a newer version"
  within 130 "the newer version is on" version 9.9.9
  layout; ok $? "the layout of the user is still there"
  systemctl reboot
  exit
fi
within 200 "after a restart it is on" on
within 60 "after a restart ZimaOS refuses the figures to who is not signed in" guest
journalctl --no-pager -b -u tidyhome -o short-monotonic | tail -8
within 30 "after a restart the timer of the night service is on" night_on
settings; ok $? "the settings outlived the updates and the restart"
planted "after a restart"
out="$($G check)"; ok $? "check finds nothing wrong"; says <<<"$out"
[ -z "$(failed)" ]; ok $? "no unit of ours has failed"; failed | says
z remove tidyhome; ok $? "zpkg remove"
within 130 "ZimaOS's own page is back to the byte" native
within 60 "check says that the module is gone" bash -c "$G check | grep -q 'module was removed'"
z install $FROM/tidyhome.raw; ok $? "zpkg install again"
within 100 "TidyHome is on again" on
read -r this last <$S/versions
z install --force $FROM/last/tidyhome.raw; ok $? "the way back: zpkg install --force of $last over $this"
within 130 "$last is on" version "$last"
layout; ok $? "the layout of the user outlived all of it"
idle "$last" "after the way back to $last"
if [ ! -e /etc/tidyhome/tidy-verify.sh ]; then
  systemctl start $V.service tidyhome-report.service
  [ "$(systemctl show -p ConditionResult --value $V.service)$(systemctl show -p ConditionResult --value tidyhome-report.service)" = nono ]
  ok $? "the units of the full check and of the report, which $last does not know, find nothing to start"
fi
$G uninstall; z remove tidyhome; ok $? "uninstall of $last, then zpkg remove"
within 20 "ZimaOS's own page to the byte" native
within 5 "nothing is left, except units of the night service that $last does not know" clean_but_night
idle "$last" "after the uninstall of $last"
z install $FROM/tidyhome.raw; ok $? "zpkg install of this version, to take it away by its own means"
within 130 "$this is on" version "$this"
within 10 "its night service too" night_on
lost=0; within 60 "a notice, for the uninstall to take away" kept "$(bell card_id $T)"; echo "notices that ZimaOS had not kept after it was asked three times: $lost" | says
$G uninstall; port="$(sed -n 's|^http://127.0.0.1:||p' /run/casaos/message-bus.url)"; sleep 1
bells="$(curl -s -m 5 "http://127.0.0.1:$port/v2/message_bus/ysk")"; grep -q '"data"' <<<"$bells" && ! grep -q tidyhome: <<<"$bells"; ok $? "the uninstall leaves no notice of ours"
z remove tidyhome; ok $? "uninstall, then zpkg remove"
within 20 "ZimaOS's own page to the byte" native
within 5 "nothing is left" clean; left | says
planted "after the uninstall"
[ ! -e $S/dumb ] || cat $S/dumb
echo "THE END: $bad"
sync; systemctl poweroff
