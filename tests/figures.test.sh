#!/bin/bash
# The words about disks, arrays, the UPS and the backup, on made-up answers of the tools: bash tests/figures.test.sh
# Needs no root and no ZimaOS. Without jq the part about SMART is skipped, and says so.
# shellcheck disable=SC2016,SC2034,SC1091
set -u
cd "$(dirname "$0")/.." || exit 1
T="$(mktemp -d)" || exit 1; trap 'rm -rf "$T"' EXIT
export TIDYHOME_SYS="$T/sys" TIDYHOME_RUN="$T/run" TIDYHOME_PROFILES="$T/profiles" TIDYHOME_WWW="$T/www" TIDYHOME_OS="$T/os" TIDYHOME_STATE="$T/state" PATH="$T/bin:$PATH"
mkdir -p "$T/bin" "$T/run" "$T/state" "$T/sys/block/sda/queue" "$T/sys/block/nvme0n1/queue" "$T/sys/block/mmcblk0/device" "$T/sys/block/md0/md"
echo 1 >"$T/sys/block/sda/queue/rotational"; echo 0 >"$T/sys/block/nvme0n1/queue/rotational"
printf '#!/bin/bash\nshift; exec "$@"\n' >"$T/bin/timeout"
printf '#!/bin/bash\ncat "%s/${*: -1:1}" 2>/dev/null\n' "$T/smart" | sed 's|/\${|${|' >"$T/bin/smartctl"
printf '#!/bin/bash\n[ "$1" = -l ] && { cat "%s/ups.names" 2>/dev/null; exit; }\ncat "%s/ups"\n' "$T" "$T" >"$T/bin/upsc"
chmod +x "$T"/bin/*
mkdir -p "$T/smart/dev"
# shellcheck source=src/tidyhome
. src/tidyhome
bad=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\", not \"$3\""; bad=1; fi; }
[ -n "${EPOCHSECONDS:-}" ] || EPOCHSECONDS="$(date +%s)"   # a Bash older than 5
word() { examine; health "$1" | cut -d' ' -f1,2; }

echo 0x02 0x01 >"$T/sys/block/mmcblk0/device/life_time"
if command -v jq >/dev/null; then
  sda() { echo "$1" >"$T/smart/dev/sda"; word sda; }
  is "a sound disk" "$(sda '{"smart_status":{"passed":true},"temperature":{"current":38}}')" "ok 38"
  is "a disk that fails its own test" "$(sda '{"smart_status":{"passed":false},"temperature":{"current":38}}')" "failing 38"
  is "sectors it cannot read" "$(sda '{"smart_status":{"passed":true},"temperature":{"current":38},"ata_smart_attributes":{"table":[{"id":197,"raw":{"value":8}}]}}')" "sectors 38"
  is "a hard disk is hot from 55" "$(sda '{"smart_status":{"passed":true},"temperature":{"current":55}}')" "hot 55"
  is "a USB box that hides the disk" "$(sda '{"smartctl":{"exit_status":2}}')" "unknown 0"
  is "an answer that is not JSON" "$(sda 'Permission denied')" "unknown 0"
  sda '{"smart_status":{"passed":true},"temperature":{"current":41}}' >/dev/null
  is "a sleeping disk keeps its last answer" "$(sda '{"smartctl":{"messages":[{"string":"Device is in STANDBY mode"}]}}')" "ok 41"
  echo '{"smart_status":{"passed":true},"temperature":{"current":60},"nvme_smart_health_information_log":{"percentage_used":100}}' >"$T/smart/dev/nvme0n1"
  is "an SSD past its life" "$(word nvme0n1)" "worn 60"
  is "of two disks the worse one is told" "$(health sda nvme0n1 | cut -d' ' -f1,2)" "worn 60"
  printf '%s\n' "sda ok 38 300" "sdb unknown 0 0" "sdc ok 40 200" >"$RUN/health"
  is "an array: the oldest answer of its disks" "$(health sda sdc)" "ok 40 200"
  is "an array with a disk that does not tell is not called sound" "$(health sda sdb)" "unknown 38 300"
  is "a disk that never told: 0" "$(health sdb)" "unknown 0 0"
  sda '{"smartctl":{"messages":[{"string":"Device is in STANDBY mode"}]}}' >/dev/null
  is "a sleeping disk keeps the time of its last answer" "$(health sda)" "ok 38 300"
  sda 'Permission denied' >/dev/null; is "no answer now: the time of the last one stays" "$(health sda)" "unknown 0 300"
  sda '{"smart_status":{"passed":true},"temperature":{"current":38}}' >/dev/null
  is "an answer has the time of now" "$([ $(($(date +%s) - $(health sda | cut -d' ' -f3))) -lt 10 ] && echo now)" now
else echo "skip  SMART: there is no jq here"; examine; fi
is "eMMC within its life" "$(health mmcblk0 | cut -d' ' -f1,2)" "ok 0"
echo 0x0b 0x01 >"$T/sys/block/mmcblk0/device/life_time"
is "eMMC past its life" "$(word mmcblk0)" "worn 0"
echo 0x01 0x0b >"$T/sys/block/mmcblk0/device/life_time"
is "eMMC: the worse of its two kinds of memory counts" "$(word mmcblk0)" "worn 0"
echo 0x00 0x00 >"$T/sys/block/mmcblk0/device/life_time"
is "eMMC that does not tell is not called sound" "$(word mmcblk0)" "unknown 0"

md() { echo "$1" >"$T/sys/block/md0/md/degraded"; echo "$2" >"$T/sys/block/md0/md/sync_action"; array md0; }
is "an array in order" "$(md 0 idle)" ok
is "an array without a disk" "$(md 1 idle)" degraded
is "an array that is being rebuilt" "$(md 1 recover)" rebuild
is "a planned check is not a fault" "$(md 0 check)" ok
is "a plain disk is no array" "$(array sda)" ""
rm "$T/sys/block/md0/md/degraded"; mkdir "$T/sys/block/md0/md/degraded"
is "an array that gives no answer is not an array in order" "$(array md0)" unknown
rmdir "$T/sys/block/md0/md/degraded"; echo 0 >"$T/sys/block/md0/md/degraded"
echo recover >"$T/sys/block/md0/md/sync_action"
synced_is() { echo "$1" >"$T/sys/block/md0/md/sync_completed"; synced "$T/sys/block/md0/md"; rm "$T/sys/block/md0/md/sync_completed"; }
is "how far a rebuild is" "$(synced_is "50 / 200") $(synced_is none) $(synced_is "5 / 0") $(synced "$T/nowhere")" "25 null null null"
is "a rebuild is a job" "$(jobs_now idle && echo read)" '{"k":"rebuild","at":0,"pct":null}'$'\n'read
rm "$T/sys/block/md0/md/sync_action"
is "an array without a spare copy (RAID 0) has no such work" "$(jobs_now idle && echo read)" $'\n'read
mkdir "$T/sys/block/md0/md/sync_action"
is "work of an array that cannot be read is not \"no work\"" "$(jobs_now idle || echo lost)" $'\n'lost
rmdir "$T/sys/block/md0/md/sync_action"
rm "$T/sys/block/md0/md/degraded"; echo inactive >"$T/sys/block/md0/md/array_state"
is "an array that did not start is told" "$(array md0)" unknown
is "and is not \"no work\"" "$(jobs_now idle || echo lost)" $'\n'lost
echo external:imsm >"$T/sys/block/md0/md/metadata_version"
is "a container of the BIOS's own RAID never starts, and that is no fault" "$(array md0)$(jobs_now idle && echo read)" $'\n'read
rm "$T/sys/block/md0/md/array_state" "$T/sys/block/md0/md/metadata_version"; echo 0 >"$T/sys/block/md0/md/degraded"

is "no sensor of heat" "$(chip)" ""
H="$T/sys/class/hwmon"; mkdir -p "$H/hwmon0" "$H/hwmon1" "$T/proc"
echo acpitz >"$H/hwmon0/name"; echo 44000 >"$H/hwmon0/temp1_input"; echo coretemp >"$H/hwmon1/name"
i=2; for v in 35000 43000 41000 39000; do echo $v >"$H/hwmon1/temp${i}_input"; i=$((i + 1)); done
is "older Intel: a sensor for each core" "$(chip | grep -c hwmon1)" 4
if [ -n "${EPOCHREALTIME:-}" ]; then
  echo "cpu 1 1 1 1 1 1 1 1" >"$T/proc/stat"; printf 'MemTotal: 8 kB\nMemAvailable: 4 kB\n' >"$T/proc/meminfo"
  degrees() { local cpu_all=0 cpu_idle=0 energy=0 energy_at=0 heat=() engine=""; mapfile -t heat < <(chip); PROC="$T/proc" engine; [[ "$engine" =~ \"temp\":([a-z0-9]+) ]]; echo "${BASH_REMATCH[1]}"; }
  is "older Intel: the hottest core is told" "$(degrees)" 43
  echo k10temp >"$H/hwmon1/name"; echo 51600 >"$H/hwmon1/temp1_input"; is "AMD: its own sensor" "$(degrees)" 52
  mkdir -p "$T/sys/class/thermal/thermal_zone0"; echo x86_pkg_temp >"$T/sys/class/thermal/thermal_zone0/type"; echo 38000 >"$T/sys/class/thermal/thermal_zone0/temp"
  is "newer Intel: the sensor of the whole chip" "$(degrees)" 38
  rm -r "$H" "$T/sys/class/thermal"; is "no sensor: not known, and no zero" "$(degrees)" null
else echo "skip  the degrees: this Bash is older than 5"; fi

is "no UPS" "$(ups 0)" null
echo home >"$T/ups.names"; printf 'battery.charge: 87\ninput.voltage: 228.0\nups.load: 12\nups.status: OB DISCHRG\n' >"$T/ups"
is "a UPS on battery" "$(ups 5)" '{"status":"OB DISCHRG","charge":87,"load":12,"volt":228,"since":5}'
echo 'ups.status: OL' >"$T/ups"
is "a UPS that tells neither its charge nor its load" "$(ups 0)" '{"status":"OL","charge":null,"load":null,"volt":0,"since":0}'
: >"$T/ups"
is "a UPS that does not answer" "$(ups 0)" '{"status":"","charge":0,"load":0,"volt":0,"since":0}'
rm "$T/ups.names"
is "a UPS was there, and now nobody can be asked about it" "$(ups 0 '{"status":"OL"}')" '{"status":"","charge":0,"load":0,"volt":0,"since":0}'
is "there was none before either" "$(ups 0 null)" null

if stat -c %Y . >/dev/null 2>&1; then
  is "no backup set up" "$(backup)" null
  BACKUP_STAMP="$T/stamp" BACKUP_PROGRESS="$T/pct"
  told() { printf '{"at":%s,"hours":36,"pct":%s,"stuck":%s,"lost":%s,"blind":%s,"was":%s,"week":%s}' "$1" "$2" "$3" "$4" "${6:-false}" "$5" "${7:-null}"; }   # at, pct, stuck, lost, was, blind, week
  forget() { rm -f "$RUN/backup" "$T/pct"; touch -d @1000000 "$T/stamp"; }
  ago() { touch -d "$1 seconds ago" "$2"; stat -c %Y "$2"; }
  is "a backup that has never ended" "$(backup)" "$(told 0 null null false 0)"
  forget; is "a backup at rest" "$(backup)" "$(told 1000000 null null false 0)"
  at="$(ago -600 "$T/stamp")"; echo 64 >"$T/pct"; is "the clock was set back by ten minutes after the last good end: what is written now is a new run" "$(backup)" "$(told "$at" 64 null false 0)"
  forget; touch -d "1 year" "$T/stamp"; is "set back by a year: how old the last good end is nobody knows" "$(backup)" "$(told null null null false 0)"
  echo 64 >"$T/pct"; is "and a backup under way is told" "$(backup)" "$(told null 64 null false 0)"; forget
  echo "64.2%" >"$T/pct"; is "a backup under way" "$(backup)" "$(told 1000000 64 null false 0)"
  ago 60 "$T/pct" >/dev/null; at="$(ago 0 "$T/stamp")"
  is "a good end after the last number: it is over, whatever the number" "$(backup)" "$(told "$at" null null false 0)"
  forget; echo 08 >"$T/pct"; is "08 is a number" "$(backup)" "$(told 1000000 8 null false 0)"
  echo 64 >"$T/pct"; ago 3600 "$T/pct" >/dev/null; is "a copy that went silent halfway, and no good end since" "$(backup)" "$(told 1000000 null 64 false 0)"
  at="$(ago 0 "$T/stamp")"; is "a good end after it: nothing is stuck" "$(backup)" "$(told "$at" null null false 0)"
  for i in 100 '$(id)' ""; do
    forget; echo "$i" >"$T/pct"; is "\"$i\" is the end: a minute's grace for the stamp" "$(backup)" "$(told 1000000 99 null false 0)"
    at="$(ago 90 "$T/pct")"; is "\"$i\", and no good end within a minute: the run is lost" "$(backup)" "$(told 1000000 null null true "$at")"
    at="$(ago 0 "$T/stamp")"; is "\"$i\", then a good end: all is well" "$(backup)" "$(told "$at" null null false 0)"
  done
  forget; at="$(ago 300 "$T/stamp")"; echo 100 >"$T/pct"; ago 250 "$T/pct" >/dev/null
  is "100 written a little after the stamp is no other run" "$(backup)" "$(told "$at" null null false 0)"
  # The file of a run that was seen is deleted. The memory of it: when it last wrote, when it was last seen.
  forget; is "no file and no run seen: at rest" "$(backup)" "$(told 1000000 null null false 0)"
  echo 64 >"$T/pct"; at="$(ago 300 "$T/pct")"; backup >/dev/null; rm "$T/pct"
  is "the file is gone: a minute's grace, also for a script that writes seldom" "$(backup)" "$(told 1000000 99 null false 0)"
  echo "$at $((at + 9))" >"$RUN/backup"
  is "the file is gone and no good end came: the run is lost" "$(backup)" "$(told 1000000 null null true "$at")"
  is "it stays lost" "$(backup)" "$(told 1000000 null null true "$at")"
  echo 3 >"$T/pct"; is "the next run is under way" "$(backup)" "$(told 1000000 3 null false 0)"
  rm "$T/pct"; at="$(ago 0 "$T/stamp")"; is "a good end, its file deleted: all is well" "$(backup)" "$(told "$at" null null false 0)"
  touch -d @1000000 "$T/stamp"; is "a run that ended well is forgotten" "$(backup)" "$(told 1000000 null null false 0)"
  # No right to look, and a hung disk.
  mkdir "$T/hung"; printf '#!/bin/bash\necho "stat: cannot statx: Permission denied" >&2; exit 1\n' >"$T/hung/stat"; chmod +x "$T/hung/stat"
  forget; printf '#!/bin/bash\n[ "${*: -1}" != "%s" ] || { echo "stat: cannot statx: Permission denied" >&2; exit 1; }\nPATH="${PATH#*:}" exec stat "$@"\n' "$T/pct" >"$T/hung/stat"
  echo "5 5" >"$RUN/backup"; is "the file of the run cannot be asked: that is said, and the last good end stays" "$(PATH="$T/hung:$PATH" backup)" "$(told 1000000 null null false 0 true)"
  printf '#!/bin/bash\necho "stat: cannot statx: Permission denied" >&2; exit 1\n' >"$T/hung/stat"
  forget; echo 64 >"$T/pct"; backup >/dev/null
  is "the stamp cannot be asked: not known, and nothing is called lost" "$(echo "5 5" >"$RUN/backup"; PATH="$T/hung:$PATH" backup)" "$(told null null null false 0 true)"
  real="$(PATH="${PATH#*:}" command -v timeout)"
  if [ -n "$real" ]; then
    printf '#!/bin/bash\nexec sleep 60\n' | tee "$T/hung/stat" "$T/hung/lsblk" >"$T/hung/head"; chmod +x "$T"/hung/*; ln -s "$real" "$T/hung/timeout"
    t0=$SECONDS; backup >/dev/null
    is "a hung disk does not hold the backup" "$(PATH="$T/hung:$PATH" backup)" "$(told null 99 null false 0)"
    is "nor lsblk the rest" "$(PATH="$T/hung:$PATH" usb_disks || echo "no answer")" "no answer"
    is "all that within seconds" "$([ $((SECONDS - t0)) -lt 15 ] && echo yes)" yes
  else echo "skip  a hung disk: there is no timeout here"; fi
  forget
  week() { printf '%s %s\n' "$((EPOCHSECONDS - $1))" "$2" >"$STATE/backup-week"; backup | sed 's/.*"week"://; s/}$//'; }
  is "the week of the backup" "$(week 3600 1,0,null,1,1,1,0)" "[1,0,null,1,1,1,0]"
  is "no night has looked for two days: not the last seven" "$(week 180000 1,1,1,1,1,1,1)" null
  is "a week from the future" "$(week -7200 1,1,1,1,1,1,1)" null
  for i in 1,1,1,1,1,1 1,1,1,1,1,1,1,1 1,1,1,1,1,1,2 '1,1,1,1,1,1,1],"x":[1' ''; do is "no week: $i" "$(week 60 "$i")" null; done
  rm "$STATE/backup-week"
  BACKUP_STAMP="" BACKUP_PROGRESS=""
else echo "skip  the backup: this stat is not GNU's"; fi
# Time Machine: one image has many pieces open, and two Macs have two images.
mkdir -p "$T/proc/7/fd" "$T/sys/fs/cgroup"
is "Time Machine: the services cannot be seen" "$(PROC="$T/proc" macs)" null
mkdir "$T/sys/fs/cgroup/system.slice"
is "Samba does not run: no Mac copies" "$(PROC="$T/proc" macs)" 0
mkdir "$T/sys/fs/cgroup/system.slice/smb.service"; echo 7 >"$T/sys/fs/cgroup/system.slice/smb.service/cgroup.procs"
is "Samba runs, but its files cannot be seen" "$(PROC="$T/proc" macs)" null
mv "$T/sys/fs/cgroup/system.slice/smb.service/cgroup.procs" "$T/procs"
is "Samba is there, but its programs cannot be read: not zero" "$(PROC="$T/proc" macs)" null
: >"$T/sys/fs/cgroup/system.slice/smb.service/cgroup.procs"
is "the service is there without a program: no Mac copies" "$(PROC="$T/proc" macs)" 0
mv "$T/procs" "$T/sys/fs/cgroup/system.slice/smb.service/cgroup.procs"
ln -s /dev/null "$T/proc/7/fd/0"
is "no Mac copies" "$(PROC="$T/proc" macs)" 0
for i in 1 2 3; do ln -s "/media/disk/TM/anna.sparsebundle/bands/c$i" "$T/proc/7/fd/$i"; done
is "a Mac with three pieces open is one Mac" "$(PROC="$T/proc" macs)" 1
ln -s "/media/disk/TM/ben.sparsebundle/bands/c1" "$T/proc/7/fd/4"
is "two images are two Macs" "$(PROC="$T/proc" macs)" 2
ln -s "/media/disk/TM/cleo.backupbundle/bands/c1" "$T/proc/7/fd/5"
is "the other kind of image too" "$(PROC="$T/proc" open_images | tail -n 1)" "/media/disk/TM/cleo.backupbundle"; rm "$T/proc/7/fd/5"
mkdir "$T/here"; ln -s "$PWD"/src/* "$T/here/"
limits() { printf '%s\n' "$1" >"$T/here/settings.conf"; (HERE="$T/here"; settings; fullness 82 "$2"); }   # SETTINGS FREE
is "82 %, and 300 GB are free: one step calmer" "$(limits "" 300000000000)" ""
is "82 %, and 100 GB are free" "$(limits "" 100000000000)" filling
is "the limits of a full disk count" "$(limits FULL_FREE=500 300000000000)" filling
is "so they do from a file with the mark of Windows before its first line" "$(limits $'\xef\xbb\xbfFULL_FREE=500\r' 300000000000)" filling
is "a limit that is not a number is not taken" "$(limits 'FULL_FREE=1e3' 300000000000)" ""
is "almost full, and filling with much free" "$(limits FULL_CRIT=80 1000) $(limits FULL_CRIT=80 300000000000)" "full filling"
is "a disk that does not answer is not full" "$(fullness null 0)" ""
# The mark on the bar of a disk is where "fullness" begins to speak.
mark() { printf '%s\n' "$1" >"$T/here/settings.conf"; (HERE="$T/here"; settings; at="$(tight "$2")"; echo "$at $(fullness $((at - 1)) $(($2 * (101 - at) / 100)))|$(fullness "$at" $(($2 * (100 - at) / 100 - 1)))"); }   # SETTINGS SIZE
is "the mark of a small disk: where it fills up" "$(mark "" 500000000000)" "75 |filling"
is "of a large one: later, for much is free there" "$(mark "" 1000000000000)" "80 |filling"
is "of a very large one: where it would be almost full, were less free" "$(mark "" 12000000000000)" "90 |filling"
is "the settings move it" "$(mark $'FULL_WARN=60\nFULL_FREE=900' 2000000000000)" "60 |filling"
# Is there a way out: only who has set INTERNET_CHECK asks, and what is not known is neither yes nor no.
outside() { dev=eth0 rx=1 tx=2; internet | grep -o '"out":[a-z]*'; }
asks() { # WHAT CURL DOES [ADDRESS]
  printf '#!/bin/bash\necho "$*" >>"%s/curl.asked"; cat >>"%s/curl.asked"; %s\n' "$T" "$T" "$1" >"$T/bin/curl"; chmod +x "$T/bin/curl"; rm -f "$RUN/internet" "$T/curl.asked"
  INTERNET_CHECK="${2:-https://example.com/}"; reach; outside
}
is "no address is set: nobody has been asked" "$(INTERNET_CHECK=""; echo "$EPOCHSECONDS 0" >"$RUN/internet"; outside)" '"out":null'
is "it answers" "$(asks 'exit 0')" '"out":true'
is "asked once, by the address alone" "$(grep -c '^url = "https://example.com/"$' "$T/curl.asked") $(grep -c -- '^-q .*-I ' "$T/curl.asked")" "1 1"
is "one lost question is no fault" "$(asks "[ -e '$T/twice' ] || { : >'$T/twice'; exit 28; }")" '"out":true'
for i in 6 7 28; do is "nothing comes back: $i" "$(asks "exit $i") $(grep -c ^url "$T/curl.asked")" '"out":false 2'; done
is "it was there, and hung up without a word: that is an answer" "$(asks 'exit 52') $(grep -c ^url "$T/curl.asked")" '"out":true 1'
for i in 2 56 60 127; do is "that says nothing about the way out: $i" "$(asks "exit $i")" '"out":null'; done
is "an answer of six minutes ago is none" "$(asks 'exit 0' >/dev/null; echo "$((EPOCHSECONDS - 360)) 1" >"$RUN/internet"; INTERNET_CHECK=x; outside)" '"out":null'
# shellcheck disable=SC2030,SC2031  # each asks in a shell of its own
is "nor is one from tomorrow, nor half a line" "$(INTERNET_CHECK=x; echo "$((EPOCHSECONDS + 86400)) 0" >"$RUN/internet"; outside; echo "$EPOCHSECONDS" >"$RUN/internet"; outside)" $'"out":null\n"out":null'
# shellcheck disable=SC2031
taken() { printf '%s\n' "$1" >"$T/here/settings.conf"; (HERE="$T/here"; settings; echo "$INTERNET_CHECK"); }
is "the address in the settings" "$(taken 'INTERNET_CHECK=https://example.com:8443/a?b=c ')" "https://example.com:8443/a?b=c"
for i in 'ftp://example.com/' 'https://me:word@example.com/' 'example.com' 'https://example.com/"x' 'file:///etc/passwd' ''; do is "not an address to ask: $i" "$(taken "INTERNET_CHECK=$i")" ""; done
rm -f "$T/bin/curl" "$RUN/internet"; INTERNET_CHECK=""
is "a long name comes whole" "$(quote 'WD Elements Backup A' Disk)" "WD Elements Backup A"
# "Files moving": every disk that holds data, each once. sda1 is a plain disk, sdb a part of md0, sdc1 a USB disk.
mkdir -p "$T/sys/class/block" "$T/sys/devices"
for i in sda/sda1 sdb/sdb1 sdc/sdc1 md0; do
  mkdir -p "$T/sys/devices/$i"; ln -s "$T/sys/devices/$i" "$T/sys/class/block/${i##*/}"; [[ "$i" = md0 ]] || : >"$T/sys/devices/$i/partition"
