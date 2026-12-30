#!/bin/bash
# The words about disks, arrays, the UPS and the backup, on made-up answers of the tools: bash tests/figures.test.sh
# Needs no root and no ZimaOS. Without jq the part about SMART is skipped, and says so.
# shellcheck disable=SC2016,SC2034,SC1091
set -u
cd "$(dirname "$0")/.." || exit 1
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export TIDYHOME_SYS="$T/sys" TIDYHOME_RUN="$T/run" PATH="$T/bin:$PATH"
mkdir -p "$T/bin" "$T/run" "$T/sys/block/sda/queue" "$T/sys/block/nvme0n1/queue" "$T/sys/block/mmcblk0/device" "$T/sys/block/md0/md"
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
word() { examine; health "$1"; }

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
  is "of two disks the worse one is told" "$(health sda nvme0n1)" "worn 60"
else echo "skip  SMART: there is no jq here"; examine; fi
is "eMMC within its life" "$(health mmcblk0)" "ok 0"
echo 0x0b 0x01 >"$T/sys/block/mmcblk0/device/life_time"
is "eMMC past its life" "$(word mmcblk0)" "worn 0"

md() { echo "$1" >"$T/sys/block/md0/md/degraded"; echo "$2" >"$T/sys/block/md0/md/sync_action"; array md0; }
is "an array in order" "$(md 0 idle)" ok
is "an array without a disk" "$(md 1 idle)" degraded
is "an array that is being rebuilt" "$(md 1 recover)" rebuild
is "a planned check is not a fault" "$(md 0 check)" ok
is "a plain disk is no array" "$(array sda)" ""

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
: >"$T/ups"
is "a UPS that does not answer" "$(ups 0)" '{"status":"","charge":0,"load":0,"volt":0,"since":0}'

if stat -c %Y . >/dev/null 2>&1; then
  is "no backup set up" "$(backup)" null
  BACKUP_STAMP="$T/stamp" BACKUP_PROGRESS="$T/pct"
  is "a backup that has never ended" "$(backup)" '{"at":0,"hours":36,"pct":null}'
  touch -d @1000000 "$T/stamp"
  is "a backup at rest" "$(backup)" '{"at":1000000,"hours":36,"pct":null}'
  echo "64.2%" >"$T/pct"; is "a backup under way" "$(backup)" '{"at":1000000,"hours":36,"pct":64}'
  echo 08 >"$T/pct"; is "08 is a number" "$(backup)" '{"at":1000000,"hours":36,"pct":8}'
  echo 100 >"$T/pct"; is "100 is the end" "$(backup)" '{"at":1000000,"hours":36,"pct":null}'
  echo '$(id)' >"$T/pct"; is "anything else is not a number" "$(backup)" '{"at":1000000,"hours":36,"pct":null}'
  echo 64 >"$T/pct"; touch -d '1 hour ago' "$T/pct"; is "a progress nobody moves on" "$(backup)" '{"at":1000000,"hours":36,"pct":null}'
else echo "skip  the backup: this stat is not GNU's"; fi
# Time Machine: one image has many pieces open, and two Macs have two images.
mkdir -p "$T/proc/7/fd" "$T/sys/fs/cgroup/system.slice/smb.service"; echo 7 >"$T/sys/fs/cgroup/system.slice/smb.service/cgroup.procs"
is "no Mac copies" "$(PROC="$T/proc" macs)" 0
for i in 1 2 3; do ln -s "/media/disk/TM/anna.sparsebundle/bands/c$i" "$T/proc/7/fd/$i"; done
is "a Mac with three pieces open is one Mac" "$(PROC="$T/proc" macs)" 1
ln -s "/media/disk/TM/ben.sparsebundle/bands/c1" "$T/proc/7/fd/4"
is "two images are two Macs" "$(PROC="$T/proc" macs)" 2
mkdir "$T/here"; ln -s "$PWD"/src/* "$T/here/"
limits() { printf '%s\n' "$1" >"$T/here/settings.conf"; (HERE="$T/here"; settings; addition | grep -o 'FULL = "[0-9,]*"'); }
is "the limits of a full disk reach the page" "$(limits FULL_FREE=500)" 'FULL = "75,90,500"'
is "a limit that is not a number is not taken" "$(limits 'FULL_FREE=1e3')" 'FULL = "75,90,200"'
is "a long name comes whole" "$(quote 'WD Elements Backup A' Disk)" "WD Elements Backup A"
is "a name cannot break the JSON" "$(quote 'Fi"l\\ms}' Disk)" Films
exit $bad
