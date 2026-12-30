#!/bin/bash
# The night service, on made-up answers of Docker and systemd: bash tests/tidy.test.sh
# Needs no root, no Docker and no ZimaOS; Bash 5, flock and GNU tools. Its life under a real systemd: tests/install.test.sh.
# shellcheck disable=SC2016,SC2034,SC1091,SC2030,SC2031
set -u
cd "$(dirname "$0")/.." || exit 1
{ [ -n "${EPOCHREALTIME:-}" ] && command -v flock >/dev/null; } || { echo "skip  the night service: it needs Bash 5 and flock"; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
H="$T/home" S="$T/home/state" DAY=86400
mkdir -p "$T/bin" "$T/units" "$T/module" "$H"
cp src/tidyhome src/tidy src/tidyhome-tidy.service src/tidyhome-tidy.timer "$H/"
export TIDYHOME_STATE="$S" TIDYHOME_LOCK="$T/lock" TIDYHOME_UNITS="$T/units" TIDYHOME_STAMP="$T/stamp" TIDYHOME_MODULE="$T/module" PATH="$T/bin:$PATH" T
printf '#!/bin/bash\necho "$*" >>"$T/docker.asked"; [ ! -e "$T/docker.silent" ]\n' >"$T/bin/docker"
cat >"$T/bin/systemctl" <<'X'
#!/bin/bash
echo "$*" >>"$T/systemctl.asked"
case "$1" in
  enable) [ ! -e "$T/systemctl.fails" ] && : >"$T/enabled" ;;
  disable) rm -f "$T/enabled" ;;
  is-enabled) [ -e "$T/enabled" ] && echo enabled ;;
  is-active) [ -e "$T/enabled" ] && [[ "$*" = *timer* ]] && echo active ;;
esac
X
chmod +x "$T"/bin/*
bad=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\", not \"$3\""; bad=1; sed 's/^/      /' "$T/said"; fi; }
# Two steps in the place of the cleaners. Each writes down that it was called, and whether only to look.
one() { echo "one $DRY" >>"$T/steps"; printf '1000\timage\tan old picture\n24\tlog\tbell\a\n'; }
two() { echo "two $DRY" >>"$T/steps"; printf '500\timage\tanother\n'; }
torn() { echo "torn $DRY" >>"$T/steps"; printf '7\timage\thalf of it\n'; return 1; }
steps="one two"
night() { # the script anew, as at every start; prints the exit code
  rm -f "$T/steps" "$T/docker.asked" "$T/systemctl.asked"
  # shellcheck disable=SC2206
  ( . "$H/tidy"; STEPS=($steps); tidy_settings; "$@" ) >"$T/said" 2>&1; echo $?
}
of() { grep -oE "\"$1\":(\"[a-z]*\"|[0-9]+|null)" "$S/status.json" | head -1 | cut -d: -f2 | tr -d '"'; }
called() { [ ! -e "$T/steps" ] || tr '\n' ' ' <"$T/steps"; }
says() { grep -c -- "$1" "$T/said"; }
line() { night tidy_line >/dev/null; cat "$T/said"; }
base="$(( $(sed -n 's/^RELEASED=\([0-9]*\).*/\1/p' src/tidy) + 10 * DAY ))"
at() { export TIDYHOME_NOW=$((base + $1)); }

# --- a night that goes well
at 0
is "a night: ends well" "$(night tidy_run)" 0
is "a night: every step once, for real" "$(called)" "one 0 two 0 "
is "a night: said to be fine" "$(of state)" ok
is "a night: when" "$(of at)" "$base"
is "a night: what was freed" "$(of freed)" 1524
is "a night: since when" "$(of since)" "$base"
is "a night: no app is being moved" "$(of moving)" null
is "only root can read the state" "$(stat -c %a "$S" "$S"/* | sort -u | xargs)" "600 700"
is "nothing half written is left" "$(find "$S" -name '*.new')" ""
is "a control character in a name does not reach the terminal" "$(grep -c $'\a' "$T/said")" 0
if command -v jq >/dev/null; then
  is "status.json: the names the screen reads" "$(jq -r 'keys_unsorted | join(" ")' "$S/status.json")" "at state moving down stale skipped freed since"
  is "status.json: three lists" "$(jq -c '[.down,.stale,.skipped]' "$S/status.json")" "[[],[],[]]"
else echo "skip  the form of status.json: it needs jq"; fi
at $DAY
night tidy_run >/dev/null
is "the next night: the sum grows" "$(of freed)" 3048
is "the next night: counted since the first one" "$(of since)" "$base"