done
printf '%s\n' "/dev/sda1 /DATA ext4 rw 0 0" "/dev/sda1 /media/HD ext4 rw 0 0" "/dev/md0 /media/Family btrfs rw 0 0" "/dev/sdc1 /media/Films exfat rw 0 0" "/dev/sda9 /boot vfat rw 0 0" >"$T/proc/mounts"
stats() { printf '8 0 %s 1 0 %s 0 1 0 %s 0 0 0 0\n' sda 0 "$1" sda1 0 "$1" sdb 0 "$2" sdb1 0 "$2" md0 0 "$2" sdc 0 "$3" sdc1 0 "$3" >"$T/proc/diskstats"; }
bytes() { local all usb usbs_dev=" sdc" plain_dev; stats "$@"; PROC="$T/proc"; plain_dev="$(plain_disks)"; moved; echo "$all $usb"; }
is "written to a plain disk" "$(bytes 2 0 0)" "1024 0"
is "written to an array: once, not for each of its disks" "$(bytes 0 2 0)" "1024 0"
is "written to a USB disk: once" "$(bytes 0 0 2)" "1024 1024"
# A copy goes through memory: the disks stand still between two bursts, what programs write does not. In pages of 4 KB.
memory() { printf '%s\n' "nr_free_pages 9" "nr_dirty $2" "nr_writeback $3" "nr_writeback_temp 7" "nr_dirtied $1" "nr_written 5" "nr_dirty_threshold 99" >"$T/proc/vmstat"; }
speed() { local PROC="$T/proc" all usb put kept all0=0 usb0=0 put0=0 usbs_dev="" plain_dev=" sda1 "; stats "$1" 0 0; memory "$2" "$3" "$4"; moved && moving 10000000 || echo null; }
is "nobody copies: the small writes of the system" "$(speed 40000 2000 500 0)" 0
is "between two bursts: the disks stand still, programs write 20 MB/s" "$(speed 0 48828 0 0)" 19999948
is "a slow copy of 2 MB/s" "$(speed 0 4883 0 0)" 2000076
is "the copy has ended, 400 MB still wait in memory" "$(speed 0 0 90000 10000)" 40960000
is "only read: a disk gives 10 MB/s" "$(speed 200000 0 0 0)" 10240000
rm "$T/proc/vmstat"
is "the kernel does not tell what waits: not known, so no go-ahead" "$(PROC="$T/proc" usbs_dev="" plain_dev=" sda1 "; moved && echo told || echo null)" null
# How the night went: what the night service left in its state, as one value of the line of figures.
# The line as "write_status" of src/tidy writes it: AGE in seconds, STATE, and the names in "down".
# DAYS: the days of the trash, not told before 1.3.2.
status() { printf '{"at":%s,"state":"%s","moving":null,"down":[%s],"stale":[],"skipped":[],"freed":5,"since":7%s}\n' $((EPOCHSECONDS - $1)) "$2" "${3:-}" "${4+,\"days\":$4}"; }
tells() { status "$@" >"$T/state/status.json"; asked; }
asked() { night=nothing; last_night; echo "$night"; }
short() { sed -E 's/"at":[0-9]+/"at":N/; s/,"moving".*"since":7//' <<<"$1"; }
json() { jq -s length <<<"$1" 2>/dev/null || echo broken; } # how many values it is
command -v jq >/dev/null || { echo "skip  whether it is one value of JSON: it needs jq"; json() { echo 1; }; }
is "no night yet" "$(asked)" null
is "a good night comes whole" "$(tells 60 ok | sed -E 's/"at":[0-9]+/"at":N/')" '{"at":N,"state":"ok","moving":null,"down":[],"stale":[],"skipped":[],"freed":5,"since":7,"left":[],"why":""}'
for i in 0 7 9999; do is "the days of the trash come with it: $i" "$(tells 60 ok "" $i | sed 's/.*"since":7,//')" "\"days\":$i,\"left\":[],\"why\":\"\"}"; done
for i in 007 10000 -1 '"7"' null '7,"x":1'; do is "days that are none: $i" "$(tells 60 ok "" "$i")" null; done
is "47 hours ago is still the last night" "$(short "$(tells $((47 * 3600)) ok)")" '{"at":N,"state":"ok","left":[],"why":""}'
is "49 hours ago: nobody knows how it is now" "$(tells $((49 * 3600)) ok)" null
is "switched off stays switched off, however long ago" "$(short "$(tells $((90 * 86400)) off)")" '{"at":N,"state":"off","left":[],"why":""}'
is "a clock a little behind the night" "$(short "$(tells -1800 ok)")" '{"at":N,"state":"ok","left":[],"why":""}'
is "a night from the future is not a fresh one" "$(tells -7200 ok)" null
is "a word that is not known" "$(tells 60 fine)" null
is "an app that is down, with a quote and a backslash in its name" "$(short "$(tells 60 down '"my \"app\\","Фото"' | sed 's/"moving":null,"down"/"down"/; s/,"stale".*"since":7//')")" '{"at":N,"state":"down","down":["my \"app\\","Фото"],"left":[],"why":""}'
for i in '"my "app""' '"my app\"' '"my \app"' $'"my\tapp"' '"a" "b"' '"a",' '"a"],"x":["b"'; do is "names that are not JSON: $i" "$(tells 60 down "$i")" null; done
# A name cut inside a letter: one such byte, and the page could read none of the figures. The night is told, the letters are not.
utf8() { iconv -f UTF-8 -t UTF-8 <<<"$1" >/dev/null 2>&1 && json "$1" || echo broken; }
for i in $'\xd0' $'\xe2\x82' $'\xf0\x9f\x92' $'\xff' $'\x82\xac' $'\xc0\xa2' $'\xed\xa0\x80' $'\xf4\x90\x80\x80' $'\xe2\xd0\x90\x82'; do
  tells 60 down "\"diary\",\"Ж$i\"" >"$T/one-night"; night="$(cat "$T/one-night")"
  is "a name with $(printf %s "$i" | od -An -tx1 | tr -d ' \n') in it: the night is still told" "$(utf8 "$night") $(grep -ac '"state":"down".*"down":\["diary","??*"\]' <<<"$night")" "1 1"
