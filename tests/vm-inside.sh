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
clean() { [ -z "$(ls -d /etc/tidyhome* /etc/systemd/system/tidyhome.service /usr/share/tidyhome /var/lib/casaos/*/tidyhome*.json /run/tidyhome 2>/dev/null; grep tidyhome /proc/self/mountinfo)" ]; }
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
guest() { [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' "http://$(ip -4 route get 10.0.2.2 | sed -n 's/.* src \([0-9.]*\).*/\1/p')/v1/users/current/custom/tidyhome-now")" = 401 ]; }
page() { curl -s -m 5 -o /dev/null -w '%{http_code}' http://127.0.0.1/ | grep -q 200; }

echo; echo "== $(sed -n 's/^PRETTY_NAME=//p' /etc/os-release), start $(cat $S/start 2>/dev/null || echo 1), $(cut -d' ' -f1 /proc/uptime) s after the kernel"
if [ ! -f $S/start ]; then
  echo 2 >$S/start
  within 120 "ZimaOS shows its own page" page
  sum >$S/before
  curl -s $FROM/versions >$S/versions; read -r this last <$S/versions
  z install $FROM/last/tidyhome.raw; ok $? "zpkg install of the last release, $last"
  within 100 "$last is on" version "$last"
  z install --force $FROM/tidyhome.raw; ok $? "zpkg install --force of this version, $this"
  within 130 "$this is on" version "$this"
  ls /etc/tidyhome/from-module >/dev/null; ok $? "it knows that it came as a module"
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
z remove tidyhome; ok $? "zpkg remove"
within 130 "ZimaOS's own page is back to the byte" native
within 60 "check says that the module is gone" bash -c "$G check | grep -q 'module was removed'"
z install $FROM/tidyhome.raw; ok $? "zpkg install again"
within 100 "TidyHome is on again" on
read -r this last <$S/versions
z install --force $FROM/last/tidyhome.raw; ok $? "the way back: zpkg install --force of $last over $this"
within 130 "$last is on" version "$last"
layout; ok $? "the layout of the user outlived all of it"
$G uninstall; z remove tidyhome; ok $? "uninstall, then zpkg remove"
within 20 "ZimaOS's own page to the byte" native
within 5 "nothing is left" clean
echo "THE END: $bad"
sync; systemctl poweroff