# --- what cannot be checked is left alone
at $((2 * DAY)); : >"$T/docker.silent"
is "Docker does not answer: ends without an error" "$(night tidy_run)" 0
is "Docker does not answer: unknown" "$(of state)" unknown
is "Docker does not answer: no step was called" "$(called)" ""
is "Docker does not answer: the sum stays" "$(of freed)" 3048
is "Docker does not answer: said in words" "$(line | grep -c 'Docker does not answer')" 0
: >"$T/enabled"; : >"$T/units/tidyhome-tidy.timer"
is "and once it is on, said in words" "$(line | grep -c 'Docker does not answer')" 1
rm "$T/docker.silent"
at $((DAY - 60))
is "the clock went back before the last night: no error" "$(night tidy_run)" 0
is "the clock went back: unknown, and nothing called" "$(of state) $(called)" "unknown "
night tidy_run >/dev/null; is "the clock is still behind: still nothing" "$(of state) $(called)" "unknown "
at $((-11 * DAY)); rm "$S/last"
night tidy_run >/dev/null; is "the clock is before the release: unknown, and nothing called" "$(of state) $(called)" "unknown "
at $((3 * DAY))
night tidy_run >/dev/null; is "the clock is right again: the night goes on" "$(of state) $(called)" "ok one 0 two 0 "
echo "not a number" >"$S/freed"
night tidy_run >/dev/null; is "a spoilt sum begins anew" "$(of state) $(of freed)" "ok 1524"
steps="one torn two"
is "a step that could not check: no error" "$(night tidy_run)" 0
is "a step that could not check: unknown, the ones after it wait" "$(of state) $(called)" "unknown one 0 torn 0 "
is "what was freed until then is counted" "$(of freed)" 2555

# --- cut off in the middle, by a power loss or by "systemctl stop": never reads as a good night
steps="one two"; night tidy_run >/dev/null; was="$(of state) $(of freed) $(of since)"
is "before the cut: a good night" "$was $(line | grep -c 'went well')" "ok 4079 $base 1"
severed() { cp "$S/status.json" "$T/midway"; read -r _ _ _ p _ <"/proc/$BASHPID/stat"; kill -9 "$p"; }   # the shell of the night itself
steps="one severed two"
is "cut off: really cut off" "$(night tidy_run 2>/dev/null) $(called)" "137 one 0 "
is "cut off: not a good night" "$(of state)" unknown
is "cut off: what the earlier nights freed stays" "$(of freed) $(of since)" "4079 $base"
is "cut off: it was written before the first step" "$(cmp "$T/midway" "$S/status.json" 2>&1)" ""
is "cut off: said in words" "$(line)" "on, the last night (less than an hour ago) did not come to its end: it is still at work or was cut off"
steps="one two"
night tidy_run >/dev/null; is "the night after it: counts what the cut one did" "$(of state) $(of freed)" "ok 6627"
# Only the word "ok" is a good night.
for i in busy down stale other; do
  sed "s/\"state\":\"ok\"/\"state\":\"$i\"/" "$S/status.json" >"$T/word"; mv "$S/status.json" "$T/good"; mv "$T/word" "$S/status.json"
  is "the word $i: not called a good night" "$(line)" "on, but how the last night (less than an hour ago) went could not be told"
  mv "$T/good" "$S/status.json"
done
cp "$S/status.json" "$T/good"; echo '{"at":' >"$S/status.json"
is "a status that cannot be read: said so" "$(line)" "on, but how the last night went could not be told"
mv "$T/good" "$S/status.json"
mkdir "$S/status.json.new"
is "the status cannot be written: a failure" "$(night tidy_run)" 1
is "the status cannot be written: no step was called" "$(called)" ""
rmdir "$S/status.json.new"

# --- switched off, no module, already at work
echo TIDY=0 >"$H/settings.conf"
is "TIDY=0: ends well" "$(night tidy_run)" 0
is "TIDY=0: off, nothing called, Docker not asked" "$(of state) $(called)$(cat "$T/docker.asked" 2>/dev/null)" "off "
is "TIDY=0: a dry run still shows what would go" "$(night tidy_dry)$(called)" "0one 1 two 1 "
rm "$H/settings.conf"; : >"$H/from-module"
is "the module was removed: ends well" "$(night tidy_run)" 0
is "the module was removed: starts nothing" "$(of state) $(called)" "off "
is "the module was removed: said in words" "$(line | grep -c 'module was removed')" 1
is "the module was removed: not switched on" "$(night tidy_on)" 1
rm "$H/from-module"
was="$(cat "$S/status.json")"
flock "$T/lock" sleep 3 & sleep 0.5
is "the lock is held for too long: ends well" "$(TIDYHOME_WAIT=1 night tidy_run)" 0
is "the lock is held for too long: does nothing" "$(called)$(cat "$S/status.json")" "$was"
is "the lock is held for too long: says so, whoever holds it" "$(says 'Another night or an installation is still at work: nothing was done')" 1
wait
flock "$T/lock" sleep 1 & sleep 0.5
is "the lock is let go in time: the night goes on" "$(night tidy_run) $(called)" "0 one 0 two 0 "
wait