done
is "names in whole letters stay as they are" "$(tells 60 down '"Фото été 写真 💾"' | grep -o '"down":[^]]*]')" '"down":["Фото été 写真 💾"]'
good="$(status 60 ok)"
broken() { printf %s "$2" >"$T/state/status.json"; is "$1" "$(asked)" null; }
broken "an empty file" ''
broken "not JSON" $'ok\n'
broken "a line cut in half" "${good:0:40}"$'\n'
broken "a line without its last letter" "${good%?}"$'\n'
broken "something behind the line" "$good,\"x\":1"$'\n'
broken "a second line" "$good"$'\n{}\n'
broken "something before the line" "x$good"$'\n'
broken "a number that is none in JSON" $'{"at":007,"state":"off","moving":null,"down":[],"stale":[],"skipped":[],"freed":5,"since":7}\n'
rm "$T/state/status.json"; mkdir "$T/state/status.json"; is "a file that cannot be read" "$(asked 2>&1)" null; rmdir "$T/state/status.json"
left() { printf %b "$1" >"$T/state/left-alone"; tells 60 ok | sed 's/.*"since":7,//'; }
is "what was left alone, and why" "$(left 'images\tOld images are left alone: one & two\ntrash\tThe network trash is left alone\n')" '"left":["Old images are left alone: one & two","The network trash is left alone"],"why":""}'
is "large logs too" "$(left 'logs\tLarge container logs are left alone: no room\n')" '"left":["Large container logs are left alone: no room"],"why":""}'
is "a reason with a quote and a backslash" "$(left 'trash\tnot "C:\\new" here\n')" '"left":["not \"C:\\new\" here"],"why":""}'
is "control characters and letters that are not ours" "$(left 'trash\ta\033[1mb\tc\r\xffd\n')" '"left":["a?[1mb?c??d"],"why":""}'
is "lines that are no reason" "$(left 'trash\nother\tx\n\n\timages\nimages\t\ntrash\tthis one')" '"left":["this one"],"why":""}'
long="$(printf '"%.0s' {1..999})"; night="$(for i in {1..50}; do printf 'trash\t%s\n' "$long"; done >"$T/state/left-alone"; tells 60 ok)"
is "neither long nor many" "$(grep -o '"left":.*' <<<"$night" | tr -cd '\\,' | wc -c | tr -d ' ')" $((8 * 300 + 8))
is "and still JSON after the cut" "$(json "$night")" 1
rm "$T/state/left-alone"; printf '%s\n' 'the "clock" went \back' >"$T/state/why"
is "why it is not known how the night went" "$(tells 60 unknown | sed 's/.*"since":7,//')" '"left":[],"why":"the \"clock\" went \\back"}'
is "the reason of an earlier night is not told with a good one" "$(tells 60 ok | sed 's/.*"since":7,//')" '"left":[],"why":""}'
is "an app is down, and the night did not end well either" "$(tells 60 down | sed 's/.*"since":7,//')" '"left":[],"why":"the \"clock\" went \\back"}'
rm "$T/state/why"; is "not known, and no reason" "$(tells 60 unknown | sed 's/.*"since":7,//')" '"left":[],"why":""}'
# The writer itself: what it writes is what is read here. "first": the first night that updates, as the screen may tell it once.
mkdir -p "$T/root/var/lib/casaos/apps"/{one,two,three,four}
writes() { # WORDS OF write_status, then anything to do before it
  TIDYHOME_ROOT="$T/root" bash -c '. src/tidy; EPOCHSECONDS=$2 TRASH_DAYS=90; eval "$3"; write_status $1' _ "$1" "$EPOCHSECONDS" "${2:-}" >/dev/null 2>&1
  asked | sed 's/"at":[0-9]*,//'
}
wrote() { echo "{\"state\":\"$1\",\"moving\":$2,\"down\":[$3],\"stale\":[$4],\"skipped\":[$5],\"freed\":0,\"since\":0,\"days\":90,\"update\":${7:-1},\"first\":0,\"health\":${8:-1},\"step\":\"\",\"updated\":[],\"took\":0,\"macs\":0,\"left\":[],\"why\":\"\"${6:+,\"reasons\":{$6\}}}"; }
for i in ok off unknown; do is "as src/tidy writes it: $i" "$(writes $i)" "$(wrote $i null "" "" "")"; done
printf 'one\tskipped\t5\t0\tits data are in a volume\nthree\tstale\t5\t0\tit "says" no\ntwo\tdown\t5\t0\tit did not come back\nfour\tok\t5\t0\t\ngone\tdown\t5\t0\tx\n' >"$T/state/apps"
why='"two":"it did not come back","three":"it \"says\" no","one":"its data are in a volume"'
is "what became of the apps, and why: down comes first" "$(writes ok)" "$(wrote down null '"two"' '"three"' '"one"' "$why")"
is "one that is down is said, however the night went" "$(writes unknown | cut -c1-45) $(json "$(asked)")" '{"state":"down","moving":null,"down":["two"], 1'
is "switched off: nothing is looked after, so nobody is called down" "$(writes off)" "$(wrote off null "" "" "")"
is "HEALTH=0: it is said" "$(writes off 'HEALTH=0')" "$(wrote off null "" "" "" "" 1 0)"
is "UPDATE=0: only what is down" "$(writes ok 'UPDATE=0')" "$(wrote down null '"two"' "" "" '"two":"it did not come back"' 0)"
sed -i '/^two/d' "$T/state/apps"
is "one is behind" "$(writes ok | cut -c1-16) $(writes unknown | cut -c1-18)" '{"state":"stale" {"state":"unknown"'
sed -i '/^three/d' "$T/state/apps"
is "one that cannot be updated is no fault" "$(writes ok)" "$(wrote ok null "" "" '"one"' '"one":"its data are in a volume"')"
# An app is being updated: as long as the program that says so is there. "pid" says which one: its number, when it began, and after which start
# of the server. The clock has no say in it: after a power cut it is often set right in the middle of the work.
up="$T/uptime"; mkdir -p "$up/sys/kernel/random" "$up/77"; echo one-start >"$up/sys/kernel/random/boot_id"; echo "60.12 5.0" >"$up/uptime"
program() { echo "77 ($1) ${2:-S} 1 77 77 0 -1 4194560 900 0 0 0 1 2 0 0 20 0 1 0 ${3:-4000} 9000000 900 18446744073709551615" >"$up/77/stat"; }   # NAME [STATE [TICKS]]
program tidy; busy='"state":"busy","moving":"one"'; cut='"state":"unknown","moving":null'
now_is() { PROC="$up" asked | grep -oE '"state":"[a-z]*","moving":(null|"[^"]*")|^null$|^\{"update":1\}$'; }
aged() { sed -i "s/\"at\":[0-9]*/\"at\":$((EPOCHSECONDS - $1))/" "$T/state/status.json"; }
writes busy CHANGING=one >/dev/null; is "the writer says which program it is" "$(sed -E 's/^[1-9][0-9]* [0-9]+ [0-9a-f-]{36}$/all three/' "$T/state/pid")" "all three"
echo "77 4000 one-start" >"$T/state/pid"
is "an app is being updated: which one" "$(now_is) $(json "$(PROC="$up" asked)")" "$busy 1"
for i in 300 31536000 -31536000; do aged $i; is "the clock was set right by $i seconds meanwhile: it is still at work" "$(now_is)" "$busy"; done
aged 60
for i in 'a b' 'a) S 1 (b' '(x)' $'a\n) Z 1'; do program "$i"; is "the name of a program may be anything: $(printf %q "$i")" "$(now_is)" "$busy"; done
program tidy S 4001; is "another program has its number by now" "$(now_is)" "$cut"
program tidy Z; is "it was ended, and nobody has fetched it yet" "$(now_is)" "$cut"
program tidy; echo another-start >"$up/sys/kernel/random/boot_id"; is "the server started anew, and another one began at the same moment of it" "$(now_is) $(json "$(PROC="$up" asked)")" "$cut 1"
echo one-start >"$up/sys/kernel/random/boot_id"; : >"$up/77/stat"; is "nothing can be read of it" "$(now_is)" "$cut"
rm "$up/77/stat"; is "the program was ended in the middle of it: nobody is at work" "$(now_is)" "$cut"
aged 200000; is "and that was more than two days ago: no news, but updates are on" "$(now_is)" '{"update":1}'
program tidy; rm "$up/sys/kernel/random/boot_id"; aged 60; is "which start it was cannot be seen now" "$(now_is)" "$cut"
echo "77 4000" >"$T/state/pid"; is "nor could it be then" "$(now_is)" "$busy"
# An earlier build of 1.4.0 wrote the number alone: there the age counts.
echo 77 >"$T/state/pid"; is "the number alone, and as old as the server allows" "$(now_is)" "$busy"
aged 61; is "the number alone: the server started anew since" "$(now_is) $(json "$(PROC="$up" asked)")" "$cut 1"
echo "900000.12 5.0" >"$up/uptime"; aged 172000; is "the number alone: it is not that long ago" "$(now_is)" "$busy"
aged 173000; is "the number alone: two days are too long" "$(now_is)" '{"update":1}'
aged 60; rm -r "$up/77"; is "the number alone: it has ended" "$(now_is)" "$cut"
rm "$T/state/pid"; is "no such file, as 1.3.2 left it: nobody knows which program it was" "$(now_is)" "$cut"
rm -r "$up"
for i in ok unknown stale down; do is "three days ago and updates are on, so the page knows that it does not know: $i" "$(tells 259200 $i "" '30,"update":1,"first":0')" '{"update":1}'; done
is "three days ago, and updates are off" "$(tells 259200 ok "" '30,"update":0,"first":0')" null
is "three days ago, and all is off" "$(short "$(tells 259200 off "" '30,"update":1,"first":0')" | cut -c1-21)" '{"at":N,"state":"off"'
# More apps than any server has: the line stays one that is read, and what is in it is whole.
for i in {1..400}; do mkdir "$T/root/var/lib/casaos/apps/an-app-with-a-long-name-$i"; printf 'an-app-with-a-long-name-%s\tskipped\t5\t0\tits "data" are in a volume\n' "$i"; done >"$T/state/apps"
writes ok >"$T/many"; is "four hundred apps that are not updated: still read, still JSON" "$(json "$(asked)") $([ "$(grep -o an-app "$T/many" | wc -l)" -gt 200 ] && echo many)" "1 many"
printf '%s\n' $'a b\tx' $'"x\ty' $'good\ta "b" \\c' $'bad\xff\tx' $'../x\ty' >"$T/state/reasons"
is "reasons: only plain names of folders" "$(tells 60 ok | grep -o '"reasons".*')" '"reasons":{"good":"a \"b\" \\c"}}'
rm -rf "${T:?}/state"/{apps,reasons,night} "${T:?}/root"
for i in '"update":2,"first":0' '"update":1' '"first":0' '"update":1,"first":007' '"update":1,"first":0,"x":1'; do is "not the line of 1.4.0: $i" "$(tells 60 ok "" "30,$i")" null; done
is "the line of 1.4.0" "$(tells 60 ok "" '30,"update":1,"first":1798700000' | sed 's/.*"days"/"days"/')" '"days":30,"update":1,"first":1798700000,"left":[],"why":""}'
for i in '"health":2' '"health":' '"x":1' '"health":1,"health":1'; do is "not the line of 1.6.0: $i" "$(tells 60 ok "" "30,\"update\":1,\"first\":0,$i")" null; done
for i in 0 1; do is "the line of 1.6.0, it looks at the disks: $i" "$(tells 60 ok "" "30,\"update\":1,\"first\":0,\"health\":$i" | sed 's/.*"first"/"first"/')" "\"first\":0,\"health\":$i,\"left\":[],\"why\":\"\"}"; done
# What 1.8.0 tells besides, in a file of its own: what the night is at, and what it has done.
new='"step":"trash","updated":["a-b","c"],"took":31,"macs":1798700000' none='"health":1,"left":[],"why":""}'
since() { # WHAT THE FILE HOLDS AFTER "at" [SECONDS BESIDE THE NIGHT]
  status 60 ok "" '30,"update":1,"first":0,"health":1' >"$T/state/status.json"; printf '{"at":%s,%s}\n' $(($(grep -oE '[0-9]{9,}' "$T/state/status.json" | head -1) + ${2:-0})) "$1" >"$T/state/status-more"
  asked | sed 's/.*"health"/"health"/'
}
is "the file of 1.8.0: what the night is at, and what it has done" "$(since "$new") $(json "$(asked)")" "\"health\":1,$new,\"left\":[],\"why\":\"\"} 1"
is "at no step, and nothing done" "$(since '"step":"","updated":[],"took":0,"macs":0')" '"health":1,"step":"","updated":[],"took":0,"macs":0,"left":[],"why":""}'
for i in '"step":"<b>"' '"step":trash' '"took":-1' '"took":007' '"macs":null' '"updated":["a" "b"]' '"updated":"a"' '"step":"abcdefghijklmnopqrstu"'; do
  k="${i%%:*}"; is "not the file of 1.8.0, so the night is told without it: $i" "$(since "$(sed -E "s/$k:(\"[^\"]*\"|\[[^]]*\]|[0-9]+)/${i//\//\\/}/" <<<"$new")")" "$none"
