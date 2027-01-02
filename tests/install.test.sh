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
# The night service: its units, and what it remembers.
N=tidyhome-tidy S=$DIR/state LOCK=/run/tidyhome-tidy.lock
state() { grep -q "\"state\":\"$1\"" "$S/status.json"; }
kept() { [ "$(cat "$S/mark")" = 7 ] && [ "$(stat -c '%a %u' "$S" "$S/mark" | xargs)" = "700 0 600 0" ]; }
left() { # what must not be there after "uninstall"
  ls -d $DIR $DIR.new $DIR.old /etc/systemd/system/tidyhome* /etc/systemd/system/*/tidyhome* /run/tidyhome* /var/lib/systemd/timers/stamp-tidyhome* /var/lib/casaos/*/tidyhome*.json 2>/dev/null
  grep tidyhome /proc/self/mountinfo; systemctl list-units --all --plain --no-legend 'tidyhome*' | grep -v tidyhome-module
}
# shellcheck disable=SC2329
empty() { local l; l="$(left)"; [ -z "$l" ] || { echo "$l"; return 1; }; }   # it says what is there
before="$(sum)" bench="$(left)"   # the bench puts one saved layout there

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
# Who agrees reads first what goes, when, and what never does. The numbers are those of the code, not of this test.
plan() { bash install.sh --dry-run 2>&1 | tr -s ' \n' ' '; }
says() { [[ "$(plan)" == *"$1"* ]]; }
mb() { echo $(($(grep -ohE "\b$1=[0-9]+" src/tidy-common.sh src/tidy-docker.sh | head -1 | cut -d= -f2) / 1000000)); }
t "the numbers are read from the code" test "$(mb LOG_MAX) $(mb LOG_KEPT)" = "100 10"
t "the plan: when" says "Every night, from 04:30 on:"
t "the plan: images and build cache" says "Docker images that nothing here has needed for 7 days, and build cache as old"
t "the plan: logs" says "container logs above $(mb LOG_MAX) MB: only the last $(mb LOG_KEPT) MB are kept"
t "the plan: the network trash" says "files that lay 30 days in the network trash (.trash/smb), and its empty folders, none before it has worked here for 30 days"
t "the plan: what never goes" says "ZimaOS's own files, Docker volumes, your files outside the network trash. The data of an app are changed only by its own new version, and put back if that one does not work."
t "the plan: updates of apps, and how to switch them off" says "Your apps, from the second night on. A new version is tried on a copy of the data first"
t "the plan: the setting for that" says "To switch only this off: UPDATE=0 in $DIR/settings.conf"
t "the plan: it does not say any more that nothing updates by itself" not says "nothing updates by itself"
t "the plan: single apps can be left out" says "To leave out single apps: UPDATE_SKIP= there, or the tile Home screen"
t "the plan: a trial adds a container for a while" says "No container is added for good, no port is opened."
t "the plan: the old promise is gone" not says "your disks and your data. No container"
t "the plan: how to look first, and how to switch it off" says "Once it is installed: what would go, without deleting: sudo $G tidy --dry-run to switch it off: sudo $G tidy off"
t "a dry run leaves nothing" test "$(left)" = "$bench"
t "refuses an unknown option" not bash install.sh --force
t "installs" bash install.sh --yes
t "check says it is on" $G check
$G check >/tmp/gs-on; t "check: how it was installed, and that nobody looks" test "$(grep -cE 'Installed with install.sh|nobody is looking now' /tmp/gs-on)" = 2
t "the page has the addition once" test "$(grep -c '<style id="tidyhome">' $WWW/index.html)" = 1
# What each part says of itself is there for everybody: "check" is asked without root too.
t "the files of the parts can be read by everybody, and changed by nobody else" test "$(stat -c %a $DIR/modules $DIR/modules/updates | xargs)" = "755 644"
# shellcheck disable=SC2016  # for the shell it starts
parts() { "$@" bash -c '. /etc/tidyhome/tidyhome; modules; night_files; of_module updates name; echo $?' 2>&1; }
t "who is not root reads the same of them" test "$(parts runuser -u nobody --)" = "$(parts env)" -a "$(parts env | tail -1)" = 0
night_said() { "$@" $G check | grep '^Night service:'; }
t "and hears the same of the night service" test "$(night_said runuser -u nobody --)" = "$(night_said env)" -a -n "$(night_said env)"
# A file of a part is missing from what is to be installed.
mkdir /tmp/gs-part; cp -R install.sh src /tmp/gs-part/; rm /tmp/gs-part/src/modules/docker; was="$(stat -c %i $DIR) $(cd $DIR && find . -type f -exec sha256sum {} + | sort)"
t "a part is missing: it is not installed" not bash /tmp/gs-part/install.sh --yes
cp /tmp/gs-out /tmp/gs-on; t "a part is missing: says what, and nothing else" test "$(cat /tmp/gs-on)" = "Not installed: tidy-docker.sh belongs to no part: a file in modules is missing."
t "a part is missing: what was installed is as it was" test "$(stat -c %i $DIR) $(cd $DIR && find . -type f -exec sha256sum {} + | sort)" = "$was" -a ! -e $DIR.new
cp src/modules/docker /tmp/gs-part/src/modules/
for i in tidy tidy-trash.sh tidyhome; do   # cut off between two functions: the rest still reads as a program
  head -n "$(grep -n '^}$' src/$i | tail -n 2 | head -n 1 | cut -d: -f1)" src/$i >/tmp/gs-part/src/$i
  t "$i is cut off: it can be read" bash -n /tmp/gs-part/src/$i; t "$i is cut off: it is not installed" not bash /tmp/gs-part/install.sh --yes
  cp /tmp/gs-out /tmp/gs-on; t "$i is cut off: says so, and nothing else" test "$(cat /tmp/gs-on)" = "Not installed: $i is damaged."
  cp src/$i /tmp/gs-part/src/$i
