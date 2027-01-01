#!/bin/bash
# The updates of real apps on a real ZimaOS in a virtual machine: four apps of its store, each in an older version, a night, the way back of
# each, and a power cut in the middle of a change. It has five parts, each with a machine of its own, for together they take too long. What happens in the machine is in tests/vm-apps-inside.sh.
# On a Linux you can throw away, with KVM (GitHub's runners have it); .github/workflows/vm.yml does it all.
#   sudo bash tests/vm-apps.sh the-installer-of-zimaos.iso small      # or filled, try, large, cut
# ZimaOS and the files of its store are taken from IceWhale's own places and never stored in this repository.
# Lines that begin with RESULT say what became of an app, those with ANSWER what ZimaOS does; neither is a failure. FAIL is one.
set -euo pipefail
cd "$(dirname "$0")/.."
ISO="$(realpath "$1")" PART="${2:-}"
[[ " small filled try large cut " = *" $PART "* && "$PART" ]] || { echo "which part: small, filled, try, large or cut?" >&2; exit 2; }
[ "$(id -u)" = 0 ] && [ -e /dev/kvm ] || { echo "needs root and /dev/kvm" >&2; exit 2; }
# The disk of the machine grows to some 20 GB: it goes where there is most room.
roomy=/tmp; ! mountpoint -q /mnt || [ "$(df --output=avail /mnt | tail -1)" -lt "$(df --output=avail /tmp | tail -1)" ] || roomy=/mnt
W="$(mktemp -d -p $roomy)"; loop="" serve="" vm=""
# shellcheck source=tests/vm-machine.sh
. tests/vm-machine.sh
trap '[ -z "$vm" ] || kill -9 "$vm" 2>/dev/null || true; machine_off' EXIT
df -h "$W" | sed 's/^/      # /'; free -m | sed 's/^/      # /'

# The older versions. Each has a newer one within its major version, for a big step waits for a week; and a number of three parts, for a
# shorter one is a tag that moves. Of the build of Jellyfin in the store of today that is so: see the first try in the machine.
STORE=https://raw.githubusercontent.com/IceWhaleTech/CasaOS-AppStore/09c77501816a8a841ce200c5ad099903cc277d52/Apps
OLDER=(
  "Vaultwarden vaultwarden/server 1.37.4"
  "Jellyfin linuxserver/jellyfin 10.11.8ubu2404-ls30"
  "Syncthing linuxserver/syncthing 2.1.7"
  "Immich ghcr.io/immich-app/immich-server v4.0.0"
  "Immich ghcr.io/immich-app/immich-machine-learning v4.0.0"
)
mkdir -p "$W/web/apps"
for line in "${OLDER[@]}"; do
  read -r app image tag <<<"$line"
  file="$W/web/apps/${app,,}.yml"
  [ -e "$file" ] || curl -fsSL --proto '=https' --retry 3 -o "$file" "$STORE/$app/docker-compose.yml"
  sed -i -E "s|^( *image: *)$image:[^ ]+|\1$image:$tag|" "$file"
  grep -q "image: $image:$tag\$" "$file" || { echo "FAIL  the file of $app in the store has no image $image" >&2; exit 1; }
done
# As the store has them these two are left alone, and the part "try" looks at that: Jellyfin names devices that hardly a server has and a folder of
# the system, to Syncthing all of /DATA is open. Here they are without that, as somebody has them who has taken it out: all the rest, with the names ZimaOS fills in, stays.
if [ "$PART" = filled ]; then
  python3 - "$W/web/apps" <<'P'
import re, sys
for app, gone in ("jellyfin", ["    devices:\n(?:      - /dev/.*\n)+", "      - type: bind\n        source: /opt/vc/lib\n.*\n"]), ("syncthing", ["      - type: bind\n        source: /DATA\n.*\n"]):
    path = f"{sys.argv[1]}/{app}.yml"; text = open(path).read()
    for part in gone:
        text, n = re.subn(part, "", text)
        if n != 1: sys.exit(f"FAIL  the file of {app} in the store is another one: {part!r}")
    open(path, "w").write(text)
P
fi
bash scripts/pack.sh; cp dist/tidyhome.raw "$W/web/"
machine_web

machine_disk 64G tests/vm-apps-inside.sh "$PART"
rm -rf "${W:?}/data"
memory="$(($(free -m | awk '$1 == "Mem:" { print $2 }') * 2 / 3))M"
machine_on "$memory" "$W/serial"
tail -f -n +1 --pid=$vm "$W/serial" | tr -d '\r' &
{ until grep -aq '^READY FOR A BROWSER' "$W/serial"; do sleep 1; done
  if timeout 100 node tests/vm-apps-page.mjs http://127.0.0.1:8088; then touch "$W/page.ok"; else echo "FAIL  the page in the browser: exit code $?" | tee "$W/page.bad"; fi
  touch "$W/web/page.done"; } & page=$!
cut=0
for _ in $(seq 7200); do   # 30 minutes
  kill -0 $vm 2>/dev/null || break
  if [ $cut = 0 ] && grep -aq '^PULL THE PLUG' "$W/serial"; then
    # The memory of the machine is gone with it, and what it had not written yet.
    kill -9 $vm; wait $vm 2>/dev/null || true; cut=1; sleep 2
    echo "      # the machine is cut off and started again"
    machine_on "$memory" "$W/serial-2"
    tail -f -n +1 --pid=$vm "$W/serial-2" | tr -d '\r' &
  fi
  sleep 0.25
done
late=0; ! kill -9 $vm 2>/dev/null || { late=1; echo "FAIL  the machine did not end by itself in 30 minutes"; }
wait $vm || true; vm=""; kill $page 2>/dev/null || true; sleep 1
# All that counts once more, in one piece.
echo; echo "== in short"
cat "$W"/serial* | tr -d '\r' | grep -aE '^(FAIL|RESULT|ANSWER|NOT LOOKED AT|THE END)' || true
[ "$PART" != cut ] || [ $cut = 1 ] || late=1   # what was to be shown was not shown
[ "$PART" != small ] || [ -e "$W/page.ok" ] || { late=1; echo "FAIL  the page was not looked at in a browser to the end"; }
[ $late = 0 ] && [ ! -e "$W/page.bad" ] && ! grep -aq '^FAIL' "$W"/serial* && grep -aq '^THE END: 0' "$W"/serial*