done
is "one of the four is missing" "$(since '"step":"trash","updated":[],"took":31')" "$none"
is "it is of another night: an older version has been here meanwhile" "$(since "$new" -86400)" "$none"
rm "$T/state/status-more"; is "there is no such file" "$(asked | sed 's/.*"health"/"health"/')" "$none"
rm -f "$T/state/status.json"

# Whole turns, as the service makes them: what is asked how often. Every start of a stub is written down.
if [ -n "${EPOCHREALTIME:-}" ] && command -v sqlite3 >/dev/null; then
  stub() { printf '#!/bin/bash\necho %s >>"%s/calls"\n%s\n' "$1" "$T" "$2" >"$T/bin/$1"; chmod +x "$T/bin/$1"; }
  calls() { grep -c "^$1$" "$T/calls"; }
  stub busctl 'echo "s \"idle\""'
  stub lsblk 'cat "'"$T"'/lsblk"'
  stub docker 'if [ "$1" = ps ]; then cat "'"$T"'/ps"; else cat "'"$T"'/inspect"; fi'
  figures="" J="$T/jelly"; mkdir -p "$J/data" "$T/proc/net" "$T/proc/4711"; : >"$T/calls"; : >"$T/proc/net/route"; memory 0 0 0; stats 0 0 0
  plug() { printf '%s\n' "/dev/sda1 /DATA ext4 rw 0 0" "overlay /var/lib/docker/overlay2/1/merged overlay rw 0 0" "$@" >"$T/proc/mounts"; }
  plug; echo 'NAME="sda" PKNAME="" TRAN="sata" MOUNTPOINT=""' >"$T/lsblk"
  echo 'jellyfin|jellyfin|running|Up 2 hours|jellyfin/jellyfin:10' >"$T/ps"; echo "2026-01-01T10:00:00.5Z|4711|$J" >"$T/inspect"
  sqlite3 "$J/data/jellyfin.db" 'CREATE TABLE ActivityLogs (Id INTEGER PRIMARY KEY, Type TEXT, UserId TEXT, ItemId TEXT, DateCreated TEXT)'
  plays() { sqlite3 "$J/data/jellyfin.db" "INSERT INTO ActivityLogs (Type, UserId, ItemId, DateCreated) VALUES ('$1', 'u', '$2', datetime('now', '$3'))"; }
  turns() { local i; for ((i = 0; i < $1; i++)); do turn; done; }
  value() { [[ "$figures" =~ \"$1\":([^,}]*) ]] && echo "${BASH_REMATCH[1]}"; }
  service() { # in one shell, with the variables of "live"
    eval "$(declare -f live | grep '^ *local ')"
    local PROC="$T/proc"; begin
    turn; wait; is "nobody watches" "$(value watching)" 0
    is "an app list that is asked is there" "$(value down)" "[]"
    is "no night yet, and the line is one JSON" "$(grep -o '"tidy":null' <<<"$figures") $(json "$figures")" '"tidy":null 1'
    status 60 down '"my \"app\\"' >"$T/state/status.json"; printf 'trash\tnot "C:\\new"\n' >"$T/state/left-alone"; turns 5
    is "the night is told within 10 seconds" "$(grep -o '"tidy":{.*}' <<<"$figures" | grep -oE '"state":"down"|"down":\["my [^]]*\]|"left":\[[^]]*\]' | tr '\n' ' ')" '"state":"down" "down":["my \"app\\"] "left":["not \"C:\\new\""] '
    is "and the line is still one JSON" "$(json "$figures")" 1
    printf '{"at":' >"$T/state/status.json"; turns 5; is "a night cut in half does not break the line" "$(grep -o '"tidy":null' <<<"$figures") $(json "$figures")" '"tidy":null 1'
    rm "$T/state/status.json" "$T/state/left-alone"
    plays VideoPlayback film '-1 minute'; plays VideoPlayback old '-13 hours'
    turns 5; is "a viewer is seen within 10 seconds, one of 13 hours ago is none" "$(value watching)" 1
    is "and Docker is not asked for it again" "$(calls docker)" 2
    is "the USB disks are asked once, not every time" "$(calls lsblk)" 1
    plug "overlay /var/lib/docker/overlay2/2/merged overlay rw 0 0"; turns 5
    is "a container that starts does not make it ask for disks" "$(calls lsblk)" 1
    plug "/dev/sdc1 /media/Films exfat rw 0 0"; printf '%s\n' 'NAME="sdc" PKNAME="" TRAN="usb" MOUNTPOINT=""' 'NAME="sdc1" PKNAME="sdc" TRAN="" MOUNTPOINT="/media/Films"' >"$T/lsblk"
    turns 5; wait; is "a USB disk plugged in is there within 10 seconds" "$(grep -o '"kind":"usb","name":"Films"' <<<"$figures")" '"kind":"usb","name":"Films"'
    is "and is asked about once" "$(calls lsblk)" 2
    is "it was just seen: no word yet whether it is free" "$(value usb)" '"look"'
    plug; echo 'NAME="sda" PKNAME="" TRAN="sata" MOUNTPOINT=""' >"$T/lsblk"
    turns 5; wait; is "taken out: gone within 10 seconds" "$(grep -c Films <<<"$figures")" 0
    ln -s "$J/data" "$T/elsewhere-data"; mv "$J/data" "$J/real"; ln -s "$J/real" "$J/data"
    turns 5; is "a link in place of the folder of Jellyfin is not followed: not known" "$(value watching)" null
    rm "$J/data"; mv "$J/real" "$J/data"
    turns 5; is "the folder is back" "$(value watching)" 1
    mkdir "$J/deep"; mv "$J/data" "$J/deep/data"; mv "$J/deep" "$J/data"
    turns 5; is "linuxserver.io keeps the database one folder deeper" "$(value watching)" 1
    sqlite3 "$J/data/jellyfin.db" 'CREATE TABLE ActivityLogs (Id INTEGER PRIMARY KEY, Type TEXT, UserId TEXT, ItemId TEXT, DateCreated TEXT)'
    turns 5; is "and an old one beside it does not hide the viewer" "$(value watching)" 1
    rm "$J/data/jellyfin.db"; mv "$J/data" "$J/deep"; mv "$J/deep/data" "$J/data"; rmdir "$J/deep"
    rmdir "$T/proc/4711"; echo 'jellyfin|jellyfin|exited|Exited|jellyfin/jellyfin:10' >"$T/ps"
    turns 5; is "Jellyfin was stopped: within 10 seconds nobody watches" "$(value watching)" 0
    mkdir "$T/proc/4711"; echo 'jellyfin|jellyfin|running|Up|jellyfin/jellyfin:10' >"$T/ps"; stub docker 'exit 1'
    turns 30; is "Docker gives no answer: not known" "$(value watching) $(value down)" "null null"
    stub docker 'if [ "$1" = ps ]; then cat "'"$T"'/ps"; else cat "'"$T"'/inspect"; fi'
    for image in lscr.io/linuxserver/jellyfin jellyfin/jellyfin@sha256:1f 0123456789ab; do
      echo "|jellyfin|running|Up|$image" >"$T/ps"; look_at_apps; is "Jellyfin without a tag and without a project: $image" "${jelly%%|*}" 4711
    done
    echo "|db|running|Up|0123456789ab" >"$T/ps"; look_at_apps; is "another app is not Jellyfin" "$jelly" ""
    echo home >"$T/ups.names"; echo 'ups.status: OL' >"$T/ups"; begin; turn; echo 'ups.status: OB' >"$T/ups"; begin; turn
    is "on battery since nobody knows when: nobody looked" "$(value since)" 0
    echo 'ups.status: OL' >"$T/ups"; power=""; turns 5; is "a UPS" "$(value status)" '"OL"'
    rm "$T/ups.names"; turns 5; is "the program that asks the UPS has stopped: no answer, not \"no UPS\"" "$(value status)" '""'
    : >"$T/lsblk"; plug "/dev/sdc1 /media/Films exfat rw 0 0"; turns 10; wait
    is "lsblk gives no answer: whether a USB disk is free is not known" "$(value usb)" '"unknown"'
  }
  service
  # The clock is set between two looks: files that are being copied do not stand still for it
  jump() { # two looks, ten seconds apart and a year by the clock, and what the page is told of the files that are written between them
    eval "$(declare -f live | grep '^ *local ')"
    local PROC="$T/proc"; begin; memory 0 0 0; echo "100.00 1" >"$PROC/uptime"; turn
    unset EPOCHREALTIME; EPOCHREALTIME="$(($(date +%s) + 31536000)).000000"; n=5; memory 48828 0 0; echo "110.00 1" >"$PROC/uptime"; turn; value moving
  }
  is "the clock is set forward while files are copied: they are seen" "$(jump)" 19999948
  rm "$T/proc/uptime"
  # Jellyfin has run for so many seconds, and by the clock of its start it began then; a video was begun by that clock or by the one of now
  up="$T/up"; mkdir -p "$up/4712"; echo "90000.00 1" >"$up/uptime"; rm -rf "$J/data"; mkdir "$J/data"; sqlite3 "$J/data/jellyfin.db" 'CREATE TABLE ActivityLogs (Id INTEGER PRIMARY KEY, Type TEXT, UserId TEXT, ItemId TEXT, DateCreated TEXT)'
  seen() { # SECONDS it has run, its START and that of the video as sqlite3 reads them
    echo "4712 (jellyfin) S 1 $(printf '0 %.0s' {1..17})$(((90000 - $1) * 100)) 0" >"$up/4712/stat"; sqlite3 "$J/data/jellyfin.db" 'DELETE FROM ActivityLogs'; plays VideoPlayback film "$3"
    PROC="$up" watching "4712|$(sqlite3 :memory: "SELECT datetime('now', '$2')")|$J"
  }
  is "the clock was not touched: a viewer, one from before its start, one of 13 hours ago" "$(seen 300 '-300 seconds' '-60 seconds') $(seen 300 '-300 seconds' '-400 seconds') $(seen 50000 '-50000 seconds' '-13 hours')" "1 0 0"
  is "set forward by ten minutes or a year in the middle of a video: it is seen" "$(seen 300 '-900 seconds' '-700 seconds') $(seen 300 '-31536300 seconds' '-31536100 seconds')" "1 1"
  is "set back before a video: it is seen" "$(seen 300 '+300 seconds' '-60 seconds') $(seen 300 '+31536000 seconds' '-60 seconds')" "1 1"
  # The clock is set back by five hours while nobody looks: all that was written is from the future then.
  back() ( # how many times the figures were made, for one page that looked once
    seats() { :; }; still_ours() { :; }; begin() { n=1; }; k=0; turn() { echo >>"$T/turned"; figures='{"n":1}'; }
    nap() {
      case $((++k)) in
        3) seen=$((EPOCHSECONDS + 18000)); touch -d '5 hours' "$RUN/health" "$RUN/figures"; touch -d '5 hours' "$RUN/rest" ;;
        5) sleep 0.1; cat "$RUN/figures" >/dev/null; sleep 0.02 ;;
        40) exit ;;
        *) sleep 0.02 ;;
      esac
    }
    : >"$T/turned"; : >"$RUN/index.html"; live
  )
  back; is "the clock was set back: a page that comes is seen, and then it sleeps again" "$(wc -l <"$T/turned" | tr -d ' ') $(cat "$RUN/figures")" "1 {}"
  is "and the health of the disks is asked for anew" "$(find "$RUN/health" -mmin -30)" ""
  rm "$T/bin/lsblk" "$T/bin/docker" "$T/bin/busctl"