done
t "a part is cut off: what was installed is as it was" test "$(stat -c %i $DIR) $(cd $DIR && find . -type f -exec sha256sum {} + | sort)" = "$was" -a ! -e $DIR.new
rm -r /tmp/gs-part
t "the night service starts with the server" systemctl is-enabled $N.timer
t "and waits for the night" systemctl is-active $N.timer
more="tidyhome-verify.timer tidyhome-report.timer"   # the full check of the disks and the report
# shellcheck disable=SC2086  # two words
t "two more timers are there, and wait" test "$(systemctl is-enabled $more | xargs) $(systemctl is-active $more | xargs)" = "enabled enabled active active"
t "nobody has asked for what they start: it does nothing, and that is no error" systemctl start tidyhome-verify.service tidyhome-report.service
t "and nothing of it is remembered" test "$(ls $S/verify* $S/copy /run/tidyhome-health/reported 2>/dev/null)" = ""
t "if memory runs out, the night is stopped first, and the screen like any other" test "$(systemctl show -p OOMScoreAdjust --value $N.service) $(systemctl show -p OOMScoreAdjust --value tidyhome.service)" = "1000 0"
t "it did not run at once" test ! -e $S/status.json
t "a night" systemctl start $N.service
t "a night: went well" state ok
# "check" sends people to "journalctl -u". What the night says of the apps has to be there, once, and under its name as well.
echo UPDATE_SKIP=nobody >$DIR/settings.conf; since="$(cat $S/updates-since)"; echo $(($(date +%s) - 90000)) >$S/updates-since; systemctl start $N.service; journalctl --sync
told() { journalctl "$@" --since -1min -o cat | grep -c 'names what is no app here: nobody$'; }
t "the journal of the unit has what the night says of the apps, once" test "$(told -u $N.service) $(told -t $N)" = "1 1"
rm $DIR/settings.conf; echo "$since" >$S/updates-since
# What an update has left, under a real systemd. A line that names no container goes as soon as somebody looks after it.
F9=tidyhome-finish.service
gone_soon() { local _; for _ in {1..80}; do [ -e "$1" ] || return 0; sleep 0.25; done; return 1; }
# Its work is done a moment before the unit has ended, and to start one that still runs does nothing.
ended() { local _; for _ in {1..120}; do case "$(systemctl is-active "$1")" in active|activating|deactivating) ;; *) return 0 ;; esac; sleep 0.25; done; return 1; }
# It has looked for the disk and asks again in a minute: the "sleep" it has started is there. Active alone it is from the first moment on.
waits() { local _; for _ in {1..120}; do ! pgrep -P "$(systemctl show -p MainPID --value "$1")" -x "${2:-sleep}" >/dev/null 2>&1 || return 0; sleep 0.25; done; return 1; }
t "systemd understands the units" systemd-analyze verify /etc/systemd/system/$N.service /etc/systemd/system/$F9
t "what a power cut breaks off is ended at a start of the server" systemctl is-enabled $F9
echo x >$S/frozen; systemctl start $F9; t "it ends it" gone_soon $S/frozen
t "and comes to its end" ended $F9; t "and that is no failure" not systemctl is-failed $F9
# A version before 1.4.0 put over this one leaves the unit behind, and knows no "finish". It never had this file.
mv /etc/tidyhome/tidy-move.sh /tmp/gs-move; systemctl start $F9; ended $F9
t "an older version does not start it, and that is no failure either" test "$(systemctl show -p ConditionResult --value $F9) $(systemctl show -p ActiveState --value $F9)" = "no inactive"
mv /tmp/gs-move /etc/tidyhome/tidy-move.sh
was="$(cat $S/status.json)"; echo x >$S/frozen
# It is killed while it waits for the lock: too early "systemctl kill" finds no process, and says nothing.
( flock 8; : >/tmp/gs-held; for _ in {1..120}; do [ -e /tmp/gs-held ] || exit; sleep 0.25; done ) 8>$LOCK & for _ in {1..80}; do [ ! -e /tmp/gs-held ] || break; sleep 0.25; done
systemctl start --no-block $N.service; t "a night waits for the one before it" waits $N.service flock; systemctl kill -s KILL $N.service; rm -f /tmp/gs-held
t "a night that was killed: what it has left goes right after it" gone_soon $S/frozen
# For a moment the screen hears that this app is at work: the word is looked at when the service has come to its end.
t "the service comes to its end" ended $N.service
t "and the word of the last night stays" test "$(cat $S/status.json)" = "$was"
systemctl reset-failed $N.service
limits() { systemctl show -p "$1" --value "$N.service" "$F9" | xargs; }
t "it may take its time to put things back" test "$(limits KillMode) $(limits TimeoutStopUSec)" = "control-group control-group 1min 30s 1min 30s"
t "and to carry through an update that has begun, however long its files take" test "$(limits TimeoutStartUSec | cut -d' ' -f1) $(limits RuntimeMaxUSec)" = "infinity infinity infinity"
$G check >/tmp/gs-on; t "check: how the night went" grep -q '^Night service: on, the last night (less than an hour ago) went well\.$' /tmp/gs-on
bash install.sh --dry-run 2>&1 | grep -oE "sudo $G( [a-z-]+)+" | sort -u >/tmp/gs-named
t "the plan names commands" test "$(grep -cE ' (tidy --dry-run|tidy off|uninstall)$' /tmp/gs-named)" = 3
t "a dry run of a night" $G tidy --dry-run
t "only root sees the state" test "$(stat -c '%a %u' $S $S/status.json | xargs)" = "700 0 600 0"
t "every file of the night is there: it says how the disks are" bash -c "$DIR/tidyhome tidy health --json 2>&1 | jq -e '.at > 0 and (.items | type) == \"array\"'"
echo 7 >$S/mark; chmod 600 $S/mark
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
( flock 8; sleep 4; : >/tmp/gs-night ) 8>$LOCK & sleep 1
t "a second install updates" bash install.sh --yes
t "it waited until the night was over" test -e /tmp/gs-night
rm -f /tmp/gs-night
t "an update keeps the state, closed" kept
echo TIDY_AT=03:15 >$DIR/settings.conf
t "the night service at another hour" $G tidy on
t "systemd knows the hour" bash -c "systemctl show -p TimersCalendar $N.timer | grep -q '03:15:00'"
t "the night service off" $G tidy off
t "tidy off: the timer is gone" not systemctl is-active $N.timer
t "tidy off: the screen stays" $G check
t "the plan of an update: it stays off and deletes nothing" says "The night service is off and stays off: it deletes nothing and updates no app."
t "the plan of an update: not a word that something goes" not says "for 7 days"
t "an update" bash install.sh --yes
t "an update does not switch it on again" not systemctl is-enabled $N.timer
t "but what is broken off would still be ended" systemctl is-enabled $F9
t "an update keeps the settings" grep -q TIDY_AT=03:15 $DIR/settings.conf
rm $DIR/settings.conf
t "the night service on again" $G tidy on
printf 'TRASH_DAYS=45\n' >$DIR/settings.conf
t "the plan: other days for the trash" says "files that lay 45 days in the network trash (.trash/smb), and its empty folders, none before it has worked here for 45 days"
printf 'TIDY_AT=05:15\nTRASH_DAYS=7\n' >$DIR/settings.conf
t "the plan: another hour" says "Every night, from 05:15 on:"
t "the plan: fewer days, and still a month before the first" says "files that lay 7 days in the network trash (.trash/smb), and its empty folders, none before it has worked here for 30 days"
for v in 0 week; do
  echo "TRASH_DAYS=$v" >$DIR/settings.conf
  t "the plan: TRASH_DAYS=$v, nothing from the trash" says "nothing from the network trash: TRASH_DAYS in settings.conf"
  t "the plan: TRASH_DAYS=$v, not a word that it goes" not says "files that lay"
