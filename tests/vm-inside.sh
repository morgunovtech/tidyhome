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
newer() { [ "$($G version)" = 9.9.9 ] && on; }
clean() { [ -z "$(ls -d /etc/tidyhome* /etc/systemd/system/tidyhome.service /usr/share/tidyhome /var/lib/casaos/*/tidyhome.json /run/tidyhome 2>/dev/null; grep tidyhome /proc/self/mountinfo)" ]; }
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
# A question, not yet a test: can the figures go through the profile of the user, where ZimaOS asks for a sign-in?
probe() {
  local ip key token P=/v1/users/current/custom/tidyhome-probe f=/run/probe.json dir id t0
  say() { echo "      ? $*"; }
  ip="$(ip -4 -o addr show scope global | awk '{ split($4, a, "/"); print a[1]; exit }')"
  get() { curl -s -m 5 -w ' <%{http_code}>' "$@" | cut -c1-300; }
  say "address $ip; services: $(systemctl list-units --no-legend --type=service 'casaos*' 'zimaos*' | awk '{print $1}' | tr '\n' ' ')"
  say "before a user: $(find /var/lib/casaos -maxdepth 2 -ls | tr '\n' ';')"
  say "status: $(get "http://$ip/v1/users/status")"
  key="$(curl -s "http://$ip/v1/users/status" | jq -r '.data.key // empty')"
  say "register: $(get -H 'Content-Type: application/json' -d "{\"username\":\"probe\",\"password\":\"probe-1234\",\"key\":\"$key\"}" "http://$ip/v1/users/register")"
  token="$(curl -s -H 'Content-Type: application/json' -d '{"username":"probe","password":"probe-1234"}' "http://$ip/v1/users/login" | jq -r '.data.token.access_token // empty')"
  say "token of ${#token} letters; roles: $(cut -d. -f2 <<<"$token" | tr '_-' '/+' | base64 -d 2>/dev/null)"
  id="$(curl -s -H "Authorization: $token" "http://$ip/v1/users/current" | jq -r '.data.id // empty')"
  say "user $id; save through the API: $(get -H "Authorization: $token" -H 'Content-Type: application/json' -d '{"v":0}' "http://$ip$P")"
  say "where it lies: $(find / -xdev -name 'tidyhome-probe.json' 2>/dev/null | tr '\n' ' '; find /var/lib/casaos /DATA -name 'tidyhome-probe.json' -exec ls -la {} + 2>/dev/null)"
  dir="$(dirname "$(find /var/lib/casaos -name tidyhome-probe.json | head -1)")"
  rm -f "$dir/tidyhome-probe.json"
  echo '{"secret":1}' >$f; chmod 600 $f; ln -s $f "$dir/tidyhome-probe.json"
  sleep 0.1; echo '{"secret":2}' >$f
  [ -N $f ] && say "not read yet: seen as not read" || say "PROBLEM: -N does not say so"
  say "signed in, through a link into /run: $(get -H "Authorization: $token" "http://$ip$P")"
  [ -N $f ] && say "PROBLEM: read, but not seen as read" || say "read: seen as read"
  say "nobody: $(get "http://$ip$P")"
  say "a wrong token: $(get -H "Authorization: x$token" "http://$ip$P")"
  for h in "X-Real-IP: 127.0.0.1" "X-Forwarded-For: 127.0.0.1" "X-Real-Ip: ::1" "Forwarded: for=127.0.0.1"; do
    say "nobody, $h: $(get -H "$h" -H "user_id: $id" "http://$ip$P")"
  done
  say "nobody, from the server itself: $(get -H "user_id: $id" "http://127.0.0.1$P")"
  say "the token in the address: $(get "http://$ip$P?token=$token" | cut -c1-60)"
  t0=${EPOCHREALTIME/[.,]/}; for _ in $(seq 50); do curl -s -o /dev/null -H "Authorization: $token" "http://$ip$P"; done
  say "50 questions with a sign-in: $(((${EPOCHREALTIME/[.,]/} - t0) / 1000)) ms"
  t0=${EPOCHREALTIME/[.,]/}; for _ in $(seq 50); do curl -s -o /dev/null "http://$ip/images/bg-ota-default.jpg"; done
  say "50 questions of the open file: $(((${EPOCHREALTIME/[.,]/} - t0) / 1000)) ms"
  say "delete through the API: $(get -X DELETE -H "Authorization: $token" "http://$ip$P"); left: $(find "$dir" $f -ls 2>&1 | tr '\n' ';')"
  rm -f "$dir/tidyhome-probe.json" $f
}
page() { curl -s -m 5 -o /dev/null -w '%{http_code}' http://127.0.0.1/ | grep -q 200; }

echo; echo "== $(sed -n 's/^PRETTY_NAME=//p' /etc/os-release), start $(cat $S/start 2>/dev/null || echo 1), $(cut -d' ' -f1 /proc/uptime) s after the kernel"
if [ ! -f $S/start ]; then
  echo 2 >$S/start
  within 120 "ZimaOS shows its own page" page
  sum >$S/before
  z install $FROM/tidyhome.raw; ok $? "zpkg install from an address"
  within 100 "TidyHome is on" on
  [ -f /etc/tidyhome/from-module ]; ok $? "it knows that it came as a module"
  probe
  z install --force $FROM/next/tidyhome.raw; ok $? "zpkg install --force of a newer version"
  within 130 "the newer version is on" newer
  systemctl reboot
  exit
fi
within 200 "after a restart it is on" on
journalctl --no-pager -b -u tidyhome -o short-monotonic | tail -8
z remove tidyhome; ok $? "zpkg remove"
within 130 "ZimaOS's own page is back to the byte" native
within 60 "check says that the module is gone" bash -c "$G check | grep -q 'module was removed'"
z install $FROM/tidyhome.raw; ok $? "zpkg install again"
within 100 "TidyHome is on again" on
$G uninstall; z remove tidyhome; ok $? "uninstall, then zpkg remove"
within 20 "ZimaOS's own page to the byte" native
within 5 "nothing is left" clean
echo "THE END: $bad"
sync; systemctl poweroff
