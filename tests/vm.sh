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
W="$(mktemp -d)"; loop="" serve="" vm=""
# shellcheck source=tests/vm-machine.sh
. tests/vm-machine.sh
trap machine_off EXIT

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
machine_web

machine_disk 24G tests/vm-inside.sh
truncate -s 400M "$W/extra.1" "$W/extra.2" "$W/extra.3"   # for an array and a disk of their own, which the test breaks
machine_on 6G "$W/serial"
tail -f -n +1 --pid=$vm "$W/serial" | tr -d '\r' &
{ until grep -aq '^READY FOR A BROWSER' "$W/serial"; do sleep 1; done
  timeout 240 node tests/vm-page.mjs http://127.0.0.1:8088 "$W/web" && touch "$W/page.good"; touch "$W/web/page.done"; } &
for _ in $(seq 720); do kill -0 $vm 2>/dev/null || break; sleep 1; done
! kill $vm 2>/dev/null || echo "FAIL  the machine did not end by itself in 12 minutes"
wait $vm || true; sleep 1
[[ -f "$W/page.good" ]] || { echo "FAIL  the page in the browser, see above"; exit 1; }
! grep -aq '^FAIL' "$W/serial" && grep -aq '^THE END: 0' "$W/serial"