done
for v in no 0; do
  echo "TIDY=$v" >$DIR/settings.conf
  t "the plan: TIDY=$v, it deletes nothing" says "The night service is off (TIDY in settings.conf) and stays off: it deletes nothing and updates no app."
  t "the plan: TIDY=$v, not a word that something goes" not says "for 7 days"
  t "the plan: TIDY=$v, not a word that apps are updated" not says "from the second night on"
done
echo UPDATE=0 >$DIR/settings.conf
t "the plan: UPDATE=0" says "Updates of apps are off (UPDATE in settings.conf) and stay off."
t "the plan: UPDATE=0, the clean-up is as it was" says "Docker images that nothing here has needed for 7 days"
: >$DIR/settings.conf
t "the plan: settings.conf is empty: no word of updates that do not come, and the way out" says "Nothing for now: settings.conf is empty (delete it if nothing is to be set). Until that is put right no app is updated."
t "the plan: settings.conf is empty: nothing is deleted either" not says "for 7 days"
rm $DIR/settings.conf; mkdir /tmp/gs-ill; printf '#!/bin/sh\nexit 1\n' >/tmp/gs-ill/rsync; chmod +x /tmp/gs-ill/rsync
t "the plan: a program that updates need does not work" env PATH="/tmp/gs-ill:$PATH" bash -c 'bash install.sh --dry-run 2>&1 | tr -s " \n" " " | grep -F "Nothing for now: the program rsync is missing or does not work as it must. Until that is put right no app is updated. 4. What the night service will delete Every night"'
rm -r /tmp/gs-ill; : >$DIR/settings.conf
# What was left out in it must not be forgotten without a word.
for i in folder link; do
  rm $DIR/settings.conf; if [ $i = folder ]; then mkdir $DIR/settings.conf; else ln -s /media/away/settings.conf $DIR/settings.conf; fi
  was="$(find $DIR -printf '%p %i %C@\n' | sort)"
  t "settings.conf is a $i that cannot be read: no installation" not bash install.sh --yes
  t "a $i: and why" says "settings.conf cannot be read"
  t "a $i: nothing was changed" test "$(find $DIR -printf '%p %i %C@\n' | sort)" = "$was"
  rm -r $DIR/settings.conf; : >$DIR/settings.conf
