#!/bin/bash
# The virtual ZimaOS of tests/vm.sh and tests/vm-apps.sh: its disk, and its start. Read by them; it only defines functions.
# Whoever reads it is root on a Linux with KVM, and has set
#   ISO    the installer of ZimaOS, from IceWhale's own release
#   W      a folder of its own, taken away at the end; $W/web is served to the machine, which finds it at http://10.0.2.2:8099
#   loop serve   empty; machine_off needs them
machine_off() { # for the trap at the end
  umount "$W/overlay" 2>/dev/null || true; [ -z "$loop" ] || losetup -d "$loop" || true; [ -z "$serve" ] || kill "$serve" || true; rm -rf "$W"
}
machine_web() { python3 -m http.server -d "$W/web" 8099 >/dev/null 2>&1 & serve=$!; }
machine_disk() { # SIZE SCRIPT [WORD]: SCRIPT runs in the machine at each of its starts, as /mnt/overlay/vm-inside.sh; it finds WORD in vm-part beside it
  # The disk, as the installer of ZimaOS lays it out (data/genimage-efi.cfg in the ISO).
  (cd "$W" && 7z x -y "$ISO" data >/dev/null && gunzip data/boot.vfat.gz data/data.ext4.gz)
  truncate -s "$1" "$W/disk"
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
  local units="$W/overlay/upper_etc/systemd/system"; mkdir -p "$units/multi-user.target.wants"
  install -m 755 "$2" "$W/overlay/vm-inside.sh"
  [ -z "${3:-}" ] || echo "$3" >"$W/overlay/vm-part"
  printf '[Unit]\nDescription=the test of tidyhome\n[Service]\nType=simple\nExecStart=/bin/bash /mnt/overlay/vm-inside.sh\nTimeoutStopSec=5\n[Install]\nWantedBy=multi-user.target\n' >"$units/vm-inside.service"
  ln -s ../vm-inside.service "$units/multi-user.target.wants/vm-inside.service"
  umount "$W/overlay"; losetup -d "$loop"; loop=""; sync
  cp /usr/share/OVMF/OVMF_VARS_4M.fd "$W/vars"
}
# shellcheck disable=SC2034  # vm is for whoever called
machine_on() { # MEMORY SERIAL: starts it, with the disks $W/extra.* beside its own -> vm, the number of its process. What it says goes to the file SERIAL; its page is at 127.0.0.1:8088
  local f more=() n=1
  for f in "$W"/extra.*; do [ ! -f "$f" ] || { more+=(-drive "file=$f,format=raw,if=none,id=e$n,cache=unsafe" -device "ide-hd,drive=e$n,bus=ide.$n,serial=extra$n"); n=$((n + 1)); }; done
  : >"$2"
  qemu-system-x86_64 -enable-kvm -cpu host -smp "$(nproc)" -m "$1" -machine q35 \
    -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file="$W/vars" \
    -drive file="$W/disk",format=raw,if=none,id=d,cache=unsafe -device ide-hd,drive=d,bus=ide.0 ${more[@]+"${more[@]}"} \
    -netdev user,id=n,hostfwd=tcp:127.0.0.1:8088-:80 -device e1000e,netdev=n -vga std -display none -monitor none -serial file:"$2" &
  vm=$!
}
