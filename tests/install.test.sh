#!/bin/bash
# The whole life on a throw-away Linux with systemd: install, look, off, on, update, foreign mount, another page, uninstall.
# It mounts things and writes to /etc: never run it on a server you need. Prepare: tests/README.md. Usage: sudo TIDYHOME_TEST=1 bash tests/install.test.sh
set -u
[ "${TIDYHOME_TEST:-}" = 1 ] && [ "$(id -u)" = 0 ] || { echo "see tests/README.md"; exit 2; }
cd "$(dirname "$0")/.." || exit 1
WWW=/usr/share/casaos/www DIR=/etc/tidyhome G=/etc/tidyhome/tidyhome bad=0
sum() { cat "$WWW/index.html" "$WWW/images/bg-ota-default.jpg" | sha256sum; }
ok() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAIL  $2"; bad=1; fi; }
t() { local what="$1"; shift; "$@" >/tmp/gs-out 2>&1; local c=$?; ok $c "$what"; [ $c = 0 ] || sed 's/^/      /' /tmp/gs-out; }
# shellcheck disable=SC2329
not() { ! "$@"; }
before="$(sum)"

cp /etc/os-release /tmp/os-real
t "refuses on another system" not bash install.sh --yes
t "left nothing there" test ! -e $DIR
mount --bind /run/os-zima /etc/os-release
mkdir $DIR; chown 1000 $DIR
t "refuses a folder somebody else made" not bash install.sh --yes
rmdir $DIR
t "asks: without a terminal and --yes it does nothing" not bash install.sh </dev/null
t "a dry run" bash install.sh --dry-run
bash install.sh --dry-run >/tmp/gs-on; t "a dry run says who brings updates" grep -q 'Updates: they come with a new install.sh' /tmp/gs-on
t "a dry run leaves nothing" test ! -e $DIR -a ! -e /etc/systemd/system/tidyhome.service
t "refuses an unknown option" not bash install.sh --force
t "installs" bash install.sh --yes
t "check says it is on" $G check
$G check >/tmp/gs-on; t "check: how it was installed, and that nobody looks" test "$(grep -cE 'Installed with install.sh|nobody is looking now' /tmp/gs-on)" = 2
t "the page has the addition once" test "$(grep -c '<style id="tidyhome">' $WWW/index.html)" = 1
t "files belong to root" test -z "$(find $DIR ! -user root -o -perm -002 ! -type l)"
sleep 1
F=/var/lib/casaos/1/tidyhome-now.json   # what ZimaOS gives to the user 1, signed in
read_figures() { cat $F >/dev/null; sleep 3; cat $F; }
f="$(read_figures)"; sleep 11; f="$(read_figures)"
t "figures are JSON with disks, net and cpu" python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["disks"] and "up" in d["net"] and "cpu" in d; assert d["ups"] is None and d["backup"] is None' "$f"
echo "      $f" | cut -c1-900
cat $F >/dev/null; $G check >/tmp/gs-on; t "check: somebody looks, and the figures are fresh" grep -q 'fresh, somebody is looking' /tmp/gs-on
sleep 14
t "nobody reads: it sleeps" test "$(cat $F)" = '{}'
t "the figures lie nowhere in the open" not grep -rqsF '"disks":[' $WWW
t "only root can read them" test "$(stat -L -c '%a %u' $F)" = "600 0"
mkdir -p /var/lib/casaos/2; sleep 8
t "a new user has them within seconds" test /var/lib/casaos/2/tidyhome-now.json -ef $F
t "a second install updates" bash install.sh --yes
t "the page has the addition once" test "$(grep -c '<style id="tidyhome">' $WWW/index.html)" = 1
t "off" $G off
t "off: ZimaOS's own page to the byte" test "$(sum)" = "$before"
t "off: no link is left in a profile" test -z "$(find /var/lib/casaos/ -name tidyhome-now.json)"
t "off: not started at boot" not systemctl is-enabled tidyhome
$G check >/tmp/gs-on; t "off: check answers 1" test $? = 1
t "off: check says that it was switched off" grep -q 'it was switched off' /tmp/gs-on
t "on again" $G on
kill -9 "$(systemctl show -p MainPID --value tidyhome)"; sleep 2
t "killed: ZimaOS's own page to the byte" test "$(sum)" = "$before"
systemctl restart tidyhome; sleep 1
t "started again" $G check
# Another add-on over the same page is not touched.
$G off >/dev/null; cp $WWW/index.html /tmp/other.html; echo '<!-- other -->' >>/tmp/other.html
mount --bind /tmp/other.html $WWW/index.html
t "another add-on on the page: not laid" not $G on
t "the other one's page stays" grep -q '<!-- other -->' $WWW/index.html
$G off >/dev/null
t "off leaves the other one's page" grep -q '<!-- other -->' $WWW/index.html
umount $WWW/index.html
# A page of an unknown form.
# shellcheck disable=SC2012
a="$(ls $WWW/assets/Home-*.js | head -1)"; sed 's/apps-panel-app-card-item/other-name/g' "$a" >/tmp/home.js
# shellcheck disable=SC2012
if [ "$(ls $WWW/assets/Home-*.js | wc -l)" = 1 ]; then
  mount --bind /tmp/home.js "$a"
  $G on >/tmp/gs-on 2>&1; t "an unknown page: not laid, and says why" grep -q 'apps-panel-app-card-item' /tmp/gs-on
  t "the service waits, does not fail" systemctl is-active tidyhome
  umount "$a"