done
echo TIDY=0 >$DIR/settings.conf
t "TIDY=0: an update" bash install.sh --yes
t "TIDY=0: an update keeps it" grep -qx TIDY=0 $DIR/settings.conf
chmod 600 $DIR/settings.conf; bash install.sh --yes >/dev/null 2>&1; t "settings that were closed stay closed" test "$(stat -c %a $DIR/settings.conf)" = 600
setpriv --reuid=65534 --regid=65534 --clear-groups bash $G check >/tmp/gs-on 2>&1; t "check, without root: it says that it could not read them" grep -q '^settings.conf is closed to this user' /tmp/gs-on
$G check >/tmp/gs-on; t "check, with root: not a word of that" not grep -q 'is closed' /tmp/gs-on
chmod 644 $DIR/settings.conf
rm -f $S/status.json; systemctl start $N.service
t "TIDY=0: a night does nothing and says so" state off
rm $DIR/settings.conf
t "no night is made up for" not systemctl is-active $N.service
t "the page has the addition once" test "$(grep -c '<style id="tidyhome">' $WWW/index.html)" = 1
t "off" $G off
t "off: ZimaOS's own page to the byte" test "$(sum)" = "$before"
t "off: no link is left in a profile" test -z "$(find /var/lib/casaos/ -name tidyhome-now.json)"
t "off: not started at boot" not systemctl is-enabled tidyhome
t "off: the night service stays" systemctl is-active $N.timer
t "off: and starts with the server" systemctl is-enabled $N.timer
$G check >/tmp/gs-on; t "off: check answers 1" test $? = 1
t "off: check says that it was switched off" grep -q 'it was switched off' /tmp/gs-on
t "on again" $G on
kill -9 "$(systemctl show -p MainPID --value tidyhome)"; for _ in {1..40}; do [ "$(sum)" != "$before" ] || break; sleep 0.5; done
t "killed: ZimaOS's own page to the byte" test "$(sum)" = "$before"
systemctl restart tidyhome; for _ in {1..40}; do ! $G check >/dev/null 2>&1 || break; sleep 0.5; done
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
  t "an unknown page: an update installs all the same" bash install.sh --yes
  $G check >/tmp/gs-on; t "an unknown page: the screen is off" test $? = 2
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
t "the folder is gone: the night does nothing, and that is no error" systemctl start $N.service
t "and the folder is not made anew" test ! -e $DIR
mv /tmp/gs-gone $DIR; systemctl start tidyhome
# An update that breaks off between the two moves.
mkdir /tmp/gs-bin
# shellcheck disable=SC2016
printf '#!/bin/bash\n[ "$1" != %s ] || exit 1\nexec /bin/mv "$@"\n' $DIR.new >/tmp/gs-bin/mv; chmod +x /tmp/gs-bin/mv
t "an update cannot put the new folder in place" not env PATH="/tmp/gs-bin:$PATH" bash install.sh --yes
t "the old version is back at once, with its state" test -f $DIR/tidyhome -a -f $S/mark -a ! -e $DIR.old -a ! -e $DIR.new
t "and its screen runs on" $G check
# shellcheck disable=SC2016  # $PPID belongs to the fake command
sed -i 's/exit 1/{ kill -9 $PPID; exit 1; }/' /tmp/gs-bin/mv   # the power goes: nobody can clear up
t "an update breaks off" not env PATH="/tmp/gs-bin:$PATH" bash install.sh --yes
rm -r /tmp/gs-bin
t "the old version lies beside" test ! -e $DIR -a -f $DIR.old/state/mark
# What a power cut right after it leaves: the new files are on the disk before they take the place of the old ones, and that is before those go.
mkdir /tmp/gs-bin
# shellcheck disable=SC2016  # for the shell it starts
printf '#!/bin/bash\necho "$*$([ ! -d %s.new ] || echo ", new is beside")$([ ! -d %s.old ] || echo ", old is beside")" >>/tmp/gs-synced\nexit 1\n' $DIR $DIR >/tmp/gs-bin/sync; chmod +x /tmp/gs-bin/sync
t "a broken update is healed, and a \"sync\" that fails holds nothing up" env PATH="/tmp/gs-bin:$PATH" bash install.sh --yes
t "the new files go to the disk first, and their place before the old ones are deleted" test "$(grep -F -e "$DIR.new" -e "/etc, old" /tmp/gs-synced | paste -sd '|')" = "-f $DIR.new, new is beside|/etc, old is beside"
rm -r /tmp/gs-bin /tmp/gs-synced
t "the state came through" kept
t "the settings are still there" test -f $DIR/settings.conf
rm $DIR/settings.conf
t "a page that is being read right now does not hold it" bash -c "exec 9<$WWW/index.html; $G off"
t "ZimaOS's own page to the byte" test "$(sum)" = "$before"
$G on >/dev/null
echo "the end of a log" | gzip >$S/log-app.gz   # it goes with the rest
# An app that is down is a fault for "check", and none of the installation.
mkdir /var/lib/casaos/apps/an-app; printf 'an-app\tdown\t5\t0\tit did not come back after an update\n' >$S/apps
$G check >/tmp/gs-on; t "check: an app is down, exit code 1, and not its name" test "$?$(grep -c '^1 app is down after an update' /tmp/gs-on)$(grep -c an-app /tmp/gs-on)" = 110
t "an app is down: \"on\" has nothing to complain about" $G on
rmdir /var/lib/casaos/apps/an-app
mount -t tmpfs tmpfs /DATA   # as if its disk had not come
systemctl stop $F9; t "uninstall, and /DATA is not there: refused" not $G uninstall
t "and who was to finish an update had nothing to do: it is not started" not systemctl is-active $F9
systemctl start $F9; t "it waits for that disk" waits $F9; was="$(systemctl show -p MainPID $F9)"
t "uninstall, and /DATA is not there: refused again" not $G uninstall
cp /tmp/gs-out /tmp/gs-on; t "uninstall, and /DATA is not there: says why, and the way out" bash -c "grep -q '^Nothing was removed' /tmp/gs-on && grep -q 'uninstall --data-is-lost' /tmp/gs-on"
t "a refused uninstall: it waits for that disk again" waits $F9; t "and it was started anew" test "$(systemctl show -p MainPID $F9)" != "$was"
t "uninstall, and /DATA is not there: everything stays" test -f $G -a -f $DIR/tidy; t "uninstall, and /DATA is not there: the night service is on again" systemctl is-active $N.timer
t "uninstall, and /DATA is lost" $G uninstall --data-is-lost; t "uninstall, and /DATA is lost: nothing is left" empty
umount /DATA; bash install.sh --yes >/dev/null 2>&1
t "uninstall with a word it does not know: refused" not $G uninstall --all; t "and nothing is gone" $G check
[ -d $S ] || mkdir -m 700 $S; mkdir -p /media/Kept/.tidyhome/settings; printf '/media/Kept\n/media/Unplugged\n' >$S/copy-places
t "uninstall, from another copy" bash src/tidyhome uninstall; cp /tmp/gs-out /tmp/gs-on
t "uninstall names the copy of the settings that stays" grep -q 'stays in /media/Kept/.tidyhome/settings. There are passwords' /tmp/gs-on
t "and one on a disk that is not connected" grep -q 'may still lie on a disk that is not connected now, in /media/Unplugged/.tidyhome/settings' /tmp/gs-on
t "it has not deleted it" rmdir /media/Kept/.tidyhome/settings /media/Kept/.tidyhome /media/Kept
t "uninstall: ZimaOS's own page to the byte" test "$(sum)" = "$before"
t "uninstall: no files, no service, no layouts, no mounts, no night" empty
# A file of it is lost. What only that file could tell is said, and not guessed; what holds it up is only what can be seen of an update.
K=/DATA/.tidyhome; had_copies="$(ls -d $K 2>/dev/null)"
bash install.sh --yes >/dev/null 2>&1; rm $DIR/tidy-copy.sh
t "uninstall without the file of the copy of the settings" $G uninstall; cp /tmp/gs-out /tmp/gs-on
t "and it says that nobody knows where such a copy lies" grep -q '^Whether a copy of the settings of this server, with passwords and keys in it, .* cannot be told: a file of TidyHome was missing' /tmp/gs-on
t "nothing is left of it" empty
bash install.sh --yes >/dev/null 2>&1; rm $DIR/tidy-move.sh; [ -d $S ] || mkdir -m 700 $S; mkdir -p $K/kept/web; echo 1 >$K/kept/web/started; echo web >$S/frozen
t "an update is not finished, and the file that would finish it is lost: uninstall is refused" not $G uninstall; cp /tmp/gs-out /tmp/gs-on
t "it names the folder, and installing again as the way out" bash -c "grep -q '$K/kept/web' /tmp/gs-on && grep -q 'Install TidyHome again' /tmp/gs-on && grep -q 'uninstall --data-is-lost' /tmp/gs-on"
t "it does not ask anybody to delete the copies" not grep -q 'delete that folder yourself' /tmp/gs-on
t "all is still there, and the timer" bash -c "[ -f $G ] && [ -f $K/kept/web/started ] && systemctl is-active $N.timer"
t "who gives the data up gets out" $G uninstall --data-is-lost; cp /tmp/gs-out /tmp/gs-on; t "and nothing is left of it" empty
t "and hears once more which app may still be paused" test "$(grep -c '^  web was paused for an update, and may be so still' /tmp/gs-on)" = 1
t "and is told not to delete what nobody could judge" bash -c "! grep -q 'delete that folder yourself' /tmp/gs-on && grep -q '$K stays.*Do not delete it' /tmp/gs-on"
rm -r $K/kept; bash install.sh --yes >/dev/null 2>&1; rm $DIR/tidy-move.sh; mkdir -p $K/kept/web; echo 1 | tee $K/kept/web/started >$K/kept/web/good
t "an update that came to its end does not hold it up" $G uninstall; cp /tmp/gs-out /tmp/gs-on
t "nor is its copy given free" bash -c "! grep -q 'delete that folder yourself' /tmp/gs-on && grep -q '$K stays.*Do not delete it' /tmp/gs-on"
# The night service itself is gone, empty, or cut off where the rest still reads as a program: one case. Nobody can look, so the removal goes through and says so.
for i in "gone" "empty" "cut off between two functions" "cut off in a function"; do
  bash install.sh --yes >/dev/null 2>&1; [ -d $S ] || mkdir -m 700 $S; mkdir -p $K/kept/web; echo 1 >$K/kept/web/started; rm -f $K/kept/web/good; echo web >$S/frozen
  case "$i" in
    gone) rm $DIR/tidy ;;
    empty) : >$DIR/tidy ;;
    *between*) head -n "$(grep -n '^}$' src/tidy | sed -n 20p | cut -d: -f1)" src/tidy >$DIR/tidy; t "the night service is $i: it can be read" bash -n $DIR/tidy ;;
    *) head -n "$(($(grep -n '^}$' src/tidy | sed -n 20p | cut -d: -f1) - 1))" src/tidy >$DIR/tidy; t "the night service is $i: it cannot be read" not bash -n $DIR/tidy ;;
  esac
  t "the night service is $i: uninstall goes through" $G uninstall; cp /tmp/gs-out /tmp/gs-on; t "the night service is $i: nothing is left of it" empty
  t "the night service is $i: says that it could not look" grep -q '^  Whether an update of an app was cut off cannot be told' /tmp/gs-on
  t "the night service is $i: nobody is asked to delete the newest data" bash -c "! grep -q 'delete that folder yourself' /tmp/gs-on && grep -q '$K stays.*Do not delete it' /tmp/gs-on && [ -f $K/kept/web/started ]"
  t "the night service is $i: the app that may be paused is named" grep -q '^  web was paused for an update, and may be so still' /tmp/gs-on
  t "the night service is $i: nor does it keep silent about the copy of the settings" grep -q '^Whether a copy of the settings of this server' /tmp/gs-on
