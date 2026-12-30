#!/bin/bash
# Makes a throw-away Linux look like ZimaOS for tests/install.test.sh. Never on a server you need.
#   sudo bash tests/bench.sh [a copy of /usr/share/casaos/www]
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$(id -u)" = 0 ] || { echo "run it as root" >&2; exit 1; }
if grep -q '^ID=zimaos' /etc/os-release; then echo "this is a real ZimaOS: no" >&2; exit 1; fi
WWW=/usr/share/casaos/www
[ ! -e /DATA ] && [ ! -e "$WWW" ] || { echo "/DATA or $WWW is there already" >&2; exit 1; }
mkdir -p "$WWW" /var/lib/casaos/1 /var/lib/casaos/apps /run/bench /media/Films /DATA
mount -t tmpfs tmpfs "$WWW"
if [ -n "${1:-}" ]; then cp -R "$1/." "$WWW/"
else
  mkdir "$WWW/assets"; cp demo/page.html "$WWW/index.html"
  # The names install.sh looks for in the script of the page.
  echo '"data-app-key apps-panel-app-card-item desktop-card-surface min-h-100vh min-w-68 clock-state zimaos-app page-header"' >"$WWW/assets/Home-bench.js"
fi
mkdir -p "$WWW/images"; [ -f "$WWW/images/bg-ota-default.jpg" ] || echo picture >"$WWW/images/bg-ota-default.jpg"
mount -o remount,ro "$WWW"
# Real block devices: figures are given for these only.
for pair in data:/DATA films:/media/Films; do
  truncate -s 64M "/run/bench/${pair%%:*}"; mkfs.ext4 -q "/run/bench/${pair%%:*}"; mount -o loop "/run/bench/${pair%%:*}" "${pair#*:}"
done
mkdir -m 1777 /DATA/AppData
echo '{}' >/var/lib/casaos/1/tidyhome.json
printf 'ID=zimaos\nVERSION_ID=1.8.1\n' >/run/os-zima
echo "The bench is ready: sudo TIDYHOME_TEST=1 bash tests/install.test.sh"
