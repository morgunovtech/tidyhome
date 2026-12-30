#!/bin/bash
# The module on a real ZimaOS in a virtual machine: the last release, this version over it, its page in a browser,
# a newer version, a restart, remove, and the way back to the last release.
# On a Linux you can throw away, with KVM (GitHub's runners have it); .github/workflows/vm.yml does it all.
#   sudo bash tests/vm.sh the-installer-of-zimaos.iso
# ZimaOS is taken from IceWhale's own release and never stored in this repository.
set -euo pipefail
cd "$(dirname "$0")/.."
ISO="$(realpath "$1")"
[ "$(id -u)" = 0 ] && [ -e /dev/kvm ] || { echo "needs root and /dev/kvm" >&2; exit 2; }
W="$(mktemp -d)"; loop="" serve=""
finish() { umount "$W/overlay" 2>/dev/null || true; [ -z "$loop" ] || losetup -d "$loop" || true; [ -z "$serve" ] || kill "$serve" || true; rm -rf "$W"; }
trap finish EXIT

# The module as it is, and the same one called 9.9.9: the update.
mkdir -p "$W/web/next" "$W/next"
bash scripts/pack.sh; cp dist/tidyhome.raw "$W/web/"
cp -R src module scripts install.sh CHANGELOG.md "$W/next/"
sed -i 's/^VERSION=.*/VERSION=9.9.9/' "$W/next/src/tidyhome"; echo "## 9.9.9 — 2099-01-01" >>"$W/next/CHANGELOG.md"
bash "$W/next/scripts/pack.sh"; cp "$W/next/dist/tidyhome.raw" "$W/web/next/"
# The last release, as people have it.
mkdir "$W/web/last"
curl -fsSL --proto '=https' -o "$W/web/last/tidyhome.raw" https://github.com/morgunovtech/tidyhome/releases/latest/download/tidyhome.raw
{ bash src/tidyhome version; unsquashfs -cat "$W/web/last/tidyhome.raw" usr/share/tidyhome/VERSION; } | tr '\n' ' ' >"$W/web/versions"
python3 -m http.server -d "$W/web" 8099 >/dev/null 2>&1 & serve=$!

# The disk, as the installer of ZimaOS lays it out (data/genimage-efi.cfg in the ISO).
(cd "$W" && 7z x -y "$ISO" data >/dev/null && gunzip data/boot.vfat.gz data/data.ext4.gz)
truncate -s 24G "$W/disk"
sfdisk -q "$W/disk" <<'E'
label: gpt
start=1MiB, size=128MiB, type=U, uuid=b3dd0952-733c-4c88-8cba-cab9b8b4377f, name=casaos-boot
size=24MiB, type=L, uuid=26700fc6-b0bc-4ccf-9837-ea1a4cba3e65, name=casaos-kernel0
size=6144MiB, type=L, uuid=8d3d53e3-6d49-4c38-8349-aff6859e82fd, name=casaos-system0
size=24MiB, type=L, uuid=fc02a4f0-5350-406f-93a2-56cbed636b5f, name=casaos-kernel1
size=6144MiB, type=L, uuid=a3ec664e-32ce-4665-95ea-7ae90ce9aa20, name=casaos-system1
size=8MiB, type=L, uuid=33236519-7F32-4DFF-8002-3390B62C309D, name=casaos-bootstate
size=96MiB, type=L, uuid=f1326040-5236-40eb-b683-aaa100a9afcf, name=casaos-overlay
type=L, uuid=a52a4597-fa3a-4851-aefd-2fbe9f849079, name=casaos-data
E
loop="$(losetup -Pf --show "$W/disk")"
dd if="$W/data/boot.vfat" of="${loop}p1" bs=4M status=none
dd if="$W/data/kernel.img" of="${loop}p2" bs=4M status=none
dd if="$W/data/rootfs.squashfs" of="${loop}p3" bs=4M status=none
mkfs.ext4 -q -L casaos-overlay "${loop}p7"
dd if="$W/data/data.ext4" of="${loop}p8" bs=4M status=none

# What a user would type, as a service of the machine: it lies where ZimaOS keeps its changes of /etc.
mkdir "$W/overlay"; mount "${loop}p7" "$W/overlay"
units="$W/overlay/upper_etc/systemd/system"; mkdir -p "$units/multi-user.target.wants"
install -m 755 tests/vm-inside.sh "$W/overlay/vm-inside.sh"
printf '[Unit]\nDescription=the test of tidyhome\n[Service]\nType=simple\nExecStart=/bin/bash /mnt/overlay/vm-inside.sh\nTimeoutStopSec=5\n[Install]\nWantedBy=multi-user.target\n' >"$units/vm-inside.service"
ln -s ../vm-inside.service "$units/multi-user.target.wants/vm-inside.service"
umount "$W/overlay"; losetup -d "$loop"; loop=""; sync

cp /usr/share/OVMF/OVMF_VARS_4M.fd "$W/vars"
: >"$W/serial"
qemu-system-x86_64 -enable-kvm -cpu host -smp "$(nproc)" -m 6G -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file="$W/vars" \
  -drive file="$W/disk",format=raw,if=none,id=d,cache=unsafe -device ide-hd,drive=d,bus=ide.0 \
  -netdev user,id=n,hostfwd=tcp:127.0.0.1:8088-:80 -device e1000e,netdev=n -vga std -display none -monitor none -serial file:"$W/serial" &
vm=$!
tail -f -n +1 --pid=$vm "$W/serial" | tr -d '\r' &
page=1
{ until grep -aq '^READY FOR A BROWSER' "$W/serial"; do sleep 1; done
  timeout 240 node tests/vm-page.mjs http://127.0.0.1:8088 "$W/web" && touch "$W/page.good"; touch "$W/web/page.done"; } &
for _ in $(seq 660); do kill -0 $vm 2>/dev/null || break; sleep 1; done
! kill $vm 2>/dev/null || echo "FAIL  the machine did not end by itself in 11 minutes"
wait $vm || true; sleep 1
[ ! -f "$W/page.good" ] || page=0
[ $page = 0 ] || { echo "FAIL  the page in the browser, see above"; exit 1; }
! grep -aq '^FAIL' "$W/serial" && grep -aq '^THE END: 0' "$W/serial"