done
# The look itself is killed, as when memory has run out: that says nothing of the files, and the next time it may come to its end.
rm -r $K; bash install.sh --yes >/dev/null 2>&1
# shellcheck disable=SC2016  # for the program it is put into
sed -i '1a [ "${1:-}" != leave ] || kill -9 $$' $DIR/tidy; echo >>$DIR/tidy   # an empty line at the end is no damage
t "the look is killed: uninstall is refused" not $G uninstall; cp /tmp/gs-out /tmp/gs-on
t "the look is killed: why, and what to do" grep -q 'was broken off itself.*Nothing was removed\. Run this again\.$' /tmp/gs-on
t "the look is killed: not a word of a damaged file" not grep -qE 'damaged|Install TidyHome again|data-is-lost' /tmp/gs-on
t "the look is killed: all is still there, and the timer" bash -c "[ -f $G ] && systemctl is-active $N.timer"
sed -i 2d $DIR/tidy; t "and the next time it goes through, with an empty line at the end of the night service" $G uninstall; cp /tmp/gs-out /tmp/gs-on; t "and nothing is left of it" empty
t "and it could look" not grep -q 'cannot be told' /tmp/gs-on
mkdir -p $K/kept/web; echo 1 >$K/kept/web/started
# What all of the night leans on is lost: it cannot look either, but it can say so. Installed again, it can.
for i in common disks; do
  bash install.sh --yes >/dev/null 2>&1; if [ $i = common ]; then rm $DIR/tidy-$i.sh; else sed -i '$d' $DIR/tidy-$i.sh; fi
  t "without tidy-$i.sh: uninstall is refused" not $G uninstall; cp /tmp/gs-out /tmp/gs-on
  t "without tidy-$i.sh: it claims nothing about an update" not grep -q 'Something of an update' /tmp/gs-on
  t "without tidy-$i.sh: why, and both ways out" bash -c "grep -q 'is missing or damaged.*Nothing was removed.*Install TidyHome again' /tmp/gs-on && grep -q 'uninstall --data-is-lost' /tmp/gs-on"
  t "without tidy-$i.sh: all is still there, and the timer" bash -c "[ -f $G ] && systemctl is-active $N.timer"
  t "without tidy-$i.sh: who gives the data up gets out" $G uninstall --data-is-lost; cp /tmp/gs-out /tmp/gs-on; t "without tidy-$i.sh: nothing is left of it" empty
  t "without tidy-$i.sh: nobody is asked to delete what could not be judged" bash -c "! grep -q 'delete that folder yourself' /tmp/gs-on && grep -q '$K stays.*Do not delete it' /tmp/gs-on"
done
rm -r $K; [ -z "$had_copies" ] || mkdir -m 700 $K
# An unknown page from the start: all is there, only the screen waits.
a="$(find $WWW/assets -name 'Home-*.js' | head -1)"; mount --bind /tmp/home.js "$a"
bash install.sh --yes >/tmp/gs-on 2>&1; t "an unknown page: installs, no error" test $? = 0
t "an unknown page: says why the screen stays" grep -q 'stays ZimaOS.s own.*apps-panel-app-card-item' /tmp/gs-on
$G check >/tmp/gs-on; t "an unknown page: the screen is off" test $? = 2
t "an unknown page: ZimaOS's own page to the byte" test "$(sum)" = "$before"
t "an unknown page: the night service is on" systemctl is-enabled $N.timer
umount "$a"; $G uninstall >/dev/null
# Over a version without the night service: its files, its one unit.
mkdir $DIR; cp -R src/tidyhome src/home.js src/home.css src/fonts $DIR/; echo FULL_WARN=60 >$DIR/settings.conf
cp src/tidyhome.service /etc/systemd/system/; systemctl daemon-reload; $G on >/dev/null
t "over a version without it" bash install.sh --yes
t "what the parts say of themselves, which it had not, is there now" diff -r src/modules $DIR/modules
t "its settings are kept" grep -q FULL_WARN=60 $DIR/settings.conf
t "and the night service is on" systemctl is-active $N.timer
# Back to such a version: the units stay, and do nothing.
mv $DIR/tidy /tmp/gs-tidy
t "an older version put over it: the night is no error" systemctl start $N.service
t "and starts nothing" test "$(systemctl show -p ConditionResult --value $N.service)" = no
mv /tmp/gs-tidy $DIR/tidy
# What cannot be done is refused, and then everything goes on as it was.
mkdir -p $S; chmod 700 $S; echo 7 >$S/mark; chmod 600 $S/mark
hold() { ( flock 8; exec sleep 20 ) 8>$LOCK & held=$!; sleep 1; }
screen() { systemctl show -p MainPID,ActiveState,UnitFileState tidyhome; stat -c %i $DIR; }
same() { # WHAT
  t "$1: the screen runs on, and its folder is the same" test "$(screen)" = "$was"
  t "$1: the page is ours" $G check
  t "$1: the settings are there" grep -q FULL_WARN=60 $DIR/settings.conf
  t "$1: the state is there, closed" kept
  t "$1: nothing half done is left" test ! -e $DIR.new -a ! -e $DIR.old
}
timer() { systemctl is-enabled "$N.timer" && systemctl is-active "$N.timer"; }
was="$(screen)"; hold
t "an update while the lock is held: refused" not env TIDYHOME_WAIT=1 bash install.sh --yes
cp /tmp/gs-out /tmp/gs-on; t "an update while the lock is held: says why" grep -q 'Not installed: the night service is still at work' /tmp/gs-on
kill $held 2>/dev/null; wait
same "a refused update"; t "a refused update: the night service is on" timer
was="$(screen)"; hold
t "uninstall while the lock is held: refused" not env TIDYHOME_WAIT=1 $G uninstall
cp /tmp/gs-out /tmp/gs-on; t "uninstall while the lock is held: says why" grep -q 'nothing was removed' /tmp/gs-on
kill $held 2>/dev/null; wait
if [ -f $G ]; then
  same "a refused uninstall"; t "a refused uninstall: the night service is on again" timer
  # Broken off while it waits. KILL is a power cut: nothing is left to put anything back, so nothing may be switched off yet.
  was_on() { [ "$(systemctl is-enabled "$N.timer" tidyhome-finish.service | xargs)" = "enabled enabled" ]; }
  for i in INT TERM KILL; do
    hold; { timeout -s $i 3 bash $G uninstall >/tmp/gs-on 2>&1; } 2>/dev/null
    t "uninstall broken off by $i: both services of the night start with the server as before" was_on
    [ $i = KILL ] || { t "uninstall broken off by $i: the timer runs again" timer; t "uninstall broken off by $i: it says so" grep -q '^Stopped: nothing was removed' /tmp/gs-on; }
    kill $held 2>/dev/null; wait; same "uninstall broken off by $i"
  done
  systemctl start $N.timer
  $G tidy off >/dev/null; hold
  t "uninstall while the lock is held, the night service off: refused" not env TIDYHOME_WAIT=1 $G uninstall
  kill $held 2>/dev/null; wait
  t "a refused uninstall: what was off stays off" not systemctl is-enabled $N.timer
  $G tidy on >/dev/null
  mkdir /run/tidyhome/held; mount -t tmpfs none /run/tidyhome/held   # "bare" cannot take its folder away
  t "uninstall, and the page cannot be taken away: refused" not $G uninstall
  cp /tmp/gs-out /tmp/gs-on; t "uninstall, and the page cannot be taken away: says why" grep -q 'Could not take the page away.*nothing was removed' /tmp/gs-on
  t "the page cannot be taken away: the night service is on again" timer
  t "the page cannot be taken away: the screen comes back with the server" systemctl is-enabled tidyhome
  t "the page cannot be taken away: settings and state are there" bash -c "grep -q FULL_WARN=60 $DIR/settings.conf && [ -f $S/mark ]"
  $G off >/dev/null 2>&1
  t "the page cannot be taken away, the screen off before: refused" not $G uninstall
  t "and what was off stays off" not systemctl is-enabled tidyhome
  umount /run/tidyhome/held
  t "the screen on again" $G on