else echo "skip  whole turns: they need Bash 5 and sqlite3"; fi

# "check": its text goes into public issues.
if [ -n "${EPOCHREALTIME:-}" ] && stat -c %Y . >/dev/null 2>&1; then
  mkdir -p "$T/www/assets" "$T/proc/self"; printf 'ID=zimaos\nVERSION_ID=1.8.1\n' >"$T/os"
  sed -n 's/^  for word in \(.*\); do$/\1/p' src/tidyhome >"$T/www/assets/Home-1.js"
  printf '<html>\n</head>\n' >"$T/www/index.html"; : >"$T/proc/self/mountinfo"
  printf '#!/bin/bash\n[ "$1" != is-active ] || echo active\n' >"$T/bin/systemctl"; chmod +x "$T/bin/systemctl"
  ask() { PROC="$T/proc" check >"$T/said"; echo "$?"; }
  says() { grep -c -- "$1" "$T/said"; }
  is "off, nothing in the way: answers 1" "$(ask)" 1
  is "and says what next" "$(says '^Next: ')" 1
  for i in "its module was removed with zpkg" "this is not ZimaOS" "ZimaOS 1.9 is not tested yet, and ONLY_TESTED=1" "another add-on is already laid over index.html" '"min-w-68" is not in its page'; do
    echo "$i" >"$RUN/native"; is "$i: answers 2" "$(ask)" 2; is "$i: the reason, and what next" "$(says "$i")$(says '^Next: ')" 11
  done
  rm "$RUN/native"; echo "$MARK" >>"$T/www/index.html"; echo "1 1 0:1 /run/index.html $PAGE rw" >"$T/proc/self/mountinfo"
  echo '{}' >"$RUN/figures"; chmod 600 "$RUN/figures"
  is "on, nobody looks: answers 0" "$(ask)" 0; is "on, nobody looks: says so" "$(says 'nobody is looking')" 1
  echo '{"name":"Holiday 2019","down":["diary"]}' >"$RUN/figures"; status 60 down '"diary"' >"$T/state/status.json"
  is "on, somebody looks: answers 0" "$(ask)" 0; is "on: the figures are fresh" "$(says fresh)" 1
  is "who can read them" "$(says 'signed in')" 1
  is "no name of a disk or an app, no folder of a user" "$(grep -cE "Holiday|diary|/media|/DATA|$T|$HOME" "$T/said")" 0
  chmod 644 "$RUN/figures"; ask >/dev/null; is "figures in the open are called a fault" "$(says 'that is a fault')" 1; chmod 600 "$RUN/figures"
  touch -d '5 minutes ago' "$RUN/figures"; is "somebody looks and the figures are old: answers 1" "$(ask)" 1; is "and says so" "$(says 'stopped, the last ones are')" 1
  rm "$RUN/figures"; is "on without its service: answers 1" "$(ask)" 1
  echo '{}' >"$RUN/figures"