# --- a dry run
mv "$S" "$T/state.away"; rm -f "$T/lock"
is "a dry run: ends well" "$(night tidy_dry)" 0
is "a dry run: the steps only look" "$(called)" "one 1 two 1 "
is "a dry run: what would go, and how much" "$(says 'an old picture')$(says '1.5 kB')" 11
is "a dry run: says that nothing was changed" "$(says 'Nothing was changed')" 1
is "a dry run: leaves nothing behind" "$(ls -d "$S" "$T/lock" 2>/dev/null)" ""
: >"$T/docker.silent"; night tidy_dry >/dev/null
is "a dry run without Docker: says so, looks at nothing" "$(says 'Docker does not answer')$(called)" 1
rm "$T/docker.silent"; mv "$T/state.away" "$S"
mv "$H" "$T/away"; mkdir "$T/copy"; cp "$T"/away/tidy* "$T/copy/"
is "the folder was removed under it: not made anew" "$(H="$T/copy"; night tidy_run)$(ls -d "$H" 2>/dev/null)" 1
is "the folder was removed under it: and nothing was deleted" "$(called)" ""
mv "$T/away" "$H"

# --- settings
got() { printf '%b\n' "$1" >"$H/settings.conf"; night eval 'echo "$TIDY $TIDY_AT $TRASH_DAYS $TRASH_SKIP"' >/dev/null; cat "$T/said"; rm "$H/settings.conf"; }
is "no settings" "$(got '# nothing')" "1 04:30 30 "
is "all of them" "$(got 'TIDY=0\nTIDY_AT=03:15\nTRASH_DAYS=90\nTRASH_SKIP=/media/a b,/DATA')" "0 03:15 90 /media/a b,/DATA"
is "written on Windows" "$(got 'TIDY_AT=23:59\r\nTRASH_DAYS=0\r')" "1 23:59 0 "
for i in 24:00 4:30 04:60 04:30:00 '*' '04:30;reboot' ''; do is "TIDY_AT=$i: the usual hour" "$(got "TIDY_AT=$i")" "1 04:30 30 "; done
is "days that cannot be read: the trash is left alone" "$(got 'TRASH_DAYS=90 days')" "1 04:30 0 "
is "TIDY=no: does nothing" "$(got 'TIDY=no')" "0 04:30 30 "
got 'TIDY=$(touch $T/ran)\nTRASH_SKIP=`touch $T/ran`\nPATH=/nowhere' >/dev/null
is "the file is read, never run" "$(ls "$T/ran" 2>/dev/null)" ""

# --- on and off
rm -f "$T/enabled" "$T/units"/*
is "never installed: says so" "$(line)" "not installed"
echo TIDY_AT=03:15 >"$H/settings.conf"
is "on" "$(night tidy_on)" 0
is "on: at the hour of the settings" "$(grep ^OnCalendar= "$T/units/tidyhome-tidy.timer")" 'OnCalendar=*-*-* 03:15:00'
is "on: the rest of the timer is as it was" "$(diff "$H/tidyhome-tidy.timer" "$T/units/tidyhome-tidy.timer" | grep -c '^[<>]')" 2
is "on: starts with the server" "$(ls "$T/enabled")" "$T/enabled"
rm "$H/settings.conf"; : >"$T/stamp"
is "off" "$(night tidy_off)" 0
is "off: told to the screen" "$(of state)" off
is "off: only the night service was spoken to" "$(grep -vcE '^(disable --now|stop|is-enabled) tidyhome-tidy\.(timer|service)$' "$T/systemctl.asked")" 0
is "off: the missed nights are not made up for later" "$(ls "$T/stamp" 2>/dev/null)" ""
is "off: said in words, with the way back" "$(line | grep -c 'switched off. Back: sudo /etc/tidyhome/tidyhome tidy on')" 1
night tidy_on >/dev/null; is "on again: the word off is gone" "$(ls "$S/status.json" 2>/dev/null)" ""
is "on again: no night yet" "$(line)" "on, no night yet"
night tidy_run >/dev/null; is "after a night" "$(line)" "on, the last night (less than an hour ago) went well"
at $((3 * DAY + 5 * 3600)); is "five hours later" "$(line)" "on, the last night (5 h ago) went well"
is "no name of what was deleted" "$(line | grep -cE 'picture|another|bell')" 0
rm "$T/enabled" "$T/units"/*; : >"$T/systemctl.fails"
is "systemd refuses: told as a failure" "$(night tidy_on)" 1
is "systemd refuses: no timer is left behind" "$(ls "$T/units")" ""
exit $bad