fi
# With an app in the middle of an update. The mark is made up, and of a form that no version knows: it can never be finished.
C=/DATA/.tidyhome/kept/app; mkdir -p /var/lib/casaos/apps/app; echo 'services: {}' >/var/lib/casaos/apps/app/docker-compose.yml; had_copies="$(ls -d /DATA/.tidyhome 2>/dev/null)"
mkdir -p $C; chmod 700 /DATA/.tidyhome; echo 1 >$C/started; echo 99 >$C/format
# shellcheck disable=SC2329
marks() { [ "$(cd "$C" && head -v -n 9 -- * | xargs)" = "==> format <== 99 ==> started <== 1" ]; }
t "installed while an update is unfinished" bash install.sh --yes
cp /tmp/gs-out /tmp/gs-on; t "it says so, and how it is finished" grep -q 'was cut off before.*tidyhome tidy finish' /tmp/gs-on
t "its copy and its marks are as they were" marks; t "and the state came along" kept
t "it cannot be finished: uninstall is refused" not $G uninstall
cp /tmp/gs-out /tmp/gs-on; t "uninstall says why, and names the folder" bash -c "grep -q 'nothing was removed' /tmp/gs-on && grep -q '$C' /tmp/gs-on"
t "after that all is there: the page, the marks, the night service" bash -c "$G check >/dev/null && [ -f $C/started ]"
t "and the timer" timer
rm -r /DATA/.tidyhome /var/lib/casaos/apps/app; [ -z "$had_copies" ] || mkdir -m 700 /DATA/.tidyhome
# An update and the room in /etc: a disk as small as that of ZimaOS. Until the folders are swapped the state lies there twice.
# The real /etc again, also when the test is broken off.
uncover() { trap - EXIT; systemctl stop tidyhome; umount -l /etc; rmdir /tmp/gs-etc; systemctl daemon-reload; }
# shellcheck disable=SC2329
small_etc() { # /etc on a disk of its own, with 77 MB free as on ZimaOS: so large is it, and what lies in /etc here on top, in the 4 KB
  # pages of tmpfs. "files" is how many files it can hold: those of /etc and 1000 more. Only a whole copy covers /etc
  local kb files
  read -r kb files < <(find /etc -printf '%s\n' | awk '{ p += int(($1 + 4095) / 4096) } END { print p * 4 + 77 * 1024, NR + 1000 }')
  mkdir /tmp/gs-etc; mount -t tmpfs -o "size=${kb}k,nr_inodes=$files,mode=755" none /tmp/gs-etc || { rmdir /tmp/gs-etc; return 1; }
  # Once more, if a file went away while it was copied: that says nothing about the room.
  if { cp -a /etc/. /tmp/gs-etc/ 2>/dev/null || cp -a /etc/. /tmp/gs-etc/ 2>/tmp/gs-cp; } && trap uncover EXIT && mount --bind /tmp/gs-etc /etc; then small=1; umount /tmp/gs-etc; return; fi
  trap - EXIT; echo "a disk of $kb KB for $files files:"; head -3 /tmp/gs-cp; umount /tmp/gs-etc; rmdir /tmp/gs-etc; return 1
}
room() { echo $(($(stat -f -c '%a * %S' /etc))); }
leave() { rm -f /etc/gs-ballast; head -c $(($(room) - $1)) /dev/zero >/etc/gs-ballast; }   # BYTES that stay free
marks=$S/seen-files-0000-a.gz
fill() { ( umask 077; head -c 4000000 /dev/urandom >$marks; head -c 2000000 /dev/urandom >$S/log-app.gz; echo 1 >$S/seen-disks ); }
content() { ( cd $S && sha256sum -- * ); }
fake() { printf '#!/bin/bash\n%s\nexec %s "$@"\n' "$2" "$(PATH=/usr/bin:/bin type -P "$1")" >"/tmp/gs-bin/$1"; chmod +x "/tmp/gs-bin/$1"; }   # PROGRAM WHAT IT DOES FIRST
refused() { # WHAT SENTENCE [VARIABLE=VALUE…]: exit 1, one sentence, and all is as it was
  local rc; was="$(screen)" had="$(content)"
  env "${@:3}" bash install.sh --yes >/tmp/gs-on 2>&1; rc=$?
  t "$1: refused" test $rc = 1
  t "$1: says why in a sentence" grep -qE "^Not installed: $2.* Nothing was changed" /tmp/gs-on
  t "$1: and nothing else" test "$(grep -cE '^[a-z/]+: |install.sh: line' /tmp/gs-on)" = 0
  same "$1"; t "$1: the state is the same to the byte" test "$(content)" = "$had"
}
small=0; t "/etc is copied to a small disk (if not, the checks of the room are left out)" small_etc
if [ $small = 1 ]; then
  mkdir /tmp/gs-bin; systemctl daemon-reload; systemctl restart tidyhome; sleep 1
  fill; leave 60000000; had="$(content)"
  t "there is room for the state twice: an update" bash install.sh --yes
  t "all of the state came along" test "$(content)" = "$had" -a "$(grep -c 'waiting time' /tmp/gs-out)" = 0
  t "closed as before" kept
  leave 54500000; had="$(content | grep -v seen-files)"
  t "room only without the marks of the trash: an update" bash install.sh --yes
  cp /tmp/gs-out /tmp/gs-on; t "it says that the waiting time starts anew" test "$(grep -c 'waiting time.* starts anew' /tmp/gs-on)" = 1
  t "all the rest of the state came along" test "$(content)" = "$had" -a ! -e $marks
  t "that is closed as before" kept
  fill; leave 51500000; refused "no room for the state" "there is not enough free room"
  leave 200000; refused "no room even for the program" "the new files could not be written"
  fake df 'exit 1'; rm /etc/gs-ballast; refused "the room cannot be read" "how much room is free in /etc could not be read" PATH="/tmp/gs-bin:$PATH"; rm /tmp/gs-bin/df
  # "df" says that there is room, and the copy fails all the same.
  fake cp '[[ "$*" != */state* ]] || { echo "cp: error writing" >&2; exit 1; }'
  refused "the state cannot be copied" "the new files could not be written" PATH="/tmp/gs-bin:$PATH"; rm /tmp/gs-bin/cp
  # Broken off from outside: while it waits for the lock, that is with the new files laid and before the swap.
  for i in TERM INT; do
    was="$(screen)" had="$(content)"; hold
    # Not simply with "&": a shell without a terminal lets such a program ignore Ctrl-C.
    python3 -c 'import signal,os,sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execvp("bash", ["bash", "install.sh", "--yes"])' >/tmp/gs-on 2>&1 & broken=$!
    for _ in $(seq 50); do [ ! -e $DIR.new/tidy ] || break; sleep 0.2; done; sleep 0.5
    t "$i before the swap: the new files are there" test -e $DIR.new/tidy
    kill -$i $broken; wait $broken; rc=$?; kill $held 2>/dev/null; wait
    t "$i before the swap: it ends" test $rc = $((128 + $(kill -l $i)))
    t "$i before the swap: says so" grep -q '^Not installed: .*broken off.* Nothing was changed' /tmp/gs-on
    same "$i before the swap"; t "$i before the swap: the state is the same to the byte" test "$(content)" = "$had"
  done
  # In the middle of the swap it is ended first; after it nothing of the new version is taken away.
  had="$(content)"; fake mv "[ \"\$1\" != $DIR ] || kill -TERM \$PPID"
  t "TERM during the swap: the update goes on" env PATH="/tmp/gs-bin:$PATH" bash install.sh --yes
  t "TERM during the swap: the state came along" test "$(content)" = "$had" -a ! -e $DIR.new -a ! -e $DIR.old
  rm /tmp/gs-bin/mv
  # shellcheck disable=SC2016  # $PPID belongs to the fake command
  fake install 'kill -TERM $PPID'
  t "TERM after the swap: it ends" not env PATH="/tmp/gs-bin:$PATH" bash install.sh --yes
  t "TERM after the swap: the new version stays, with its state" test -f $DIR/tidyhome -a "$(content)" = "$had" -a ! -e $DIR.new -a ! -e $DIR.old
  rm -r /tmp/gs-bin; t "and the next installation is a whole one" bash install.sh --yes
  t "with its state" test "$(content)" = "$had"; t "and on" $G check
  uncover
  t "the disk of before: the screen on again" $G on