fi
# A version not tested: works, unless told otherwise.
printf 'ID=zimaos\nVERSION_ID=1.9.0\n' >/run/os-zima
$G on >/tmp/gs-on 2>&1; t "a new version with a known page: laid, called not tested" grep -q 'not tested yet' /tmp/gs-on
echo ONLY_TESTED=1 >$DIR/settings.conf; chmod 644 $DIR/settings.conf
t "ONLY_TESTED=1: not laid" not $G on
t "ONLY_TESTED=1: ZimaOS's own page to the byte" test "$(sum)" = "$before"
printf 'ID=zimaos\nVERSION_ID=1.8.1\n' >/run/os-zima
$G on >/dev/null
# The system lays its own page anew under us.
mkdir -p /run/systemd/system/tidyhome.service.d; printf '[Service]\nRestartSec=1\n' >/run/systemd/system/tidyhome.service.d/t.conf; systemctl daemon-reload
umount $WWW/index.html
for _ in $(seq 25); do read_figures >/dev/null; $G check >/dev/null && break; done
t "the page was taken from under it: laid again by itself" $G check
rm -r /run/systemd/system/tidyhome.service.d
# Somebody deletes the folder by hand: the way back is still there.
mv $DIR /tmp/gs-gone; systemctl stop tidyhome
t "the folder is gone: ZimaOS's own page to the byte" test "$(sum)" = "$before"
# An update that broke off between the two moves.
mv /tmp/gs-gone $DIR.old
t "a broken update is healed" bash install.sh --yes
t "the settings are still there" test -f $DIR/settings.conf
rm $DIR/settings.conf
t "a page that is being read right now does not hold it" bash -c "exec 9<$WWW/index.html; $G off"
t "ZimaOS's own page to the byte" test "$(sum)" = "$before"
$G on >/dev/null
t "uninstall, from another copy" bash src/tidyhome uninstall
t "uninstall: ZimaOS's own page to the byte" test "$(sum)" = "$before"
t "uninstall: no files, no service, no layouts, no mounts" test -z "$(ls -d $DIR /etc/systemd/system/tidyhome.service /etc/systemd/system/*/tidyhome.service /var/lib/casaos/*/tidyhome*.json /run/tidyhome $DIR.new $DIR.old 2>/dev/null; grep tidyhome /proc/self/mountinfo)"
# As a module of ZimaOS: the same files, laid into /usr by zpkg. zpkg itself is tried on a real ZimaOS: tests/vm.sh.
M=/usr/share/tidyhome
mkdir $M; cp -R src install.sh $M/; bash src/tidyhome version >$M/VERSION; cp module/tidyhome-module.service /run/systemd/system/; systemctl daemon-reload
a="$(find $WWW/assets -name 'Home-*.js' | head -1)"; mount --bind /tmp/home.js "$a"
systemctl start tidyhome-module 2>/dev/null
$G check >/tmp/gs-on; t "module, an unknown page: check is there and says why" grep -q 'apps-panel-app-card-item' /tmp/gs-on
t "module, an unknown page: ZimaOS's own page to the byte" test "$(sum)" = "$before"
umount "$a"; $G uninstall >/dev/null
t "module: its service installs" systemctl start tidyhome-module
t "module: check says it is on" $G check
$G check >/tmp/gs-on; t "module: check says who brings updates" grep -q 'zpkg install --force' /tmp/gs-on
bash install.sh --dry-run >/tmp/gs-on; t "the script over the module: says before what changes" grep -q 'until now they came with the ZimaOS module, from now on with install.sh' /tmp/gs-on
t "and has changed nothing" test -e $DIR/from-module
rm $M/VERSION; systemctl restart tidyhome; sleep 1
t "module removed: ZimaOS's own page to the byte" test "$(sum)" = "$before"
$G check >/tmp/gs-on; t "module removed: check says so" grep -q 'module was removed' /tmp/gs-on
sed -i 's/^VERSION=.*/VERSION=9.9.9/' $M/src/tidyhome; echo 9.9.9 >$M/VERSION   # it comes by itself: the service looks every 20 s
for _ in $(seq 90); do sleep 1; [ "$($G version)" = 9.9.9 ] && $G check >/dev/null && break; done
t "another version of the module: its files come by themselves" test "$($G version)" = 9.9.9
t "another version of the module: on" $G check
t "installed by hand over the module" bash install.sh --yes
t "then the module does not decide" test ! -e $DIR/from-module -a "$($G version)" != 9.9.9
bash $M/install.sh --dry-run >/tmp/gs-on; t "the module over the script: says before what changes" grep -q 'until now they came with install.sh, from now on they come with the module' /tmp/gs-on
t "uninstall names the module that stays" bash -c "$G uninstall | grep -q 'zpkg remove tidyhome'"
t "uninstall: ZimaOS's own page to the byte" test "$(sum)" = "$before"
rm -r $M /run/systemd/system/tidyhome-module.service; systemctl daemon-reload
umount /etc/os-release; rm -f /tmp/gs-out /tmp/gs-on /tmp/other.html /tmp/home.js /tmp/os-real
exit $bad