else echo "skip  check: it needs Bash 5 and GNU stat"; fi

# A reader that stops early, as "| head -3", is no fault to complain of. Where a broken pipe does not end a program, bash says so for each line.
cut_short() { ( trap '' PIPE; { bash src/tidyhome check 2>"$T/complaint"; echo "$?" >"$T/answer"; } | : ); wc -l <"$T/complaint" | tr -d ' '; }
is "check, and nobody reads to the end: not a word on it" "$(cut_short)" 0
is "and the answer is the same" "$(cat "$T/answer")" "$(bash src/tidyhome check >/dev/null 2>&1; echo $?)"

# The figures reach the page through the ZimaOS profile of each user: a link there, to a file that only root can read.
P="$T/profiles"; mkdir -p "$P/1" "$P/2/tidyhome-now.json" "$P/12" "$P/db" "$T/elsewhere"; ln -s "$T/elsewhere" "$P/3"; echo old >"$P/12/tidyhome-now.json"
echo '{}' >"$RUN/figures"; seats
is "every user has the link, also one who had a file there" "$(readlink "$P/1/tidyhome-now.json" "$P/12/tidyhome-now.json" | sort -u)" "$RUN/figures"
is "nothing is laid beside the users, behind a link, or into a folder" "$(find "$P/db" "$P/2" "$T/elsewhere" -type l)" ""
unseat; is "all the links go, and nothing else" "$(cd "$P" && echo */*)" "2/tidyhome-now.json"
is "a name cannot break the JSON" "$(quote 'Fi"l\\ms}' Disk)" Films
# The service may run in any locale, or in none: the letters are the same.
for l in C "$(locale -a | grep -im1 'utf-*8')"; do
  LC_ALL=$l
  is "$l: a name in any script comes whole" "$(quote 'Фото été 写真 💾' Disk)" 'Фото été 写真 💾'
  is "$l: nor can one in another script break the JSON" "$(quote $'Ф"и\\134л\\042ь\x01\t\n\x7f\xc2\x85м' Disk)" Фильм
  # A lone first byte, a stray one, a quote written too long, half of a pair of UTF-16, past the last letter, cut at the end.
  is "$l: broken UTF-8 is left out" "$(quote $'\xd0"\xffД\xc0\xa2и\xed\xa0\x80с\xf4\x90\x80\x80к\xf0\x9f\x92' Disk)" Диск
  is "$l: nothing but broken UTF-8 is no name" "$(quote $'\xc4\xe8\xf1\xea' Disk)" Disk
  a="$(printf 'a%.0s' {1..99})"
  is "$l: a long name is cut between letters" "$(quote "a${a//a/я}" Disk)" "$(b="$(quote "$a" Disk)"; echo "a${b//a/я}" | sed 's/я$//')"
done
unset LC_ALL
is "a digit after a space, as /proc/mounts writes it" "$(quote 'Диск\0401' Disk)" "Диск 1"
is "a label as lsblk writes it" "$(quote '\xd0\x94\xd0\xb8\xd1\x81\xd0\xba\x202' Disk)" "Диск 2"
# The folder is asked by its real name: this stat knows no other.
mkdir "$T/one"; printf '#!/bin/bash\n[ "${*: -1}" = "/media/Диск 1" ] && echo 100 50 1\n' >"$T/one/stat"; chmod +x "$T/one/stat"
printf '%s\n' '/dev/sdz1 /media/Диск\0401 ext4 rw 0 0' >"$T/proc/mounts"
is "a disk with a digit after a space answers" "$(PATH="$T/one:$PATH" PROC="$T/proc" usbs_dev=""; disks | grep -o '"name":"Д[^}]*"silent":[a-z]*')" \
  '"name":"Диск 1","used":50,"free":50,"silent":false'
exit $bad