fi
# Nothing may begin while the files go: the lock is held until they are gone.
mkdir /tmp/gs-bin
printf '#!/bin/bash\n[[ " $* " != *" %s "* ]] || flock -n %s true || : >/tmp/gs-locked\nexec /bin/rm "$@"\n' $DIR $LOCK >/tmp/gs-bin/rm; chmod +x /tmp/gs-bin/rm
( flock 8; sleep 3; : >/tmp/gs-night ) 8>$LOCK & sleep 1
t "uninstall in the middle of a night" env PATH="/tmp/gs-bin:$PATH" $G uninstall
t "waited for its end" test -e /tmp/gs-night
t "no night can begin while the files are removed" test -e /tmp/gs-locked
/bin/rm -rf /tmp/gs-night /tmp/gs-locked /tmp/gs-bin
t "and left nothing" empty
# The way back to the release before the parts, 1.6.0: it finds all that a night of this version remembers, under the same names, and goes on with it.
B="${TIDYHOME_BEFORE:-}"   # a folder with the files of that release, see tests/README.md
if [ -z "$B" ]; then echo "skip  THE WAY BACK TO 1.6.0 IS NOT TESTED: TIDYHOME_BEFORE names no folder with that release, see tests/README.md"
else
  # shellcheck disable=SC2329  # "t" calls it
  night_of() { # FOLDER of a release: installed, with all switched on that leaves something in the state, and one night
    bash "$1/install.sh" --yes && printf 'VERIFY=1\nSETTINGS_COPY=/media/Films\n' >"$DIR/settings.conf" && mkdir -p /DATA/.trash/smb/Share && echo x >/DATA/.trash/smb/Share/old && systemctl start "$N.service"
  }
  programs() { (cd $DIR && find . -path ./state -prune -o -print | sort); }
  remembered() { (cd $S && find . -type f -exec sha256sum {} + | sort -k2); }
  ages() { (cd $S && tail -n +1 since updates-since verify-since seen-disks && zcat seen-files-*); }   # since when something is so: what begins anew here waits for weeks once more
  t "the release before is there" test "$(bash "$B/src/tidyhome" version)" = 1.6.0
  t "1.6.0: a night" night_of "$B"; t "1.6.0: it went well" state ok
  names="$(ls -A $S)" had="$(programs)"; echo "      $(xargs <<<"$names")"
  t "1.6.0: it remembers something of each kind" test "$(grep -cE '^(since|updates-since|verify-since|seen-disks|seen-files-.*\.gz|copy-places|health)$' <<<"$names")" -ge 7
  $G uninstall >/dev/null 2>&1; rm -rf /media/Films/.tidyhome; t "1.6.0: nothing is left of it" empty
  t "this version on the same bench: a night" night_of .; t "this version: it went well" state ok
  t "the state has the same names, and one more that 1.6.0 does not read" diff <(printf '%s\nstatus-more\n' "$names" | sort) <(find $S -mindepth 1 -maxdepth 1 -printf '%f\n' | sort)
  # What only apps, a full check of a disk and a copy that was made leave there, in the form this version writes it. Both must say the same of it.
  mkdir -p /var/lib/casaos/apps/{web,films,notes}; T=$EPOCHSECONDS
  # shellcheck disable=SC1091,SC2034  # its own file, and its functions read these
  ( . $DIR/tidy; tidy_settings; set -e
    RECORDS=(); record web down $((T - 7200)) 0 "it does not answer as it did before"; record films skipped $((T - 7200)) 0 "its data are in a volume"
    record notes stale $((T - 9 * 86400)) 0 "its registry was not reached"; write_status ok
    keep verify "$(health_key scrub one)"$'\tscrub\t'$((T - 86400))$'\tmended\t3\n'"$(health_key check two)"$'\tcheck\t'$((T - 86400))$'\tok\t-'
    keep copy $((T - 3600))$'\t'$((T - 3600))$'\t-\t/media/Films' ); t "marks of apps, checks and a copy are laid" test $? = 0
  # shellcheck disable=SC1091,SC2034,SC2329  # the file of the version that is on, and what its functions read
  told_of() { # all that is said of them, without the second of now and the number of the version
    $G tidy status | grep -v '^The next'; $G check | tail -n +2
    ( . $DIR/tidy; tidy_settings; now() { echo "$T"; }; ITEMS="" FOUND=""; verified scrub one sda One; verified check two md0 Two; look_at_copy; echo "$ITEMS"; echo "$FOUND" )
    $G figures | jq -c '.tidy | del(.step, .updated, .took, .macs)'   # these four came with 1.8.0
  }
  told="$(told_of 2>&1)"; printf '%s\n' "$told" | sed 's/^/      /'
  t "this version tells of each of them" test "$(grep -cE '^  web is down: it does not answer|^  films is not updated: its data|^  notes could not be updated|^1 app is down|^The settings of this server were copied|"found":3|"kind":"check"|"reasons":\{.*"films":"its data' <<<"$told")" -ge 8
  was="$(remembered)"; t "1.6.0 over it" bash "$B/install.sh" --yes
  t "1.6.0 is on" test "$($G version)" = 1.6.0
  t "the state is the same to the byte" diff <(echo "$was") <(remembered)
  t "and it says the same of the apps, the checks and the copy" diff <(echo "$told") <(told_of 2>&1)
  rm -r /var/lib/casaos/apps/{web,films,notes}
  t "no file of this version is left beside it" diff <(echo "$had") <(programs)
  t "nor one of those that 1.6.0 has not" test -z "$(ls -d $DIR/modules $DIR/tidy-{common,disks,docker,trash,tonight}.sh 2>/dev/null)"
  was="$(ages)"; t "1.6.0: the next night" systemctl start $N.service; t "1.6.0: it goes on well" state ok
  t "and no time of waiting begins anew" diff <(echo "$was") <(ages)
  t "1.6.0 takes itself away" $G uninstall; rm -rf /media/Films/.tidyhome /DATA/.trash; t "and leaves nothing" empty
fi
# The program itself is damaged or lost: to install again is the cure, and nothing of what the owner has set or the nights have seen goes with it.
bash install.sh --yes >/dev/null 2>&1; printf 'UPDATE_SKIP=web\nTRASH_DAYS=60\n' >$DIR/settings.conf; chmod 600 $DIR/settings.conf
systemctl start $N.service; mine() { (cd $DIR && stat -c '%a %n' settings.conf state && find settings.conf state -type f -exec sha256sum {} + | sort -k2); }; was="$(mine)"
for i in "cut off in a function" "cut off between two functions" "full of zeros" "empty" "lost"; do
  # In another file that takes its place, for the service still reads the old one.
  case "$i" in
    *"in a"*) head -n "$(($(grep -n '^uninstall() ' src/tidyhome | cut -d: -f1) + 5))" src/tidyhome >/tmp/gs-half; t "tidyhome is $i: it cannot be read" not bash -n /tmp/gs-half ;;
    *between*) head -n "$(($(grep -n '^uninstall() ' src/tidyhome | cut -d: -f1) - 1))" src/tidyhome >/tmp/gs-half ;;
    *zeros) head -c "$(stat -c %s src/tidyhome)" /dev/zero >/tmp/gs-half ;;
    *) : >/tmp/gs-half ;;
  esac
  if [ "$i" = lost ]; then rm $G; else mv /tmp/gs-half $G; fi
  t "tidyhome is $i: it is installed again" bash install.sh --yes; cp /tmp/gs-out /tmp/gs-on
  t "tidyhome is $i: it says what is replaced, and nothing of Bash's" bash -c "grep -q 'A damaged version is replaced, its settings stay' /tmp/gs-on && ! grep -qE 'line [0-9]+:|cannot execute|syntax' /tmp/gs-on"
  t "tidyhome is $i: the settings and the state are the same to the byte" diff <(echo "$was") <(mine)
  t "tidyhome is $i: all is well after it" $G check; t "tidyhome is $i: the page has the addition once" test "$(grep -c '<style id="tidyhome">' $WWW/index.html)" = 1
done
t "and it goes away whole" $G uninstall; t "to ZimaOS's own page" test "$(sum)" = "$before"; t "and leaves nothing behind" empty
for i in notes tidy state; do   # one name that anybody may use is no sign of ours
  mkdir $DIR; if [ $i = state ]; then mkdir $DIR/state; else echo mine >$DIR/$i; fi
  t "a stranger's folder with $i in it is refused" not bash install.sh --yes; t "and is as it was" test "$(ls -A $DIR)" = $i; rm -r $DIR
done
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
systemctl start $N.service; t "module removed: the night starts nothing" state off
sed -i 's/^VERSION=.*/VERSION=9.9.9/' $M/src/tidyhome; echo 9.9.9 >$M/VERSION   # it comes by itself: the service looks every 20 s
for _ in $(seq 90); do sleep 1; [ "$($G version)" = 9.9.9 ] && $G check >/dev/null && break; done
t "another version of the module: its files come by themselves" test "$($G version)" = 9.9.9
t "another version of the module: on" $G check
t "another version of the module: the night service too" systemctl is-active $N.timer
t "installed by hand over the module" bash install.sh --yes
t "then the module does not decide" test ! -e $DIR/from-module -a "$($G version)" != 9.9.9
bash $M/install.sh --dry-run >/tmp/gs-on; t "the module over the script: says before what changes" grep -q 'until now they came with install.sh, from now on they come with the module' /tmp/gs-on
t "uninstall names the module that stays" bash -c "$G uninstall | grep -q 'zpkg remove tidyhome'"
t "uninstall: ZimaOS's own page to the byte" test "$(sum)" = "$before"
t "uninstall: nothing is left" empty
rm -r $M /run/systemd/system/tidyhome-module.service; systemctl daemon-reload
umount /etc/os-release; rm -f /tmp/gs-out /tmp/gs-on /tmp/gs-cp /tmp/other.html /tmp/home.js /tmp/os-real
exit $bad
