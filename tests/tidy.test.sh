#!/bin/bash
# The night service, on made-up answers of Docker and systemd: bash tests/tidy.test.sh
# Needs no Docker and no ZimaOS, and root for one part only (real mounts in the trash; without root it says "skip"); Bash 5, flock and GNU tools. Its life under a real systemd: tests/install.test.sh.
# The checks are in groups, each with a folder of its own, run side by side: as many at once as there are CPUs. Each group's output is kept whole
# and printed in the order of the list at the end. Only some of them: bash tests/tidy.test.sh GROUP…
# shellcheck disable=SC2016,SC2034,SC1091,SC2030,SC2031,SC2011,SC2329  # src/tidy reads and calls what is made up here
set -u
cd "$(dirname "$0")/.." || exit 1
{ [ -n "${EPOCHREALTIME:-}" ] && command -v flock >/dev/null; } || { echo "skip  the night service: it needs Bash 5 and flock"; exit 0; }

# What every group starts with: a folder of its own, the made-up docker and systemctl, and the words of the checks.
setup() {
T="$(mktemp -d)" || exit 1
mounted=(); trap 'for i in "${mounted[@]}"; do umount "$i" 2>/dev/null; done; chattr -Rf -i "$T" 2>/dev/null; rm -rf "$T"' EXIT
H="$T/home" S="$T/home/state" DAY=86400
mkdir -p "$T/bin" "$T/units" "$T/module" "$T/proc" "$H"; echo "5000.1 1" >"$T/proc/uptime"
cp src/tidyhome src/tidy src/tidy-*.sh src/tidyhome-*.service src/tidyhome-*.timer "$H/"
cp -R src/modules "$H/"
R="$T/root" D="$T/docker.has"; mkdir -p "$R/DATA/AppData"   # a night without /DATA is no good one
export TIDYHOME_REST=0 TIDYHOME_BUS="$T/bus.url" TIDYHOME_PROFILES="$T/profiles" TIDYHOME_ROOT="$R" TIDYHOME_PROC="$T/proc" TIDYHOME_SYS="$T/sys" TIDYHOME_STATE="$S" TIDYHOME_LOCK="$T/lock" TIDYHOME_UNITS="$T/units" TIDYHOME_STAMP="$T/stamp" TIDYHOME_VERIFY_STAMP="$T/verify.stamp" TIDYHOME_VERIFY_LOCK="$T/verify.lock" TIDYHOME_VERIFY_PACE=0 TIDYHOME_MODULE="$T/module" PATH="$T/bin:$PATH" T
# Docker: at first it only answers or does not; for the cleaners it has images and containers in two files.
cat >"$T/bin/docker" <<'X'
#!/bin/bash
[ "$1 $2" != "compose -f" ] || { cat "${3%/*}/spec.json"; exit; }   # called with nothing of our environment, $T neither
echo "$*" >>"$T/docker.asked"; D="$T/docker.has"
[ "$1" = builder ] || echo "${BUILDX_CONFIG:-}${DOCKER_CONFIG:-}" >>"$T/docker.env"
cat /proc/self/oom_score_adj >"$T/docker.oom"
[ ! -e "$T/docker.silent" ] && [ ! -e "$D/$1.fails" ] || exit 1
[ -d "$D" ] || exit 0
have() { jq -ce --arg n "$1" '[.[] | select(.Id == $n or ((.RepoTags // []) + (.RepoDigests // []) | index($n)))][0] // empty' "$D/image.json"; }
case "$1 $2" in
  "ps -aq") [[ "$*" != *label=* ]] || exit 0   # nothing of a rehearsal is left
    jq -r '.[].Id' "$D/container.json" ;;
  "image ls") jq -r '.[] | .Id, .Id' "$D/image.json" ;;   # one line for every name, as the real one
  "container inspect"|"image inspect")   # an entry for every name asked for, as the real one: two names of one image are two entries
    kind=$1; shift 2
    if [ -e "$D/gone" ]; then rm "$D/gone"; echo '[]'; exit 1; fi
    # half: an answer that ends too early and is no error. moved: the names went over to another image a moment ago.
    if [ -e "$D/half" ]; then jq -c '.[1:]' "$D/$kind.json"; exit 0; fi
    if [ -e "$D/moved" ] && [[ "$1" != sha256:* ]] && [ "$kind" = image ]; then mv "$D/moved" "$D/image.json"; fi
    jq '[$ARGS.positional[] as $n | .[] | select((.RepoTags // []) + [.Id] | index($n))]' "$D/$kind.json" --args "$@" ;;
  rmi\ *)
    shift; [ "$1" != -f ] || shift
    for n; do
      i="$(have "$n")" || exit 1
      id="$(jq -r .Id <<<"$i")"
      if [ "$n" = "$id" ] && [ "$(jq '.RepoTags | length' <<<"$i")" -gt 1 ]; then echo "must be forced" >&2; exit 1; fi
      if jq -e --arg i "$id" 'any(.Image == $i)' "$D/container.json" >/dev/null; then echo "in use" >&2; exit 1; fi
      jq --arg i "$id" --arg n "$n" 'map(if .Id == $i and $n != $i then .RepoTags -= [$n] else . end)
        | map(select(.Id != $i or ($n != $i and (.RepoTags | length) > 0)))' "$D/image.json" >"$D/new" && mv "$D/new" "$D/image.json"
      have "$id" >/dev/null || echo "Deleted: $id"
    done ;;
  "builder prune")
    # The real one is a plugin that needs a folder of its own, else it makes one in the home folder of root: on ZimaOS nobody can.
    [ -d "${BUILDX_CONFIG:-}" ] && : >"$BUILDX_CONFIG/.lock" || { echo "ERROR: mkdir /root/.docker: read-only file system" >&2; exit 1; }
    stat -c '%a %n' "$BUILDX_CONFIG" >"$T/buildx.asked"
    [ ! -e "$D/builder.late" ] || { cat "$D/builder.late" >&2; exit 1; }
    [ ! -e "$D/builder.hangs" ] || exec sleep 60
    printf 'ID\tRECLAIMABLE\nabc\ttrue\nTotal:\t%s\n' "$(cat "$D/cache")" ;;
  "system df") cat "$D/df.json" ;;
esac
X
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
torn_step() { echo "torn $DRY" >>"$T/steps"; printf '7\timage\thalf of it\n'; return 1; }
steps="one two"
night() { # the script anew, as at every start; prints the exit code
  rm -f "$T/steps" "$T/docker.asked" "$T/systemctl.asked"
  # shellcheck disable=SC2206
  # The updates have the groups "order" and "hand"; to all others they would only write lines about apps that are made up, and ask the made-up programs.
  # ONLY: the night has these parts and no others. Who is called and is not there is written down.
  ( [ -z "${ONLY+x}" ] || export TIDYHOME_ONLY="$ONLY"; command_not_found_handle() { echo "$1" >>"$T/unknown"; return 127; }
    . "$H/tidy"; STEPS=($steps); [ -n "${updates:-}" ] || { update_apps() { :; }; dry_updates() { :; }; able() { :; }; }; tidy_settings; "$@" ) >"$T/said" 2>&1; echo $?
}
of() { grep -oE "\"$1\":(\"[a-z]*\"|[0-9]+|null)" "$S/status.json" | head -1 | cut -d: -f2 | tr -d '"'; }
called() { [ ! -e "$T/steps" ] || tr '\n' ' ' <"$T/steps"; }
says() { grep -c -- "$1" "$T/said"; }
line() { night tidy_line >/dev/null; cat "$T/said"; }
base="$(( $(sed -n 's/^RELEASED=\([0-9]*\).*/\1/p' src/tidy) + 10 * DAY ))"
at() { export TIDYHOME_NOW=$((base + $1)); }

fresh() { rm -rf "${T:?}/home/state" "${T:?}/docker.has" "${T:?}/root"; mkdir -p "$R/DATA/AppData"; }
id() { printf 'sha256:%064d' "$1"; }
image() { # NUMBER "TAG TAG" "REPOSITORY …" CREATED [more fields as JSON]
  jq -n --arg i "$(id "$1")" --arg t "$2" --arg d "$3" --arg c "$4" --argjson more "${5:-null}" --arg s "$(printf %064d "9$1")" \
    '{Id: $i, RepoTags: ($t / " " - [""]), RepoDigests: ($d / " " - [""] | map(. + "@sha256:" + $s)), Created: $c, Size: 1000} + $more'
}
container() { # NUMBER IMAGE-NUMBER IMAGE-NAME [more fields as JSON]
  jq -n --arg i "$(printf %064d "7$1")" --arg n "/c$1" --arg m "$(id "$2")" --arg c "$3" --argjson more "${4:-null}" \
    '{Id: $i, Name: $n, Image: $m, State: {Running: false}, Config: {Image: $c, Labels: {}}, LogPath: "", HostConfig: {LogConfig: {Type: "json-file"}}} + $more'
}
app() { mkdir -p "$R/var/lib/casaos/apps/$1"; cat >"$R/var/lib/casaos/apps/$1/${2:-docker-compose.yml}"; }
left() { jq -r '.[].Id' "$D/image.json" | sed 's/^sha256:0*//' | xargs; }
runs() { local d; for d; do at $((d * DAY)); night tidy_run >/dev/null; done; }
docks() { fresh; mkdir -p "$D" "$R/var/lib/casaos/apps"; echo '[]' | tee "$D/container.json" "$D/image.json" >"$D/df.json"; echo 0B >"$D/cache"; }
stock() {
  docks
  printf 'services:\n  a:\n    image: named/app:2\n    volumes: [/DATA/AppData/a:/config]\n' | app a
  printf 'services:\n  b:\n    image: "docker.io/library/plain"\n' | app b
  printf 'services:\n  c:\n    image: old/copy:1\n' | app c docker-compose.yml.bak
  printf 'services:\n  c:\n    image: pinned/one@sha256:%064d\n' 916 | app c
  printf 'services:\n  d:\n    image: open/ver:${TAG:-3}\n' | app d
  {
    image 1 "stopped/x:1" "stopped/x" 2026-01-01T00:00:00Z          # a stopped container has it
    image 2 "named/app:2" "named/app" 2026-06-01T00:00:00Z          # an app names it, no container
    image 3 "mine:1" "" 2020-01-01T00:00:00Z                        # built by hand
    image 4 "mine:2" "" 2020-01-01T00:00:00Z '{"RepoDigests": ["mine@'"$(id 4)"'"], "Identity": {"Build": [{}]}}'  # the same in a newer Docker
    image 5 "nobody/x:1" "nobody/x" 2026-01-01T00:00:00Z            # nobody's
    image 6 "" "named/app" 2026-05-01T00:00:00.5Z                   # former ones of an app
    image 7 "" "named/app" 2026-04-01T00:00:00Z
    image 8 "plain:latest" "plain" 2026-01-01T00:00:00Z             # named with the words Docker leaves out
    image 9 "old/copy:1" "old/copy" 2026-01-01T00:00:00Z            # named in a copy beside the compose file
    image 10 "two/tags:1 two/tags:latest" "two/tags" 2026-01-01T00:00:00Z   # nobody's, with two names
    image 11 "" "" 2026-05-02T00:00:00+05:00 '{"Identity": {"Pull": [{"Repository": "docker.io/named/app"}]}}'  # the newest former one, in a newer Docker
    image 12 "" "named/app" ""                                      # a former one that does not tell its date
    image 13 "" "pinned/one" 2026-05-01T00:00:00Z                   # the newest former one of its app: so the next one stays for its digest only
    image 14 "open/ver:10" "open/ver" 2026-05-01T00:00:00Z          # the same for the variable
    image 16 "" "pinned/one" 2026-01-01T00:00:00Z                   # named by its digest
    image 17 "open/ver:9" "open/ver" 2026-01-01T00:00:00Z           # the tag is a variable: any of them may be meant
    image 18 "from/c:1" "from/c" 2026-01-01T00:00:00Z               # by the name, in a container that still has the one before
  } | jq -s . >"$D/image.json"
  { container 1 1 stopped/x:1; container 2 77 from/c:1; } | jq -s . >"$D/container.json"
}
ago() { date -u -d "@$((base - $1 * DAY))" '+%F %T.123456789 +0000 UTC'; }
log() { # NUMBER BYTES [FORMAT]: a container with a log of that size, which ends in "the end"
  local i f; i="$(printf %064d "7$1")"; f="$T/logs/$i/$i-json.log"
  mkdir -p "${f%/*}"; truncate -s "$(($2 - 8))" "$f"; echo "the end" >>"$f"
  container "$1" 1 x '{"LogPath": "'"$f"'", "HostConfig": {"LogConfig": {"Type": "'"${3:-json-file}"'"}}}' >>"$T/c"
}
logs() { docks; rm -rf "${T:?}/logs" "$T/c"; }
listed() { jq -s . "$T/c" >"$D/container.json"; }
noise() { head -c 10000000 /dev/urandom >>"$(ls "$T"/logs/*"7$1"/*.log)"; }   # NUMBER: the end of its log cannot be packed any smaller
packed() { local f; for f in "$S"/log-*.gz; do echo "${f##*/} $(gzip -dc "$f" | wc -c)"; done | xargs; }
logged() { stat -c %s "$T"/logs/*/*-json.log | xargs; }
need_jq() { command -v jq >/dev/null || { echo "skip  $1: it needs jq"; return 1; }; }
}

trash_setup() {
# --- the network trash, with the find of ZimaOS (BusyBox) and with the usual one
# The age of a file is its ctime, which nobody can set. So find is asked for mtime instead here, and one test below asks for the real one.
# What is in $T/then happens right after the files were listed, before any is deleted.
cat >"$T/bin/find" <<'X'
#!/bin/bash
echo "$*" >>"$T/find.asked"
a=()
for i; do
  case "$i" in
    -ctime) [ -e "$T/ctime" ] || i=-mtime ;;
    -cmin) [ -e "$T/ctime" ] || i=-mmin ;;
  esac
  a+=("$i")
done
$FIND "${a[@]}"; rc=$?
[ ! -e "$T/then" ] || [[ "$*" = *-ctime* ]] || { . "$T/then"; rm "$T/then"; }
exit $rc
X
# Traps in the middle of a night, each once: $T/asked-b when the disk tidyb is asked whether it sleeps, so after /DATA was looked at;
# $T/walk when the first files are looked at by their whole path, $T/batch when by their bare names.
# As long as $T/dead is there, the folder that the night stands in does not answer, and as long as $T/lost
# is there, the bare name in it.
cat >"$T/bin/stat" <<'X'
#!/bin/bash
if [[ "$1 $3" = --printf\ * ]]; then
  i="$T/walk"; [[ "$3" != ./* ]] || i="$T/batch"
  [ ! -e "$i" ] || { . "$i"; rm "$i"; }
fi
[ ! -e "$T/dead" ] || [ "${!#}" != . ] || { echo "stat: cannot statx '.': Input/output error" >&2; exit 1; }
[ ! -e "$T/lost" ] || [ "${!#}" != "$(cat "$T/lost")" ] || { echo "stat: cannot statx '${!#}': Input/output error" >&2; exit 1; }
exec "$STAT" "$@"
X
cat >"$T/bin/smartctl" <<'X'
#!/bin/bash
i="$*"; i="$T/asked-${i##*tidy}"; [ ! -e "$i" ] || { . "$i"; rm "$i"; }
[[ "$*" != *tidyz* ]] || { echo '{"power_mode": "STANDBY"}'; exit 2; }
X
STAT="$(type -P stat)"; export STAT
chmod +x "$T/bin/find" "$T/bin/stat" "$T/bin/smartctl"
real="$(PATH="${PATH#*:}"; command -v find)"
steps=clean_trash
disk() { # LETTER MOUNT-POINT FORMAT [OPTIONS]
  mkdir -p "$(printf %b "$R$2")" "$T/sys/devices/tidy$1/tidy${1}1" "$T/sys/class/block" "$R/dev/disk/by-uuid"
  : >"$T/sys/devices/tidy$1/tidy${1}1/partition"
  ln -sfn "$T/sys/devices/tidy$1/tidy${1}1" "$T/sys/class/block/tidy${1}1"
  ln -sfn "/dev/tidy${1}1" "$R/dev/disk/by-uuid/0000-$1"
  echo "/dev/tidy${1}1 $2 $3 ${4:-rw,relatime} 0 0" >>"$T/proc/mounts"
}
file() { mkdir -p "$(dirname "$R$2")"; printf 'x%.0s' {1..100} >"$R$2"; touch -d "$1 days ago" "$R$2"; }   # AGE PATH
in_trash() { ls "$R$1/.trash/smb/s" | xargs -d '\n'; }
tree() { ( cd "$R" && "$real" . -print0 | LC_ALL=C sort -z | tr '\n\0' '?\n' ); }
gone() { tree >"$T/after"; diff "$T/before" "$T/after" | sed -n 's/^[<>] //p' | xargs -d '\n'; }   # everything that is not as it was
nights() { local d; for ((d = $1; d <= $2; d += 3)); do at $((d * DAY)); night tidy_run >/dev/null; done; }
place() { fresh; rm -rf "${T:?}/proc" "${T:?}/sys" "$T"/{asked-*,walk,batch,find.asked} "$H/settings.conf"; mkdir -p "$T/proc"; echo "5000.1 1" >"$T/proc/uptime"; disk a /DATA ext4; }
everywhere() { grep '^/' "$T/find.asked" | grep -c -- "${1:--xdev}"; }   # how often a whole folder was searched
: >"$T/enabled"; : >"$T/units/tidyhome-tidy.timer"   # the night service is on, or the status speaks of that only
export FIND="$real"
}

group_night() {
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
  is "status.json: the names the screen reads" "$(jq -r 'keys_unsorted | join(" ")' "$S/status.json")" "at state moving down stale skipped freed since days update first health"
  is "status.json: three lists" "$(jq -c '[.down,.stale,.skipped]' "$S/status.json")" "[[],[],[]]"
  is "status-more: of the same second, at nothing any more, and what this night has freed" "$(jq -c . "$S/status-more")" "{\"at\":$(of at),\"step\":\"\",\"updated\":[],\"took\":1524,\"macs\":0}"
  # A step that looks at what the screen is told meanwhile.
  clean_spy() { jq -sc '[.[0].state,.[1].step,.[1].took]' "$S/status.json" "$S/status-more" >"$T/then"; }
  steps="one clean_spy two"; night tidy_run >/dev/null; steps="one two"
  is "while it works, the screen knows at what, and what it has freed so far" "$(cat "$T/then")" '["busy","spy",1024]'
  rm "$S/status.json"; night tidy_dry >/dev/null; is "a dry run tells the screen nothing" "$(ls "$S/status.json" 2>/dev/null)" ""
  echo 1524 >"$S/freed"
else echo "skip  the form of status.json: it needs jq"; fi
at "$DAY"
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
is "the clock went back: what to do is told where it is read" "$(line | grep -c 'If it shows the right time and the next nights say this too, delete the files clock, last and since in /etc/tidyhome/state')" 1
night tidy_run >/dev/null; is "the clock is still behind: still nothing" "$(of state) $(called)" "unknown "
at $((-11 * DAY)); rm "$S/last"
night tidy_run >/dev/null; is "the clock is before the release: unknown, and nothing called" "$(of state) $(called)" "unknown "
mv "$S" "$T/was"; night tidy_run >/dev/null; is "and so it is on a server that has had no night yet" "$(of state) $(called)$(says 'the clock of the server is wrong')" "unknown 1"
rm -r "${S:?}"; mv "$T/was" "$S"
at $((3 * DAY))
night tidy_run >/dev/null; is "the clock is right again: the night goes on" "$(of state) $(called)" "ok one 0 two 0 "
echo "not a number" >"$S/freed"
night tidy_run >/dev/null; is "a spoilt sum begins anew" "$(of state) $(of freed)" "ok 1524"
steps="one torn_step two"
is "a step that could not check: no error" "$(night tidy_run)" 0
is "a step that could not check: unknown, the ones after it wait" "$(of state) $(called)" "unknown one 0 torn 0 "
is "what was freed until then is counted" "$(of freed)" 2555
# The copies of apps would pile up behind a trash that fails each night.
own='clean_copies() { one; [ -z "$FAILS" ] || return 1; }; clean_fetched() { two; }; tidy_run'
steps="torn_step clean_copies clean_fetched"; cp -R "$S" "$T/was"
is "a step that could not check: the copies and what was fetched go on their own" "$(FAILS="" night eval "$own") $(of state) $(called) $(cat "$S/why")" "0 unknown torn 0 one 0 two 0  it stopped, something could not be checked there"
is "the copies cannot be checked: what was fetched goes all the same" "$(FAILS=1 night eval "$own") $(called) $(cat "$S/why")" \
  "0 torn 0 one 0 two 0  it stopped, something could not be checked there, and it stopped at the copies of apps, something could not be checked there"
rm -r "${S:?}"; mv "$T/was" "$S"

# --- if memory runs out, the kernel stops the night first, and no app. The whole program, as a hand starts it: without its unit
: >"$T/docker.silent"
mkdir "$T/hand"; printf '#!/bin/bash\necho 0\n' >"$T/hand/id"; chmod +x "$T/hand/id"   # it asks for root
for i in run --dry-run; do
  rm -f "$T/docker.oom"
  PATH="$T/hand:$PATH" TIDYHOME_STATE="$T/hand/state" bash "$H/tidy" "$i" >"$T/said" 2>&1
  is "memory: what \"tidy $i\" starts is stopped before any app" "$(cat "$T/docker.oom" 2>&1)" 1000
done
rm -r "$T/docker.silent" "${T:?}/hand"

# --- cut off in the middle, by a power loss or by "systemctl stop": never reads as a good night
steps="one two"; night tidy_run >/dev/null; was="$(of state) $(of freed) $(of since)"
is "before the cut: a good night" "$was $(line | grep -c 'went well')" "ok 4079 $base 1"
severed() { cp "$S/status.json" "$T/midway"; read -r _ _ _ p _ <"/proc/$BASHPID/stat"; kill -9 "$p"; }   # the shell of the night itself
steps="one severed two"
is "cut off: really cut off" "$(night tidy_run 2>/dev/null) $(called)" "137 one 0 "
is "cut off: not a good night" "$(of state) $(of moving) $([ "$(cut -d" " -f1 "$S/pid")" -gt 1 ] && echo pid)" "busy null pid"
sed -i "s/^{\"at\":[0-9]*/{\"at\":$EPOCHSECONDS/" "$S/status.json"; night eval 'last_night; echo "$night"' >/dev/null; cp "$T/midway" "$S/status.json"
is "cut off: so the screen is told that it is not known" "$(grep -o '"state":"[a-z]*"' "$T/said")" '"state":"unknown"'
is "cut off: what the earlier nights freed stays, and what this one did before the cut" "$(of freed) $(of since)" "5103 $base"
is "cut off: it was written before the first step" "$(cmp "$T/midway" "$S/status.json" 2>&1)" ""
is "cut off: said in words" "$(line)" "on, the last night (less than an hour ago) did not come to its end: it is still at work or was cut off"
steps="one two"
night tidy_run >/dev/null; is "the night after it: counts what the cut one did" "$(of state) $(of freed)" "ok 6627"
# Only the word "ok" is a good night. "night" is read first; the word of a version before 1.4.0 stands in status.json alone.
mv "$S/night" "$T/night"
is "a night of an older version: told all the same" "$(line)" "on, the last night (less than an hour ago) went well"
for i in busy down stale other; do
  want="on, but how the last night (less than an hour ago) went could not be told"; [ "$i" != down ] || want="on, no night yet"   # only the list spoke
  sed "s/\"state\":\"ok\"/\"state\":\"$i\"/" "$S/status.json" >"$T/word"; mv "$S/status.json" "$T/good"; mv "$T/word" "$S/status.json"
  is "the word $i: not called a good night" "$(line)" "$want"
  mv "$T/good" "$S/status.json"
done
cp "$S/status.json" "$T/good"; echo '{"at":' >"$S/status.json"
is "a status that cannot be read: said so" "$(line)" "on, but how the last night went could not be told"
mv "$T/good" "$S/status.json"; mv "$T/night" "$S/night"
mkdir "$S/status.json.new"
is "the status cannot be written: a failure" "$(night tidy_run)" 1
is "the status cannot be written: no step was called" "$(called)" ""
rmdir "$S/status.json.new"

# --- switched off, no module, already at work
echo TIDY=0 >"$H/settings.conf"
is "TIDY=0: ends well" "$(night tidy_run)" 0
is "TIDY=0: off, nothing called, Docker only asked for what an update has left" "$(of state) $(called)$(grep -v 'label=tidyhome.rehearsal$' "$T/docker.asked")" "off "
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
is "the lock is held: whoever starts a night by hand is told that it waits" "$(says 'is at work: waiting for it')" 1
flock "$T/lock" sleep 1 & sleep 0.5
is "the lock is let go in time: the night goes on" "$(night tidy_run) $(called)" "0 one 0 two 0 "
wait
night tidy_run >/dev/null; is "nobody holds the lock: nothing is said about waiting" "$(says waiting)" 0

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
told_days() { echo "$1" >"$H/settings.conf"; night write_status ok >/dev/null; rm "$H/settings.conf"; of days; }
is "the days of the trash are told to the screen" "$(told_days TRASH_DAYS=90) $(told_days TRASH_DAYS=0) $(told_days '# nothing')" "90 0 30"
is "TIDY=no: does nothing" "$(got 'TIDY=no')" "0 04:30 30 "
is "TRASH_SKIP in two lines, with blanks: both count" "$(got 'TRASH_SKIP=/media/a\n TRASH_SKIP =/media/b')" "1 04:30 30 /media/a,/media/b"
is "days with a blank before them: never, not the usual 30" "$(got 'TRASH_DAYS = 60')" "1 04:30 0 "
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
is "off: only the night service was spoken to" "$(grep -vcE '^(disable --now|stop|is-enabled)( tidyhome-(tidy|finish|verify|report)\.(timer|service))+$' "$T/systemctl.asked")" 0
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
# --- the clock ran ahead: a server that was off for long, or a clock that is wrong. Either way one night deletes nothing
steps="one two"
fresh; at 0; night tidy_run >/dev/null; at $((3 * DAY)); night tidy_run >/dev/null
is "three days without a night: goes on" "$(of state) $(called)" "ok one 0 two 0 "
at $((13 * DAY)); is "ten days ahead: no error" "$(night tidy_run)" 0
is "ten days ahead: unknown, and nothing called" "$(of state) $(called)" "unknown "
is "ten days ahead: said in words" "$(says 'Nothing was deleted: the clock of the server went far ahead')" 1
at $((13 * DAY + 600)); night tidy_run >/dev/null; is "a second try by hand right away: still nothing" "$(of state) $(called)" "unknown "
was="$(cat "$S"/*)"; at $((14 * DAY)); night tidy_dry >/dev/null
is "a dry run the day after: shows, and writes nothing" "$(called) $([ "$was" = "$(cat "$S"/*)" ] && echo same)" "one 1 two 1  same"
night tidy_run >/dev/null; is "the next night: goes on" "$(of state) $(called)" "ok one 0 two 0 "
at $((15 * DAY)); night tidy_run >/dev/null; is "and the one after it" "$(of state) $(called)" "ok one 0 two 0 "
at $((40 * DAY)); night tidy_run >/dev/null; at $((60 * DAY)); night tidy_run >/dev/null
is "ahead twice in a row: still nothing" "$(of state) $(called)" "unknown "
at $((16 * DAY)); night tidy_run >/dev/null; is "a clock that was ahead for a night is put right: goes on" "$(of state) $(called)" "ok one 0 two 0 "
# The very first clock was far ahead: the right one is behind it for years, and only the files that hold it can end that.
fresh; at $((400 * DAY)); night tidy_run >/dev/null; for i in 0 1 2; do at $((i * DAY)); night tidy_run >/dev/null; done
is "the first clock was far ahead: each night is left out, and the remedy is told" "$(of state) $(called) $(says 'delete the files clock, last and since in /etc/tidyhome/state\.$')" "unknown  1"
rm "$S"/{clock,last,since}; night tidy_run >/dev/null
is "the first clock was far ahead, the remedy: goes on, and the month before the trash starts anew" "$(of state) $(called) $(cat "$S/since")" "ok one 0 two 0  $((base + 2 * DAY))"
is "the first clock was far ahead, the remedy: what is freed counts from the new date too" "$(of since) $(of freed)" "$((base + 2 * DAY)) 1524"
mkdir "$S/clock.new"; is "the clock cannot be written down: a failure, and nothing called" "$(night tidy_run)$(called)" 1; rmdir "$S/clock.new"
}

group_images() {
# --- the cleaners themselves
is "what a night does, and in which order" "$( . "$H/tidy"; echo "${STEPS[*]}")" "clean_images clean_builds clean_logs clean_trash clean_copies clean_fetched"
need_jq "images" || return 0

steps=clean_images; stock; all="$(left)" rest="1 2 3 4 8 9 11 12 13 14 16 17 18"
runs 0 3 6; is "images: six days nobody's: all of them stay" "$(of state) $(left)" "ok $all"
runs 7; is "images: seven days: nobody's go, everything else stays" "$(of state) $(left)" "ok $rest"
is "images: four of them, and what they took" "$(of freed) $(says '1.0 kB  image')" "4000 4"
is "images: never by force" "$(grep -c '^rmi' "$T/docker.asked") $(grep '^rmi' "$T/docker.asked" | grep -cE -- ' (-f|--force)')" "4 0"
is "images: Docker is told nothing else that deletes" "$(grep -vcE '^(ps|network ls|image ls|image inspect|container inspect|rmi) ' "$T/docker.asked")" 0
stock; runs 0 3; cp "$D/container.json" "$T/c.old"; jq --arg i "$(id 5)" '.[0].Image = $i' "$T/c.old" >"$D/container.json"
runs 5; mv "$T/c.old" "$D/container.json"; runs 7 10 13; is "images: needed again for a night: the seven days begin anew" "$(left | grep -cw 5)" 1
runs 14; is "images: and run out" "$(left | grep -cw 5)" 0
stock; runs 0 3 6; at $((7 * DAY)); was="$(cat "$S"/*)"; night tidy_dry >/dev/null
is "images: a dry run shows the four and touches nothing" "$(says '1.0 kB  image') $(left) $([ "$was" = "$(cat "$S"/*)" ] && echo same)" "4 $all same"
stock; for i in 0 3 6 9; do at $((i * DAY)); night tidy_dry >/dev/null; done
is "images: dry runs are not remembered as nights" "$(says '  image') $(ls "$S" 2>/dev/null)" "0 "
stock; runs 0 3 23; is "images: the clock ran ahead: unknown, all stay" "$(of state) $(left)" "unknown $all"
runs 24 25 27; is "images: the jump does not count as days" "$(of state) $(left)" "ok $all"
runs 28; is "images: seven days without the jump" "$(left)" "$rest"
stock; runs 0; printf 'x\n1\t%s\n\t%s\n' "$(id 5)" "$(id 5)" >"$S/seen-images"; runs 1 4 7
is "images: marks that cannot be right do not make an image old" "$(left)" "$all"
stock; runs 0; printf '99999999999\t%s\n' "$(id 5)" >"$S/seen-images"; runs 1 4 7 8
is "images: a mark from the future does not keep an image forever" "$(left)" "$rest"
stock; runs 0 3 23 24; rm "$S/clock"; : >"$D/image.fails"; runs 25; rm "$D/image.fails"; runs 26
is "images: marks from before a jump are worth nothing when the jump is forgotten" "$(of state) $(left)" "ok $all"
runs 29 32 33; is "images: seven days later they go" "$(left)" "$rest"
stock; cp -r "$R/var/lib/casaos/apps" "$T/apps"; runs 0 3 6; rm -r "${T:?}/root/var/lib/casaos/apps"; runs 7
is "images: the folder of the apps is missing: all stay, and that ends no night" "$(of state) $(left)" "ok $all"
is "images: and why is kept, for root only" "$(cat "$S/left-alone") $(stat -c %a "$S/left-alone")" "images	Old images are left alone: the folder of the apps, /var/lib/casaos/apps, could not be checked 600"
mkdir -p "$R/var/lib/casaos"; cp -r "$T/apps" "$R/var/lib/casaos/apps"; runs 8 11 14
is "images: the folder is back: what was seen before proves nothing, the seven days begin anew" "$(of state) $(left) $(ls "$S/left-alone" 2>/dev/null)" "ok $all "
runs 15; is "images: and run out after a week that could be judged" "$(left)" "$rest"
stock; runs 0 3 6; rm -r "${T:?}/root/var/lib/casaos/apps"; at $((7 * DAY)); was="$(cat "$S"/*)"; night tidy_dry >/dev/null
is "images: a dry run without the folder: says why, shows none, writes nothing" "$(says 'images are left alone: the folder of the apps, /var/lib/casaos/apps, could not be checked') $(says '  image') $([ "$was" = "$(cat "$S"/*)" ] && echo same) $(ls "$S/left-alone" 2>/dev/null)" "1 0 same "
stock; rm -r "${T:?}/root/var/lib/casaos/apps"; : >"$D/image.fails"; runs 0
is "images: no folder, and Docker does not tell its images: unknown" "$(of state) $(ls "$S/left-alone" 2>/dev/null)" "unknown "
stock; runs 0 3 6; : >"$D/image.fails"; runs 7; is "images: Docker does not tell its images: unknown" "$(of state) $(left)" "unknown $all"
stock; runs 0 3 6; : >"$D/half"; runs 7; is "images: Docker tells less than it was asked for: unknown, all stay" "$(of state) $(left)" "unknown $all"
stock; runs 0 3 6; jq --argjson new "$(image 19 "two/tags:1 two/tags:latest" "two/tags" 2026-06-01T00:00:00Z)" --arg i "$(id 10)" \
  'map(if .Id == $i then .RepoTags = [] else . end) + [$new]' "$D/image.json" >"$D/moved"; runs 7
is "images: names that went over to a new image: it stays, and so does the old one until the next night" "$(of state) $(left | grep -ow -e 10 -e 19 | xargs) $(ls "$D/moved" 2>/dev/null)" "ok 10 19 "
stock; runs 0 3 6; echo '[{"Id":' >"$D/container.json"; runs 7; is "images: an answer that cannot be read: unknown, all stay" "$(of state) $(left)" "unknown $all"
stock; runs 0 3 6; : >"$D/gone"; runs 7; is "images: something went away in between: asked once more" "$(of state) $(left)" "ok $rest"
stock; rm "${T:?}"/root/var/lib/casaos/apps/*/*; runs 0 3 6
container 1 1 stopped/x:1 '{"Config": {"Image": "stopped/x:1", "Labels": {"com.docker.compose.project.working_dir": "/var/lib/casaos/apps/a"}}}' | jq -s . >"$D/container.json"
runs 7; is "images: apps run but their files are not there: all stay, and it is said" "$(of state) $(left) $(says 'images are left alone: the folder of the apps, /var/lib/casaos/apps, could not be checked')" "ok $all 1"
stock; printf 'services:\n  e:\n    image: ${WHAT}\n' | app e; runs 0 3 6 7
is "images: an app that does not tell its image: all stay, and it is said" "$(of state) $(left) $(says 'images are left alone: an app names its image only by a variable')" "ok $all 1"
stock; runs 0 3 6; printf 'services:\n  e:\n    image: ${WHAT}\n' | app e; runs 7; rm -r "$R/var/lib/casaos/apps/e"; runs 8 11 14
is "images: it tells its image again: the seven days begin anew" "$(left)" "$all"
runs 15; is "images: and run out too" "$(left)" "$rest"
stock; rm "$R/var/lib/casaos/apps/a/docker-compose.yml"; mkdir "$R/var/lib/casaos/apps/a/docker-compose.yml"; runs 0 3 6 7
is "images: a compose file that cannot be read: all stay, and it is said" "$(of state) $(left) $(says 'images are left alone: the folder of the apps, /var/lib/casaos/apps, could not be checked')" "ok $all 1"
}

group_builds() {
need_jq "the build cache" || return 0
# --- the build cache
steps=clean_builds; docks; echo 1.5MB >"$D/cache"; at 0
night tidy_run >/dev/null; is "build cache: older than seven days, and what it took" "$(of freed) $(grep '^builder' "$T/docker.asked")" "1500000 builder prune -af --filter until=168h"
is "build cache: nothing else is asked for" "$(grep -vcE '^(ps -q|builder prune .*|.* label=tidyhome.rehearsal)$' "$T/docker.asked")" 0
runs 3 23 24; is "build cache: the clock ran ahead by 21 days: only what is older by as much" "$(grep '^builder' "$T/docker.asked")" "builder prune -af --filter until=672h"
runs 27 30; is "build cache: seven days later: seven days again" "$(runs 31; grep '^builder' "$T/docker.asked")" "builder prune -af --filter until=168h"
docks; at 0; night tidy_run >/dev/null; is "build cache: none: no line" "$(of state) $(says 'build')" "ok 0"
: >"$D/builder.fails"; night tidy_run >/dev/null; is "build cache: Docker refuses: unknown" "$(of state)" unknown
# The folder for the programs of Docker: one for the whole night, for root only, and never left behind.
ours() { find "$T" -maxdepth 1 -name 'lock-*' | wc -l; }
rm -f "$T/buildx.asked" "$T/docker.env"
docks; echo 5MB >"$D/cache"; at 0; night tidy_run >/dev/null
is "build cache: the plugin of Docker gets a folder of its own, beside the lock" "$(of state) $(of freed) $(cat "$T/buildx.asked" 2>&1)" "ok 5000000 700 $T/lock-apps/docker/buildx"
is "build cache: it is gone afterwards" "$(wc -l <"$T/buildx.asked") $(ours)" "1 0"
is "build cache: all other calls of Docker in the night have the same one" "$(wc -l <"$T/buildx.asked") $(sort -u "$T/docker.env")" "1 $T/lock-apps/docker/buildx$T/lock-apps/docker"
rm "$T/docker.env"; night tidy_dry >/dev/null; is "build cache: a dry run makes none" "$(sort -u "$T/docker.env") $(ours)" " 0"
: >"$D/builder.late"; rm -f "$T/buildx.asked"; night tidy_run >/dev/null
is "build cache: the plugin fails: unknown, and the folder is gone too" "$(of state) $(wc -l <"$T/buildx.asked") $(ours)" "unknown 1 0"
is "build cache: the plugin fails without a word: nothing is said for it" "$(cat "$S/why")" "the build cache could not be cleaned, the rest went on without it"
# What Docker says itself may name a folder, and people paste "check" into public issues: it goes to the journal and nowhere else.
is "build cache: and nothing in the journal" "$(says 'Docker said')" 0
quoted() { grep '^Docker said: ' "$T/said"; }
only_there() { echo "$(cat "$S/why") $(grep -rlE 'Docker said|room|/DATA' "$S" | wc -l)"; }
plain="the build cache could not be cleaned, the rest went on without it 0"
printf '\n\033[31mERROR:\tno "room" \303\251 in /DATA\r\nthe second line\n' >"$D/builder.late"; night tidy_run >/dev/null
is "build cache: the plugin says why it fails: the journal has its first line" "$(quoted)" 'Docker said: [31mERROR: no "room" in /DATA'
is "build cache: and what is kept for the screen and \"check\" has nothing of it" "$(only_there)" "$plain"
printf 'WARNING: an old setting\nERROR: no room\n' >"$D/builder.late"; night tidy_run >/dev/null
is "build cache: a warning comes before the error: the error is told" "$(quoted)" "Docker said: ERROR: no room"
echo "WARNING: an old setting" >"$D/builder.late"; night tidy_run >/dev/null
is "build cache: there is only a warning: it is told" "$(quoted)" "Docker said: WARNING: an old setting"
printf '%0200d\n' 0 >"$D/builder.late"; night tidy_run >/dev/null
is "build cache: a long line of Docker is cut" "$(quoted)" "Docker said: $(printf '%0120d' 0)"
rm "$D/builder.late"; : >"$D/builder.hangs"; rm -f "$T/buildx.asked"
printf '#!/bin/bash\n[ "$1" != 600 ] || { shift; set -- 1 "$@"; }\nexec %s "$@"\n' "$(PATH=/usr/bin:/bin type -P timeout)" >"$T/bin/timeout"; chmod +x "$T/bin/timeout"
night tidy_run >/dev/null; rm "$T/bin/timeout"
is "build cache: the plugin hangs: unknown, and the folder is gone too" "$(of state) $(wc -l <"$T/buildx.asked") $(ours)" "unknown 1 0"
is "build cache: cut off in the middle, part of it may be gone: the words are true then too" "$(cat "$S/why")" "the build cache could not be cleaned, the rest went on without it"
# As systemd stops a service: every process of the night gets the signal, and what is left of it a second one, here in the middle of the "rm".
rm "$T/buildx.asked"; printf '#!/bin/bash\n: >>"%s"; sleep 1\nexec %s "$@"\n' "$T/rm.asked" "$(PATH=/usr/bin:/bin type -P rm)" >"$T/bin/rm"; chmod +x "$T/bin/rm"
setsid bash -c '. "$1/tidy"; STEPS=(clean_builds); tidy_settings; tidy_run' _ "$H" >/dev/null 2>&1 & pid=$!
for _ in {1..100}; do [ ! -s "$T/buildx.asked" ] || break; sleep 0.1; done
was="$(ours)"; pkill -TERM -s "$pid"; wait "$pid" 2>/dev/null
for _ in {1..50}; do [ ! -e "$T/rm.asked" ] || break; sleep 0.1; done
pkill -TERM -s "$pid"; /bin/rm "$T/bin/rm"
for _ in {1..50}; do [ "$(ours)" != 0 ] || break; sleep 0.1; done
is "build cache: the night is stopped while the plugin works: the folder is gone too" "$was $(ours)" "1 0"
rm "$D/builder.hangs"; : >"$T/lock-apps"; printf '#!/bin/bash\n[[ "$*" != *lock-apps* ]] || exit 1\nexec /bin/rm "$@"\n' >"$T/bin/rm"; chmod +x "$T/bin/rm"; hash -r
night tidy_run >/dev/null; /bin/rm "$T/bin/rm" "$T/lock-apps"; hash -r
is "build cache: the folder cannot be made: unknown, and Docker is not asked to delete" "$(of state) $(of freed) $(grep -c '^builder' "$T/docker.asked")" "unknown 5000000 0"
night tidy_run >/dev/null; is "build cache: and the night after it works by itself" "$(of state) $(of freed)" "ok 10000000"
jq -n --arg o "$(ago 8)" --arg n "$(ago 6)" '[{Size: "2MB", InUse: "false", CreatedAt: $o, LastUsedAt: $o}, {Size: "4MB", InUse: "false", CreatedAt: $o, LastUsedAt: $n},
  {Size: "8MB", InUse: "true", CreatedAt: $o, LastUsedAt: $o}]' >"$D/df.json"
night tidy_dry >/dev/null; is "build cache: a dry run counts the old and unused, deletes nothing" "$(says '2.0 MB  build cache') $(grep -c '^builder' "$T/docker.asked")" "1 0"
}

group_logs() {
need_jq "logs" || return 0
# --- logs
steps=clean_logs
logs; log 1 99000000; log 2 101000000; log 3 101000000 local; listed; at 0
night tidy_dry >/dev/null; is "logs: a dry run shows one, changes none" "$(says '  log  c2') $(logged) $(ls "$S" 2>/dev/null)" "1 99000000 101000000 101000000 "
dry="$(cat "$T/said")"
night tidy_run >/dev/null; is "logs: only the one over 100 MB is emptied" "$(of state) $(logged)" "ok 99000000 0 101000000"
is "logs: its last 10 MB are kept, packed, for root only" "$(stat -c '%a %u' "$S/log-c2.gz") $(gzip -dc "$S/log-c2.gz" | wc -c) $(gzip -dc "$S/log-c2.gz" | tail -c 8)" "600 0 10000000 the end"
is "logs: what was freed: the log without what its copy takes" "$(of freed)" $((101000000 - $(stat -c %s "$S/log-c2.gz" || echo 0)))
is "logs: a dry run told the same" "$(grep '  log  ' <<<"$dry")" "$(grep '  log  ' "$T/said")"
logs; log 2 101000000; noise 2; listed; end="$(tail -c 10000000 "$T"/logs/*/* | sha256sum)"; night tidy_run >/dev/null
is "logs: the copy is the end of the log to the byte, and nothing else is written" "$(gzip -dc "$S/log-c2.gz" | sha256sum) $(logged) $(cd "$S" && ls -d log-*)" "$end 0 log-c2.gz"
logs; log 2 101000000; listed; f="$(ls "$T"/logs/*/*)"; mv "$f" "$T/elsewhere"; ln -s "$T/elsewhere" "$f"; night tidy_run >/dev/null
is "logs: a link in its place is left alone" "$(stat -c %s "$T/elsewhere")" 101000000
logs; log 2 101000000; listed; jq --arg f "$T/elsewhere" '.[0].LogPath = $f' "$D/container.json" >"$T/c"; mv "$T/c" "$D/container.json"; night tidy_run >/dev/null
is "logs: a file that is not a log of Docker is left alone" "$(stat -c %s "$T/elsewhere")" 101000000

# A copy of 10 MB must not fill the disk the settings lie on: there must be room for it, and 50 MB must stay free after it.
# What df says to this: the file $T/df, run in its place. Without it df is the real one, or that of BusyBox.
cat >"$T/bin/df" <<X
#!/bin/bash
echo "\$*" >>"$T/df.asked"
if [ -e "$T/df" ]; then . "$T/df"; else exec \$(cat "$T/df.real") "\$@"; fi
X
chmod +x "$T/bin/df"; real="$(PATH=/usr/bin:/bin type -P df)"
room() { printf 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"; echo "/dev/a disk 99999999 88888888 %s 90%% /etc/a place"\n' "$1" >"$T/df"; }
pair() { logs; log 2 101000000; log 4 102000000; listed; sha="$(sha256sum "$T"/logs/*/*)"; }
same() { [ "$sha" != "$(sha256sum "$T"/logs/*/*)" ] || echo same; }
few="Large container logs are left alone: there is not enough free room in /etc/tidyhome/state to keep their last 10 MB"
one="At least one large container log is left alone"   # said when others were emptied, or when it is not known yet
fewer="$one: there is not enough free room in /etc/tidyhome/state to keep its last 10 MB"
unread="Large container logs are left alone: how much room is free in /etc/tidyhome/state could not be read"
for i in "$real" "busybox df"; do
  echo "$i" >"$T/df.real"; pair; night tidy_dry >/dev/null; night tidy_run >/dev/null
  is "logs ($i): the real one tells of enough room: both are emptied" "$(of state) $(logged) $(packed)" "ok 0 0 log-c2.gz 10000000 log-c4.gz 10000000"
done
is "logs: df is asked in the one form that both know, about the folder that is there" "$(sort -u "$T/df.asked")" "-P -k ${S%/*}
-P -k $S"
steps="clean_logs clean_builds"; : >"$T/enabled"; : >"$T/units/tidyhome-tidy.timer"
pair; echo 5MB >"$D/cache"; room 58594; night tidy_run >/dev/null
is "logs: just enough room: emptied" "$(of state) $(logged) $(line)" "ok 0 0 on, the last night (less than an hour ago) went well"
refused() { # WHAT SENTENCE
  local was dry
  pair; echo 5MB >"$D/cache"; night tidy_dry >/dev/null; dry="$(says '  log  ') $(says "^$2\.\$") $(ls "$S" 2>/dev/null)"
  is "logs, $1: a dry run shows none, says why and writes nothing" "$dry" "0 1 "
  is "logs, $1: the night ends without an error" "$(night tidy_run)" 0
  is "logs, $1: they stay to the byte, no copy is there" "$(same) $(find "$S" -name 'log-*' -o -name '*.new')" "same "
  is "logs, $1: the rest of the night is done" "$(of state) $(says 'build cache') $(of freed)" "ok 1 5000000"
  is "logs, $1: the reason is told once, without names" "$(cat "$S/left-alone")|$(line)" "logs	$2|on, the last night (less than an hour ago) went well.
$2"
  echo old | gzip >"$S/log-c4.gz"; was="$(sha256sum "$S/log-c4.gz")"; night tidy_run >/dev/null
  is "logs, $1: the copy of an earlier night stays" "$(same) $([ "$was" = "$(sha256sum "$S/log-c4.gz")" ] && echo same)" "same same"
}
room 58593; refused "1 KB too little" "$few"
room 0; refused "a full disk" "$few"
room -5; refused "less than nothing" "$unread"
room -; refused "no number" "$unread"
echo 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' >"$T/df"; refused "no line" "$unread"
: >"$T/df"; refused "no answer" "$unread"
room 9999999; echo 'exit 1' >>"$T/df"; refused "df fails" "$unread"
# Before a log there must be room for a copy that cannot be packed at all. After it only what the copy really takes is gone.
cat >"$T/df" <<X
echo "Filesystem 1024-blocks Used Available Capacity Mounted on"
echo "/dev/a 9 9 \$((60000 - \$(cat "$S"/log-*.gz 2>/dev/null | wc -c) / 1024)) 9% /"
X
noisy() { pair; noise 2; noise 4; }
noisy; night tidy_dry >/dev/null; is "logs, room for one: a dry run shows one and says why not the other" "$(says '  log  ') $(says '  log  c2$') $(says "^$fewer\.\$") $(says 'left alone')" "1 1 1 1"
night tidy_run >/dev/null; is "logs, room for one: and so it goes" "$(of state) $(logged) $(cut -f2 "$S/left-alone")" "ok 0 112000000 $fewer"
# And df that answers once: the first log is emptied, about the second nothing is known.
cat >"$T/df" <<X
[ ! -e "$T/df.once" ] || exit 1
: >"$T/df.once"; echo "Filesystem 1024-blocks Used Available Capacity Mounted on"; echo "/dev/a 9 9 9999999 9% /"
X
pair; rm -f "$T/df.once"; night tidy_run >/dev/null
is "logs, one is emptied, then the room is not known: not told of all" "$(of state) $(logged) $(cut -f2 "$S/left-alone")" "ok 0 102000000 $one: how much room is free in /etc/tidyhome/state could not be read"
cat >"$T/df" <<X
echo "Filesystem 1024-blocks Used Available Capacity Mounted on"
echo "/dev/a 9 9 \$((60000 - \$(cat "$S"/log-*.gz 2>/dev/null | wc -c) / 1024)) 9% /"
X
pair; night tidy_dry >/dev/null; is "logs, room for one, but the copies are small: a dry run shows both" "$(says '  log  ') $(says "^$few\.\$")" "2 0"
night tidy_run >/dev/null; is "logs, room for one, but the copies are small: and so it goes" "$(of state) $(logged) $(cat "$S/left-alone" 2>/dev/null)" "ok 0 0 "
noisy; mkdir "$S"; tail -c 10000000 "$T"/logs/*2/* | gzip >"$S/log-c2.gz"; room 58594
night tidy_dry >/dev/null; is "logs: a copy that replaces the one of an earlier night takes no more room" "$(says '  log  ') $(says "^$few\.\$")" "2 0"
rm "$T/df" "$T/bin/df"

# A log is emptied only after its copy was read back and lies on the disk. The file $T/gzip, $T/tail and so on runs in place of the real one.
# In what order they were called: $T/order.
lost="$one: a packed copy of its last 10 MB could not be made"
for i in gzip tail sync mv truncate; do
  type -P "$i" >"$T/$i.real"
  printf '#!/bin/bash\necho "%s $*" >>"%s"; real="$(cat "%s")"\nif [ -e "%s" ]; then . "%s"; else exec $real "$@"; fi\n' "$i" "$T/order" "$T/$i.real" "$T/$i" "$T/$i" >"$T/bin/$i"; chmod +x "$T/bin/$i"
done; hash -r
real="$(cat "$T/gzip.real")"; echo "busybox gzip" >"$T/gzip.real"; pair; night tidy_run >/dev/null
is "logs: gzip of BusyBox does it too" "$(of state) $(logged) $(packed)" "ok 0 0 log-c2.gz 10000000 log-c4.gz 10000000"
echo "$real" >"$T/gzip.real"
for i in "$(cat "$T/sync.real")" "busybox sync"; do   # a power cut may come at any moment: first the data, then the name, then the log
  echo "$i" >"$T/sync.real"; logs; log 2 101000000; listed; rm "$T/order"; night tidy_run >/dev/null
  is "logs ($i): the copy and its name are on the disk before the log is emptied" "$(of state) $(grep -E 'log-c2|json.log' "$T/order" | grep -vE '^(tail|gzip) ')" "ok sync $S/log-c2.gz.new
mv -f $S/log-c2.gz.new $S/log-c2.gz
sync $S/log-c2.gz $S $H
truncate -s 0 $(ls "$T"/logs/*/*)"
done
unproved() { # WHAT [A STEP BEFORE IT]: neither the logs nor the copy of an earlier night may change
  local was; pair; echo 5MB >"$D/cache"; mkdir "$S"; echo old | "$real" >"$S/log-c2.gz"; was="$(sha256sum "$S/log-c2.gz")"
  steps="${2:-} clean_logs clean_builds"
  is "logs, $1: the night ends without an error" "$(night tidy_run)" 0
  steps="clean_logs clean_builds"
  is "logs, $1: they stay to the byte" "$(same)" same
  is "logs, $1: the copy of an earlier night stays, nothing half done does" "$([ "$was" = "$(sha256sum "$S/log-c2.gz")" ] && echo same) $(cd "$S" && ls -d log-*)" "same log-c2.gz"
  is "logs, $1: the rest of the night is done, the reason is told" "$(of state) $(of freed) $(cat "$S/left-alone")|$(line)" "ok 5000000 logs	$lost|on, the last night (less than an hour ago) went well.
$lost"
}
unlisted() { pair; night tidy_dry >/dev/null; is "logs, $1: a dry run shows none and says why" "$(same) $(says '  log  ') $(says "^$lost\.\$") $(ls "$S" 2>/dev/null)" "same 0 1 "; }
echo 'exit 1' >"$T/gzip"; unproved "gzip fails"; unlisted "gzip fails"
echo 'case "$*" in -c) $real "$@" | head -c 3000; exit 1 ;; esac; exec $real "$@"' >"$T/gzip"; unproved "gzip breaks off"; unlisted "gzip breaks off"
echo 'case "$*" in -c) $real "$@" | head -c 3000; exit 0 ;; esac; exec $real "$@"' >"$T/gzip"; unproved "the copy is cut short and nobody says so"
echo 'case "$*" in -c) head -c 9999999 | $real "$@"; exit ;; esac; exec $real "$@"' >"$T/gzip"; unproved "a sound copy that lacks a byte"
echo 'case "$*" in -t) exit 1 ;; esac; exec $real "$@"' >"$T/gzip"; unproved "the copy does not pass its test"
rm "$T/gzip"
echo 'exit 1' >"$T/sync"; unproved "the copy does not get to the disk"
echo '[ $# = 1 ] || exit 1' >"$T/sync"; pair; night tidy_run >/dev/null; rm "$T/sync"
is "logs, the name of the copy does not get to the disk: they stay to the byte" "$(same) $(of state) $(packed) $(cat "$S/left-alone")" "same ok log-c2.gz 10000000 log-c4.gz 10000000 logs	$lost"
echo '$real "$@"; exit 1' >"$T/tail"; unproved "the log could not be read to its end"; unlisted "the log could not be read to its end"; rm "$T/tail"
full_disk() { ln -s /dev/full "$S/log-c2.gz.new"; ln -s /dev/full "$S/log-c4.gz.new"; }; unproved "the disk is full" full_disk
mkdir "$T/without"; cp -s /usr/bin/* "$T/without/"; was="$PATH"
for i in gzip sync; do
  rm "$T/without/$i"; mv "$T/bin/$i" "$T/kept"; PATH="$T/bin:$T/without"
  is "without $i: it is really gone" "$(type -P "$i")" ""
  unproved "no $i"; unlisted "no $i"; PATH="$was"; mv "$T/kept" "$T/bin/$i"; cp -s "/usr/bin/$i" "$T/without/"
done
# What is wrong with one log is not wrong with the next: else the same one would keep all the others from being emptied, every night.
others() { # WHAT: c2 stays, c4 goes
  local two; two="$(sha256sum "$T"/logs/*2/*)"; night tidy_run >/dev/null
  is "logs, $1: it stays, the next one is emptied, the reason is told once" "$([ "$two" = "$(sha256sum "$T"/logs/*2/*)" ] && echo same) $(of state) $(logged) $(says "^$lost\.\$") $(cat "$S/left-alone")" "same ok 101000000 0 1 logs	$lost"
}
pair; mkdir -p "$S/log-c2.gz.new"; others "a folder where the copy of one goes"
echo 'case "$*" in *2-json.log) head -c 5000000 /dev/zero; exit 1 ;; esac; exec $real "$@"' >"$T/tail"
pair; night tidy_dry >/dev/null
is "logs, one cannot be read: a dry run shows only the next one, and says why" "$(same) $(says '  log  ') $(says '  log  c4$') $(says "^$lost\.\$")" "same 1 1 1"
others "one cannot be read"
echo 'case "$*" in *json.log) exit 1 ;; esac; exec $real "$@"' >"$T/tail"; pair; night tidy_run >/dev/null
is "logs, none can be read: the reason is told once" "$(same) $(says "^$lost\.\$") $(grep -c . "$S/left-alone")" "same 1 1"
echo 'case "$*" in *2-json.log) exit 1 ;; esac; exec $real "$@"' >"$T/tail"; pair; mkdir -p "$S/left-alone.new"; night tidy_run >/dev/null
is "logs, one cannot be read and the reason cannot be written down: unknown, nothing more is emptied" "$(same) $(of state) $(says 'build cache')" "same unknown 0"
rm -r "$T/without" "$T/tail"; for i in gzip tail sync mv truncate; do rm "$T/bin/$i"; done; hash -r
rm "$T/enabled" "$T/units"/*; steps=clean_logs
}

# Every check of the network trash, once with each find.
trash_with() {
trash_setup
export FIND="$1"; n="${FIND##*/}"
$FIND "$T/bin" -name none >/dev/null 2>&1 || { echo "skip  the trash with $FIND: not here"; return 0; }
  place; disk b '/media/My\040Films' btrfs; disk c /media/Skipped ext4; disk d /media/ReadOnly ext4 ro,relatime; disk e /media/Linked ext4; disk z /media/Asleep ext4
  disk f /mnt/Other ext4; disk g /media/Through ext4
  printf '%s rw 0 0\n' "/dev/tidya1 /media ext4" "/dev/tidya1 /media/Again ext4" "cloud: /media/Cloud fuse.rclone" >>"$T/proc/mounts"
  ln -s ../DATA "$R/media/ZimaOS-HD"
  for i in "/DATA/.trash/smb/s/-rf" "/DATA/.trash/smb/s/two words" $'/DATA/.trash/smb/s/two\nlines' "/DATA/.trash/smb/Общая/Отпуск.jpg" '/media/My Films/.trash/smb/f/$(touch x);*'; do file 31 "$i"; done
  for i in rf two words lines; do file 29 "/DATA/.trash/smb/s/$i"; done; file 29 "/DATA/.trash/smb/Общая/Отпуск2.jpg"
  for i in /DATA/AppData/app/db /DATA/Documents/a /DATA/.trash/files/a /DATA/.trash/a /DATA/smb/a /DATA/docker/volumes/v/_data/a \
    /media/Skipped/.trash/smb/s/a /media/ReadOnly/.trash/smb/s/a /media/Linked/target/a /media/Asleep/.trash/smb/s/a /media/Again/.trash/smb/s/a \
    /media/Cloud/.trash/smb/s/a /media/Unmounted/.trash/smb/s/a /.trash/smb/a /mnt/Other/.trash/smb/s/a /media/Through/kept/smb/s/a; do file 400 "$i"; done
  mkdir "$R/media/Linked/.trash"; ln -s ../target "$R/media/Linked/.trash/smb"; ln -s kept "$R/media/Through/.trash"
  ln -s ../../../AppData "$R/DATA/.trash/smb/s/AppData"; touch -h -d "400 days ago" "$R/DATA/.trash/smb/s/AppData"
  echo 'TRASH_SKIP= , /media/Skipped/' >"$H/settings.conf"
  tree >"$T/before"; nights 0 27; at $((29 * DAY)); night tidy_run >/dev/null
  is "trash ($n): 31 days in it, 29 since the first night: all stay" "$(of state) $(gone)" "ok "
  at $((30 * DAY)); was="$(cat "$S"/*)"; night tidy_dry >/dev/null
  is "trash ($n): a dry run shows two disks and touches nothing" "$(says ' B  trash  /') $(gone)$([ "$was" = "$(cat "$S"/*)" ] && echo same)" "2 same"
  night tidy_run >/dev/null
  is "trash ($n): 30 days since the first night: exactly the old files go" "$(of state) $(gone)" \
    'ok ./DATA/.trash/smb/s/-rf ./DATA/.trash/smb/s/two?lines ./DATA/.trash/smb/s/two words ./DATA/.trash/smb/Общая/Отпуск.jpg ./media/My Films/.trash/smb/f/$(touch x);*'
  is "trash ($n): what was freed, and no name of a file" "$(of freed) $(says 'trash  /DATA (4 files)') $(says 'trash  /media/My Films (1 file)') $(grep -c Отпуск "$T/said")" "500 1 1 0"
  is "trash ($n): a sleeping disk is not touched, clouds are not looked at" "$(grep -cE 'Asleep|Cloud|Skipped|ReadOnly|Linked|Again|Other|Through' "$T/find.asked")" 0
  # Empty folders go; the trash itself stays.
  "$real" "$R/media/My Films/.trash" -type d -exec touch -d "2 hours ago" {} +
  mkdir "$R/DATA/.trash/smb/new"; tree >"$T/before"; at $((31 * DAY)); night tidy_run >/dev/null
  is "trash ($n): an empty folder goes, one made just now stays" "$(of state) $(gone)" "ok ./media/My Films/.trash/smb/f"
  "$real" "$R/media/My Films/.trash" -type d -exec touch -d "2 hours ago" {} +
  tree >"$T/before"; at $((32 * DAY)); night tidy_run >/dev/null; is "trash ($n): .trash/smb stays when it is empty" "$(of state) $(gone)" "ok "

  is "trash ($n): every search stays on its disk" "$(($(everywhere /) - $(everywhere)))" 0

  # Empty folders are named as files are: by disk and number, before they go and when they went. They weigh nothing.
  hollow() { mkdir -p "$R$1"; touch -d "2 hours ago" "$R$1"; }
  place; disk c /media/None ext4; file 31 /DATA/.trash/smb/s/a; file 1 /media/None/.trash/smb/s/a
  for i in one "tw o" $'thr\nee'; do hollow "/DATA/.trash/smb/$i"; done; nights 0 15
  disk b /media/New ext4; hollow /media/New/.trash/smb/one; tree >"$T/before"; nights 18 27
  at $((29 * DAY)); night tidy_dry >/dev/null; is "trash ($n): empty folders before the month is over: not named by a dry run" "$(says 'empty folder') $(gone)" "0 "
  night tidy_run >/dev/null; is "trash ($n): empty folders before the month is over: not by a night either, and all stay" "$(of state) $(says 'empty folder') $(gone)" "ok 0 "
  at $((30 * DAY)); was="$(cat "$S"/*)"; night tidy_dry >/dev/null
  is "trash ($n): empty folders: a dry run names their number and adds no bytes" "$(says '  0 B  trash  /DATA (3 empty folders)$') $(says '^Together: 100 B\.')" "1 1"
  is "trash ($n): empty folders: a dry run leaves them" "$(gone)$([ "$was" = "$(cat "$S"/*)" ] && echo same)" same
  is "trash ($n): empty folders: no line for a disk that has none or still waits" "$(says 'empty folder')" 1
  night tidy_run >/dev/null
  is "trash ($n): empty folders: the night names what the dry run named" "$(of state) $(says '  0 B  trash  /DATA (3 empty folders)$') $(says 'empty folder') $(gone)" \
    "ok 1 1 ./DATA/.trash/smb/one ./DATA/.trash/smb/s/a ./DATA/.trash/smb/thr?ee ./DATA/.trash/smb/tw o"
  is "trash ($n): empty folders: only the file counts as freed" "$(of freed) $(says '^Done: 100 B freed')" "100 1"
  hollow /DATA/.trash/smb/one; at $((31 * DAY)); night tidy_run >/dev/null
  is "trash ($n): a night with one empty folder and nothing else: freed stays as it was" "$(of state) $(says '(1 empty folder)$') $(says '^Done: 0 B freed') $(of freed)" "ok 1 1 100"
  # Somebody puts a file into one of them right before they go: that one stays and is not counted.
  hollow /DATA/.trash/smb/hollow1; hollow /DATA/.trash/smb/hollow2
  echo "[[ \"\$3 \$4\" = *./hollow* ]] || exec \"\$STAT\" \"\$@\"; : >'$R/DATA/.trash/smb/hollow2/late'" >"$T/batch"; at $((32 * DAY)); night tidy_run >/dev/null
  is "trash ($n): empty folders: only those that are gone are counted" \
    "$(of state) $(says '/DATA (1 empty folder)$') $(says 'empty folder') $(cd "$R/DATA/.trash/smb" && ls -d hollow* hollow2/late | xargs) $(ls "$T/batch" 2>/dev/null)" "unknown 1 1 hollow2 hollow2/late "
  is "trash ($n): empty folders: one is still there: the night says that, and not that it could not look" \
    "$(says '^Not all folders left empty in the trash on /DATA could be deleted\.$') $(cat "$S/why")" "1 it stopped at the network trash, something could not be deleted there"

  # Folders with odd names too.
  place; for i in $'/two\nlines' "/[0]] \$(touch x)" "/'\"\\*" /-rf/@; do file 400 "/DATA/.trash/smb/s$i/a b"; done; nights 0 30
  is "trash ($n): odd names of folders" "$(of state) $(of freed) $("$real" "$R/DATA/.trash" -type f | wc -l)" "ok 400 0"

  # A disk that came later has a month of its own.
  place; file 31 /DATA/.trash/smb/s/a; nights 0 15; disk b /media/New xfs; file 400 /media/New/.trash/smb/s/a; tree >"$T/before"
  nights 18 45; is "trash ($n): a disk that came on day 18 keeps its files on day 45" "$(gone)" "./DATA/.trash/smb/s/a"
  nights 48 48; is "trash ($n): and not on day 48" "$(gone)" "./DATA/.trash/smb/s/a ./media/New/.trash/smb/s/a"
  file 400 /media/New/.trash/smb/s/a; mv "$R/dev/disk/by-uuid/0000-b" "$R/dev/disk/by-uuid/0000-x"
  nights 49 49; is "trash ($n): another disk in the same place is a new one" "$(of state) $(in_trash /media/New)" "ok a"
  file 31 /DATA/.trash/smb/s/a; nights 49 49; rm "$R/dev/disk/by-uuid/0000-x"; nights 52 79
  is "trash ($n): a disk without a number of its own: unknown, left alone; the others are done" "$(of state) $(in_trash /media/New) $(in_trash /DATA)" "unknown a "

  # Never before the installation, whatever the marks say.
  place; file 31 /DATA/.trash/smb/s/a; nights 0 27; echo $((base + 25 * DAY)) >"$S/since"; nights 30 30
  is "trash ($n): 31 days in it, installed 5 days ago: stays" "$(in_trash /DATA)" a
  echo "$base" >"$S/since"; nights 31 31; is "trash ($n): installed 31 days ago: goes" "$(in_trash /DATA)" ""

  # Settings.
  for i in TRASH_DAYS=0 TRASH_DAYS=60 TRASH_SKIP=/DATA TRASH_SKIP=/DATA/Documents TRASH_SKIP=/media/ZimaOS-HD TRASH_SKIP=/media/ZimaOS-HD/Documents "TRASH_SKIP= /DATA/ ,"; do
    place; mkdir -p "$R/media" "$R/DATA/Documents"; ln -s ../DATA "$R/media/ZimaOS-HD"; file 31 /DATA/.trash/smb/s/a; echo "$i" >"$H/settings.conf"; nights 0 33
    is "trash ($n): $i: stays, and that is no mistake" "$(of state) $(in_trash /DATA) $(line | grep -c 'left alone')" "ok a 0"
  done
  place; echo TRASH_DAYS=60 >"$H/settings.conf"; file 59 /DATA/.trash/smb/s/a; file 61 /DATA/.trash/smb/s/b; nights 0 60
  is "trash ($n): TRASH_DAYS=60: after 60 days" "$(in_trash /DATA)" a
  # A longer time in the trash makes the first month longer, for empty folders too, and that of a disk that came later.
  place; echo TRASH_DAYS=60 >"$H/settings.conf"; hollow /DATA/.trash/smb/one; nights 0 15
  disk b /media/New ext4; hollow /media/New/.trash/smb/one; tree >"$T/before"; nights 18 57
  at $((59 * DAY)); night tidy_run >/dev/null; is "trash ($n): TRASH_DAYS=60: an empty folder is still there on day 59" "$(of state) $(says 'empty folder') $(gone)" "ok 0 "
  at $((60 * DAY)); night tidy_run >/dev/null; is "trash ($n): TRASH_DAYS=60: and gone on day 60, but not from a disk that came on day 18" "$(of state) $(says '/DATA (1 empty folder)$') $(gone)" "ok 1 ./DATA/.trash/smb/one"

  # exFAT and the like forget the day of the move when they are plugged in anew: there the cleaner must have seen the file itself for a month.
  place; disk b /media/Stick exfat; file 400 /media/Stick/.trash/smb/s/early; file 400 $'/media/Stick/.trash/smb/s/-a\nb'; nights 0 9
  file 400 /media/Stick/.trash/smb/s/late; nights 12 27; file 1 /media/Stick/.trash/smb/s/today
  is "trash ($n): exFAT: before the month all stay" "$(in_trash /media/Stick)" "-a b early late today"
  tree >"$T/before"; at $((30 * DAY)); night tidy_dry >/dev/null; is "trash ($n): exFAT: a dry run" "$(says 'trash  /media/Stick (2 files)') $(gone)" "1 "
  night tidy_run >/dev/null
  is "trash ($n): exFAT: what was seen for a month goes, what came later stays" "$(of state) $(gone)" "ok ./media/Stick/.trash/smb/s/-a?b ./media/Stick/.trash/smb/s/early"
  is "trash ($n): exFAT: every search stays on its disk" "$(($(everywhere /) - $(everywhere)))" 0
  rm "$S"/seen-files-*; nights 33 39; is "trash ($n): exFAT: the marks are lost: the month begins anew" "$(in_trash /media/Stick)" "late today"
  nights 42 63; is "trash ($n): exFAT: and what is fresh by its own date stays" "$(in_trash /media/Stick)" "today"

  # Such a disk can have links too. A folder that became one after the files were listed must not lead out of the trash.
  place; disk b /media/Stick ntfs3; for i in .trash/smb/s/a .trash/smb/t/a kept/a; do file 400 "/media/Stick/$i"; done; nights 0 27
  echo "mv '$R/media/Stick/.trash/smb/s' '$R/media/Stick/moved'; ln -s ../../kept '$R/media/Stick/.trash/smb/s'" >"$T/then"; nights 30 30
  is "trash ($n): a folder turned into a link: nothing outside the trash goes" \
    "$(of state) $(cd "$R/media/Stick" && ls -d "$T/then" kept/a moved/a .trash/smb/t/a 2>/dev/null | xargs)" "ok kept/a moved/a"

  # And no other way out of it, on any file system. What lies outside is a twin of what lies in the trash, so only the place tells them apart.
  # A process may be allowed to write to the trash and not to the folder that the link names.
  twins() { # FORMAT: a file and an old empty folder in the trash, the same in the folder of an app
    place; disk a /DATA "$1"; disk b /media/Next ext4
    for i in a b c; do file 400 "/DATA/.trash/smb/s/$i"; done; mkdir "$R/DATA/.trash/smb/s/hollow"; touch -d "400 days ago" "$R/DATA/.trash/smb/s/hollow"
    mkdir -p "$R/DATA/AppData/app"; cp -a "$R/DATA/.trash/smb" "$R/DATA/AppData/app/smb"; nights 0 27
  }
  outside() { ls "$R/DATA/AppData/app/smb/s" | xargs; }
  moved() { ls "$R/DATA/moved$1" | xargs; }   # and what was moved out of the trash is somebody's again: nothing of it may go either
  for how in "ext4 asked-b" "ntfs3 asked-b" "ext4 walk" "ext4 batch"; do
    twins "${how% *}"; echo "mv '$R/DATA/.trash' '$R/DATA/moved'; ln -s AppData/app '$R/DATA/.trash'" >"$T/${how#* }"; nights 30 30
    is "trash ($n): .trash turned into a link ($how): nothing outside goes" "$(of state) $(outside), $(moved /smb/s) $(ls "$T/${how#* }" 2>/dev/null)" "ok a b c hollow, a b c hollow "
    twins "${how% *}"; echo "mv '$R/DATA/.trash/smb/s' '$R/DATA/moved'; ln -s ../../AppData/app/smb/s '$R/DATA/.trash/smb/s'" >"$T/${how#* }"; nights 30 30
    is "trash ($n): a folder in it turned into a link ($how): nothing outside goes" "$(of state) $(outside), $(moved "") $(ls "$T/${how#* }" 2>/dev/null)" "ok a b c hollow, a b c hollow "
  done

  # A folder is taken out of the trash while the night is in it, between two batches of files, or when its empty folders are about to go.
  # The trap writes down what was in it at that moment: all of that must be there after the night. How big a batch is does not matter here.
  sums() { ( cd "$R/DATA/moved" && "$real" . -type d -print -o -type f -exec md5sum {} + | LC_ALL=C sort ); }
  export R real; export -f sums
  while IFS='|' read -r i what when; do
    place; disk b /media/Next ext4; for d in r t u v; do file 400 "/DATA/.trash/smb/$d/a"; done; file 400 /media/Next/.trash/smb/s/a
    mkdir -p "$R/DATA/.trash/smb/s"/hollow{1,2}; for ((k = 0; k < 1100; k++)); do printf %0100d "$k" >"$R/DATA/.trash/smb/s/$k"; done
    "$real" "$R/DATA/.trash/smb/s" -mindepth 1 -exec touch -d "400 days ago" {} +; nights 0 27; rm -f "$T/first" "$T/sums"
    echo "[[ \$PWD = */smb/s && ( $when ) ]] || { [[ \$PWD != */smb/s ]] || : >'$T/first'; exec \"\$STAT\" \"\$@\"; }; mv '$R/DATA/$what' '$R/DATA/moved'; sums >'$T/sums'" >"$T/batch"
    nights 30 30; left="$("$real" "$R/DATA" -type f | wc -l)"
    is "trash ($n): $i: what was still in it stays, the others are done" \
      "$(of state) $(sums | cmp - "$T/sums" 2>&1) $(ls "$T/batch" 2>/dev/null) $(ls -d "$R"/DATA/.trash/smb/*/a "$R"/media/Next/.trash/smb/s/a 2>/dev/null)" "ok   "
    is "trash ($n): $i: freed is what the night deleted" "$(of freed) $([ "$left" -lt 1100 ] && echo some)" "$(((1105 - left) * 100)) some"
    is "trash ($n): $i: its empty folders stay, and none is named" "$("$real" "$R/DATA/moved" -name 'hollow?' | wc -l) $(says 'empty folder')" "2 0"
    is "trash ($n): $i: it is said once, without its name" "$(says '^Something in the trash on /DATA is left alone: its folder is no longer where it was\.$') $(says smb/s)" "1 0"
  done <<'X'
a folder is taken out between two batches|.trash/smb/s|-e "$T/first"
the whole trash is taken out between two batches|.trash|-e "$T/first"
a folder is taken out before its empty folders go|.trash/smb/s|"$3" = ./hollow* || "$4" = ./hollow*
the whole trash is taken out before the empty folders go|.trash|"$3" = ./hollow* || "$4" = ./hollow*
X

  # A file that somebody takes away while it is looked at is no trouble of the night. A disk that stops answering is.
  place; for i in a b; do file 400 "/DATA/.trash/smb/s/$i"; done; nights 0 27; echo "/bin/rm '$R/DATA/.trash/smb/s/b'" >"$T/batch"; nights 30 30
  is "trash ($n): a file is taken away while it is looked at: the night is fine, the other one is counted" \
    "$(of state) $(of freed) $(says '/DATA (1 file)$') $(in_trash /DATA) $(ls "$T/batch" 2>/dev/null)" "ok 100 1  "
  place; for i in a b; do file 400 "/DATA/.trash/smb/s/$i"; done; nights 0 27; echo "exit 1" >"$T/batch"; nights 30 30; rm "$T/batch"
  is "trash ($n): the files cannot be looked at, though all are there: unknown, nothing goes, and it is said" \
    "$(of state) $(in_trash /DATA) $(says '^Not all old files in the trash on /DATA could be looked at\.$') $(cat "$S/why")" "unknown a b 1 it stopped at the network trash, something could not be checked there"
  place; file 400 /DATA/.trash/smb/s/a; nights 0 27; : >"$T/dead"; nights 30 30; rm "$T/dead"
  is "trash ($n): the disk stops answering before the first file goes: unknown, nothing goes, and it is said" \
    "$(of state) $(in_trash /DATA) $(says '^Not all old files in the trash on /DATA could be looked at\.$')" "unknown a 1"
  # Bash sees a name neither when it is gone nor when the disk does not answer for it. Here "rm" fails, and then the disk is silent about b.
  place; for i in a b; do file 400 "/DATA/.trash/smb/s/$i"; done; nights 0 27
  printf '#!/bin/bash\n%s "$@" || exit\n[[ "$*" != "-f -- ./"* ]] || { echo ./b >"%s"; exit 1; }\n' "$(PATH=/usr/bin:/bin type -P rm)" "$T/lost" >"$T/bin/rm"; chmod +x "$T/bin/rm"; hash -r
  nights 30 30; /bin/rm "$T/bin/rm"; hash -r
  is "trash ($n): the disk stops answering during the rm: only what is surely gone is counted, unknown, and it is said" \
    "$(of state) $(of freed) $(says '^Not all old files in the trash on /DATA could be looked at\.$') $(cat "$T/lost")" "unknown 100 1 ./b"
  rm -f "$T/lost"

  # What only comes out when the rm fails.
  firm() { # PLACE WHAT: the rm of old files on this place fails, and WHAT happens then
    printf '#!/bin/bash\nif [[ "$*" = "-f -- ./"* && "$PWD" = */%s/* ]]; then\n%s\nexit 1; fi\nexec /bin/rm "$@"\n' "$1" "$2" >"$T/bin/rm"; chmod +x "$T/bin/rm"; hash -r; }
  soft() { /bin/rm "$T/bin/rm"; hash -r; }
  ro="The network trash of a disk is left alone: the disk can only be read now"
  place; disk b /media/Stick ext4; disk c /media/Next ext4; for i in Stick Next; do file 400 "/media/$i/.trash/smb/s/a"; hollow "/media/$i/.trash/smb/one"; done; nights 0 27
  firm Stick "sed -i '/tidyb1/s/rw,relatime/ro,relatime/' '$T/proc/mounts'"; nights 30 30; soft
  is "trash ($n): a disk turns read-only during the rm: it is said, once" \
    "$(says '^The disk at /media/Stick can only be read now\.$') $(grep -c "$ro" "$S/left-alone") $(of state) $(cat "$S/why")" "1 1 unknown it stopped at the network trash, something could not be deleted there"
  is "trash ($n): a disk turns read-only during the rm: nothing more is tried on it, the next disk is done" \
    "$(ls "$R/media/Stick/.trash/smb" | xargs) $(in_trash /media/Stick) $(ls "$R/media/Next/.trash/smb" | xargs) $(in_trash /media/Next)" "one s a s "
  # The same while the trash is looked through: that find fails.
  place; disk b /media/Stick ext4; file 400 /media/Stick/.trash/smb/s/a; nights 0 27
  echo "sed -i '/tidyb1/s/rw,relatime/ro,relatime/' '$T/proc/mounts'; rm '$T/then'; exit 1" >"$T/then"; nights 30 30
  is "trash ($n): a disk turns read-only while its trash is looked through: it is said, once" \
    "$(says '^The disk at /media/Stick can only be read now\.$') $(grep -c "$ro" "$S/left-alone") $(of state) $(in_trash /media/Stick) $(cat "$S/why")" "1 1 unknown a it stopped at the network trash, something could not be checked there"
  place; file 400 /DATA/.trash/smb/s/a; nights 0 27; firm DATA :; nights 30 30; soft
  is "trash ($n): the rm fails on a disk that can be written: not a word of read-only" "$(says 'can only be read') $(in_trash /DATA) $(cat "$S/why")" "0 a it stopped at the network trash, something could not be deleted there"
  both="it stopped at the network trash, something could not be checked and something could not be deleted there"
  place; disk b /media/Stick ext4; for i in /DATA /media/Stick; do file 400 "$i/.trash/smb/s/a"; done; nights 0 27; rm "$R/dev/disk/by-uuid/0000-b"; firm DATA :; nights 30 30; soft
  is "trash ($n): one disk cannot be checked, on another a file cannot be deleted: both are said" "$(of state) $(in_trash /DATA) $(in_trash /media/Stick) $(cat "$S/why")" "unknown a a $both"
  place; disk b /media/Stick ext4; for i in /DATA /media/Stick; do file 400 "$i/.trash/smb/s/a"; done; nights 0 27; firm DATA "/bin/rm '$T/proc/mounts'"; nights 30 30; soft
  is "trash ($n): a file cannot be deleted, and then the night has to stop: both are said" "$(of state) $(in_trash /DATA) $(in_trash /media/Stick) $(cat "$S/why")" "unknown a a $both"

  # The disks change while the night is at work: that trash is left alone, and the next night looks anew.
  while IFS='|' read -r i when trap words; do
    place; disk b /media/Stick ext4; disk c /media/Next ext4; file 400 /media/Stick/.trash/smb/s/a; nights 0 27; echo "$trap" >"$T/$when"; nights 30 30
    is "trash ($n): $i ($when): left alone, and said" "$(of state) $(in_trash /media/Stick) $(says "is left alone: $words") $(ls "$T/$when" 2>/dev/null)" "ok a 1 "
  done <<X
another disk in the same place|asked-c|sed -i s/tidyb1/tidyx1/ "$T/proc/mounts"|it is not the same disk any more
another disk in the same place|walk|sed -i s/tidyb1/tidyx1/ "$T/proc/mounts"|it is not the same disk any more
another disk with the same device name|asked-c|mv "$R/dev/disk/by-uuid/0000-b" "$R/dev/disk/by-uuid/0000-y"|it is not the same disk any more
a disk can only be read now|asked-c|sed -i '/tidyb1/s/rw,relatime/ro,relatime/' "$T/proc/mounts"|the disk can only be read now
a disk can only be read now|walk|sed -i '/tidyb1/s/rw,relatime/ro,relatime/' "$T/proc/mounts"|the disk can only be read now
a disk is taken out|asked-c|sed -i /tidyb1/d "$T/proc/mounts"|it is not the same disk any more
something is mounted in the trash|asked-c|echo "/dev/tidyx1 /media/Stick/.trash/smb/in ext4 rw 0 0" >>"$T/proc/mounts"|something is mounted in it
something is mounted in the trash|walk|echo "/dev/tidyx1 /media/Stick/.trash/smb/in ext4 rw 0 0" >>"$T/proc/mounts"|something is mounted in it
X

  # Freed is only what is gone.
  place; file 400 /DATA/.trash/smb/s/a; file 400 /DATA/.trash/smb/s/firm
  if chattr +i "$R/DATA/.trash/smb/s/firm" 2>/dev/null; then
    nights 0 30; chattr -i "$R/DATA/.trash/smb/s/firm"
    is "trash ($n): a file that cannot be deleted: not counted, unknown, and no name of it" \
      "$(of state) $(in_trash /DATA) $(of freed) $(says 'trash  /DATA (1 file)') $(says firm)" "unknown firm 100 1 0"
  else echo "skip  a file that cannot be deleted: this needs root and chattr"; fi

  # Both dates count on every file system: how long the clean-up knows the file, and how long it has been there by its own date.
  place; file 1 /DATA/.trash/smb/s/fresh; nights 0 30; file 400 /DATA/.trash/smb/s/late; nights 33 60
  is "trash ($n): ext4: 27 days seen, or fresh by its own date: stay" "$(of state) $(in_trash /DATA)" "ok fresh late"
  nights 63 63; is "trash ($n): ext4: 30 days seen and old: goes" "$(of state) $(in_trash /DATA)" "ok fresh"

  # A shorter time in the trash does not shorten the month after the installation, and the month of a disk that came later.
  place; echo TRASH_DAYS=5 >"$H/settings.conf"; file 400 /DATA/.trash/smb/s/a; nights 0 12
  disk b /media/New ext4; file 400 /media/New/.trash/smb/s/a; nights 15 27; nights 29 29
  is "trash ($n): TRASH_DAYS=5: 29 days after the installation: stays" "$(of state) $(in_trash /DATA)" "ok a"
  nights 30 30; is "trash ($n): TRASH_DAYS=5: 30 days after it: goes" "$(of state) $(in_trash /DATA)" "ok "
  file 6 /DATA/.trash/smb/s/b; nights 33 36; is "trash ($n): TRASH_DAYS=5: after that a file stays for 5 days" "$(in_trash /DATA)" "b"
  nights 39 42; is "trash ($n): TRASH_DAYS=5: and no longer; a disk that came on day 15 still has its month" "$(in_trash /DATA)+$(in_trash /media/New)" "+a"
  nights 45 45; is "trash ($n): TRASH_DAYS=5: until its day 30" "$(in_trash /media/New)" ""

  # The clock ran ahead by twenty days, after which the files look older by as much.
  place; echo TRASH_DAYS=5 >"$H/settings.conf"; mkdir -p "$R/DATA/.trash/smb/s"; nights 0 30
  file 10 /DATA/.trash/smb/s/b; nights 33 33; file 10 /DATA/.trash/smb/s/a; nights 36 36
  nights 56 56; is "trash ($n): the clock ran ahead: unknown, stays" "$(of state) $(in_trash /DATA)" "unknown a b"
  # On day 60 the clean-up has seen b for long enough, and only the days added to its own date keep it.
  nights 57 60; is "trash ($n): the jump does not count as days in the trash" "$(of state) $(in_trash /DATA)" "ok a b"
  nights 63 63; is "trash ($n): days without the jump do" "$(in_trash /DATA)" ""

  # The day of the move counts and not the age of the file.
  place; disk b /media/Stick exfat; file 400 /DATA/.trash/smb/s/a; file 400 /media/Stick/.trash/smb/s/a; : >"$T/ctime"; nights 0 33; rm "$T/ctime"
  is "trash ($n): an old file that was moved there today stays" "$(of state) $(in_trash /DATA)" "ok a"
  is "trash ($n): exFAT: and there too, however long it was seen" "$(in_trash /media/Stick)" "a"

  # Something is mounted inside the trash, or in place of it: that trash is left alone. Even a folder of the same disk, which no find can tell.
  place; disk b /media/Stick exfat; disk c /media/Top ext4; disk d /media/Near btrfs
  printf '%s rw 0 0\n' "tmpfs /DATA/.trash/smb/s/in\\040it tmpfs" "/dev/tidyx1 /media/Stick/.trash/smb/in ext4" "/dev/tidyc1 /media/Top/.trash/smb ext4" \
    "/dev/tidyx1 /media/Near/.trash-2 ext4" >>"$T/proc/mounts"
  for i in "/DATA/.trash/smb/s/in it/a" /DATA/.trash/smb/s/a /media/Stick/.trash/smb/in/a /media/Top/.trash/smb/s/a /media/Near/.trash/smb/s/a; do file 400 "$i"; done
  tree >"$T/before"; nights 0 30
  is "trash ($n): something mounted in the trash: left alone, and the journal says so" "$(of state) $(gone) $(says 'is left alone: something is mounted in it')" "ok ./media/Near/.trash/smb/s/a 3"
  # Mounted after the list was read: the number of the disk tells it, folder by folder.
  place; disk b /media/Stick exfat; disk c /media/Top ext4
  for i in /DATA/.trash/smb/in /media/Stick/.trash/smb/in /media/Top/.trash/smb; do
    mkdir -p "$R$i"; mount -t tmpfs none "$R$i" 2>/dev/null && mounted+=("$R$i") && file 400 "$i/s/a" && mkdir "$R$i/empty" && touch -d "2 hours ago" "$R$i/empty"
  done
  if [ "${#mounted[@]}" = 3 ]; then
    file 400 /DATA/.trash/smb/s/a; file 400 /media/Stick/.trash/smb/s/a; nights 0 27; tree >"$T/before"; nights 30 30
    is "trash ($n): really mounted and not in the list: left alone too" "$(gone)" "./DATA/.trash/smb/s/a ./media/Stick/.trash/smb/s/a"
  else
    echo "skip  the trash with another disk really mounted in it: this needs root"
  fi
  for i in "${mounted[@]}"; do umount "$i"; done; mounted=()
  # Mounted over a folder of the trash when the first files are about to go, so after the last look at the list.
  for how in ext4 ntfs3; do
    place; disk a /DATA "$how"; rm -rf "$T/other"; mkdir "$T/other"
    if mount -t tmpfs none "$T/other" 2>/dev/null; then
      mounted=("$T/other"); file 400 /DATA/.trash/smb/s/a; file 400 /DATA/.trash/smb/t/a; cp -p "$R/DATA/.trash/smb/s/a" "$T/other/a"; nights 0 27
      echo "for d in s t; do [ \"\${PWD##*/}\" = \$d ] || mount --bind '$T/other' '$R/DATA/.trash/smb/'\$d; done" >"$T/batch"; nights 30 30
      is "trash ($n): another disk mounted over a folder at the last moment ($how): stays" "$(of state) $(of freed) $(ls "$T/other") $(ls "$T/batch" 2>/dev/null)" "ok 100 a "
      for i in "$R/DATA/.trash/smb/s" "$R/DATA/.trash/smb/t" "$T/other"; do umount "$i" 2>/dev/null; done; mounted=()
    else echo "skip  a disk mounted over a folder of the trash: this needs root"; fi
  done
}

group_trash_gnu() { trash_with "$(command -v find)"; }
group_trash_busybox() { trash_with "busybox find"; }

group_trash_skip() {
trash_setup
# TRASH_SKIP names something that is not there: which disk was meant? Nobody knows, so no trash is emptied until it is corrected.
export FIND="$real"; place; disk b /media/Films ext4; disk r / ext4; disk z /media/Asleep ext4
printf '%s rw 0 0\n' "/dev/tidya1 /media ext4" "cloud: /media/Cloud fuse.rclone" >>"$T/proc/mounts"
mkdir -p "$R/DATA/Documents" "$R/media/Films/Photos" "$R/media/Gone" "$R/media/Cloud"; ln -s ../../DATA "$R/media/Films/Link"; ln -s Gone "$R/media/Old"
born="$(date -d "31 days ago" +%s)"; both() { local i; for i in /DATA/.trash/smb/s/a /media/Films/.trash/smb/s/b; do file 31 "$i"; touch -d "@$born" "$R$i"; done; }   # always the same files
both; nights 0 27; at $((30 * DAY))
wrong() { # NAME ENTRIES WORDS: all stays, and the dry run, the journal and the status say the same words
  local dry
  both; echo "TRASH_SKIP=$2" >"$H/settings.conf"; was="$(cat "$S"/*)"
  night tidy_dry >/dev/null; dry="$(says 'network trash is left alone: .*'"$3") $(says ' trash  ')$([ "$was" = "$(cat "$S"/*)" ] && echo same)"
  night tidy_run >/dev/null
  is "TRASH_SKIP, $1: no trash is emptied, and why" "$dry $(says 'network trash is left alone: .*'"$3") $(of state) $(in_trash /DATA)$(in_trash /media/Films)" "1 0same 1 ok ab"
  is "TRASH_SKIP, $1: the status says it without names" "$(line | grep -c "^The network trash is left alone: .*$3") $(line | grep -cE '/media|/DATA|Films|Filmz|Gone|Photo')" "1 0"
}
lost="on no disk .*plug" away="does not exist" form="whole path"
wrong "a typo in the name of a disk" /media/Filmz "$lost"
wrong "a disk that is not plugged in" /media/Unplugged/Photos "$lost"
wrong "a disk that is not plugged in, its empty folder is still there" /media/Gone "$lost"
wrong "a link to a disk that is not plugged in" /media/Old "$lost"
wrong "a typo in /DATA" /DATAA "$lost"
wrong "a cloud, which is no disk" /media/Cloud "$lost"
wrong "a folder that does not exist" /media/Films/Photoz "$away"
wrong "a folder that does not exist on /DATA" /DATA/Documents/x "$away"
wrong "a link that leads to another disk" /media/Films/Link/Documents "$away"
wrong "not a whole path" Films "$form"
wrong "in quotes" '"/media/Films"' "$form"
wrong "one is right, one is not" "/media/Films, /media/Gone" "$lost"
both; steps="one clean_trash two"; night tidy_run >/dev/null
is "TRASH_SKIP: a mistake there: the other steps still run" "$(of state) $(called)" "ok one 0 two 0 "
steps=clean_trash; echo TRASH_SKIP=/media/Films/Photos >"$H/settings.conf"; night tidy_run >/dev/null
is "TRASH_SKIP: corrected: that disk stays, the other is done, and the word is gone" "$(in_trash /DATA)+$(in_trash /media/Films) $(line | grep -c 'left alone')" "+b 0"
both; echo TRASH_SKIP=/media/Asleep/Photoz >"$H/settings.conf"; night tidy_run >/dev/null
is "TRASH_SKIP: a disk that sleeps is not woken to look for the folder" "$(in_trash /DATA)+$(in_trash /media/Films) $(line | grep -c 'left alone')" "+ 0"
both; rm "$H/settings.conf"; echo "echo TRASH_SKIP=/media/Films >'$H/settings.conf'" >"$T/then"; night tidy_run >/dev/null
is "TRASH_SKIP: written while a trash is looked through: nothing is deleted any more, and it is said" "$(in_trash /DATA)+$(in_trash /media/Films) $(of state) $(line | grep -c 'left alone: settings.conf was changed meanwhile')" "a+b ok 1"
night tidy_run >/dev/null; is "TRASH_SKIP: the next night goes by it" "$(in_trash /DATA)+$(in_trash /media/Films) $(line | grep -c 'left alone')" "+b 0"
both; echo TRASH_SKIP=/media >"$H/settings.conf"; night tidy_run >/dev/null
is "TRASH_SKIP: /media stands for all that is in it" "$(in_trash /DATA)+$(in_trash /media/Films) $(line | grep -c 'left alone')" "a+b 0"
}

group_left_alone() {
trash_setup
stock; all="$(left)"; cp -r "$R/var/lib/casaos/apps" "$T/apps"
# --- what was left alone is told: by the status and by "check", a line for each reason, without names
whole() { place; stock; disk a /DATA ext4; disk b /media/Stick exfat; file 31 /DATA/.trash/smb/s/a; echo 5MB >"$D/cache"; }
apps="Old images are left alone: the folder of the apps, /var/lib/casaos/apps, could not be checked"
inside="The network trash of a disk is left alone: something is mounted in it"
steps="clean_images clean_builds clean_logs clean_trash"
whole; rm -r "${T:?}/root/var/lib/casaos/apps"; nights 0 27; at $((30 * DAY))
is "no folder of the apps: the night ends without an error" "$(night tidy_run)" 0
is "no folder of the apps: images stay, build cache and trash go" "$(of state) $(left) $(says 'build cache') $(in_trash /DATA)" "ok $all 1 "
is "status.json: no other shape for it" "$(jq -c '[keys_unsorted, .skipped]' "$S/status.json")" '[["at","state","moving","down","stale","skipped","freed","since","days","update","first","health"],[]]'
is "one reason: a line of its own" "$(line)" "on, the last night (less than an hour ago) went well.
$apps"
is "the status shows it" "$(night tidy_status) $(says "^$apps\$")" "0 1"
printf '%s rw 0 0\n' "/dev/tidyx1 /DATA/.trash/smb/in ext4" "/dev/tidyx1 /media/Stick/.trash/smb/in ext4" >>"$T/proc/mounts"; night tidy_run >/dev/null
is "two reasons, one of them on two disks: a line for each" "$(line)" "on, the last night (less than an hour ago) went well.
$apps.
$inside"
bash "$H/tidyhome" check >"$T/said" 2>&1; rc=$?
is "check: every reason is a sentence, and none has a name" "$(says "^$apps\.\$") $(says "^$inside\.\$") $(grep -cE '/media|/DATA|Stick|named|stopped' "$T/said")" "1 1 0"
: >"$D/builder.fails"; night tidy_run >/dev/null; rm "$D/builder.fails"
is "Docker fails after it: unknown, and the reasons are told too" "$(of state) $(line | tail -n +2)" "unknown $apps.
$inside"
night tidy_run >/dev/null; : >"$T/docker.silent"; night tidy_run >/dev/null; rm "$T/docker.silent"
is "a night that did not begin: no reasons of the one before" "$(of state) $(line | wc -l)" "unknown 1"
night tidy_run >/dev/null; echo TIDY=0 >"$H/settings.conf"; night tidy_run >/dev/null; rm "$H/settings.conf"
is "a night that is switched off has none either" "$(of state) $(ls "$S/left-alone" 2>/dev/null)" "off "
night tidy_run >/dev/null; sed -i /tidyx1/d "$T/proc/mounts"; cp -r "$T/apps" "$R/var/lib/casaos/apps"; night tidy_run >/dev/null
is "a good night: the reasons are gone" "$(of state) $(line) $(ls "$S/left-alone" 2>/dev/null)" "ok on, the last night (less than an hour ago) went well "
bash "$H/tidyhome" check >"$T/said" 2>&1; is "check: a reason does not change its exit code" "$?" "$rc"
night tidy_run >/dev/null; mkdir "$S/left-alone.new"; rm -r "${T:?}/root/var/lib/casaos/apps"; night tidy_run >/dev/null
is "a reason that cannot be written down: unknown, nothing more is deleted" "$(of state) $(left) $(says 'build cache')" "unknown $all 0"
steps=clean_trash
}

# --- the marks of the trash: a line for each file, so they are packed, and they never take the room the settings of the whole system need
marks_setup() {
trash_setup
cat >"$T/bin/df" <<'X'
#!/bin/bash
if [ -e "$T/df" ]; then . "$T/df"; else exec "$DF" "$@"; fi
X
DF="$(PATH="${PATH#*:}"; command -v df)" MV="$(PATH="${PATH#*:}"; command -v mv)"; export DF MV
chmod +x "$T/bin/df"; hash -r
free() { printf 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"; echo "/dev/a disk 99999999 88888888 %s 90%% /etc/a place"\n' "$1" >"$T/df"; }   # KB
marks="$S/seen-files-0000-a.gz" alone="The network trash of a disk is left alone"
few="$alone: there is not enough free room in /etc/tidyhome/state to remember since when its files lie there"
unread="$alone: how much room is free in /etc/tidyhome/state could not be read"
lost="$alone: since when its files lie there could not be written down"
halves() { find "$S" -name '*.new' -exec echo {} +; }
month() { # a trash with the marks of 27 days, a file and an empty folder that are due on day 30, and another file that nobody saw yet
  place; file 31 /DATA/.trash/smb/s/a; mkdir "$R/DATA/.trash/smb/empty"; touch -d "2 hours ago" "$R/DATA/.trash/smb/empty"
  nights 0 27; file 31 /DATA/.trash/smb/s/b; at $((30 * DAY))
}
there() { ( cd "$R/DATA/.trash/smb" && for i in empty s/a s/b; do [ ! -e "$i" ] || echo "${i#s/}"; done | xargs ); }
}

group_marks() {
marks_setup
month; night tidy_run >/dev/null
is "marks: packed, for root only, a line for each file" "$(stat -c '%a %u' "$marks") $(gzip -dc "$marks" | grep -cE '^[0-9]+'$'\t''.100/[0-9]+ /') $(find "$S" -name 'seen-files*' | wc -l)" "600 0 2 1"
is "marks: what is due goes, what is new stays" "$(there) $(of state)" "b ok"
stays() { # WHAT SENTENCE: the night and a dry run leave this trash alone and say why; all the rest goes on. After it the next night works by itself
  local was dry
  was="$(sha256sum "$S"/*)"; steps="one clean_trash two"
  night tidy_dry >/dev/null; dry="$(says "^$2\.\$") $(says ' trash  ') $(says 'could not be checked')"; [ "$was" = "$(sha256sum "$S"/*)" ] || dry+=" written"
  is "marks, $1: a dry run says why, shows nothing and writes nothing" "$dry" "${3:-1 0 0}"
  was="$(sha256sum "$marks")"
  is "marks, $1: the night ends without an error" "$(night tidy_run)" 0
  is "marks, $1: files and empty folders stay, the other steps go on" "$(there) $(of state) $(called)" "empty a b ok one 0 two 0 "
  is "marks, $1: the old ones are as they were, nothing half written is left" "$([ "$was" = "$(sha256sum "$marks")" ] && echo same) $(halves)" "same "
  is "marks, $1: the reason is told" "$(says "^$2\.\$") $(cat "$S/left-alone")" "1 trash"$'\t'"$2"
  steps=clean_trash
}
again() { at $((31 * DAY)); night tidy_run >/dev/null; is "marks, $1: the night after it works by itself" "$(there) $(of state) $(ls "$S/left-alone" 2>/dev/null)" "b ok "; }
# The list is one block of 4 KB here, and 50,000,000 bytes must stay free.
month; free 48832; stays "1 KB too little" "$few"; rm "$T/df"; again "1 KB too little"
month; free 48833; night tidy_run >/dev/null; is "marks, just enough room: the night works" "$(there) $(of state)" "b ok"
month; free 0; stays "a full disk" "$few"; rm "$T/df"; again "a full disk"
month; : >"$T/df"; stays "no answer about the room" "$unread"; rm "$T/df"; again "no answer about the room"
# There is room, and still it cannot be written.
month; mkdir "$marks.new"; steps="one clean_trash two"; night tidy_run >/dev/null; steps=clean_trash
is "marks, their file cannot be written: nothing goes, the night goes on, and why" "$(there) $(of state) $(called)$(cat "$S/left-alone")" "empty a b ok one 0 two 0 trash"$'\t'"$lost"
rmdir "$marks.new"; again "their file could not be written"
month; printf '#!/bin/bash\nexit 1\n' >"$T/bin/sync"; chmod +x "$T/bin/sync"; hash -r
was="$(sha256sum "$marks")"; night tidy_run >/dev/null
is "marks, they do not reach the disk: nothing goes, the old ones stay" "$(there) $(of state) $(cat "$S/left-alone") $([ "$was" = "$(sha256sum "$marks")" ] && echo same) $(halves)" "empty a b ok trash"$'\t'"$lost same "
rm "$T/bin/sync"; hash -r; again "they did not reach the disk"
# Two disks: what stops one does not stop the other.
month; disk b /media/Films ext4; file 31 /media/Films/.trash/smb/s/c; mkdir "$marks.new"; night tidy_run >/dev/null
is "marks, one disk of two: the marks of the other are written" "$(there) $(of state) $(find "$S" -name seen-files-0000-b.gz | wc -l)" "empty a b ok 1"

# A list that is not whole is no list, not even its good lines: every file is new again, and that only delays.
gz="$(PATH="${PATH#*:}"; command -v gzip)"
for how in "$gz" "busybox gzip"; do
  $how -c </dev/null >/dev/null 2>&1 || { echo "skip  damaged marks with $how: not here"; continue; }
  printf '#!/bin/bash\nexec %s "$@"\n' "$how" >"$T/bin/gzip"; chmod +x "$T/bin/gzip"; hash -r; n="${how##*/}"
  spoilt() { # WHAT, the new list on stdin
    cat >"$T/spoilt"; cat "$T/spoilt" >"$marks"; night tidy_run >/dev/null
    is "marks ($n), $1: nothing goes early" "$(there | sed 's/empty //') $(of state) $(gzip -dc "$marks" | cut -f1 | sort -u)" "a b ok $((base + 30 * DAY))"
  }
  month; spoilt "cut short by a byte" < <(head -c -1 "$marks")
  gzip -dc "$marks" | wc -l >/dev/null; nights 33 57; is "marks ($n), cut short: still nothing" "$(there)" "a b"
  nights 60 60; is "marks ($n), cut short: gone when the time has passed anew" "$(there)" ""
  month; spoilt "without their end" < <(head -c -8 "$marks")
  month; spoilt "half of them" < <(head -c $(($(stat -c %s "$marks") / 2)) "$marks")
  month; spoilt "a wrong sum at the end" < <(head -c -8 "$marks"; printf '\1\2\3\4'; tail -c 4 "$marks")
  month; spoilt "not packed" < <(gzip -dc "$marks")
  month; spoilt "empty" </dev/null
done
rm "$T/bin/gzip"; hash -r

# What a power cut left half written.
month; echo half | tee "$marks.new" "$S/clock.new" >"$S/log-x.gz.new"; was="$(sha256sum "$S"/*)"; night tidy_dry >/dev/null
is "half written files: a dry run touches nothing" "$([ "$was" = "$(sha256sum "$S"/*)" ] && echo same)" same
night tidy_run >/dev/null; is "half written files: a night takes them away" "$(of state) $(there) $(halves)" "ok b "
echo half >"$S/log-x.gz.new"; night tidy_line >/dev/null; is "half written files: a look at the status does not" "$(halves)" "$S/log-x.gz.new"
exec 7>"$T/lock"; flock 7; TIDYHOME_WAIT=0 night tidy_run >/dev/null; exec 7>&-
is "half written files: not while another night or an installation is at work" "$(halves)" "$S/log-x.gz.new"
}

# The real thing: as much room as ZimaOS has there, and very many files with long names.
small_disk() {
marks_setup
place; mkdir -p "$S"
mount -t tmpfs -o size=77m none "$S" 2>/dev/null || return 1
  mounted=("$S"); chmod 700 "$S"
  room() { echo $(($(stat -f -c '%a * %S' "$S"))); }
  # Before a new file takes the place of the old one both are there: then the room is the smallest.
  printf '#!/bin/bash\n[[ "$*" != *.new* ]] || echo $(($(stat -f -c "%%a * %%S" "%s"))) >>"$T/rooms"\nexec "$MV" "$@"\n' "$S" >"$T/bin/mv"; chmod +x "$T/bin/mv"; hash -r
  least() { sort -n "$T/rooms" | head -1; }
  many="$R/DATA/.trash/smb/Общая папка"
  lots() { ( mkdir -p "$many"; cd "$many" && seq -f 'Фотографии из отпуска на море, лето две тысячи двадцать шестого года %.0f.jpg' "$1" | tr '\n' '\0' | xargs -0 touch -d "5 days ago" ); }
  # The nights between are left out: the state says that the last one was yesterday.
  later() { echo "$((base + $1 * DAY - DAY)) 0 0 0" >"$S/clock"; echo "$((base + $1 * DAY - DAY))" >"$S/last"; at $(($1 * DAY)); }
}

group_small_disk() {
small_disk || { echo "skip  very many files on a small disk: this needs root"; return 0; }
lots 20000; file 31 /DATA/.trash/smb/s/a; at 0; night tidy_run >/dev/null; file 31 /DATA/.trash/smb/s/b
# df says that there is room, and there is none: the write itself fails.
later 30; was="$(sha256sum "$marks")"; head -c $(($(room) - 100000)) /dev/zero >"$S/ballast"; free 9999999; night tidy_run >/dev/null
is "the disk is full in spite of df: nothing goes" "$(there) $(of state) $(cat "$S/left-alone" 2>/dev/null) $([ "$was" = "$(sha256sum "$marks")" ] && echo same) $(halves)" "a b ok trash"$'\t'"$lost same "
rm "$T/df"; head -c 2000000 /dev/zero >"$T/big"
# shellcheck disable=SC2329  # called by night
keeps() { keep big <"$T/big"; }
is "a text that does not fit is not kept, and leaves nothing half written" "$(night keeps) $(find "$S" -name 'big*')" "1 "
# No room, told by the real df.
rm "$S/ballast"; head -c $(($(room) - 50100000)) /dev/zero >"$S/ballast"; night tidy_run >/dev/null
is "too little room: nothing goes, and why" "$(there) $(of state) $(cat "$S/left-alone" 2>/dev/null) $([ "$was" = "$(sha256sum "$marks")" ] && echo same) $(halves)" "a b ok trash"$'\t'"$few same "
rm "$S/ballast"; later 31; night tidy_run >/dev/null
is "room again: what is due goes, the rest stays" "$(there) $(of state) $("$real" "$many" -type f | wc -l)" "b ok 20000"
rm "$T/bin/mv"; hash -r
if command -v jq >/dev/null; then
  # The copy of a log takes the room of the marks. A dry run writes no copy and says it all the same.
  rm -rf "${S:?}"/* "${T:?}/proc"; mkdir "$T/proc"; logs; disk a /DATA ext4; file 31 /DATA/.trash/smb/s/a
  nights 0 27; log 2 101000000; noise 2; listed; at $((30 * DAY)); steps="clean_logs clean_trash"
  head -c $(($(room) - 60010000)) /dev/zero >"$S/ballast"
  night tidy_dry >/dev/null; dry="$(grep -E '^  |^The' "$T/said")"; night tidy_run >/dev/null
  is "a log takes the last room: the marks are not written, and a dry run told the same" "$(there) $(logged) $(says "^$few\.\$") $([ "$dry" = "$(grep -E '^  |^The' "$T/said")" ] && echo same)" "a 0 1 same"
  steps=clean_trash
fi
cd / && umount "$S"; cd - >/dev/null || exit 1; mounted=()
}

group_many_files() {
small_disk || { echo "skip  100,000 files on a small disk: this needs root"; return 0; }
# And as many as a big trash has.
lots 100000; file 31 /DATA/.trash/smb/s/a
at 0; night tidy_run >/dev/null; file 31 /DATA/.trash/smb/s/b
is "100,000 files: a night remembers them all" "$(of state) $(gzip -dc "$marks" 2>/dev/null | wc -l) $(cat "$S/left-alone" 2>/dev/null)" "ok 100001 "
later 31; night tidy_run >/dev/null
is "100,000 files: what is due goes, the rest stays" "$(there) $(of state) $("$real" "$many" -type f | wc -l)" "b ok 100000"
is "100,000 files: at no moment less than 50 MB were free" "$([ "$(least)" -ge 50000000 ] && echo yes || least)" yes
rm "$T/bin/mv"; hash -r
cd / && umount "$S"; cd - >/dev/null || exit 1; mounted=()
}

group_failed_step() {
trash_setup
# A find that fails: said, and what is not sure stays.
export FIND="$real"; place; file 31 /DATA/.trash/smb/s/a; nights 0 27; FIND=false; nights 30 30
is "trash: it cannot be looked through: unknown, and it is said" "$(of state) $(in_trash /DATA) $(says '^The trash on /DATA could not be looked through\.$')" "unknown a 1"
FIND="$real"; rm "$T/proc/mounts"; nights 31 31
is "trash: no list of the disks: unknown" "$(of state) $(in_trash /DATA)" "unknown a"

# --- what a failed step takes with it. The build cache: nothing, the others prove their own ground. Any other: all that comes after it.
# And the journal, "check" and the screen say which one it was, in words that name no disk, no folder and no app.
all="clean_images clean_builds clean_logs clean_trash"
ended() { echo "on, the last night (less than an hour ago) did not come to its end: $1"; }
due() { # a log over 100 MB, 5 MB of build cache and a file in the trash that is due: all go in this night
  place; file 31 /DATA/.trash/smb/s/a; steps=clean_trash; nights 0 27; at $((30 * DAY)); steps="$all"
  rm -rf "${T:?}/logs" "$T/c"; mkdir -p "$D" "$R/var/lib/casaos/apps"; log 2 101000000; listed; echo '[]' >"$D/image.json"; echo 5MB >"$D/cache"
  jq -n --arg o "$(ago 8)" '[{Size: "5MB", InUse: "false", CreatedAt: $o, LastUsedAt: $o}]' >"$D/df.json"
}
packs() { stat -c %s "$S/log-c2.gz"; }
due; night tidy_run >/dev/null
is "all four steps: a good night" "$(of state) $(logged) $(in_trash /DATA) $(of freed)" "ok 0  $((106000100 - $(packs)))"
missed="the build cache could not be cleaned, the rest went on without it"
due; : >"$D/builder.fails"
is "no build cache: ends without an error" "$(night tidy_run)" 0
is "no build cache: logs and trash are cleaned all the same" "$(logged) $(in_trash /DATA)" "0 "
is "no build cache: what they freed is counted, and it is no good night" "$(of state) $(of freed)" "unknown $((101000100 - $(packs)))"
is "no build cache: the journal says so" "$(tail -1 "$T/said")" "Not finished: $missed. $(size="$(of freed)"; awk -v n="$size" 'BEGIN { printf "%.1f", n / 1000000 }') MB freed."
is "no build cache: and so does \"check\"" "$(cat "$S/why")|$(line)" "$missed|$(ended "$missed")"
echo "ERROR: no room in /DATA" >"$D/builder.late"; rm "$D/builder.fails"; night tidy_run >/dev/null; told="$(says '^Docker said: ERROR: no room in /DATA$')"
bash "$H/tidyhome" check >"$T/said" 2>&1; rm "$D/builder.late"; : >"$D/builder.fails"
is "no build cache: what Docker said is in the journal, not in \"check\"" "$told $(says "$missed") $(grep -cE 'Docker said|no room|/DATA' "$T/said")" "1 1 0"
is "no build cache: such a night is not remembered as the last good one" "$(cat "$S/last")" "$((base + 27 * DAY))"
due; : >"$D/system.fails"; was="$(sha256sum "$S"/*)"; night tidy_dry >/dev/null
is "no build cache: a dry run goes on too, says so and changes nothing" "$(says '  log  ') $(says ' trash  ') $(says "^Not finished: $missed\.\$") $(logged) $(in_trash /DATA) $([ "$was" = "$(sha256sum "$S"/*)" ] && echo same)" "1 1 1 101000000 a same"
stops() { # WHAT WORDS LOGS TRASH FREED: the night ended there, and it is said where
  is "$1: the night ends without an error" "$(night tidy_run)" 0
  is "$1: what comes after it waits" "$(of state) $(logged) $(in_trash /DATA) $(of freed)" "unknown $3 $4 $5"
  is "$1: the journal, the file and \"check\" say where" "$(says "^Not finished: $2\. ")|$(cat "$S/why")|$(line)" "1|$2|$(ended "$2")"
}
where() { echo "it stopped at the $1, something could not be checked there"; }
due; : >"$D/image.fails"; stops "the images fail" "$(where "old images")" 101000000 a 0
night tidy_run >/dev/null; is "the images fail: Docker is not asked to delete" "$(grep -cE '^(rmi|builder)' "$T/docker.asked")" 0
due; echo '[{"Id":' >"$D/container.json"; stops "Docker's list cannot be read" "$(where "old images")" 101000000 a 0
due; rm "$T/proc/mounts"; night tidy_run >/dev/null
is "the trash fails: the others are done, and it is said where" "$(of state) $(logged) $(in_trash /DATA) $(cat "$S/why")" "unknown 0 a $(where "network trash")"
due; steps="clean_builds clean_logs clean_trash"; : >"$D/container.fails"; stops "the logs fail" "$(where "container logs")" 101000000 a 5000000
: >"$D/builder.fails"; stops "the build cache and the logs fail" "the build cache could not be cleaned, and $(where "container logs")" 101000000 a 5000000
night tidy_dry >/dev/null; is "the logs fail: a dry run says where" "$(says "^Not finished: $(where "container logs")\.\$") $(says ' trash  ')" "1 0"
steps="one two"; due; steps="one two"; mkdir "$S/freed.new"; night tidy_run >/dev/null
is "what was freed cannot be written down: the night stops, and says so" "$(of state) $(called) $(cat "$S/why")" "unknown one 0  it stopped, what was freed could not be written down"
}

group_finished() {
# --- how a step ended, told right each time. Until 1.3.2 a good one was taken for a failed one about once in 3000, more often on a busy server
at 0
quick() { printf '1000\timage\ta\n24\tlog\tb\n'; }
hurry() { # as many at once as there are CPUs, for six seconds
  ( . "$H/tidy"; STEPS=(quick quick quick quick) DRY=1 wrong=0 end=$((SECONDS + 6))
    while [ "$SECONDS" -lt "$end" ]; do steps >/dev/null || wrong=$((wrong + 1)); done; echo "$wrong" )
}
for ((i = $(nproc); i > 0; i--)); do hurry & done >"$T/wrong"; wait
is "thousands of steps that end well: none is taken for a failed one" "$(sort -u "$T/wrong")" 0
steps="killed two"; killed() { quick; kill -9 "$BASHPID"; }; night tidy_run >/dev/null
is "a step that is cut off has failed, and what it did until then is counted" "$(of state) $(of freed) $(called)" "unknown 1024 "
for i in 'end\t0' 'end-1-2-3\t0' 'why\t' '0'; do
  steps="lies two"; lies() { quick; printf '5\timage\tx\n%b\n' "$i"; return 1; }; night tidy_run >/dev/null
  is "a name with a line of its own ($i) does not make a failed step a good one" "$(of state) $(called)" "unknown "
done
steps="long"; long() { quick; return 141; }; night tidy_run >/dev/null; is "any other code is a failure" "$(of state)" unknown
trash_setup; export FIND="$real"
# The disk falls silent in the middle of a name: what was read of it is a name too, and that one is not due.
place; for i in old old-new; do file 31 "/DATA/.trash/smb/s/$i"; done; nights 0 27
printf '%s\n' '#!/bin/bash' '[[ "$*" = ./*-mtime* ]] || exec "$real" "$@"; printf "100 ./old-new\0%s" "100 ./old"; kill -9 $PPID' >"$T/half"; chmod +x "$T/half"
real="$real" FIND="$T/half" nights 30 30
is "a list of files that is cut off in the middle of a name: nothing goes" "$(of state) $(in_trash /DATA)" "unknown old old-new"
}

# --- the updates: who is left out, what became of each app, and who is told
group_left_out() {
need_jq "who is left out of the updates" || return 0
docks; for i in one two my_app Big gone; do app "$i" </dev/null; done; rm -r "$R/var/lib/casaos/apps/gone"
printf '%s\n' '#!/bin/bash' 'echo "$*" >>"$T/journal"' >"$T/bin/logger"; chmod +x "$T/bin/logger"
who() { # SETTINGS -> the apps that are left out, and by whom
  printf '%b\n' "$1" >"$H/settings.conf"; : >"$T/journal"
  night eval 'read_skips; for i in one two my_app Big gone; do WHY=""; ! left_out $i || echo "$i:${WHY%% *}"; done; echo "${#SKIP_UNKNOWN[@]}"' >/dev/null; xargs <"$T/said"
}
P="$T/profiles"; page() { mkdir -p "$P/$1"; cat >"$P/$1/tidyhome.json"; }   # NUMBER, what it keeps on stdin
is "nobody is left out" "$(who '')" 0
is "UPDATE_SKIP, two lines, with blanks" "$(who 'UPDATE_SKIP=one , two\nUPDATE_SKIP = my_app')" "one:UPDATE_SKIP two:UPDATE_SKIP my_app:UPDATE_SKIP 0"
is "UPDATE_SKIP: large and small letters are the same" "$(who 'UPDATE_SKIP=ONE,big')" "one:UPDATE_SKIP Big:UPDATE_SKIP 0"
is "UPDATE_SKIP: names that are not here are counted, and leave nobody out" "$(who 'UPDATE_SKIP=on,gone,../one,*,,')" 4
is "and stand in the journal of the night" "$(cat "$T/journal")" "-t tidyhome-tidy -- UPDATE_SKIP in settings.conf names what is no app here: on gone ../one *"
for i in '"one,two"' "'one','two'" 'one two' 'one;two' '"one" "two"' ' one ,  two ; ' '“one”, «two»'; do is "UPDATE_SKIP, as people write it: $i" "$(who "UPDATE_SKIP=$i")" "one:UPDATE_SKIP two:UPDATE_SKIP 0"; done
is "UPDATE_SKIP: the title of an app is no folder, and is told" "$(who 'UPDATE_SKIP=Фото') $(grep -c 'no app here: Фото$' "$T/journal")" "1 1"
printf 'UPDATE_SKIP=gone\n' >"$H/settings.conf"; : >"$T/journal"; night updates_told >/dev/null; is "who only looks writes nothing into the journal" "$(cat "$T/journal")" ""
echo '{"v":1,"skip":["one"],"order":[]}' | page 1; echo '{"v":1,"skip":["Big","one"]}' | page 12; echo '{"v":1}' | page 2; mkdir -p "$P/3" "$P/db"; echo '{"skip":["two"]}' >"$P/db/tidyhome.json"
is "left out on the home screen, by whichever user" "$(who '') $(cat "$T/journal")" "one:it Big:it 0 "
is "both: the settings have the first word" "$(who UPDATE_SKIP=one)" "one:UPDATE_SKIP Big:it 0"
printf '%s' '{"skip":["gone","../two","",null,7,["two"],{"two":1},"two\ntwo","$(touch $T/ran)","my_app"]}' | page 1; rm "$P/12/tidyhome.json"
is "from a profile only names of apps that are here" "$(who '') $(cat "$T/journal")$(ls "$T/ran" 2>/dev/null)" "my_app:it 0 "
unread() { is "a profile that cannot be read: the others count, and the journal tells: $1" "$(who '') $(grep -c 'The saved settings of the home screen .* cannot be read for one user.* changes something in them.* tidyhome.json in the folders of' "$T/journal")$(grep -c 'profiles/1' "$T/journal")" "two:it 0 10"; }
echo '{"skip":["two"]}' | page 2
for i in '{"skip":["one"]' '' '["one"]' '{"skip":"one"}' '{"skip":{"one":1}}' '{"skip":["one"]}{'; do printf %s "$i" | page 1; unread "$i"; done
{ printf '{"skip":["one"],"x":"'; head -c 65536 /dev/zero | tr '\0' x; printf '"}'; } | page 1; unread "too long"
rm "$P/1/tidyhome.json"; echo '{"skip":["one"]}' >"$T/elsewhere"; ln -s "$T/elsewhere" "$P/1/tidyhome.json"; unread "a link"
rm "$P/1/tidyhome.json"; mkfifo "$P/1/tidyhome.json"; unread "a pipe"
rm -r "$P/1"; mkdir "$T/other"; echo '{"skip":["one"]}' >"$T/other/tidyhome.json"; ln -s "$T/other" "$P/1"
is "a profile that is a link is none" "$(who '')" "two:it 0"

# --- the settings
got() { printf '%b\n' "$1" >"$H/settings.conf"; night eval 'echo "$UPDATE $NOTIFY_WRONG $NOTIFY_URL"' >/dev/null; cat "$T/said"; }
is "updates are on, and nobody is told" "$(got '')" "1 0 "
for i in 0 no '' ' 1' 11 yes; do is "UPDATE=$i: no" "$(got "UPDATE=$i")" "0 0 "; done
is "UPDATE without a value: no" "$(got UPDATE)" "0 0 "
bom='\xef\xbb\xbf'   # what an editor of Windows may put before the first line
is "UPDATE=0 in the first line of a file with the mark of Windows: no" "$(got "${bom}UPDATE=0\\r\\nNOTIFY_URL=https://a.example\\r")" "0 0 https://a.example"
for i in https://ntfy.sh/a-topic_1 http://192.168.0.5:8080/x 'https://a.example/p?auth=QWE=&b=%20' https://a.example; do is "NOTIFY_URL=$i" "$(got "NOTIFY_URL=$i\\r")" "1 0 $i"; done
for i in ftp://a.example/x file:///etc/passwd a.example/x 'https://me:word@a.example/x' 'https://a.example/"' 'https://a.example/$(x)' 'https://-a.example/' https:// 'https://a.example:99999999/' "https://a.example/$(printf '%0500d' 1)" 'https://a.example/#x' 'https://a.example/\\\\n'; do
  is "NOTIFY_URL that is none: ${i:0:60}" "$(got "NOTIFY_URL=$i")" "1 1 "
done
}

# A server of the test for NOTIFY_URL and for the notices of ZimaOS, and what of it is seen where.
with_server() {
real="$(PATH="${PATH#*:}"; command -v curl)"
cat >"$T/server.py" <<'X'
import http.server, json, os, sys
T = sys.argv[1]; cards = {}; late = []
class H(http.server.BaseHTTPRequestHandler):
    def answer(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode()
        with open(T + "/heard", "a") as f: f.write(self.command + " " + self.path + " " + body + "\n")
        code, out = 200, "{}"
        if os.path.exists(T + "/refuse"): code = 503
        elif self.path == "/moved": code = 302
        elif self.path == "/half": code = 304
        elif self.path == "/v2/message_bus/event/ysk/ysk:card:upsert":
            card = json.loads(json.loads(body)["card:body"])
            if os.path.exists(T + "/forget-once"): os.remove(T + "/forget-once")
            elif os.path.exists(T + "/late"): os.remove(T + "/late"); late.append(card)
            elif not os.path.exists(T + "/forget"): cards[card["id"]] = card
        elif self.path == "/v2/message_bus/ysk":
            out = json.dumps({"data": list(cards.values())})
            for card in late: cards[card["id"]] = card
            late.clear()
        elif self.command == "DELETE":
            for i in [i for i in cards if i.startswith(self.path[len("/v2/message_bus/ysk/"):])]: del cards[i]
        self.send_response(code)
        if code == 302: self.send_header("Location", "/elsewhere")
        self.send_header("Content-Length", str(len(out))); self.end_headers(); self.wfile.write(out.encode())
    do_GET = do_POST = do_DELETE = answer
    def log_message(self, *a): pass
s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
with open(T + "/port.new", "w") as f: f.write(str(s.server_port))
os.rename(T + "/port.new", T + "/port"); s.serve_forever()
X
python3 "$T/server.py" "$T" 2>"$T/server.err" & server=$!
trap 'kill $server 2>/dev/null; rm -rf "$T"' EXIT
for ((i = 0; i < 100; i++)); do [ ! -s "$T/port" ] || break; sleep 0.1; done
[ -s "$T/port" ] || { echo "FAIL  the server of the test did not start"; bad=1; return 1; }
port="$(cat "$T/port")"
printf '%s\n' '#!/bin/bash' 'echo "$*" >>"$T/journal"' >"$T/bin/logger"
printf '%s\n' '#!/bin/bash' 'echo "$*" >>"$T/curl.asked"' "exec $real \"\$@\"" >"$T/bin/curl"; chmod +x "$T/bin/logger" "$T/bin/curl"
export TIDYHOME_PAUSE=0 TIDYHOME_SECOND_LOOK=0 TIDYHOME_CARD_PAUSE=0
bus() { echo "http://127.0.0.1:$port" >"$T/bus.url"; }
heard() { cat "$T/heard" 2>/dev/null; rm -f "$T/heard"; }
word() { heard | sed -n 's/^POST \/topic //p'; }
cards() { curl -s "http://127.0.0.1:$port/v2/message_bus/ysk" | jq -r '.data[].content.bodyIconWithText.description'; rm -f "$T/heard"; }
}
# What the apps are told to be, a server of the test for NOTIFY_URL and for the notices of ZimaOS, and what of it is seen where.
group_told() {
need_jq "what became of the apps" || return 0
command -v python3 >/dev/null || { echo "skip  what became of the apps: it needs python3"; return 0; }
with_server || return 1
one_of() { awk -F'\t' -v n="$1" '$1 == n { print $2, $5 }' "$S/apps" | sed 's/ $//'; }
lists() { jq -c '[.state, .moving, .down, .stale, .skipped]' "$S/status.json"; }
titled() { app "$1" </dev/null; jq -n --argjson t "$2" '{name: "x", services: {a: {}}, "x-casaos": {title: $t}}' >"$R/var/lib/casaos/apps/$1/spec.json"; }
begin() {
  docks; titled one '{"custom": "", "en_us": "The First"}'; titled two '{"custom": "Мой @дом", "en_us": "Second"}'; app three </dev/null
  echo "NOTIFY_URL=http://127.0.0.1:$port/topic" >"$H/settings.conf"; at 0; night tidy_run >/dev/null
  curl -s -o /dev/null -X DELETE "http://127.0.0.1:$port/v2/message_bus/ysk/tidyhome:"; rm -f "$T/heard" "$T/journal" "$T/curl.asked"
}
steps="one"

# --- one that is down
begin; bus
is "no app is known: nobody is told anything" "$(of state) $(heard)" "ok "
night app_down one >/dev/null
is "down: the title, and nothing else" "$(word)" "The First is down after an update"
is "down: a notice of ZimaOS" "$(cards)" "The First is down after an update"
is "a good night leaves no reason behind" "$(ls "$S/why" 2>/dev/null)" ""
is "down: at once in the status" "$(lists)" '["down",null,["one"],[],[]]'
is "the address is not in the list of processes, nor in the journal" "$(grep -c topic "$T/curl.asked") $(cat "$T/journal" 2>/dev/null)" "0 "
night app_down one >/dev/null; at "$DAY"; night tidy_run >/dev/null; night app_failed one "it failed" >/dev/null; night app_skipped one "it is switched off" >/dev/null
is "down: told once, and it stays the word" "$(word)|$(one_of one)|$(of state)" "|down it did not come back after an update|down"
night app_up one >/dev/null
is "up: a word" "$(word)" "The First works again"
is "up: the notice is gone" "$(cards)$(lists)" '["ok",null,[],[],[]]'
night app_up one >/dev/null; is "up twice: not a word" "$(heard)" ""
night app_down two >/dev/null; is "a title in other letters, without what is none" "$(word)" "Мой дом is down after an update"
night app_down three >/dev/null; is "no title: the name" "$(word)" "three is down after an update"
night app_done two >/dev/null; is "updated in the end: it works again" "$(word)|$(cards)" "Мой дом works again|three is down after an update"
night 'send_word' '@/etc/hostname' >/dev/null; is "a text that begins with @ is no file" "$(word)" "@/etc/hostname"

# --- what goes wrong with the word is a line in the journal
begin; bus; : >"$T/refuse"; night app_down one >/dev/null
is "refused: two tries, then the journal, without the address" "$(heard | grep -c topic) $(grep -c "NOTIFY_URL did not go out" "$T/journal") $(grep -c 127 "$T/journal")" "2 1 0"
is "refused: the notice too" "$(grep -c 'did not keep a notice' "$T/journal")" 1
is "refused: the app is down all the same" "$(lists)" '["down",null,["one"],[],[]]'
rm "$T/refuse"; night app_up one >/dev/null; heard >/dev/null; rm "$T/journal"
: >"$T/forget"; night app_down one >/dev/null; rm "$T/forget"; is "ZimaOS says yes and keeps nothing: the journal" "$(cat "$T/journal")" "-t tidyhome-tidy -- ZimaOS did not keep a notice about an app that is down"
asked() { grep -c '^POST .*card:upsert' "$T/heard"; }
is "it was asked for three times, and no more" "$(asked)" 3
begin; bus; : >"$T/forget-once"; night app_down one >/dev/null; is "a notice that is lost once is asked for again" "$(asked) $(cards)|$(cat "$T/journal" 2>/dev/null)" "2 The First is down after an update|"
begin; bus; : >"$T/late"; night app_down one >/dev/null; is "one that is kept late is not asked for again, and is one" "$(asked) $(cards)|$(cat "$T/journal" 2>/dev/null)" "1 The First is down after an update|"
heard >/dev/null; sed -i s/topic/moved/ "$H/settings.conf"; night send_word x >/dev/null; is "sent elsewhere: not followed" "$(heard | grep -c elsewhere)" 0
is "sent elsewhere: not sent, and the journal says so" "$(night send_word x) $(heard | grep -c moved) $(grep -c 'NOTIFY_URL did not go out' "$T/journal")" "1 2 2"
sed -i s/moved/half/ "$H/settings.conf"; is "an answer that is no 2xx: not sent" "$(night send_word x)" 1; heard >/dev/null
begin; for i in "http://10.0.0.1:$port" "https://127.0.0.1:$port" "http://127.0.0.1:$port@a.example" "http://127.0.0.1:$port/x" "http://localhost:$port" ""; do
  echo "$i" >"$T/bus.url"; rm -f "$T/curl.asked"; night card_up one x >/dev/null; is "the notices are only taken to this server: \"${i/$port/PORT}\"" "$(cat "$T/curl.asked" 2>/dev/null)" ""
done
rm "$T/bus.url"; is "no notices in this ZimaOS: no error" "$(night card_up one x)" 0
begin; bus; rm "$H/settings.conf"; night app_down one >/dev/null; is "no NOTIFY_URL: only the notice" "$(heard | grep -c topic) $(cards)" "0 The First is down after an update"
night app_down two >/dev/null; bash "$H/tidy" no-cards; is "all notices are taken away" "$(cards)" ""
is "names that begin alike, or differ in _: each its own notice" "$(night eval 'for i in a ab a_b axb A; do card_id $i; done' >/dev/null; sort -u "$T/said" | grep -cE '^tidyhome:app-down:[0-9a-f]{16}$')" 5

# --- a power cut between the disk and the word; and a person who puts it right, or takes the app away
begin; bus; printf 'one\tfell\t5\t0\tit did not come back after an update\n' >"$S/apps"; night tidy_run >/dev/null
is "not told before the power went: told the next night, once" "$(word) $(of state)" "The First is down after an update down"
night tidy_run >/dev/null; is "and not again" "$(word)" ""
box() { # STATE of the one container of "one"
  jq -n --arg d "$R/var/lib/casaos/apps/one" --argjson s "$1" '[{Id: "c1", Name: "/x", State: $s, Config: {Image: "a", Labels: {"com.docker.compose.project": "x", "com.docker.compose.service": "a", "com.docker.compose.project.working_dir": $d}}}]' >"$D/container.json"
}
box '{"Running": true, "Status": "restarting", "StartedAt": "1"}'; night tidy_run >/dev/null; is "it starts again and again: still down" "$(word)$(of state)" down
box '{"Running": true, "Status": "running", "StartedAt": "1", "Health": {"Status": "unhealthy"}}'; night tidy_run >/dev/null; is "it runs and is ill: still down" "$(word)$(of state)" down
box '{"Running": true, "Status": "running", "StartedAt": "1"}'
night eval 'sleep() { jq ".[0].State.StartedAt = \"2\"" "$D/container.json" >"$D/new"; mv "$D/new" "$D/container.json"; }; tidy_run' >/dev/null; is "a new start between two looks: still down" "$(word)$(of state)" down
echo UPDATE=0 >>"$H/settings.conf"; night tidy_run >/dev/null; is "a person put it right: told, without updates too" "$(word) $(lists) $(cards)" 'The First works again ["ok",null,[],[],[]] '
begin; bus; night app_down one >/dev/null; heard >/dev/null; rm -r "$R/var/lib/casaos/apps/one"; night tidy_run >/dev/null
is "it was taken away: no word, no notice" "$(word)$(cards)$(lists)" '["ok",null,[],[],[]]'
begin; night app_down one >/dev/null; mv "$R/var/lib/casaos/apps" "$T/apps.away"; night tidy_run >/dev/null; mv "$T/apps.away" "$R/var/lib/casaos/apps"
is "the folder of all apps is not there: nothing is forgotten" "$(one_of one)" "down it did not come back after an update"

# --- a word that did not go out is not forgotten
begin; bus; : >"$T/refuse"; sent() { heard | grep -c '^POST /topic'; }
night app_down one >/dev/null; night app_down two >/dev/null; is "two words did not go out: both are owed" "$(sent) $(sort "$S/owed" | xargs)" "4 one down two down"
night tidy_run >/dev/null; is "the same night: one try, not one for each" "$(sent)" 1
at "$DAY"; night tidy_run >/dev/null; is "the next night: one try" "$(sent) $(of state)" "1 down"
rm "$T/refuse"; at $((2 * DAY)); night tidy_run >/dev/null; is "it answers again: both are told" "$(word | sort | paste -sd,) $(wc -c <"$S/owed")" "The First is down after an update,Мой дом is down after an update 0"
at $((3 * DAY)); night tidy_run >/dev/null; is "and not again" "$(sent)" 0
: >"$T/refuse"; night app_up one >/dev/null; is "that it works again is owed too" "$(sent) $(xargs <"$S/owed") $(one_of one)" "2 one up ok"
rm "$T/refuse"; at $((4 * DAY)); night tidy_run >/dev/null; is "and told" "$(word)" "The First works again"
begin; : >"$T/refuse"; night app_down one >/dev/null; rm "$T/refuse"; heard >/dev/null; night app_up one >/dev/null; night tidy_run >/dev/null
is "it works again before anybody heard: not a word" "$(sent)$(xargs <"$S/owed")" 0
begin; night app_down one >/dev/null; : >"$T/refuse"; night app_up one >/dev/null; rm "$T/refuse"; heard >/dev/null; night app_down one >/dev/null
is "down once more before anybody heard that it worked: not a word" "$(sent)$(xargs <"$S/owed") $(of state)" "0 down"
begin; : >"$T/refuse"; night app_down one >/dev/null; rm "$T/refuse"; heard >/dev/null; rm -r "$R/var/lib/casaos/apps/one"; night tidy_run >/dev/null; is "it was taken away: nothing is owed" "$(sent)$(xargs <"$S/owed")" 0
begin; : >"$T/refuse"; night app_down one >/dev/null; rm "$T/refuse"; heard >/dev/null; echo TRASH_DAYS=9 >"$H/settings.conf"; night tidy_run >/dev/null; is "no address any more: nothing is owed" "$(ls "$S/owed" 2>/dev/null)" ""

begin; : >"$T/refuse"; night app_down one >/dev/null; night app_up two >/dev/null; night eval 'read_owed; owe two up' >/dev/null
for i in {1..6}; do at $((i * DAY)); night tidy_run >/dev/null; done; is "six nights in vain: both are still owed" "$(sort "$S/owed" | xargs)" "one down 6 two up 6"
heard >/dev/null; at $((7 * DAY)); night tidy_run >/dev/null; is "the seventh is the last one, and the journal says so" "$(sent) $(xargs <"$S/owed") $(grep -c 'for seven nights' "$T/journal")" "1 one down 7 2"
rm "$T/refuse"; at $((8 * DAY)); night tidy_run >/dev/null; is "after that none is tried" "$(sent) $(xargs <"$S/owed")" "0 one down 7"
night app_up one >/dev/null; is "nor that it works again: nobody heard that it was down" "$(sent)$(xargs <"$S/owed")" 0
begin; : >"$T/refuse"; night eval 'sync() { echo "${*##*/}" >>"$T/synced"; }; app_down one' >/dev/null; rm "$T/refuse"; is "what is owed is on the disk" "$(grep -cx 'owed state' "$T/synced")" 1
is "no answer about a notice is no yes, whatever jq says to nothing" "$(night eval 'bus() { :; }; jq() { return 0; }; card_there x')" 2
begin; echo "it was cut off" >"$S/why"; night write_status off >/dev/null; night tidy_on >/dev/null; is "on again: the old reason is gone" "$(ls "$S/why" 2>/dev/null)" ""
night write_status off >/dev/null; exec 7>"$T/lock"; flock 7; night tidy_on >/dev/null; is "on again while somebody is at work: the word is theirs" "$(of state)" off; exec 7>&-; rm -f "$T/enabled" "$T/units/tidyhome-tidy.timer"

# --- the list is whole, or it is the old one: a program that is killed must not make it shorter
begin; night app_down one >/dev/null; night app_done two >/dev/null; cp "$S/apps" "$T/apps.good"
for i in awk cat sort grep sed jq; do printf '%s\n' '#!/bin/bash' 'kill -9 $$' >"$T/bin/$i"; done; chmod +x "$T/bin"/{awk,cat,sort,grep,sed,jq}
night app_done three >/dev/null; night only_down >/dev/null; night grow_stale >/dev/null; night write_status again >/dev/null
rm "$T/bin"/{awk,cat,sort,grep,sed,jq}; is "programs are killed: what is down is still down" "$(one_of one) $(of state)" "down it did not come back after an update down"
is "and nobody writes a list from a pipe" "$(grep -cE '[^|]\| *keep\b' src/tidy src/tidy-common.sh src/tidy-docker.sh src/tidy-trash.sh | xargs)" "src/tidy:0 src/tidy-common.sh:0 src/tidy-docker.sh:0 src/tidy-trash.sh:0"

# --- the state cannot be written
begin; : >"$T/journal"; mkdir "$S/apps.new"; night app_down one >/dev/null; rc="$(night app_down one)"; rmdir "$S/apps.new"
is "it cannot be written down: told all the same, a line in the journal, and 1" "$rc $(word | head -1) $(grep -c 'could not be written down' "$T/journal")" "1 The First is down after an update 2"
begin; night app_down one >/dev/null; heard >/dev/null; mkdir "$S/apps.new"; rc="$(night app_up one)"; rmdir "$S/apps.new"; is "that it works cannot be written down: not told, for the next night tells it" "$rc $(word) $(one_of one)" "1  down it did not come back after an update"
begin; night eval 'send_word() { of() { :; }; grep -o "\"state\":\"[a-z]*\"" "$STATE/status.json" >"$T/then"; }; app_down one' >/dev/null; is "the screen knows it before the word goes out" "$(cat "$T/then")" '"state":"down"'

# --- switched off: TidyHome looks after nothing, and says nothing of what it knew
begin; : >"$T/enabled"; : >"$T/units/tidyhome-tidy.timer"; night app_down one >/dev/null; night tidy_off >/dev/null; rm -f "$T/enabled"
is "off: nobody is called down, and no fault" "$(lists) $(night updates_told)$(cat "$T/said") $(night tidy_status) $(grep -c 'one is down' "$T/said")" '["off",null,[],[],[]] 0 0 0'
is "off: the list stays" "$(one_of one)" "down it did not come back after an update"
night tidy_on >/dev/null; : >"$T/enabled"; is "on again: what the list holds, until a night has looked" "$(lists) $(night updates_told)" '["down",null,["one"],[],[]] 1'
echo TIDY=0 >>"$H/settings.conf"; night tidy_run >/dev/null; is "TIDY=0: the same as off" "$(lists) $(night updates_told) $(one_of one)" '["off",null,[],[],[]] 0 down it did not come back after an update'
rm -f "$T/enabled" "$T/units/tidyhome-tidy.timer"
begin; bus; night app_down one >/dev/null; rm -r "$R/var/lib/casaos/apps/one"; echo UPDATE=0 >>"$H/settings.conf"; night tidy_run >/dev/null; is "removed while updates are off: its card goes too" "$(cards)$(lists)" '["ok",null,[],[],[]]'
begin; echo UPDATE=0 >>"$H/settings.conf"; night tidy_run >/dev/null; is "updates are off from the start: no list is made" "$(ls "$S/apps" 2>/dev/null)" ""
begin; : >"$T/refuse"; night app_down one >/dev/null; rm "$T/refuse"; heard >/dev/null; mv "$S/apps" "$T/apps.kept"; mkdir "$S/apps"; night send_owed >/dev/null; rmdir "$S/apps"; mv "$T/apps.kept" "$S/apps"
is "the list cannot be read: nothing said, nothing forgotten" "$(sent) $(xargs <"$S/owed")" "0 one down"
begin; : >"$T/units/tidyhome-tidy.timer"; night app_down one >/dev/null; night tidy_off >/dev/null; night tidy_on >/dev/null; : >"$T/enabled"
is "on again with an app that is down: the line speaks of no night" "$(night eval 'systemctl() { case "$1" in is-enabled) echo enabled ;; is-active) echo active ;; esac; }; tidy_line' >/dev/null; cat "$T/said")" "on, no night yet"
rm -f "$T/enabled" "$T/units/tidyhome-tidy.timer"

# --- the last night of a version before 1.4.0
begin; rm "$S/night"; night app_down one >/dev/null; night app_up one >/dev/null; is "the word of an older version outlives an app that was down in between" "$(lists)" '["ok",null,[],[],[]]'

# --- too long without an update: 14 nights, 3 without the registry
begin; tries() { local d; for ((d = $1; d <= $2; d++)); do at $((d * DAY - (d % 2) * 1700)); night app_failed one "${3:-it failed}" "${4:-0}" >/dev/null; night tidy_run >/dev/null; done; }
tries 1 14; is "13 nights: not yet" "$(lists)" '["ok",null,[],[],[]]'
tries 15 15; is "14 nights: behind, and why" "$(lists) $(cat "$S/reasons")" '["stale",null,[],["one"],[]] one	it failed'
at $((16 * DAY)); night app_done one >/dev/null; night tidy_run >/dev/null; is "updated: all is well" "$(lists)" '["ok",null,[],[],[]]'
begin; tries 1 3 "its registry was not reached" 1; is "2 nights without the registry: not yet" "$(of state)" ok
tries 4 4 "its registry was not reached" 1; is "3 nights without the registry" "$(of state)" stale
begin; tries 1 2 "its registry was not reached" 1; tries 3 3; tries 4 5 "its registry was not reached" 1; is "reached in between: the three nights begin anew" "$(of state)" ok
begin; tries 1 1; for d in {2..15}; do at $((d * DAY)); night tidy_run >/dev/null; done; is "a night that only waits does not count as an update" "$(of state)" stale
begin; tries 1 1; at $((60 * DAY)); night tidy_run >/dev/null; is "the clock ran ahead: not behind for that" "$(of state)" unknown
for d in 61 62; do at $((d * DAY)); night tidy_run >/dev/null; done; is "nor after it: the days jumped over are none" "$(of state)" ok
begin; tries 1 15; echo UPDATE=0 >"$H/settings.conf"; night tidy_run >/dev/null; is "UPDATE=0: nobody is behind" "$(lists)" '["ok",null,[],[],[]]'
rm "$H/settings.conf"; at $((90 * DAY)); night tidy_run >/dev/null; tries 91 92; is "on again after months: it begins anew" "$(of state)" ok

# --- one that cannot be updated, one that is being updated
begin; night app_failed one x >/dev/null; night app_skipped one $'its data\tare in\na volume' >/dev/null; night tidy_run >/dev/null
is "it cannot be updated: no fault, and why" "$(lists) $(cat "$S/reasons")" '["ok",null,[],[],["one"]] one	its data are in a volume'
night app_moving two >/dev/null; is "one is being updated" "$(lists) $([ "$(cut -d" " -f1 "$S/pid")" -gt 1 ] && echo pid)" '["busy","two",[],[],["one"]] pid'
echo $$ >"$S/pid"; mkdir -p "$T/noproc/$$"; echo "9000.1 1" >"$T/noproc/uptime"   # the number alone, as an earlier build wrote it: there the age counts
sed -i "s/^{\"at\":[0-9]*/{\"at\":$((base - 9999))/" "$S/status.json"; night eval 'PROC="$T/noproc"; tidy_status' >/dev/null; is "status: the server started anew since: nothing is being updated" "$(grep -c '^Being updated now' "$T/said")" 0
sed -i "s/^{\"at\":[0-9]*/{\"at\":$base/" "$S/status.json"; night eval 'PROC="$T/noproc"; tidy_status' >/dev/null; is "status: which one it is" "$(grep -c '^Being updated now: two$' "$T/said")" 1
night app_moving >/dev/null; is "no more: the night is as it was" "$(lists) $(of at)" "[\"ok\",null,[],[],[\"one\"]] $base"
# Whoever stops, moves or starts an app says so, and it is over with every way out.
seen() { night eval 'note() { jq -c "[.state, .moving]" "$STATE/status.json" 2>/dev/null >>"$T/seen" || echo none >>"$T/seen"; }; work() { note; return 3; }; '"$1" >"$T/rc"; echo "$(cat "$T/rc") $(xargs <"$T/seen")"; rm -f "$T/seen"; }
is "an app is being changed: the screen knows, WHY and the answer stay, and then it is over" "$(seen 'WHY=mine; while_moving two work; rc=$?; note; echo "$WHY" >>"$T/seen"; (exit $rc)')" '3 [busy,two] [ok,null] mine'
is "a part of it ends, or the list is written: the whole goes on" "$(seen 'all() { while_moving two work; note; write_status again; note; while_moving one work; note; }; while_moving two all; note')" "0 [busy,two] [busy,two] [busy,two] [busy,one] [busy,two] [ok,null]"
is "in a night: after it the night is at work" "$(seen 'NIGHT=1; while_moving two work; note')" "0 [busy,two] [busy,null]"
night write_status off >/dev/null; is "switched off: what was cut off is finished all the same, and then it is off again" "$(seen 'while_moving two work; note')" "0 [busy,two] [off,null]"
night write_status ok >/dev/null; mkdir "$S/status.json.new"; is "it cannot be written: the work is done all the same" "$(seen 'while_moving two work')" "3 [ok,null]"; rmdir "$S/status.json.new"
mv "$S/apps" "$T/apps.was"; mkdir "$S/apps"; is "the list of the apps cannot be read: the screen knows, and it is over" "$(seen 'while_moving two work; note')" "0 [busy,two] [ok,null]"; rmdir "$S/apps"; mv "$T/apps.was" "$S/apps"
was="$(cat "$S/apps")"; rm -f "$S"/{night,status.json}; : >"$S/apps"; is "no night has ever been: the screen knows, and then there is no status again" "$(seen 'while_moving two work; note')" "0 [busy,two] none"
at $((-5 * DAY)); night write_status ok >/dev/null; at 0; night eval 'while_moving two eval "cp \"\$STATE/status.json\" \"\$T/then\""' >/dev/null; is "the last night was long ago: the word is of now, or it would count for nothing" "$(grep -o '"at":[0-9]*' "$T/then") $(of at)" "\"at\":$base $((base - 5 * DAY))"
echo "$was" >"$S/apps"; night write_status ok >/dev/null
for sign in "TERM 143" "INT 130"; do
  is "told to stop by ${sign% *}: it is over" "$(env --default-signal=INT bash -c '. "$1/tidy"; tidy_settings; begin_work; clear_desk() { :; }; stop() { cp "$STATE/status.json" "$T/then"; kill -'"${sign% *}"' $$; sleep 1; }; while_moving two stop' _ "$H" >/dev/null 2>&1; echo $?) $(grep -o '"moving":[^,]*' "$T/then") $(lists)" "${sign#* } \"moving\":\"two\" [\"ok\",null,[],[],[\"one\"]]"
done
# In a shell beside it, as the watcher of src/tidy-update.sh is one.
: >"$T/go"; is "who watches for a program that was killed says it is at work itself" "$(TIDYHOME_PROC=/proc bash -c '. "$1/tidy"; tidy_settings; begin_work; clear_desk() { :; }; ( while [ -e "$T/go" ]; do sleep 0.1; done; while_moving two eval "last_night; echo \"\$night\" >\"\$T/then\"" ) </dev/null >/dev/null 2>&1 & kill -KILL $$' _ "$H" >/dev/null 2>&1; sleep 1; rm "$T/go"; sleep 2; grep -o '"moving":[^,]*' "$T/then") $(lists)" '"moving":"two" ["ok",null,[],[],["one"]]'
night app_moving two >/dev/null; night tidy_rest >/dev/null; is "after a KILL: what the unit does then takes the name away" "$(lists)" '["ok",null,[],[],["one"]]'
for i in ../one 'a b' 'a"b' ''; do night app_skipped "$i" x >/dev/null; done; is "a name that is no folder of an app is not written down" "$(cut -f1 "$S/apps")" one
fresh; docks; app one </dev/null; night app_down one >/dev/null; is "down before the first night" "$(lists)" '["down",null,["one"],[],[]]'

# --- what people read. In "check" no names: it is pasted into public issues
: >"$T/enabled"; : >"$T/units/tidyhome-tidy.timer"
told_now() { night "${1:-updates_told}"; cat "$T/said"; }
begin; rm "$T/enabled"; is "switched off by hand: not a word that apps are updated" "$(told_now)" 0; : >"$T/enabled"
is "no app yet" "$(told_now)" $'0\nUpdates of apps: no app was looked at yet.'
night app_done one >/dev/null; is "all of them" "$(told_now)" $'0\nUpdates of apps: 1 updates itself, 0 do not.'
night app_done two >/dev/null; night app_skipped three "it is switched off" >/dev/null
is "some do not" "$(told_now)" $'0\nUpdates of apps: 2 update themselves, 1 does not. Which and why: sudo /etc/tidyhome/tidyhome tidy status'
night app_down one >/dev/null
is "one is down: a fault, without its name" "$(told_now | head -2)" $'1\n1 app is down after an update and did not come back. Which one: sudo /etc/tidyhome/tidyhome tidy status'
is "status: the names, and a fault too" "$(told_now tidy_status | grep -E '^[01]$|^  ' | xargs)" "1 one is down: it did not come back after an update three is not updated: it is switched off"
is "status: where a message goes, without the secret part" "$(grep -c "a message goes to http://127.0.0.1:$port\$" "$T/said")$(grep -c topic "$T/said")" 10
night app_down two >/dev/null; is "two are down" "$(told_now | sed -n 2p | cut -c1-20)" "2 apps are down afte"
printf 'UPDATE=0\nNOTIFY_URL=nowhere\n' >"$H/settings.conf"; is "UPDATE=0, and an address that is none" "$(told_now | tail -2)" $'Updates of apps: off, settings.conf says so (UPDATE).\nNOTIFY_URL in settings.conf is not an address TidyHome can use: no message goes out.'
echo UPDATE_SKIP=thre >"$H/settings.conf"; is "a name that is no app here" "$(told_now | tail -1)" "UPDATE_SKIP in settings.conf: 1 name is no app here. An app is named there as its folder in ZimaOS is."

# --- the first night that updates, for the screen: a day after the first one
begin; export TZ=UTC; hour=$((base / DAY * DAY + 4 * 3600 + 1800)); echo TIDY_AT=04:30 >"$H/settings.conf"
first() { TIDYHOME_NOW="$1" night first_update >/dev/null; cat "$T/said"; }
is "nobody knows of updates yet" "$(first $((hour + 60)))" 0
for i in 0 1799; do echo $((hour + i)) >"$S/updates-since"; is "a night that began $i s after its hour: the next one" "$(first $((hour + i)))" $((hour + DAY)); done
echo $((hour + 36000)) >"$S/updates-since"; is "a night by hand in the afternoon: the one after the next" "$(first $((hour + 36001)))" $((hour + 2 * DAY))
is "it is over" "$(first $((hour + 3 * DAY)))" 0
echo $((hour + 1)) >"$S/updates-since"; echo "$((hour + 2)) $((5 * DAY)) 0 0" >"$S/clock"; sed -i d "$S/last"
is "days the clock jumped over are none" "$(first $((hour + 5 * DAY + 5)))" $((hour + 6 * DAY))
echo UPDATE=0 >>"$H/settings.conf"; is "UPDATE=0: none" "$(first $((hour + 5)))" 0
}

group_order() { # the order of a night, and what decides which app is looked at. The updates themselves have tests/update.test.sh and tests/move.test.sh
updates=1; docks; COPIED="$T/copies"; export TIDYHOME_COPIES="$COPIED"
printf '%s\n' '#!/bin/bash' 'echo "${*:4}" >>"$T/journal"' >"$T/bin/logger"; chmod +x "$T/bin/logger"
# In the place of the finished pieces: each writes down that it was called. What an app does stands in $T/does.APP, to be read as a script.
cat >"$T/pieces" <<'X'
note() { echo "$*" >>"$T/steps"; }
finish_rest() { note "rest${1:+ $1}"; [ ! -e "$T/rest.fails" ] || { WHY="it is paused, and Docker does not let it go on"; return 1; }; }
finish_all() { note "all${1:+ $1}"; [ ! -e "$T/all.does" ] || . "$T/all.does"; }
update_app() { local rc=0; WHY="it has the newest version" UNREACHED=0; note "$1"; [ ! -e "$T/does.$1" ] || . "$T/does.$1" || rc=$?; [ $rc != 0 ] || app_done "$1"; return $rc; }
still_works() { note "still $1"; [ "${2:-}" = "$(cat "$COPIES/kept/$1/started")" ] || note "without the number of its update"; [ ! -e "$T/still.$1" ] || . "$T/still.$1"; }
unused() { note "unused [$1]"; }
clean_one() { note clean; printf '1000\timage\tx\n'; }
X
hour() { night eval '. "$T/pieces"; '"${1:-tidy_run}"; }   # with those pieces, "steps" as the settings of the group say
did() { hour "$@" >/dev/null; called; }
journaled() { cat "$T/journal" 2>/dev/null; rm -f "$T/journal"; }
anew() { rm -rf "${S:?}" "$COPIED" "$T"/{does,still}.* "$T"/{all.does,rest.fails,journal,docker.silent} "$H"/{settings.conf,from-module}; docks; mkdir -p "$R/DATA/AppData"; echo "5000.1 1" >"$T/proc/uptime"; for i in a b c; do app "$i" </dev/null; done; at 0; did >/dev/null; at "$DAY"; rm -f "$T/journal"; }
word_of() { awk -F'\t' -v n="$1" '$1 == n { print $2, $5 }' "$S/apps"; }
moved() { printf 'since_when updated "%s" "$CLOCK"; mkdir -p "$COPIES/kept/%s"; echo "$EPOCHSECONDS-$RANDOM" >"$COPIES/kept/%s/started"; : >"$COPIES/kept/%s/good"; MOVED=1 WHY="it has a new version"\n' "$1" "$1" "$1" "$1" >"$T/does.$1"; }
steps="clean_one clean_fetched"

# --- a day of grace, then all in their order
for i in c a b; do app "$i" </dev/null; done; at 0
is "the first night: what was cut off, the clean-up, and no app yet" "$(did)" "rest all clean unused [] "
is "the first night: when it was is written down" "$(cat "$S/updates-since") $(of state)" "$base ok"
is "the first night: and that is told" "$(says 'No app is updated yet')" 1
at $((DAY - 1900)); is "a night before the day is over: none yet" "$(did)" "rest all clean unused [] "
at $((DAY - 1700)); is "the next night, half an hour early: all of them, before the clean-up" "$(did)" "rest all a b c clean unused [] "
is "installed again: the day does not begin anew" "$(cat "$S/updates-since")" "$base"
is "one line for each app in the journal" "$(journaled)" $'a: it has the newest version\nb: it has the newest version\nc: it has the newest version'
is "and for the person who waits" "$(says '^  a: it has the newest version$')" 1
# What the unit prints is in the journal with its name for sure; a line of "logger" may be there without it.
in_unit() { JOURNAL_STREAM="$(stat -c %d:%i "$T/said")" hour "to_unit; tidy_run"; }
in_unit >/dev/null; is "in the unit each line stands there once, printed by the night itself" "$(says '^a: it has') $(says '^  a:') $(journaled | grep -c '^a:')" "1 0 0"
JOURNAL_STREAM=8:1 hour "to_unit; tidy_run" >/dev/null; is "by hand, in a terminal that a service has opened: as everywhere" "$(says '^a:') $(says '^  a:') $(journaled | grep -c '^a:')" "0 1 1"
echo $((base + 90 * DAY)) >"$S/updates-since"; is "a day that lies ahead begins anew" "$(did)" "rest all clean unused [] "

# --- who has waited longest
anew; printf '%s\t%s\n' $((base - 50)) a $((base - 900)) b $((base - 70)) c >"$S/seen-looked"
is "the one that has waited longest is the first" "$(did)" "rest all b c a clean unused [] "
app d </dev/null; at $((2 * DAY)); is "a new one comes before all" "$(did)" "rest all d a b c clean unused [] "
anew; echo 'kill -9 $BASHPID' >"$T/does.a"; hour >/dev/null 2>&1; at $((2 * DAY)); is "one that ends the night is not the first again" "$(did)" "rest all b c a "

# --- a program that updates need is gone, or does not do what it must
is "each program that updates need works here" "$(night eval 'for i in "${NEEDED[@]}"; do does "$i" || echo "$i"; done' >/dev/null; cat "$T/said")" ""
for i in awk cat cmp curl cut date df du find grep head jq realpath rsync sed sha256sum sort stat tail timeout tr wc; do
  for how in "exit 0" "exit 1" "echo 0"; do
    is "$i with \"$how\" does not work" "$(mkdir "$T/ill"; printf '#!/bin/sh\n%s\n' "$how" >"$T/ill/$i"; /bin/chmod +x "$T/ill/$i"; PATH="$T/ill:$PATH"; hash -r; night does "$i"; /bin/rm -r "$T/ill")" 1; done; done
is "one that is not there does not either" "$(night does no-such-program)" 1
ill() { mkdir -p "$T/ill"; printf '#!/bin/sh\n%s\n' "$2" >"$T/ill/$1"; chmod +x "$T/ill/$1"; }   # PROGRAM WHAT: from now on it does only that
did_ill() { ( PATH="$T/ill:$PATH"; hour >/dev/null ); called; }
anew; ill sort 'exit 0'; is "sort says nothing: no app is updated, and nothing is deleted" "$(did_ill) $(of state)" "rest  unknown"
is "and the reason names it" "$(cat "$S/why") $(says '^No app is updated: the program sort is missing')" "the program sort is missing or does not work as it must, so no app was updated and nothing deleted 1"
rm -r "$T/ill"; at $((2 * DAY)); is "it works again: the next night updates" "$(did) $(of state)" "rest all a b c clean unused []  ok"
anew; ill curl 'exit 1'; is "without curl what was cut off is finished all the same" "$(did_ill) $(of state)" "rest all clean unused []  unknown"
echo UPDATE=0 >"$H/settings.conf"; is "UPDATE=0: nobody needs it" "$(did_ill) $(of state)" "rest all clean unused []  ok"
ill awk 'exit 0'; is "but the clean-up judges with its own: with UPDATE=0 nothing is deleted either" "$(did_ill) $(of state) $(cat "$S/why")" "rest  unknown the program awk is missing or does not work as it must, so nothing was deleted"
( PATH="$T/ill:$PATH"; hour tidy_dry >/dev/null ); is "and a dry run says so" "$(called)$(says 'Not finished: the program awk is missing')" 1; rm "$T/ill/awk"
ill sed 'exit 0'; is "nor without sed, which takes the numbers of images out of the files" "$(did_ill) $(cat "$S/why")" "rest  the program sed is missing or does not work as it must, so nothing was deleted"; rm "$T/ill/sed"
ill stat '[ "$LC_ALL" = C ] && exec /usr/bin/stat "$@"; echo Verzeichnis'
is "a server that speaks another language: its programs are asked in English" "$(unset LC_ALL; PATH="$T/ill:$PATH"; hash -r; night does stat)" 0; rm "$T/ill/stat"
anew; ill jq 'exit 0'; mkdir -p "$COPIED/kept/a"; printf '%064d\n' 1 >"$COPIED/kept/a/started"; echo x >"$COPIED/kept/a/begun"
is "an update was cut off, and the way back lacks a program: what is paused goes on, the rest waits, and the journal says why" \
  "$(did_ill) $(journaled | grep -c 'still not finished: the program jq is missing') $(grep -c 'the program jq.*still not finished' "$S/why")" "rest  1 1"
rm -r "$T/ill"; ill du 'exit 1'
is "the way back measures with du too: without it the rest waits as well" "$(did_ill) $(journaled | grep -c 'still not finished: the program du is missing')" "rest  1"
rm -r "$T/ill"

# --- what a failure stops
anew; echo 'WHY="it does not start"; app_failed b "$WHY"; return 1' >"$T/does.b"
is "one update fails: the others and the clean-up go on" "$(did) $(of state)" "rest all a b c clean unused []  ok"
is "and why stands in the list" "$(word_of b)" "failed it does not start"
anew; echo 'echo "9999.0 1" >"$T/proc/uptime"; WHY="it had the time"' >"$T/does.a"
is "less than four hours: the next one" "$(did)" "rest all a b c clean unused [] "; echo "5000.1 1" >"$T/proc/uptime"
anew; echo 'echo "19400.1 1" >"$T/proc/uptime"' >"$T/does.b"
is "four hours: no other app, and the clean-up" "$(did)" "rest all a b clean unused [] "; echo "5000.1 1" >"$T/proc/uptime"
is "and the journal says who waits" "$(journaled | grep '^c')" "c: it waits for the next night, this one has lasted for four hours"
at $((2 * DAY)); is "and it is the first of the next night" "$(did)" "rest all c a b clean unused [] "
# The night began at 5000: it may begin with another app until 19400. An app whose health check comes late is waited for three times.
slow() { echo '{"name": "x", "services": {"x": {"image": "x"}}}' | app "$1" spec.json; jq -c --arg at "$R/var/lib/casaos/apps/$1" --argjson every "$2" '. + [{Id: "slow", State: {Status: "running"}, Config: {Image: "x", Labels: {"com.docker.compose.project.working_dir": $at, "com.docker.compose.service": "x"}, Healthcheck: {Test: ["CMD", "x"], Interval: ($every * 1000000000), Timeout: 5000000000}}}]' "$D/container.json" >"$D/new" && mv "$D/new" "$D/container.json"; }
for i in "1490 14950 waits" "1490 14800 goes" "590 18000 goes" "3600 18000 goes"; do read -r every up how <<<"$i"
  anew; echo "echo \"$up.0 1\" >\"\$T/proc/uptime\"; WHY=\"it had the time\"" >"$T/does.a"; slow b "$every"
  is "its check comes every $every s, and the night has lasted $((up - 5000)) s: it $how" "$(did)" "rest all a$([ "$how" = waits ] || echo " b") c clean unused [] "; done
echo "5000.1 1" >"$T/proc/uptime"

# --- a profile of the home screen that is there and cannot be read: its user may have left out any app
torn_page() { mkdir -p "$T/profiles/1"; echo '{"skip":["b"' >"$T/profiles/1/tidyhome.json"; }
anew; torn_page; is "a profile that cannot be read: no app is updated, and the clean-up goes on" "$(did) $(of state)" "rest all clean unused []  unknown"
is "and the reason names it" "$(cat "$S/why")" "the saved settings of the home screen (layout, apps left out) cannot be read for one user of this server; to mend it each user changes something in them, which saves them anew, so no app was updated"
mkdir -p "$T/lock-apps"; : >"$T/lock-apps/of a night"
: >"$T/enabled"; hour tidy_dry >/dev/null; is "a dry run says so too" "$(says '^No app would be updated: the saved settings of the home screen')" 1
is "and the folder of a night at work stays" "$(ls "$T/lock-apps") $(ls -d "$T"/lock-dry-* 2>/dev/null)" "of a night "; rm -r "$T/lock-apps"
rm -r "$T/profiles"; at $((2 * DAY)); is "it is whole again: they are updated" "$(did) $(of state)" "rest all a b c clean unused []  ok"
anew; { declare -f torn_page; echo 'torn_page; still_wanted c && note moved; return 1'; } >"$T/does.c"
is "it breaks while the last app is tried: that one is not moved, and the night says so" "$(did) $(of state) $(grep -c '^the saved settings of the home screen .* saves them anew, so an app was not updated$' "$S/why")" "rest all a b c clean unused []  unknown 1"
rm -r "$T/profiles"; anew; { declare -f torn_page; echo torn_page; } >"$T/does.c"
is "it breaks when the last app is done: the night says so" "$(did) $(of state) $(grep -c '^the saved settings of the home screen .* saves them anew, so it is not known which apps are left out now$' "$S/why")" "rest all a b c clean unused []  unknown 1"
rm -r "$T/profiles"
anew; { declare -f torn_page; echo 'torn_page; WHY="it was looked at"'; } >"$T/does.a"; is "it breaks in the middle of the night: no other app" "$(did) $(cat "$S/why")" "rest all a clean unused []  the saved settings of the home screen (layout, apps left out) cannot be read for one user of this server; to mend it each user changes something in them, which saves them anew, so from then on no app was updated"
rm -r "$T/profiles"

# --- switches: what was cut off is finished whatever they say
anew; echo UPDATE=0 >"$H/settings.conf"; is "UPDATE=0: no app, but what was cut off, and the clean-up" "$(did) $(of state)" "rest all clean unused []  ok"
echo TIDY=0 >"$H/settings.conf"; is "TIDY=0: only what was cut off" "$(did) $(of state)" "rest all  off"
rm "$H/settings.conf"; : >"$H/from-module"; is "the module was removed: only what was cut off" "$(did) $(of state)" "rest all  off"; rm "$H/from-module"
echo UPDATE_SKIP=b >"$H/settings.conf"; is "a name that is left out: it is not touched, but what was cut off is finished" "$(did) $(word_of b)" "rest all a c clean unused []  skipped UPDATE_SKIP in the settings leaves it out"
rm -r "$S"; echo UPDATE=0 >"$H/settings.conf"; at 0; hour >/dev/null; is "UPDATE=0 from the start: the day begins all the same" "$(cat "$S/updates-since")" "$base"
anew; printf 'app_down a; app_done b\n' >"$T/all.does"; echo TIDY=0 >"$H/settings.conf"; hour >/dev/null
is "TIDY=0: nothing to finish, and nothing was done" "$(says 'nothing was done')" 1
echo x >"$S/frozen"; hour >/dev/null; is "TIDY=0: something was finished, and nothing else was done" "$(says 'nothing else was done')" 1
is "TIDY=0: what became of the apps that were finished is written down" "$(word_of a | cut -d' ' -f1) $(of state)" "down off"
anew; : >"$T/rest.fails"; is "a container stays paused: no app is touched, the clean-up goes on" "$(did) $(of state)" "rest all clean unused []  unknown"
is "and it is said why" "$(cat "$S/why") | $(journaled)" "what an update has left could not be put right | Of an update that was cut off: it is paused, and Docker does not let it go on"

# --- an update that is still not finished
unfinished_yet="an update of an app is still not finished"
anew; echo 'return 1' >"$T/all.does"; is "it could not be finished: the others are updated, and the night is no good one" "$(did) $(of state) $(cat "$S/why")" "rest all a b c clean unused []  unknown $unfinished_yet"
is "and it is said" "$(says "^Not finished: $unfinished_yet\. ")" 1
anew; echo 'mkdir -p "$COPIES/kept/b"; : >"$COPIES/kept/b/started"; WHY="whether it works is not known yet"; return 1' >"$T/does.b"
is "not known yet at its end: neither" "$(did) $(of state) $(cat "$S/why")" "rest all a b c clean unused []  unknown $unfinished_yet"
anew; echo 'return 1' >"$T/all.does"; at $((-20 * DAY)); hour >/dev/null; is "with a wrong clock both are told" "$(grep -c "^the clock .*, and $unfinished_yet$" "$S/why") $(of state)" "1 unknown"

# --- left out while the night is at work, in the file, as a person does it
anew; echo 'echo UPDATE_SKIP=c >"$HERE/settings.conf"' >"$T/does.a"
is "left out while another one is updated: it is not touched any more" "$(did)$(jq -c .skipped "$S/status.json")" 'rest all a b clean unused [] ["c"]'
anew; echo 'echo UPDATE_SKIP=a >"$HERE/settings.conf"' >"$T/does.c"; hour >/dev/null
is "left out after its turn: the status knows it" "$(jq -c .skipped "$S/status.json") $(word_of a)" '["a"] skipped UPDATE_SKIP in the settings leaves it out'
anew; echo UPDATE_SKIP=a >"$H/settings.conf"; echo 'echo UPDATE_SKIP=nobody >"$HERE/settings.conf"' >"$T/does.c"; hour >/dev/null
is "no longer left out after its turn: the status does not say it is" "$(jq -c .skipped "$S/status.json")" "[]"
# Somebody may be saving the file, or it is damaged: an app or a disk that was left out in it is never touched because of that.
export SLEPT="$T/slept"; patient='sleep() { [ "$1" = 5 ] || return 0; echo x >>"$SLEPT"; [ ! -e "$T/later" ] || { . "$T/later"; rm "$T/later"; }; }; '
so=", so from then on no app was updated and nothing deleted"
doubt() { # WHAT DOES SENTENCE: during the update of "a" that is done to the file, and it stays so
  anew; rm -f "$SLEPT" "$T/later"; printf 'UPDATE_SKIP=c\nTRASH_SKIP=Films\n' >"$H/settings.conf"; echo "$2" >"$T/does.a"
  is "settings.conf $1: no other app, no clean-up, and why" "$(did "$patient tidy_run") $(of state) $(cat "$S/why") $(says "^No other app is updated: $3\.")" "rest all a  unknown $3$so 1"
}
doubt "is empty" ': >"$HERE/settings.conf"' "settings.conf is empty (delete it if nothing is to be set)"
is "it was given a minute" "$(wc -l <"$SLEPT")" 12
doubt "is gone" 'rm "$HERE/settings.conf"' "settings.conf is gone"
spoilt="settings.conf cannot be read, is damaged or is being written all the time"
doubt "is full of zero bytes" 'head -c 300 /dev/zero >"$HERE/settings.conf"' "$spoilt"
doubt "has some of them" 'printf "UPDATE_SKIP=c\n\0\0" >"$HERE/settings.conf"' "$spoilt"
doubt "is a folder" 'rm "$HERE/settings.conf"; mkdir "$HERE/settings.conf"' "settings.conf is no file"; rmdir "$H/settings.conf"
anew; rm -f "$SLEPT"; echo UPDATE_SKIP=c >"$H/settings.conf"; echo ': >"$HERE/settings.conf"' >"$T/does.a"; echo 'echo UPDATE_SKIP=b >"$HERE/settings.conf"' >"$T/later"
is "it is empty for a moment, for somebody saves it: what they wrote counts" "$(did "$patient tidy_run") $(of state) $(wc -l <"$SLEPT")" "rest all a c clean unused []  ok 1"
anew; rm -f "$SLEPT"; echo UPDATE_SKIP=c >"$H/settings.conf"; echo 'printf "UPDATE_SK" >"$HERE/settings.conf"; echo "echo UPDATE_SKIP=b,c >$HERE/settings.conf" >"$T/later"' >"$T/does.a"
is "half of it is written: only a file that has been at rest for five seconds is believed" "$(did "$patient REST=5; tidy_run") $(of state)" "rest all a clean unused []  ok"
anew; rm -f "$SLEPT"; echo UPDATE_SKIP=c >"$H/settings.conf"; echo 'printf "UPDATE_SK" >"$HERE/settings.conf"; echo "echo UPDATE_SKIP=b,c >$HERE/settings.conf" >"$T/later"; unset EPOCHSECONDS; EPOCHSECONDS=$(($(date +%s) + 600))' >"$T/does.a"
is "half of it is written, and the clock is set forward just then: it is not believed either" "$(did "$patient REST=5; tidy_run") $(of state)" "rest all a clean unused []  ok"
anew; rm -f "$SLEPT"; echo UPDATE_SKIP=c >"$H/settings.conf"; is "what was at rest once is not waited for again" "$(did "$patient REST=5; tidy_run") $(wc -l <"$SLEPT")" "rest all a b clean unused []  1"
anew; rm -f "$SLEPT"; echo UPDATE_SKIP=c >"$H/settings.conf"; touch -d "+3 days" "$H/settings.conf"
is "its time lies ahead, for the clock was set back: five seconds without a change are enough" "$(did "$patient REST=5; tidy_run") $(of state)" "rest all a b clean unused []  ok"
for sign in "with a value|\xef\xbb\xbfUPDATE_SKIP=b\n|rest all a c clean unused []  ok" "alone: that is empty|\xef\xbb\xbf|rest all  unknown"; do
  anew; printf %b "$(cut -d'|' -f2 <<<"$sign")" >"$H/settings.conf"; is "the mark of Windows before the first line, ${sign%%|*}" "$(did "$patient tidy_run") $(of state)" "${sign##*|}"
done
anew; : >"$H/settings.conf"; is "empty from the start, as a power cut may leave it: nothing is updated or deleted" "$(did "$patient tidy_run") $(of state)" "rest all  unknown"
anew; mkdir "$H/settings.conf"; is "a folder in its place from the start: what was cut off is finished, and nothing else is done" "$(did) $(of state) $(cat "$S/why")" "rest all  unknown settings.conf is no file$so"
is "and a dry run says so" "$(hour tidy_dry) $(says '^Nothing would be deleted, and no app updated: settings.conf is no file\.$')" "0 1"
is "and the command for the person does not break either" "$(bash "$H/tidyhome" version 2>&1)" "$(bash src/tidyhome version)"; rmdir "$H/settings.conf"
anew; night app_down b >/dev/null; head -c 300 /dev/zero >"$H/settings.conf"; printf 'b\tdown\n' >"$S/owed"; is "damaged from the start: the same, and what is owed is kept" "$(did "$patient tidy_run") $(of state) $(cut -f1,2 "$S/owed" | xargs)" "rest all  down b down"
anew; rm -r "$R/DATA"; is "/DATA is not there: no app, and no good night" "$(did) $(of state) $(cat "$S/why")" "rest all clean unused []  unknown the folder /DATA is not there, or nothing is in it"
anew; echo 'echo UPDATE=0 >"$HERE/settings.conf"' >"$T/does.a"
is "UPDATE=0 meanwhile: no other app, and the clean-up" "$(did) $(of state) $(jq -c .update "$S/status.json") $(says '^No other app is updated: ')" "rest all a clean unused []  ok 0 1"
anew; moved a; echo 'echo TIDY=0 >"$HERE/settings.conf"' >>"$T/does.a"
is "TIDY=0 meanwhile: no other app and no clean-up, but the last look" "$(did) $(of state) $(ls "$S/why" 2>/dev/null)" "rest all a still a  off "
anew; echo 'echo TIDY=0 >"$HERE/settings.conf"' >"$T/does.c"; is "TIDY=0 while the last app is updated: no clean-up" "$(did) $(of state)" "rest all a b c  off"
anew; flock "$T/lock" bash -c 'sleep 1; echo TIDY=0 >"$1"' _ "$H/settings.conf" & sleep 0.5; is "TIDY=0 while the night waits for the lock: nothing" "$(did) $(of state)" "rest all  off"; wait
anew; echo 'app_skipped a "it is switched off"; return 1' >"$T/does.a"; hour >/dev/null
is "one that cannot be updated stays in the list" "$(jq -c .skipped "$S/status.json") $(word_of a)" '["a"] skipped it is switched off'

# --- one whose present version cannot be tried
anew; echo 'UNTRIED=1 WHY="no proof"; app_skipped b "$WHY"; return 1' >"$T/does.b"; hour >/dev/null; rm "$T/does.b"
at $((2 * DAY)); is "it could not be tried: it is not looked at the night after" "$(did) $(word_of b)" "rest all a c clean unused []  skipped no proof"
for i in 3 4 5 6 7; do at $((i * DAY)); hour >/dev/null; done; is "nor on the sixth" "$(called)" "rest all a c clean unused [] "
at $((8 * DAY - 1700)); is "a week later it is" "$(did)" "rest all b a c clean unused [] "
anew; echo "$((base + DAY))	b" >"$S/seen-untried"; night eval 'read_clock; DRY=0; can_try b' >/dev/null; is "tried by hand with success: the week is over" "$(did)" "rest all a b c clean unused [] "
anew; echo "$((base + DAY))	b" >"$S/seen-untried"; is "the list knows nothing of it: it says so much" "$(did) $(word_of b)" "rest all a c clean unused []  skipped it could not be tried on a copy a short time ago"
anew; echo "$((base - 8 * DAY))	b" >"$S/seen-untried"; echo 'UNTRIED=0' >"$T/does.b"; hour >/dev/null; is "its present version works on a copy: the mark goes" "$(grep -c b "$S/seen-untried")" 0

# --- a server that was just started
early='sleep() { echo "$(($(ticks) + ${1%.*})).0 1" >"$T/proc/uptime"; echo "$1" >>"$T/slept"; }; '
anew; echo "300.5 1" >"$T/proc/uptime"; rm -f "$T/slept"
is "started five minutes ago: the apps wait until it was fifteen, and it says so once" "$(did "$early tidy_run") $(awk '{ s += $1 } END { print s }' "$T/slept") $(says 'has been up for 15 minutes')" "rest all a b c clean unused []  600 1"
anew; echo "300.5 1" >"$T/proc/uptime"; echo UPDATE=0 >"$H/settings.conf"; rm -f "$T/slept"; is "without updates nobody waits" "$(did "$early tidy_run") $(ls "$T/slept" 2>/dev/null)" "rest all clean unused []  "
anew; echo "300.5 1" >"$T/proc/uptime"; is "switched off while it waits: no app" "$(did "$early"' sleep() { echo "1000.0 1" >"$T/proc/uptime"; echo UPDATE=0 >"$HERE/settings.conf"; }; tidy_run')" "rest all clean unused [] "

# --- the last look
anew; moved b; echo 'renewed b; renewed b; renewed a' >>"$T/does.b"; hour >/dev/null; is "what has a new version this night is told once, in its order" "$(jq -c '[.updated, .step]' "$S/status-more")" '[["b","a"],""]'
echo 'WHY="it falls again and again"; app_down "$1"; return 1' >"$T/still.b"; hour >/dev/null; is "one that fell since is not among them" "$(jq -sc '[.[0].state, .[1].updated]' "$S/status.json" "$S/status-more")" '["down",["a"]]'
echo 'big_step x/y 29.0.0 30.0.0; while_moving b cp "$STATE/status-more" "$T/then"' >"$T/does.b"; rm "$T/still.b"; hour >/dev/null; is "a big step is looked at meanwhile: the page is still told what the night is at" "$(jq -r .step "$T/then")" updates
rm "$T/does.b"; at $((3 * DAY)); hour >/dev/null; is "the next night begins anew" "$(jq -c .updated "$S/status-more")" "[]"
night renewed a >/dev/null; is "what a person does by day is not of the night" "$(ls "$S/tonight" 2>/dev/null)" ""
anew; moved b; is "one that was updated is looked at once more, after the clean-up" "$(did) $(of state)" "rest all a b c clean unused [] still b  ok"
at $((2 * DAY)); rm "$T/does.b"; is "the night after: not again" "$(did)" "rest all a b c clean unused [] "
anew; moved b; echo 'WHY="it falls again and again"; return 1' >"$T/still.b"; hour >/dev/null
is "it has fallen since: that is what the list says" "$(word_of b) $(grep -c b "$S/seen-updated")" "failed it falls again and again 0"
is "and the journal" "$(journaled | grep '^b' | tail -n 1)" "b: it falls again and again"
anew; echo 'since_when updated b' >"$T/does.b"; is "the mark of its update was lost and begins anew: it was not updated, and is not looked at" "$(did)" "rest all a b c clean unused [] "
anew; moved b; echo "return 2" >"$T/still.b"; is "what became of it is not known: no good night" "$(did) $(of state) $(cat "$S/why")" "rest all a b c clean unused [] still b  unknown $unfinished_yet"
for k in 2 3 4; do anew; moved b; echo "return $k" >"$T/still.b"; hour >/dev/null; is "still_works says $k: it has seen to that itself" "$(word_of b)" "ok "; done
anew; mkdir -p "$COPIED/kept/a"; : >"$COPIED/kept/a/started"; echo ': >"$TIDYHOME_COPIES/kept/a/good"' >"$T/all.does"
anew; moved b; echo 'WHY="its copy is not as it was made"; return 4' >"$T/still.b"; hour >/dev/null
is "it was not looked at once more: no good night, and why" "$(of state) $(cat "$S/why")" "unknown an app with a new version could not be looked at once more"
is "and the journal says which one" "$(journaled | grep '^b' | tail -n 1)" "b: it was not looked at once more after its update: its copy is not as it was made"
anew; mkdir -p "$COPIED/kept/a"; echo 1-1 >"$COPIED/kept/a/started"; echo ': >"$TIDYHOME_COPIES/kept/a/good"' >"$T/all.does"
is "an update that was only finished in this night is looked at too" "$(did)" "rest all a b c clean unused [] still a "

# --- a clock that is wrong
anew; mkdir -p "$COPIED/kept/a"; : >"$COPIED/kept/a/started"; echo ': >"$TIDYHOME_COPIES/kept/a/good"' >"$T/all.does"; at $((-20 * DAY))
is "the clock is wrong: only what was cut off" "$(did) $(of state)" "rest all still a  unknown"
is "and the status says why" "$(grep -c 'clock' "$S/why")" 1
rm -r "$S"; hour >/dev/null; is "no day of grace is counted by it" "$(ls "$S/updates-since" 2>/dev/null)" ""
anew; echo 'WHY="it is refused"; return 1' >"$T/does.c"; is "a refused app is no reason to leave out the clean-up" "$(did) $(of state) $(ls "$S/why" 2>/dev/null)" "rest all a b c clean unused []  ok "

# --- what the screen sees meanwhile
anew; peek='cp "$S/status.json" "$T/peek"; jq -c "[.state, .moving]" "$T/peek" >>"$T/peeks"; [ "$(cut -d" " -f1 "$S/pid")" = $$ ] && echo pid >>"$T/peeks"'
for i in all.does does.b; do echo "$peek" >"$T/$i"; done; rm -f "$T/peeks"; echo "app_moving b; $peek; app_moving; $peek" >"$T/does.b"; hour >/dev/null
is "from its start to its end the night is at work" "$(xargs <"$T/peeks") $(of state)" "[busy,null] pid [busy,b] pid [busy,null] pid ok"

# --- soon after the start of the server
anew; rm -rf "$COPIED"; was="$(of at) $(of state)"
is "at the start: nothing was cut off: not even the lock is asked for" "$(rm -f "$T/lock"; did tidy_finish)$(ls "$T/lock" 2>/dev/null)" ""
mkdir -p "$COPIED/kept/a" "$COPIED/kept/b"; : >"$COPIED/kept/b/started"; : >"$COPIED/kept/b/good"; is "at the start: a copy that is only kept is nothing to finish" "$(did tidy_finish)" ""
rm "$COPIED/kept/b/good"; echo ': >"$COPIES/kept/b/good"' >"$T/all.does"; is "at the start: an update was cut off: it is finished, and nothing else is done" "$(did "OUT=1; tidy_finish")" "rest all "
is "at the start: the last night is as it was" "$(of at) $(of state)" "$was"
rm -r "$COPIED"; echo x >"$S/frozen"; is "at the start: a container is paused" "$(did "OUT=1; tidy_finish")" "rest all "
echo TIDY=0 >"$H/settings.conf"; echo x >"$S/frozen"; is "at the start: with TIDY=0 as well" "$(did "OUT=1; tidy_finish")" "rest all "
echo x >"$S/frozen"; flock "$T/lock" sleep 3 & sleep 0.5; is "at the start: somebody else is at work" "$(TIDYHOME_WAIT=1 did tidy_finish) $(says 'nothing was done')" " 1"; wait
flock "$T/lock" bash -c 'sleep 1; rm "$1"' _ "$S/frozen" & sleep 0.5; is "at the start: who had the lock has done it" "$(did tidy_finish)" ""; wait
mkdir -p "$COPIED/kept/a"; : >"$COPIED/kept/a/started"; rm "$H/settings.conf"; night write_status ok >/dev/null
echo ': >"$COPIES/kept/a/good"' >"$T/all.does"; : >"$T/docker.silent"
wakes='sleep() { echo "$(($(ticks) + $1)).0 1" >"$T/proc/uptime"; echo "$1" >>"$T/slept"; [ "$(wc -l <"$T/slept")" -lt "${N:-3}" ] || rm -rf "$T/docker.silent" "$T/late"; }; '
rm -f "$T/slept"; is "at the start: Docker does not answer yet: it is tried again each minute" "$(did "$wakes"'OUT=1; tidy_finish') $(xargs <"$T/slept") $(of state)" "rest all  60 60 60 ok"
rm "$COPIED/kept/a/good" "$T/slept"; mv "$R/DATA" "$R/later"; mkdir "$R/DATA"
is "at the start: the disk of the apps is not there yet" "$(did "$wakes"'OUT=1; sleep() { rmdir "$R/DATA"; mv "$R/later" "$R/DATA"; }; tidy_finish')" "rest all "
rm "$COPIED/kept/a/good"; : >"$T/docker.silent"
is "at the start: after half an hour it gives up, says why, and is no failed unit" "$(N=99 hour "$wakes"'OUT=1; tidy_finish') $(called)$(wc -l <"$T/slept") $(says 'Docker does not answer') $(of state) $(cat "$S/why")" "0 30 1 unknown $unfinished_yet"
rm -f "$T/slept"; night write_status ok >/dev/null; is "by hand: one try, and why" "$(hour "$wakes tidy_finish") $(called)$(ls "$T/slept" 2>/dev/null) $(says 'Docker does not answer')" "1  1"
night write_status ok >/dev/null; exec 7>"$T/lock"; flock 7; is "by hand, while a night is at work: the word is that of the night" "$(hour "$wakes tidy_finish") $(of state)" "1 ok"; exec 7>&-
rm "$T/docker.silent"; echo 'return 1' >"$T/all.does"; night write_status ok >/dev/null; is "at the start: it could not be finished: that is told" "$(did "OUT=1; tidy_finish") $(of state) $(cat "$S/why")" "rest all  unknown $unfinished_yet"
rm "$S/why"; night write_status off >/dev/null; is "at the start: switched off: the word stays" "$(did "OUT=1; tidy_finish") $(of state)" "rest all  off"
rm -r "$COPIED" "$T/all.does"; mv "$R/DATA" "$R/later"; night write_status ok >/dev/null
is "at the start: that disk never comes: so much is told, and no more" "$(N=99 did "$wakes"'OUT=1; tidy_finish') $(of state) $(cat "$S/why")" " unknown whether an update of an app was cut off could not be seen"
mv "$R/later" "$R/DATA"; rm -f "$T/journal"

# --- after the end of every night
is "after the end: what is left goes, within a minute" "$(did tidy_rest)" "rest 60 "
: >"$T/rest.fails"; is "after the end: it does not work: no error of the unit" "$(hour tidy_rest) $(journaled)" "0 Of an update that was cut off: it is paused, and Docker does not let it go on"
mkdir "$T/lock-apps"; hour tidy_rest >/dev/null; is "after the end: the folder with the specs goes too" "$(ls -d "$T/lock-apps" 2>/dev/null)" ""

# --- what lies in the state
anew; mkdir -p "$S"; for i in refused-x.new half.new; do echo x >"$S/$i"; done; hour >/dev/null; is "half a text goes, what is refused of an app called x.new stays" "$(cd "$S" && echo *.new)" refused-x.new
anew; rm -f "$S/apps"; mkdir "$S/apps"; is "a folder in the place of the list: nothing is done, and the screen does not show the old word" "$(hour) $(of state) $(cat "$S/why")" "1 unknown what is remembered of the apps cannot be read"

# --- told to stop
anew; echo ': >"$T/there"; sleep 30' >"$T/does.b"
setsid bash -c '. "$1/tidy"; STEPS=(clean_fetched); tidy_settings; . "$T/pieces"; let_go() { echo "let go" >>"$T/steps"; }; tidy_run' _ "$H" >/dev/null 2>&1 & pid=$!
for _ in {1..100}; do [ ! -e "$T/there" ] || break; sleep 0.1; done
pkill -TERM -s "$pid"; rc=0; wait "$pid" 2>/dev/null || rc=$?
is "it is told to stop: all is put back, no other app, no desk" "$rc $(tail -n 1 "$T/steps") $(grep -cx c "$T/steps") $(ls -d "$T/lock-apps" 2>/dev/null)" "143 let go 0 "
is "and the status is not a good one" "$(of state) $(cat "$S/why")" "busy it is still at work or was cut off"
}

hand_tools() { # the pieces of an update, made up: each only writes down that it was called
updates=1; docks; COPIED="$T/copies"; export TIDYHOME_COPIES="$COPIED"
printf '%s\n' '#!/bin/bash' 'echo "${*:4}" >>"$T/journal"' >"$T/bin/logger"; chmod +x "$T/bin/logger"
cat >"$T/pieces" <<'X'
note() { echo "$*" >>"$T/steps"; }
finish_rest() { note "rest${1:+ $1}"; [ ! -e "$T/rest.fails" ] || { WHY="it is paused, and Docker does not let it go on"; return 1; }; rm -f "$STATE/frozen"; }
finish_all() { note all; [ ! -e "$T/all.does" ] || . "$T/all.does"; }
clean_one() { printf '1000\timage\tx\n'; }
runs() { WHY="it is switched off"; [ "$1" != off ]; }
faithful() { return 0; }
called_right() { return 0; }
data_of() { [ "$1" != nodata ] || { printf 'why\tits data are not in folders\n'; return 1; }; echo /DATA/x; }
movers() { echo app; }
importing() { return 1; }
copies_ready() { return 0; }
read_spec() { return 0; }
named_image() { echo repo/x:1.0.0; }
runs_on() { printf 'app\tsha256:1\n'; }
next_images() { printf 'app\t%s\n' "$2"; }
newer_tag() { note "asks a registry for $1"; [ ! -e "$T/newer.does" ] || { . "$T/newer.does"; return; }; IMAGES=$'app\trepo/x:1.1.0' VERSION=1.1.0 ID=2; }
unused() { note "unused [$1]"; }
try_app() { note "try $*"; UNTRIED=0; [ ! -e "$T/try.does" ] || . "$T/try.does"; }
back_app() { note "back $*"; trap -p HUP >"$T/hup"; [ ! -e "$T/back.does" ] || . "$T/back.does"; }
X
hour() { night eval '. "$T/pieces"; '"$*"; }
did() { hour "$@" >/dev/null; called; }
files_of() { ( cd "$1" 2>/dev/null && find . -type f ! -name pid -exec sha256sum {} + | LC_ALL=C sort ); }
anew() { rm -rf "${S:?}" "$COPIED" "$T"/*.does "$T"/{rest.fails,journal,docker.silent} "$H/settings.conf"; mkdir -p "$R/DATA/AppData"; docks; for i in a b; do app "$i" </dev/null; done; at "$DAY"; mkdir -p "$S"; echo "$base" >"$S/updates-since"; echo "$((base + DAY)) 0 0 0" >"$S/clock"; night write_status ok >/dev/null; }
cut_up() { mkdir -p "$COPIED/kept/a"; : >"$COPIED/kept/a/started"; }
leave() { ( exec 9>"$T/lock"; flock 9; hour tidy_leave "$@" ); }
steps=clean_one
}
group_hand() { # what a person asks for an app. The rehearsal and the way back themselves have tests/update.test.sh and tests/move.test.sh
hand_tools

# --- the words of the command
anew
for i in "try a x:1" "back a --yes"; do
  # shellcheck disable=SC2086
  ( id() { echo 1; }; export -f id; bash "$H/tidy" $i ) >"$T/said" 2>&1; is "\"$i\" without root: the whole command, and 2" "$? $(cat "$T/said")" "2 This needs root: sudo /etc/tidyhome/tidyhome tidy $i"
done
for i in "try" "try a b c" "back" "back a yes" "back a --yes more"; do
  # shellcheck disable=SC2086
  bash "$H/tidy" $i >"$T/said" 2>&1; is "\"$i\": how it is meant" "$? $(says '^usage: tidyhome tidy .*try APP \[IMAGE\]|back APP \[--yes\]')" "2 1"
done
for i in tidy_try tidy_back; do
  is "$i: no such app: the names, and nothing is done" "$(hour "$i" c) $(cat "$T/said") $(called)" '2 There is no app "c" here. The apps: a b '
  is "$i: nor is a path one" "$(hour "$i" ../apps/a) $(called)" "2 "
  flock "$T/lock" sleep 2 & sleep 0.5
  is "$i: a night is at work: it says so at once" "$(hour "$i" a) $(says '^A night is at work.*Nothing was done') $(called)" "2 1 "; wait
done

# --- try
anew; was="$(files_of "$S")"
is "try: the version a night would take" "$(did tidy_try a)" "rest asks a registry for a try a repo/x:1.1.0 "
is "try: it says what, and that the app is paused, before it begins" "$(says '^  app: from repo/x:1.0.0 to repo/x:1.1.0$') $(says 'the app is paused for a moment')" "1 1"
is "try: it changes nothing of what the nights know" "$(files_of "$S")" "$was"
is "try: a version by its name: no registry is asked" "$(did tidy_try a repo/x:9)" "rest try a repo/x:9 "
echo 'WHY="it has the newest version"; app_done "$1"; return 1' >"$T/newer.does"; was="$(files_of "$S")"
is "try: nothing newer: the app is left in peace" "$(hour tidy_try a) $(called) $(says '^Nothing was tried: it has the newest version\. The app was not touched')" "2 rest asks a registry for a unused []  1"
is "try: and the list is as it was" "$(files_of "$S")" "$was"
is "try: a container with another name: a night would not take a new version, and no registry is asked" "$(hour 'called_right() { WHY="it has another name"; return 1; }; tidy_try a') $(says '^Nothing was tried: it has another name') $(called | grep -c registry)" "2 1 0"
echo 'WHY="its registry did not answer"; app_failed "$1" "$WHY" 1; return 2' >"$T/newer.does"; hour tidy_try a >/dev/null; is "try: no answer: no failure of a night" "$(says 'its registry did not answer') $(files_of "$S")" "1 $was"
is "try: an app that does not run" "$(app off </dev/null; hour tidy_try off) $(called) $(says 'it is switched off')" "2 rest  1"
anew; is "try: not the name of an image: said before anything is announced" \
  "$(hour 'next_images() { printf "why\tthis is not the name of an image\n"; return 1; }; tidy_try a --yes') $(called) $(says '^Nothing was tried: this is not the name of an image\. The app was not touched') $(says 'is paused')" "2 rest  1 0"
# The groups run in the background, where Bash is deaf to Ctrl+C for good: so this one begins with ears.
by_hand() { rm -f "$T/steps"; env --default-signal=INT bash -c '. "$H/tidy"; tidy_settings; . "$T/pieces"; "$@"' _ "$@" >"$T/said" 2>&1; echo $?; }
export H
for sign in "INT 130" "TERM 143"; do
  anew; echo "kill -${sign% *} \$BASHPID; sleep 5" >"$T/try.does"; is "try: broken off by ${sign% *}: its copy goes at once, and it says so" "$(by_hand tidy_try a repo/x:9) $(called) $(says '^Stopped\. .*the app itself stays as it was')" "${sign#* } rest try a repo/x:9 rest 60  1"
done
anew; mkdir -p "$COPIED/try" "$R/DATA/AppData"; is "finish, by hand: what a trial that was killed has left goes too" "$(hour tidy_finish) $(called) $(says 'is cleared away')" "0 rest 180  1"
anew; mkdir -p "$COPIED/try" "$R/DATA/AppData"; : >"$T/rest.fails"; is "finish, by hand: and if it does not go, it says so" "$(hour tidy_finish) $(says 'could not be cleared away: it is paused')" "1 1"
anew; echo 'return 1' >"$T/try.does"; is "try: it does not work: so the command says" "$(hour tidy_try a)" 1
anew; cut_up; is "try: its last update is not finished" "$(hour tidy_try a) $(called) $(says 'cut off')" "2 rest  1"
anew; printf '%s\ta\n%s\tb\n' "$((base + DAY - 5))" "$((base + DAY - 5))" >"$S/seen-untried"
is "try: also in the week without a try, which is over then" "$(did tidy_try a) $(cut -f2 "$S/seen-untried")" "rest asks a registry for a try a repo/x:1.1.0  b"
printf '%s\ta\n' "$((base + DAY - 5))" >"$S/seen-untried"; echo 'UNTRIED=1; return 2' >"$T/try.does"; hour tidy_try a >/dev/null
is "try: there was no proof: the week goes on" "$(cut -f2 "$S/seen-untried")" a
rm "$T/try.does"; printf '%s\ta\n%s\tb\n' "$((base + DAY - 5))" "$((base + DAY - 5))" >"$S/seen-untried"; at $((-20 * DAY)); is "try: the clock is wrong: not without a name" "$(hour tidy_try a) $(called)" "2 rest "
is "try: with a name it goes, and no mark is lost" "$(did tidy_try a repo/x:9) $(cut -f2 "$S/seen-untried" | xargs)" "rest try a repo/x:9  a b"
rm "$S/clock"; is "try: no clock was ever counted: no mark is lost either" "$(did tidy_try b repo/x:9) $(cut -f2 "$S/seen-untried" | xargs)" "rest try b repo/x:9  a b"

# --- back
anew; is "back" "$(hour tidy_back a --yes) $(called)" "0 rest back a --yes "
is "back: a connection that is lost does not end it" "$(cat "$T/hup")" "trap -- '' SIGHUP"
for i in 1 2; do echo "return $i" >"$T/back.does"; is "back: its answer is passed on: $i" "$(hour tidy_back a)" "$i"; done
anew; : >"$T/rest.fails"; is "back: another app is still paused" "$(hour tidy_back a) $(called) $(says 'Nothing was changed')" "2 rest  1"

anew; cut_up; echo 'kill -INT $BASHPID; sleep 5' >"$T/back.does"; rm -f "$T/enabled"
is "back: broken off, and the nights are off: none is promised" "$(by_hand tidy_back a) $(says 'in the middle\. The next start of the server finishes it, or now')" "130 1"
: >"$T/enabled"; is "back: broken off, and they are on" "$(by_hand tidy_back a) $(says 'in the middle\. The next night or the next start of the server finishes it, or now')" "130 1"; rm -f "$T/enabled"

# --- off, and before everything is removed
anew; is "off: nothing was cut off" "$(hour tidy_off) $(called) $(of state) $(says 'cannot be seen')" "0  off 0"
anew; mv "$R/DATA" "$R/DATA.off"; is "off: the disk with /DATA is not there: off, and that nobody can see what was cut off" "$(hour tidy_off) $(of state) $(says '^The night service is off') $(says '^But whether an update .* cannot be seen: the folder /DATA is not there.* tidy finish$')" "0 off 1 1"; mv "$R/DATA.off" "$R/DATA"
anew; cut_up; echo ': >"$COPIES/kept/a/good"; app_done a' >"$T/all.does"
is "off: what was cut off is finished, and it says so first" "$(hour tidy_off) $(called) $(of state) $(grep -n 'may take many minutes' "$T/said" | cut -d: -f1)" "0 rest 180 all  off 1"
is "off: of one that nobody spoke of, that it is finished" "$(says '^  a: its last update is finished$')" 1
anew; cut_up; echo 'mkdir -p "$COPIES/aside/a"; mv "$COPIES/kept/a" "$COPIES/aside/a/1"; journal "a: it was changed by hand. Its data from before are in $COPIES/aside/a/1"' >"$T/all.does"
is "off: it was changed by hand meanwhile: that is said, and where its data are" "$(hour tidy_off) $(says "^  a: ") $(says "^  a: .*by hand.* are in $COPIED/aside/a/1$")" "0 1 1"
anew; cut_up; echo 'rm -r "$COPIES/kept/a"; journal "a: its last update was cut off, and the version before is there"' >"$T/all.does"
is "off: TidyHome itself has put it right: not a word of a hand, nor of data that are nowhere" "$(hour tidy_off) $(says '^  a: ') $(says '^  a: its last update was cut off, and the version before is there$') $(says 'by hand') $(says aside)" "0 1 1 0 0"
anew; flock "$T/lock" sleep 3 & sleep 0.5; is "off: somebody is at work: the timer is off already, and it says so" "$(TIDYHOME_WAIT=1 hour tidy_off) $(says '^The timer is off.*once more: .* tidy off$')" "1 1"; wait
anew; cut_up; is "off: it cannot be finished: off all the same, and where the data are" "$(hour tidy_off) $(of state) $(says "$COPIED/kept/a$")" "1 off 1"
is "leave: not finished: nothing may go" "$(leave) $(says "$COPIED/kept/a$") $(says 'move the folder named above')" "1 1 1"
anew; echo - >"$S/frozen"; : >"$T/rest.fails"; is "leave: an app is still paused: no folder is spoken of, for none was named" "$(leave) $(says 'An app may still be paused, but which one cannot be told any more\..*sudo docker unpause NAME\.') $(says 'folder named above')" "1 1 0"
anew; printf '%064d\n%s\n' 7 a >"$S/frozen"; : >"$T/rest.fails"; : >"$T/docker.silent"; mkdir -p "$COPIED/try"
is "leave: and which one, how to wake it, and that Docker is silent" "$(leave) $(says '^  a may still be paused.*sudo docker unpause 000000000000\.') $(says '^  Docker does not answer\. Start it')" "1 1 1"
anew; cut_up; : >"$T/docker.silent"
is "leave: Docker is silent, and an app is half changed: its folder is not to be moved away as if that were all" "$(leave) $(says 'Put that app right') $(says 'folder named above')" "1 0 0"
is "leave: and what the way out means for it" "$(says "^  Docker does not answer\. Start it") $(says "gone for good: move $COPIED to another place.*Do not delete it: the newest data of an app may lie only there, and an app that an update has stopped stays stopped until Docker is back")" "1 1"
# The same mark, and a person has done what the line above says: moved the folder away. Then there is an end to it.
paused() { anew; printf '%064d\n%s\n' 7 a >"$S/frozen"; : >"$T/rest.fails"; : >"$T/docker.silent"; }
paused; mkdir -p "$COPIED/try"; is "leave: paused, and Docker is silent: the folder is there, so nothing goes, and it says what to do" "$(leave) $(says "gone for good: move $COPIED to another place, then run this again")" "1 1"
mv "$COPIED" "$T/moved-away"; is "leave: it was moved away as told: it goes, and how to wake that app" "$(leave) $(says "^  Docker does not answer, and $COPIED is not there any more: TidyHome goes without finishing") $(says '^  a may still be paused.*sudo docker unpause 000000000000\.') $(ls "$T/moved-away")" "0 1 1 try"; rm -r "$T/moved-away"
paused; rm -rf "$COPIED"; ln -s "$T/nowhere" "$COPIED"; is "leave: a link stands there: not moved away" "$(leave)" 1; rm "$COPIED"
paused; rm -rf "$COPIED"; mv "$R/DATA" "$R/DATA.off"; is "leave: the disk with it is not there: that is not moved away" "$(leave)" 2
is "leave: the disk is lost for good, and a person says so: it goes, and how to wake that app" "$(leave --data-is-lost) $(says '^  a may still be paused')" "0 1"; mv "$R/DATA.off" "$R/DATA"
# Without the disk nobody can see whether an update was cut off.
for sign in gone empty; do
  anew; rm -rf "$COPIED"; mv "$R/DATA" "$R/DATA.off"; [ "$sign" = gone ] || mkdir "$R/DATA"
  is "leave: /DATA is $sign: nothing may go, why, and the way out" "$(leave) $(called) $(says '^  Whether an update of an app was cut off cannot be seen: the folder /DATA is not there, or nothing is in it\.') $(says 'lost for good: sudo /etc/tidyhome/tidyhome uninstall --data-is-lost$')" "2  1 1"
  is "leave: /DATA is $sign, and a person says that it is lost" "$(leave --data-is-lost) $(says 'cannot be seen')" "0 0"
  : >"$T/docker.silent"; is "leave: /DATA is $sign and lost, and Docker with it" "$(leave --data-is-lost)" 0
  rm -rf "${R:?}/DATA"; mv "$R/DATA.off" "$R/DATA"
done
anew; cut_up; is "leave: /DATA is there: that it is lost is not believed" "$(leave --data-is-lost) $(says "$COPIED/kept/a$")" "1 1"
anew; rm -rf "$COPIED"; is "leave: /DATA is there and holds no copies: it goes as ever" "$(leave) $(called) $(cat "$T/said")" "0 rest 180 all  "
paused; rm -rf "$COPIED"; mkdir -p "$T/sys/class/net/tidyhome-try0"; is "leave: the wall of a rehearsal stands: a restart first" "$(leave) $(says 'restart the server, then run this again')" "1 1"; rm -r "$T/sys/class/net/tidyhome-try0"
paused; rm -rf "$COPIED"; rm "$T/docker.silent"; is "leave: Docker answers: then that app is woken first" "$(leave)" 1
# A server whose Docker is broken must be able to get rid of TidyHome.
anew; : >"$T/rest.fails"; : >"$T/docker.silent"; is "leave: Docker is silent, and nothing of an update is there: it may go" "$(leave) $(cat "$T/said")" "0 "
for sign in kept/a kept/.a aside/a try; do
  anew; : >"$T/rest.fails"; : >"$T/docker.silent"; mkdir -p "$COPIED/$sign"; : >"$COPIED/$sign/good"
  is "leave: Docker is silent, and there is $sign: nothing may go, and why" "$(leave) $(says '^  Docker does not answer.*Start it') $(says "move $COPIED to another place.*Do not delete it") $(ls "$COPIED/$sign")" "1 1 1 good"
done
anew; : >"$T/rest.fails"; is "leave: what a trial has left does not go: nothing may go" "$(leave) $(called) $(says 'What a trial of an update has left could not be cleared away')" "1 rest 180  1"
is "leave: only for who has the lock" "$(hour tidy_leave 9>&-) $(called)" "1 "
# Whether that folder can be trusted is asked of a real disk: tests/update.test.sh.
anew; mkdir -p "$COPIED"/{kept,gone,aside/a}; is "leave: empty folders go" "$(leave) $(ls -d "$COPIED" 2>/dev/null)" "0 "
anew; mkdir -p "$COPIED"/{kept,gone,aside/a/2026-01-01-000000}; echo x >"$COPIED/aside/a/2026-01-01-000000/x"
is "leave: data of apps stay" "$(leave) $(cd "$COPIED" && find . -type f)" "0 ./aside/a/2026-01-01-000000/x"

# --- how it is
anew; mkdir -p "$COPIED/aside/a/2026-12-20-040000"; printf 'a\t%s\t%s\nb\t%s\t%s\n' "$base" "$COPIED/aside/a/2026-12-20-040000" "$base" "$COPIED/aside/b/gone" >"$S/set-aside"; hour tidy_status >/dev/null
is "status: what a way back has set aside, as long as it is there" "$(says "^  What a wrote since $(date -d "@$base" +%F) is not in it any more\. It is in $COPIED/aside/a/2026-12-20-040000$") $(says 'What b wrote')" "1 0"

# --- a dry run
anew; for i in off nodata down week late; do app "$i" </dev/null; done; printf 'UPDATE_SKIP=b\n' >"$H/settings.conf"
hour 'read_clock; DRY=0; record down down "$CLOCK" 0 x; since_when untried week "$CLOCK"; since_when updated late "$CLOCK"' >/dev/null
cut_up; app fine </dev/null; : >"$T/enabled"; at $((2 * DAY)); was="$(files_of "$S")"; mkdir "$T/lock-apps"; : >"$T/lock-apps/of a night"
is "dry run: no registry, nothing is finished" "$(hour tidy_dry) $(called)" "0 "
for i in "a|is left alone: its last update is not finished yet" "b|is left alone: UPDATE_SKIP" "off|is left alone: it is switched off" "nodata|is left alone: its data are not in folders" \
  "down|is left alone: it is down" "week|is left alone: it could not be tried" "late|is left alone: less than a week"; do
  is "dry run: ${i%%|*}" "$(says "^  ${i%%|*} ${i#*|}")" 1
done
is "dry run: and one that has its turn" "$(says '^  fine: a new version would be looked for$')" 1
is "dry run: nothing is written, and the folder of a night at work stays" "$([ "$(files_of "$S")" = "$was" ] && echo same) $(ls "$T/lock-apps") $(ls -d "$T"/lock-dry-* 2>/dev/null)" "same of a night "
rm -r "$T/lock-apps"; rm "$S/updates-since"; hour tidy_dry >/dev/null; is "dry run: the day before the first" "$(says 'begin a day after the first night') $(ls "$S/updates-since" 2>/dev/null)" "1 "
echo UPDATE=0 >"$H/settings.conf"; hour tidy_dry >/dev/null; is "dry run: UPDATE=0" "$(says '^No app would be updated') $(says '^  fine')" "1 0"
# Whatever keeps a whole night from updating is told, and no app is promised anything.
echo TIDY=0 >"$H/settings.conf"; hour tidy_dry >/dev/null; is "dry run: TIDY=0" "$(says '^No app would be updated: switched off in settings.conf (TIDY)\.$') $(says '^  fine')" "1 0"
rm "$H/settings.conf" "$T/enabled"; hour tidy_dry >/dev/null; : >"$T/enabled"; is "dry run: the night service is off" "$(says '^No app would be updated: the night service is off\.$') $(says '^  fine')" "1 0"
: >"$H/from-module"; hour tidy_dry >/dev/null; is "dry run: the module was removed" "$(says '^No app would be updated: the module of TidyHome was removed\.$') $(says '^  fine')" "1 0"; rm "$H/from-module"
mkdir -p "$T/ill"; printf '#!/bin/sh\nexit 1\n' >"$T/ill/rsync"; chmod +x "$T/ill/rsync"; ( PATH="$T/ill:$PATH"; hour tidy_dry >/dev/null ); rm -r "$T/ill"
is "dry run: rsync is broken" "$(says '^No app would be updated: the program rsync is missing or does not work as it must\.$') $(says '^  fine')" "1 0"
mv "$R/DATA" "$R/DATA.off"; hour tidy_dry >/dev/null; mv "$R/DATA.off" "$R/DATA"
is "dry run: /DATA is not there" "$(says '^No app would be updated: the folder /DATA is not there, or nothing is in it\.$') $(says '^  fine')" "1 0"
hour tidy_dry >/dev/null; is "dry run: with all that in order it has its turn" "$(says '^No app') $(says '^  fine: a new version would be looked for$')" "0 1"
}

# How the disks are: what is found on a made-up server.
health_server() { # two disks as an array with btrfs, one inside, one on USB
  rm -rf "${T:?}/sys" "$T/health.run" "$T/smb" "$T/smart" "${R:?}/media"; docks
  mkdir -p "$T"/sys/block/{sda,sdb,sdc,sdd}/{device,queue} "$T/sys/block/md0/md" "$T/sys/class/block/md0/slaves" "$T/smart" "$T/smb" "$R/media/TM" "$R/dev/disk/by-uuid"
  for d in sda sdb sdc sdd; do echo "naa.$d" >"$T/sys/block/$d/device/wwid"; echo 1000 >"$T/sys/block/$d/size"; echo 1 >"$T/sys/block/$d/queue/rotational"; mkdir -p "$T/sys/class/block/$d"; smart "$d"; done
  ln -s "$T/sys/block/sda" "$T/sys/class/block/md0/slaves/sda"; ln -s "$T/sys/block/sdb" "$T/sys/class/block/md0/slaves/sdb"
  echo uuid-of-md0 >"$T/sys/block/md0/md/uuid"; md 0 idle
  mkdir -p "$T"/sys/fs/btrfs/u1/{devices/md0,devinfo/1}; btrfs 0
  printf '%s\n' '/dev/sdd /DATA ext4 rw 0 0' '/dev/md0 /media/Family btrfs rw 0 0' '/dev/sdc /media/Work ext4 rw 0 0' '/dev/sdu /media/Stick vfat rw 0 0' >"$T/proc/mounts"
  : >"$T/stat.full"; : >"$T/stat.silent"
}
md() { echo "$1" >"$T/sys/block/md0/md/degraded"; echo "$2" >"$T/sys/block/md0/md/sync_action"; echo "${3:-clean}" >"$T/sys/block/md0/md/array_state"; echo 1.2 >"$T/sys/block/md0/md/metadata_version"; }
btrfs() { printf '%s\n' "write_errs $1" "read_errs 0" "flush_errs 0" "corruption_errs 0" "generation_errs 0" >"$T/sys/fs/btrfs/u1/devinfo/1/error_stats"; }
smart() { # DISK [MORE JSON]
  jq -n --argjson m "${2:-null}" '{smart_status: {passed: true}, temperature: {current: 38}, power_on_time: {hours: 500}} + $m' >"$T/smart/$1"
}
health_tools() {
  printf '%s\n' '#!/bin/bash' 'd="${*: -1}"; echo "${d##*/}" >>"$T/smart.asked"; cat "$T/smart/${d##*/}"' >"$T/bin/smartctl"
  printf '%s\n' '#!/bin/bash' '[ ! -e "$T/lsblk.silent" ] || exit 1' '[[ "$*" != *-nPo* ]] || echo "NAME=\"sdu\" PKNAME=\"\" TRAN=\"usb\" MOUNTPOINT=\"/media/Stick\""' >"$T/bin/lsblk"
  # How full a place is: 100 blocks of 10 GB, half of them free.
  printf '%s\n' '#!/bin/bash' 'p="${*: -1}"' 'if [ "$1" != -f ]; then exec '"$(command -v stat)"' "$@"; fi' 'if grep -qxF "$p" "$T/stat.silent"; then exit 1; fi' \
    'f="$(sed -n "s|^$p ||p" "$T/stat.full")"; echo "100 ${f:-50} 10000000000"' >"$T/bin/stat"
  chmod +x "$T"/bin/*
  export T TIDYHOME_SMB="$T/smb" TIDYHOME_HEALTH_RUN="$T/health.run" TIDYHOME_RUN="$T/run" TIDYHOME_WARM=0
}
asleep_now() { echo '{"smartctl":{"messages":[{"string":"Device is in STANDBY mode"}]}}' >"$T/smart/$1"; }
looked() { night tidy_health >/dev/null; grep -vE '^  ok ' "$T/said" | sed 's/^ *//'; }   # what is not well
json() { night tidy_health --json >/dev/null; jq -c "$1" "$T/said"; }
mac() { # NAME DAYS-AGO|none|broken [DAYS SINCE IT WROTE]
  local b="$R/media/TM/$1.sparsebundle"; mkdir -p "$b/bands"
  case "$2" in
    none) rm -f "$b"/*.plist ;;
    broken) echo 'bplist00 nothing to read' >"$b/com.apple.TimeMachine.SnapshotHistory.plist" ;;
    *) { echo '<plist version="1.0"><dict><key>Snapshots</key><array>'
         for d in $(($2 + 20)) "$2"; do printf '<dict>\n\t<key>com.apple.backupd.SnapshotCompletionDate</key>\n\t<date>%s</date>\n</dict>\n' "$(date -u -d "@$((TIDYHOME_NOW - d * DAY - 60))" +%FT%TZ)"; done
         echo '</array></dict></plist>'; } >"$b/com.apple.TimeMachine.SnapshotHistory.plist" ;;
  esac
  touch -d "@$((TIDYHOME_NOW - ${3:-0} * DAY - 60))" "$b/bands"
}
shares() { # as ZimaOS writes them: a file for each user, the same folder in both
  printf '[global]\ninclude = /etc/samba/casa.%%U.conf\n' >"$T/smb/smb.conf"
  for d in anna ben; do printf '[Family]\npath = /media/Family\n\n[Copies]\n; a word\npath = /media/TM\r\nfruit:time machine = Yes\n[Old]\npath = /media/none\nfruit:time machine = yes\navailable = no\n' >"$T/smb/casa.$d.conf"; done
}
group_health_looks() {
need_jq "how the disks are" || return 0
steps="one"; health_tools; at 0
health_server
is "a sound server: nothing" "$(night tidy_health)$(looked)" 0
is "a server without an array, btrfs or Time Machine" "$(rm -r "$T"/sys/block/md0 "$T"/sys/fs; sed -i /md0/d "$T/proc/mounts"; night tidy_health)$(looked)" 0
health_server
is "the JSON of a sound server" "$(json '[.version != "", .at, (.items | map(.kind) | sort | unique), (.items | map(.state) | unique), .unknown]')" "[true,$base,[\"array\",\"disk\",\"files\"],[\"ok\"],[]]"
md 1 idle; is "a disk is missing" "$(looked)" "!   Family: a disk of the array is missing, so there is no spare copy now"
is "and the answer is 1, but not of the JSON" "$(night tidy_health) $(night tidy_health --json)" "1 0"
is "in the JSON" "$(json '.items[] | select(.kind == "array") | [.id, .name, .state, .words, .missing, .disks]')" '["md0","Family","bad",["degraded"],1,["sda","sdb"]]'
md 1 recover; echo "50 / 200" >"$T/sys/block/md0/md/sync_completed"
is "a spare copy is being made" "$(json '.items[] | select(.kind == "array") | [.state, .words, .job, .done]')" '["warn",["rebuild"],"rebuild",25]'
md 0 check; echo none >"$T/sys/block/md0/md/sync_completed"; is "a check is no fault" "$(json '.items[] | select(.kind == "array") | [.state, .job, .done]')" '["ok","check",null]'
md "" ""; is "an array that gives no answer is not called whole" "$(looked)" "?   Family: the array gives no answer"
md 0 idle inactive; rm "$T/sys/block/md0/md/degraded"; sed -i /md0/d "$T/proc/mounts"; is "it did not start" "$(looked)" "!   RAID: the array did not start"
md 0 idle; is "it is there and nobody has opened it" "$(looked)" "!   RAID: the array is there, but ZimaOS does not have it open"
mkdir -p "$T/sys/block/md0/holders/dm-0"; is "something else lies on it" "$(looked)" ""
health_server; btrfs 3; is "errors of btrfs" "$(looked)" "!   Family: btrfs has counted 3 errors on it"
btrfs x; is "a count that cannot be read" "$(looked)" "?   Family: the errors that btrfs has counted cannot be read"
rm -r "$T/sys/fs/btrfs"; is "no count at all is unknown too" "$(looked)" "?   Family: the errors that btrfs has counted cannot be read"
health_server
macs_told() { night tidy_health >/dev/null; night write_status ok >/dev/null; jq .macs "$S/status-more"; }
shares; mac anna 1; mac ben 4; is "the page is told of the oldest of the last Time Machine copies" "$(macs_told)" "$((TIDYHOME_NOW - 4 * DAY - 60))"
mac ben none; is "one Mac without a finished copy: of the other" "$(macs_told)" "$((TIDYHOME_NOW - DAY - 60))"
echo HEALTH=0 >"$H/settings.conf"; is "HEALTH=0: nothing of Time Machine" "$(macs_told)" 0; rm "$H/settings.conf"
health_server
echo "/media/Work 2" >"$T/stat.full"; is "almost full" "$(looked)" "!   Work is almost full: 20.0 GB left"
echo "/media/Work 12" >"$T/stat.full"; is "it fills up" "$(looked)" "!   Work is filling up: 120.0 GB left"
echo "/media/Work 21" >"$T/stat.full"; is "79 %, and 210 GB are free" "$(looked)" ""
printf '%s\n' FULL_CRIT=70 FULL_FREE=500 >"$H/settings.conf"; is "other limits in the settings count here too" "$(looked)" "!   Work is almost full: 210.0 GB left"
printf '%s\n' FULL_WARN=95 FULL_CRIT=99 >"$H/settings.conf"; echo "/media/Work 8" >"$T/stat.full"; is "and wider ones" "$(looked)" ""
printf '%s\n' FULL_WARN=abc FULL_CRIT=0 >"$H/settings.conf"; is "a number that is none does not" "$(looked)" "!   Work is almost full: 80.0 GB left"; rm "$H/settings.conf"; : >"$T/stat.full"
echo /media/Work >"$T/stat.silent"; is "a disk that does not answer" "$(looked)" "!   Work does not answer. Look at its cable and its power"
is "a disk inside: bad" "$(json '.items[] | select(.id == "sdc" and .kind == "files") | [.state, .used]')" '["bad",null]'
echo /media/Stick >"$T/stat.silent"; is "a USB disk: a warning" "$(json '.items[] | select(.id == "sdu") | .state')" '"warn"'; : >"$T/stat.silent"
for w in ro emergency_ro; do sed -i "s|ext4 [^ ]*|ext4 rw,$w|" "$T/proc/mounts"; done   # the newer word comes after "rw"
is "only to be read, in the word of a newer ext4" "$(looked | sort)" "!   The built-in disk can only be read now: nothing can be written to it
!   Work can only be read now: nothing can be written to it"
health_server; sed -i 's/vfat rw/vfat ro/' "$T/proc/mounts"; is "a stick that the system has shut" "$(looked)" "!   Stick can only be read now: nothing can be written to it"
mkdir -p "$T/sys/class/block/sdu"; echo 1 >"$T/sys/class/block/sdu/ro"; is "a stick with its switch on is meant so" "$(looked)" ""; rm -r "$T/sys/class/block/sdu"
health_server; sed -i 's|/media/Stick vfat rw|/media/Stick iso9660 ro|' "$T/proc/mounts"; is "a CD is made so" "$(looked)" ""
health_server
smart sda '{"smart_status":{"passed":false}}'; is "a disk that fails" "$(looked)" "!   Family, disk sda: it fails its own test. Copy what you cannot lose, then replace it"
smart sda '{"ata_smart_attributes":{"table":[{"id":5,"raw":{"value":7}},{"id":197,"raw":{"value":2}},{"id":198,"raw":{"value":1}}]}}'
is "sectors" "$(looked)" "!   Family, disk sda: some places on it cannot be read. Plan to replace it"
is "its figures" "$(json '.items[] | select(.id == "sda") | [.words, .temp, .hours, .moved, .unread, .test]')" '[["sectors"],38,500,7,3,"none"]'
smart sda '{"ata_smart_attributes":{"table":[{"id":5,"raw":{"value":7}}]}}'; is "moved sectors alone are no fault" "$(looked)" ""
log_of() { jq -cn '{ata_smart_self_test_log: {standard: {table: ($ARGS.positional | map({status: {value: tonumber}}))}}}' --args "$@"; }
smart sdd '{"smart_status":{"passed":false}}'; is "the disk of the system is called so once" "$(looked | cut -d: -f1) $(json '.items[] | select(.kind == "disk" and .id == "sdd") | .name')" '!   The built-in disk, sdd "The built-in disk sdd"'; smart sdd
smart sda "$(log_of 112 0)"; is "its own test has failed" "$(looked)" "!   Family, disk sda: it fails its own test. Copy what you cannot lose, then replace it"
smart sda "$(log_of 16 112)"; is "a test that was broken off does not hide that" "$(json '.items[] | select(.id == "sda") | [.words, .test]')" '[["failing"],"failed"]'
smart sda "$(log_of 0 112)"; is "a later good one does" "$(json '.items[] | select(.id == "sda") | [.words, .test]')" '[[],"ok"]'
smart sda "$(log_of 16 0)"; is "broken off" "$(json '.items[] | select(.id == "sda") | [.words, .test]')" '[[],"aborted"]'
smart sda '{"ata_smart_data":{"self_test":{"status":{"value":249}}}}'; is "one is running" "$(json '.items[] | select(.id == "sda") | .test')" '"running"'
smart sda '{"nvme_self_test_log":{"table":[{"self_test_result":{"value":7}}]}}'; is "the failed test of an NVMe" "$(json '.items[] | select(.id == "sda") | .test')" '"failed"'
smart sda '{"temperature":{"current":56}}'; is "hot" "$(looked)" "!   Family, disk sda: it is hot, 56 °C"
health_server; asleep_now sdc; is "asleep and never asked: not known" "$(looked)" "?   Work, disk sdc: it does not tell how it is, or it sleeps and is not woken"
smart sdc; looked >/dev/null; asleep_now sdc; is "asleep: what it said last" "$(looked)" ""
echo naa.other >"$T/sys/block/sdc/device/wwid"; is "another disk with the same letter, asleep: not what the one before it said" "$(looked)" "?   Work, disk sdc: it does not tell how it is, or it sleeps and is not woken"
echo 0 >"$T/sys/block/sdc/size"; rm -r "$T/health.run"; is "a reader without a card" "$(looked)" ""

# --- Time Machine
health_server; shares; mac Air 2; mac Pro 8; mac Old 31; mac New none 1; mac Left none 9; mac Odd broken
is "the Macs" "$(looked | sort)" "!   Left: no Time Machine copy of it was ever finished
!   Old: its last Time Machine copy is 31 days old
!   Pro: its last Time Machine copy is 8 days old
?   Odd: when its last Time Machine copy was finished cannot be seen"
is "once each, though two users have the folder" "$(json '[.items[] | select(.kind == "mac") | [.name, .state, .words[0], .share]] | sort')" \
  '[["Air","ok",null,"Copies"],["Left","warn","late","Copies"],["New","ok","first","Copies"],["Odd","unknown",null,"Copies"],["Old","bad","old","Copies"],["Pro","warn","late","Copies"]]'
rm -r "$R/media/TM"/{Pro,Old,New,Left,Odd}.sparsebundle
mac Air -2; is "a copy from the future is not believed" "$(looked)" "?   Air: when its last Time Machine copy was finished cannot be seen"
mac Air 2; printf '%s\n' '/dev/sdc /media/TM ext4 rw 0 0' >>"$T/proc/mounts"; sed -i '/Work/d' "$T/proc/mounts"; looked >/dev/null
is "a file on a disk that is awake" "$(night eval 'lies_asleep /media/TM/a/b' >/dev/null)" 1
asleep_now sdc; is "a file on a disk that sleeps, and one beside it" "$(night eval 'lies_asleep /media/TM/a/b' >/dev/null) $(night eval 'lies_asleep /media/TMs/a' >/dev/null)" "0 1"
rm -r "$R/media/TM/Air.sparsebundle"; is "the disk sleeps: what was seen last" "$(json '[.items[] | select(.kind == "mac") | .name], .unknown')" '["Air"]
[]'
rm -r "$T/health.run"; is "it sleeps and nothing was seen yet" "$(json '.unknown')" '["macs"]'
# Its disk sleeps each night. SYSFS counts what was written to it.
wrote() { echo "1 0 8 0 5 0 $1 0 0 0 0" >"$T/sys/class/block/sdc/stat"; }
later() { TIDYHOME_NOW=$((TIDYHOME_NOW + $1 * DAY)); }
state_of() { json '[.items[] | select(.kind == "mac") | .state, .words[0]]'; }
smart sdc; mac Air 2; wrote 100; looked >/dev/null; asleep_now sdc; was=$TIDYHOME_NOW; later 8
is "nobody has written to it since: the copy is as old as it looks" "$(state_of)" '["warn","late"]'
wrote 900; is "somebody has: it may be a new copy" "$(state_of)" '["unknown",null]'
rm "$T/sys/class/block/sdc/stat"; is "that cannot be told: not known either" "$(state_of)" '["unknown",null]'; TIDYHOME_NOW=$was
printf '#!/bin/bash\n[[ "$*" != *media/TM* ]] || echo "$*" >>"%s/looked-for"\nexec /usr/bin/readlink "$@"\n' "$T" >"$T/bin/readlink"; chmod +x "$T/bin/readlink"; looked >/dev/null
is "the folder is not looked for while its disk sleeps" "$(cat "$T/looked-for" 2>/dev/null)" ""; smart sdc; looked >/dev/null
is "and is when it does not" "$([ -s "$T/looked-for" ] && echo yes)" yes; rm "$T/bin/readlink"; rm -r "$R/media/TM"/*
smart sdc; rmdir "$R/media/TM"; is "the folder is gone" "$(json '.unknown')" '["macs"]'
rm "$T"/smb/*; is "no Samba at all" "$(json '.unknown')" '[]'
echo 'HEALTH=0' >"$H/settings.conf"; is "who asks is answered, whatever the settings say about the nights" "$(night tidy_health)" 0; rm "$H/settings.conf"
health_server; rm "$T/proc/mounts"; is "what is mounted cannot be seen" "$(json '[.unknown, (.items | map(.kind) | unique)]')" '[["files"],["disk"]]'
}

# And what is told of it, and when.
group_week() { # has the owner's own backup had a good end, night by night
steps="one"; docks; at 0; echo "BACKUP_STAMP=$T/stamp" >"$H/settings.conf"
good() { touch -d "@$((TIDYHOME_NOW - $1))" "$T/stamp"; }   # SECONDS AGO
week() { night tidy_run >/dev/null; cut -d' ' -f2 "$S/backup-week" 2>/dev/null || echo none; }
good 10800; is "the first night: the last day counts, the rest is not known" "$(week)" "null,null,null,null,null,null,1"
is "and when it looked" "$(cut -d' ' -f1 "$S/backup-week")" "$base"
at "$DAY"; is "no new copy since" "$(week)" "null,null,null,null,null,1,0"
at $((2 * DAY)); good 3600; is "a new one" "$(week)" "null,null,null,null,1,0,1"
at $((2 * DAY + 3600)); is "a second look on the same day: it is still the copy of that day" "$(week)" "null,null,null,null,1,0,1"
at $((3 * DAY)); rm "$T/stamp"; is "the file is gone: no copy" "$(week)" "null,null,null,1,0,1,0"
at $((4 * DAY)); good -86400; is "a good end that lies ahead: not known" "$(week)" "null,null,1,0,1,0,null"
at $((6 * DAY)); good 108000; is "after a night without a look: a copy of the day before is not of this one" "$(week)" "1,0,1,0,null,null,0"
printf 'x\n2026-13\t1\t5\n\t\t\n' >>"$S/backup-days"; at $((7 * DAY)); good 60; is "lines that are none do no harm" "$(week)" "0,1,0,null,null,0,1"
for i in {8..30}; do at $((i * DAY)); good 60; week >/dev/null; done; is "a month: seven nights, and not more is kept than two weeks" "$(week) $(wc -l <"$S/backup-days" | tr -d ' ')" "1,1,1,1,1,1,1 14"
if command -v jq >/dev/null; then
  TIDYHOME_NOW=$EPOCHSECONDS; good 60; night eval 'look_at_backup; backup' >/dev/null; is "the screen reads what the night has written" "$(jq -c '.week[6]' "$T/said")" 1
else echo "skip  the week as the screen reads it: it needs jq"; fi
was="$(cat "$S/backup-days")"; : >"$H/settings.conf"; at $((31 * DAY)); week >/dev/null; is "settings.conf is empty: nobody has said that there is no backup any more" "$(cat "$S/backup-days")" "$was"
echo "BACKUP_STAMP=$T/stamp" >"$H/settings.conf"; good 60; is "its disk sleeps: nobody wakes it, and this night is not known" "$(night eval 'lies_asleep() { [ "$1" = "$BACKUP_STAMP" ]; }; age() { echo "$EPOCHSECONDS"; : >"$T/woken"; }; look_at_backup' >/dev/null; cut -d' ' -f2 "$S/backup-week"; ls "$T/woken" 2>/dev/null)" "1,1,1,1,1,1,null"
echo TIDY=1 >"$H/settings.conf"; at $((32 * DAY)); is "no backup is set up any more: nothing is kept of it" "$(week) $(find "$S" -name "backup*")" "none "
}
group_health() {
need_jq "what is told of the disks" || return 0
command -v python3 >/dev/null || { echo "skip  what is told of the disks: it needs python3"; return 0; }
with_server || return 1
steps="one"; health_tools; bus
start() { health_server; rm -f "$T/refuse" "$T/forget"; curl -s -o /dev/null -X DELETE "http://127.0.0.1:$port/v2/message_bus/ysk/tidyhome:"; rm -f "$T/heard" "$T/journal"
  echo "NOTIFY_URL=http://127.0.0.1:$port/topic" >"$H/settings.conf"; day=0; at 0; }
sleeps() { day=$((day + 1)); at $((day * DAY)); night tidy_run >/dev/null; }   # a night
told_of() { echo "$(word)|$(cards)"; }
start; sleeps; is "a sound server: nobody is told anything" "$(told_of) $(of state)" "| ok"
is "in the status" "$(: >"$T/enabled"; cp "$H/tidyhome-tidy.timer" "$T/units/"; night health_line >/dev/null; cat "$T/said")" "Health of the disks: nothing wrong (less than an hour ago)."
md 1 idle; sleeps; w="Family: a disk of the array is missing, so there is no spare copy now"; is "a disk is missing" "$(told_of)" "$w|$w"
is "the night itself went well" "$(of state)" ok
is "check: no name" "$(night health_line >/dev/null; cat "$T/said")" "Health of the disks: 1 thing is not well (less than an hour ago). Which: sudo /etc/tidyhome/tidyhome tidy health"
is "status: which" "$(night tidy_status >/dev/null; says "^  $w\$")" 1
sleeps; is "told once" "$(told_of)" "|$w"
md 1 recover; sleeps; is "one question is enough to see that the notice is still there" "$(sed '/^POST/q' "$T/heard" | grep -c '^GET /v2/message_bus/ysk ')" 1
is "its spare copy is being made: only the notice changes" "$(told_of)" "|Family: the array is making its spare copy again"
md "" ""; sleeps; is "no answer ends nothing" "$(told_of)" "|Family: the array is making its spare copy again"
md 0 idle; sleeps; is "it is whole again" "$(told_of)" "Family: the array is whole again|"
sleeps; is "that too is told once" "$(told_of)" "|"
md 1 recover; sleeps; is "a spare copy being made is no fault by itself" "$(told_of)" "|"; md 0 idle; sleeps
md 1 idle; sleeps; is "the next time it is told anew" "$(told_of)" "$w|$w"

# What ZimaOS shows by itself
start; curl -s -o /dev/null -d '{"card:body": "{\"id\": \"long-notice:disk:damage:x\", \"content\": {\"bodyIconWithText\": {\"description\": \"Disk damage.\"}}}"}' "http://127.0.0.1:$port/v2/message_bus/event/ysk/ysk:card:upsert"; rm -f "$T/heard"
md 1 idle; sleeps; is "ZimaOS has a notice of its own, which names no disk: ours is there too" "$(told_of)" "$w|Disk damage.
$w"
echo "/media/Work 2" >"$T/stat.full"; sleeps; is "but one about other things" "$(told_of)" "Work is almost full: 20.0 GB left|Disk damage.
$w
Work is almost full: 20.0 GB left"
curl -s -o /dev/null -X DELETE "http://127.0.0.1:$port/v2/message_bus/ysk/long-notice:"

# A notice that somebody has closed
start; btrfs 3; sleeps; w="Family: btrfs has counted 3 errors on it"; is "errors of btrfs" "$(told_of)" "$w|$w"
curl -s -o /dev/null -X DELETE "http://127.0.0.1:$port/v2/message_bus/ysk/tidyhome:"; rm -f "$T/heard"
btrfs 4; sleeps; is "closed by a person: it stays away for one error more" "$(told_of)" "|"
btrfs 5; sleeps; is "nor for two" "$(told_of)" "|"
btrfs 6; sleeps; w="Family: btrfs has counted 6 errors on it"; is "twice as many since the word: told again" "$(told_of)" "$w|$w"

# Worse, and around a limit
start; smart sda '{"temperature":{"current":56}}'; sleeps; is "hot" "$(told_of)" "Family, disk sda: it is hot, 56 °C|Family, disk sda: it is hot, 56 °C"
smart sda; sleeps; is "no more" "$(told_of)" "Family, disk sda: it is well again|"
smart sda '{"temperature":{"current":57}}'; sleeps; is "hot again the next night: a notice, and no message" "$(told_of)" "|Family, disk sda: it is hot, 57 °C"
smart sda '{"smart_status":{"passed":false}}'; sleeps; w="Family, disk sda: it fails its own test. Copy what you cannot lose, then replace it"; is "worse: told" "$(told_of)" "$w|$w"
start; echo "/media/Work 12" >"$T/stat.full"; sleeps; is "a disk that fills up: the screen shows it, nobody is told" "$(told_of)" "|"
echo "/media/Work 2" >"$T/stat.full"; sleeps; is "almost full: told" "$(told_of)" "Work is almost full: 20.0 GB left|Work is almost full: 20.0 GB left"
echo "/media/Work 12" >"$T/stat.full"; sleeps; is "a little better is not well yet" "$(told_of)" "|Work is filling up: 120.0 GB left"
: >"$T/stat.full"; sleeps; is "room again" "$(told_of)" "Work has room again|"
for i in 1 2 3 4 5 6 7; do sleeps; done; echo "/media/Work 2" >"$T/stat.full"; sleeps; is "full again after a calm week: told" "$(word)" "Work is almost full: 20.0 GB left"

# What is gone
start; sleeps; sed -i /Work/d "$T/proc/mounts"; sleeps; is "a disk inside is gone" "$(told_of)" "Work is not there any more|Work is not there any more"
echo '/dev/sdc /media/Work ext4 rw 0 0' >>"$T/proc/mounts"; sleeps; is "and back" "$(told_of)" "Work is there again|"
sed -i /Stick/d "$T/proc/mounts"; sleeps; is "a USB disk may go" "$(told_of)" "|"
sed -i /Work/d "$T/proc/mounts"; sleeps; word >/dev/null; for ((i = 0; i < 31; i++)); do sleeps; done; is "after a month nobody waits for it: no notice, no word" "$(told_of)" "|"
# Two disks that nobody has named are both called "Disk".
start; mkdir -p "$T"/sys/block/sde/{device,queue} "$T/sys/class/block/sde"; echo naa.sde >"$T/sys/block/sde/device/wwid"; echo 1000 >"$T/sys/block/sde/size"; smart sde
sed -i 's|/media/Work|/media/sdc|' "$T/proc/mounts"; echo '/dev/sde /media/sde ext4 rw 0 0' >>"$T/proc/mounts"; sleeps
sed -i /sdc/d "$T/proc/mounts"; sleeps; is "one of two with the same name is gone" "$(told_of)" "Disk is not there any more|Disk is not there any more"
start; sleeps; sed -i 's|/dev/sdc|/dev/sdz|' "$T/proc/mounts"; sleeps; is "made anew, with its name from before: it is not missed" "$(told_of)" "|"
start; sleeps; mv "$T/sys/block/md0" "$T/md0.off"; sed -i /md0/d "$T/proc/mounts"; sleeps; is "the whole array is gone" "$(word)" "Family: the array is not there any more"; mv "$T/md0.off" "$T/sys/block/md0"
start; : >"$T/lsblk.silent"; sleeps; rm "$T/lsblk.silent"; sed -i /Stick/d "$T/proc/mounts"; sleeps; is "it was not known which disks are on USB: none of them is missed" "$(told_of)" "|"

# A message that does not go out
start; : >"$T/refuse"; md 1 idle; sleeps; w="Family: a disk of the array is missing, so there is no spare copy now"; rm "$T/refuse" "$T/heard"; sleeps; is "told the next night" "$(word)" "$w"
start; : >"$T/refuse"; md 1 idle; sleeps; md 0 idle; rm "$T/refuse" "$T/heard"; sleeps; is "over before anybody heard of it: not a word" "$(told_of)" "|"
start; : >"$T/refuse"; md 1 idle; btrfs 2; sleeps; is "the address does not answer: asked twice, and not for the second word" "$(grep -c ' /topic ' "$T/heard")" 2
for i in 1 2 3 4 5 6; do sleeps; done; rm "$T/refuse" "$T/heard"; sleeps; is "after seven nights no more" "$(word)" ""
md 0 idle; btrfs 0; sleeps; is "and no word that it is over, for nobody heard of it" "$(word)" ""
start; rm "$T/bus.url"; md 1 idle; sleeps; is "ZimaOS takes no notices: the message goes, and the night ends well" "$(word) $(of state)" "$w ok"; bus
sleeps; is "they take them again: the notice comes, without a second message" "$(told_of)" "|$w"
curl -s -o /dev/null -X DELETE "http://127.0.0.1:$port/v2/message_bus/ysk/tidyhome:"; sleeps; is "closed by a person after that: it stays away" "$(told_of)" "|"

start; rm "$T/bus.url"; md 1 idle; sleeps; word >/dev/null; bus; md 1 recover; sleeps; w="Family: the array is making its spare copy again"
is "a notice that was never shown comes the next night, though the word is another one and no worse" "$(told_of)" "|$w"
rm "$T/bus.url"; md 1 idle; sleeps; bus; sleeps; is "ZimaOS was silent in the night of another word: the notice follows a night later" "$(told_of)" "|Family: a disk of the array is missing, so there is no spare copy now"
rm "$T/bus.url"; md 1 recover; sleeps; bus; curl -s -o /dev/null -X DELETE "http://127.0.0.1:$port/v2/message_bus/ysk/tidyhome:"; sleeps; is "but not one that a person has closed" "$(told_of)" "|"
start; md 1 idle; night eval 'eval "real_$(declare -f keep)"; keep() { [ "$1" != health-cards ] && real_keep "$@"; }; tidy_run' >/dev/null
is "the list of notices cannot be written: they are put all the same" "$(cards)" "Family: a disk of the array is missing, so there is no spare copy now"; word >/dev/null

# Off
start; md 1 idle; sleeps; echo HEALTH=0 >>"$H/settings.conf"; rm -f "$T/heard"; sleeps; is "HEALTH=0: the notice is taken away, not a word" "$(told_of) $(find "$S" -name "*health*" | wc -l)" "| 0"
is "and said so" "$(night health_line >/dev/null; cat "$T/said")" "Health of the disks: not looked at, settings.conf says so (HEALTH)."
start; md 1 idle; sleeps; echo TIDY=0 >>"$H/settings.conf"; rm -f "$T/heard"; sleeps; is "TIDY=0: the same" "$(told_of) $(find "$S" -name "*health*" | wc -l)" "| 0"
start; md 1 idle; sleeps; rm -f "$T/heard"; night tidy_off >/dev/null; is "tidy off: the same" "$(told_of) $(find "$S" -name "*health*" | wc -l)" "| 0"

# It never ends the night
start; rm "$T/proc/mounts"; sleeps; is "nothing could be seen: the night goes on" "$(of state)" ok
is "and nobody is told that a disk is gone" "$(told_of)" "|"
is "it says how much is not known" "$(: >"$T/enabled"; night health_line >/dev/null; grep -c 'could not be looked at' "$T/said")" 1
}

# The longest first, so that they begin first.
# --- the full check of the disks. The made-up kernel works on while the script sleeps.
verify_tools() {
  health_tools
  printf '%s\n' '#!/bin/bash' 'echo "$*" >>"$T/btrfs.asked"; cat "$T/sys/block/md0/md/sync_action" >>"$T/btrfs.array"' \
    '[ "$2" = start ] || exit 0' '[ ! -e "$T/scrub.hangs" ] || exec '"$(command -v sleep)"' 60' 'cat "$T/scrub.says"; exit "$(cat "$T/scrub.rc")"' >"$T/bin/btrfs"
  printf '%s\n' '#!/bin/bash' 'cat "$T/kernel.says"' >"$T/bin/journalctl"
  printf '%s\n' '#!/bin/bash' '[ ! -e "$T/tick" ] || . "$T/tick"' 'exec '"$(command -v sleep)"' "$@"' >"$T/bin/sleep"
  printf '%s\n' '#!/bin/bash' 'echo "${*:4}" >>"$T/journal"' >"$T/bin/logger"
  chmod +x "$T"/bin/*
}
scrub() { # RC "ERROR SUMMARY" [CORRECTED UNCORRECTABLE [STATUS]]: what btrfs says, as btrfs-progs 6.6 writes it
  echo "$1" >"$T/scrub.rc"
  { printf 'Starting scrub on devid 1\nscrub done for 83873208-0000\nScrub started:    Fri Jan  1 23:37:15 2027\nStatus:           %s\nDuration:         0:00:00\nError summary:    %s\n' "${5:-finished}" "$2"
    [ -z "${3:-}" ] || printf '  Corrected:      %s\n  Uncorrectable:  %s\n  Unverified:     0\n' "$3" "$4"; } >"$T/scrub.says"
}
array_check() { # MISMATCHES [WORD]: the next check of the array ends so
  printf '%s\n' "s='$T/sys/block/md0/md'" '[ "$(cat "$s/sync_action")" != check ] || { echo '"$1"' >"$s/mismatch_cnt"; echo idle >"$s/sync_action"; echo "md: md0: data-check '"${2:-done}"'." >>"$T/kernel.says"; }' >"$T/tick"
}
verify_server() { health_server; rm -f "${T:?}"/{btrfs.asked,btrfs.array,journal,scrub.hangs,tick,verify.lock}; : >"$T/kernel.says"; echo VERIFY=1 >"$H/settings.conf"; scrub 0 "no errors found"; array_check 0; }
on_day() { TIDYHOME_NOW="$(date -d "$1 02:10" +%s)"; export TIDYHOME_NOW; }
full() { night tidy_verify; }
here() { if [ -e "$1" ]; then echo 1; else echo 0; fi; }
faults() { looked | sed 's/^[!?]* *//'; }   # without the marks
asked_btrfs() { { tr '\n' ';' <"$T/btrfs.asked"; } 2>/dev/null; rm -f "${T:?}/btrfs.asked"; }
lasts() { json '[.items[] | select(.kind == "scrub" or .kind == "check") | [.kind, .id, .state, (.words | join(" ")), .found, .running]] | map(map(tostring) | join(","))'; }
checks() { night tidy_health >/dev/null; grep -E 'full check' "$T/said" | sed 's/^ *//'; }
group_verify() {
need_jq "the full check of the disks" || return 0
steps="one"; verify_tools; slow="$(PATH="${PATH#*:}"; command -v sleep)"
verify_server; on_day 2027-02-08; : >"$H/settings.conf"; is "nobody has asked for it: nothing is done, and nothing said" "$(full)$(asked_btrfs)$(lasts)$(checks)" "0[]"
echo VERIFY=yes >"$H/settings.conf"; is "only 1 is a yes" "$(full)$(asked_btrfs)$(lasts)" "0[]"
printf 'VERIFY=1\nHEALTH=0\n' >"$H/settings.conf"; is "without HEALTH nobody would be told: nothing is done" "$(full)$(asked_btrfs)" "0"
printf 'VERIFY=1\nTIDY=0\n' >"$H/settings.conf"; is "nor with TIDY=0" "$(full)$(asked_btrfs)" "0"

verify_server; on_day 2027-02-05; is "asked for, and never done: not called well" "$(lasts)" '["check,md0,unknown,,null,false","scrub,md0,unknown,,null,false"]'
is "and in words" "$(checks)" "?   Family: the copies in the array had no full check yet
?   Family: its files had no full check yet"
on_day 2027-02-08; is "on the 8th: the files, and only those of btrfs" "$(full) $(asked_btrfs) $(cat "$T/sys/block/md0/md/sync_action")" "0 scrub start -B -c3 /media/Family; idle"
is "how it was" "$(lasts) $(cat "$T/journal")" '["check,md0,unknown,,null,false","scrub,md0,ok,,0,false"] Family: the full check ended, and nothing is wrong'
on_day 2027-02-22; is "on the 22nd: the array" "$(full) $(asked_btrfs) $(grep -c data-check "$T/kernel.says")" "0  1"
is "both are well" "$(lasts) $(checks)" '["check,md0,ok,,0,false","scrub,md0,ok,,0,false"] ok  Family: its last full check found the copies the same, less than a day ago
ok  Family: its last full check found all files well, 14 days ago'
on_day 2027-03-03; : >"$T/kernel.says"; is "the 22nd was missed, the server was off: the array, and not the files" "$(full) $(asked_btrfs) $(grep -c data-check "$T/kernel.says")" "0  1"
is "nothing of it is left at work" "$(here "$S/verify-now") $(here "$T/health.run/scrub")" "0 0"

# What it finds
verify_server; on_day 2027-02-08; scrub 3 csum=5 0 5; full >/dev/null; is "errors that stay" "$(lasts) $(faults | grep 'full check')" '["check,md0,unknown,,null,false","scrub,md0,bad,damaged,5,false"] Family: the copies in the array had no full check yet
Family: the full check found 5 errors in its files that btrfs could not put right. Which files: sudo journalctl -k | grep -i checksum'
verify_server; on_day 2027-02-08; scrub 0 "csum=4 verify=1" 5 0; full >/dev/null; is "errors that btrfs has put right" "$(lasts)" '["check,md0,unknown,,null,false","scrub,md0,warn,mended,5,false"]'
verify_server; on_day 2027-02-08; scrub 0 "csum=5" 4 0; full >/dev/null; is "not all of them: then it is not said" "$(lasts)" '["check,md0,unknown,,null,false","scrub,md0,bad,damaged,5,false"]'
verify_server; on_day 2027-02-08; scrub 0 "something new"; full >/dev/null; is "words nobody knows are no good ones" "$(lasts)" '["check,md0,unknown,,null,false","scrub,md0,warn,unfinished,null,false"]'
verify_server; on_day 2027-02-08; scrub 1 "no errors found" "" "" aborted; full >/dev/null; is "broken off, and no errors up to there: it proves nothing" "$(lasts)" '["check,md0,unknown,,null,false","scrub,md0,warn,unfinished,null,false"]'
verify_server; on_day 2027-02-08; scrub 1 "no errors found"; full >/dev/null; is "it ends with an error: not well, whatever it says" "$(lasts | grep -c unfinished)" 1
verify_server; on_day 2027-02-08; printf 'ERROR: scrubbing /media/Family failed for device id 1: ret=-1, errno=125 (Operation canceled)\n' >"$T/scrub.says"; echo 1 >"$T/scrub.rc"; full >/dev/null
is "why, in the journal" "$(head -n 1 "$T/journal")" "Family: the full check did not come to its end, btrfs: ERROR: scrubbing /media/Family failed for device id 1: ret=-1, errno=125 (Operation canceled)"
on_day 2027-02-22; scrub 0 "no errors found"; is "what did not end is tried again on the other day too" "$(full) $(asked_btrfs)" "0 scrub start -B -c3 /media/Family;scrub start -B -c3 /media/Family;"
verify_server; on_day 2027-02-22; array_check 128; full >/dev/null; is "copies that are not the same" "$(lasts) $(faults | grep sector)" '["check,md0,bad,differ,128,false","scrub,md0,unknown,,null,false"] Family: the copies in the array are not the same in 128 sectors. Which of them is right the array cannot tell'
verify_server; on_day 2027-02-22; array_check 0 interrupted; full >/dev/null; is "somebody broke the check of the array off" "$(lasts)" '["check,md0,warn,unfinished,null,false","scrub,md0,unknown,,null,false"]'
verify_server; on_day 2027-02-22; echo 'echo idle >"$T/sys/block/md0/md/sync_action"; echo 0 >"$T/sys/block/md0/md/mismatch_cnt"' >"$T/tick"; full >/dev/null; is "the kernel does not say how it ended" "$(lasts)" '["check,md0,warn,unfinished,null,false","scrub,md0,unknown,,null,false"]'
verify_server; on_day 2027-02-22; md 1 idle; full >/dev/null; is "with a disk missing there is nothing to compare" "$(lasts) $(cat "$T/sys/block/md0/md/sync_action")" '["check,md0,warn,unfinished,null,false","scrub,md0,unknown,,null,false"] idle'
verify_server; on_day 2027-02-08; md 1 recover; rm -f "${T:?}/ticks"
# Once, and not at each tick from then on: it would be written anew while "btrfs" reads it, and be empty for that moment
echo 'echo x >>"$T/ticks"; [ "$(wc -l <"$T/ticks")" != 3 ] || { echo idle >"$T/sys/block/md0/md/sync_action"; echo 0 >"$T/sys/block/md0/md/degraded"; }' >"$T/tick"; full >/dev/null
is "a spare copy is being made: the check waits for it" "$(cat "$T/btrfs.array") $(lasts)" 'idle ["check,md0,unknown,,null,false","scrub,md0,ok,,0,false"]'

# The kernel begins where a check that was broken off has left sync_min, and what lies before it is not read: made up here as the real one was seen to do it
half_way() { printf '%s\n' "s='$T/sys/block/md0/md'" '[ "$(cat "$s/sync_action")" != check ] || { if [ "$(cat "$s/sync_min") $(cat "$s/sync_max")" = "0 max" ]; then echo 128; else echo 0; fi >"$s/mismatch_cnt"; echo idle >"$s/sync_action"; echo "md: md0: data-check done." >>"$T/kernel.says"; }' >"$T/tick"; }
verify_server; on_day 2027-02-22; half_way; echo 307200 >"$T/sys/block/md0/md/sync_min"; echo 400000 >"$T/sys/block/md0/md/sync_max"; full >/dev/null
is "one before was broken off half way: this one begins at the start" "$(lasts)" '["check,md0,bad,differ,128,false","scrub,md0,unknown,,null,false"]'
verify_server; on_day 2027-02-22; mkdir "$T/sys/block/md0/md/sync_min"; full >/dev/null; is "where it begins cannot be set: then it proves nothing, and is not begun" "$(lasts) $(grep -c data-check "$T/kernel.says") $(grep -c 'begin at its start' "$T/journal")" '["check,md0,warn,unfinished,null,false","scrub,md0,unknown,,null,false"] 0 1'

# What was found stays until a whole check says otherwise
verify_server; on_day 2027-02-08; scrub 3 csum=5 0 5; full >/dev/null; on_day 2027-02-22; scrub 1 "no errors found" "" "" aborted; full >/dev/null
is "damaged, and the next one is broken off: still damaged" "$(lasts)" '["check,md0,ok,,0,false","scrub,md0,bad,damaged unfinished,5,false"]'
is "in words" "$(faults | grep 'full check found')" "Family: the full check found 5 errors in its files that btrfs could not put right. A newer check did not come to its end. Which files: sudo journalctl -k | grep -i checksum"
is "when it was found stays too" "$(json '.items[] | select(.kind == "scrub") | .last')" "$(date -d '2027-02-08 02:10' +%s)"
on_day 2027-03-08; : >"$T/scrub.hangs"; scrub 0 "no errors found"; rm -f "${T:?}/scrub.hangs"; full >/dev/null; is "a whole one finds nothing: now it is well" "$(lasts)" '["check,md0,ok,,0,false","scrub,md0,ok,,0,false"]'
verify_server; on_day 2027-02-22; array_check 128; full >/dev/null; k="$(cut -f1 "$S/verify")"; printf '%s\tcheck\tmd0\t\n' "$k" >"$S/verify-now"; is "a power cut in the next one: the copies still differ" "$(lasts | cut -d, -f1-5)" '["check,md0,bad,differ unfinished,128'
night tidy_verify_rest >/dev/null; is "and after it is tidied up" "$(lasts | cut -d, -f1-5) $(cut -f4 "$S/verify")" '["check,md0,bad,differ unfinished,128 differ'
now="$(date -d '2027-02-22 02:10' +%s)"; printf '%s\t%s\t%s\t%s\t%s%s\n' 0000000000000001 scrub $((now - 200 * DAY)) damaged 5 $'\t'$((now - 14 * DAY)) 0000000000000002 scrub $((now - 200 * DAY)) damaged 5 "" >"$S/verify"
night keep_verified 0000000000000003 scrub ok 0 >/dev/null; is "a disk that is still tried is not forgotten" "$(cut -f1,4 "$S/verify" | tr '\t\n' ' ;')" "0000000000000003 ok;0000000000000001 damaged;"

# Cut off
verify_server; on_day 2027-02-08; full >/dev/null; on_day 2027-02-22; full >/dev/null; on_day 2027-03-08; echo check >"$T/sys/block/md0/md/sync_action"; : >"$T/tick"; : >"$T/waits"; echo ': >"$T/waiting"' >"$T/tick"; rm -f "${T:?}"/{waiting,btrfs.asked}
( . "$H/tidy"; able() { :; }; tidy_settings; tidy_verify ) >/dev/null 2>&1 & w=$!
for ((i = 0; i < 100; i++)); do [ ! -e "$T/waiting" ] || break; "$slow" 0.1; done
kill -TERM "$w"; wait "$w"; is "told to stop while it waits for the check of somebody else: that one goes on, and the word of the last one stays" "$? $(cat "$T/sys/block/md0/md/sync_action") $(here "$T/btrfs.asked") $(lasts)" '143 check 0 ["check,md0,ok,,0,false","scrub,md0,ok,,0,false"]'
verify_server; on_day 2027-02-08; : >"$T/scrub.hangs"
( . "$H/tidy"; able() { :; }; tidy_settings; tidy_verify ) >/dev/null 2>&1 & w=$!
for ((i = 0; i < 100; i++)); do [ ! -s "$T/btrfs.asked" ] || break; "$slow" 0.1; done
is "at work: it says so, and not that it is well" "$(lasts)" '["check,md0,unknown,,null,false","scrub,md0,unknown,,null,true"]'
is "a second one does nothing" "$(full) $(grep -c 'still at work' "$T/journal") $(grep -c start "$T/btrfs.asked")" "0 1 1"
kill -TERM "$w"; wait "$w"; is "told to stop: the kernel is told too" "$? $(tail -n 1 "$T/btrfs.asked")" "143 scrub cancel /media/Family"
is "and the check counts as none" "$(lasts) $(here "$S/verify-now")" '["check,md0,unknown,,null,false","scrub,md0,warn,unfinished,null,false"] 0'
verify_server; on_day 2027-02-08; full >/dev/null; k="$(cut -f1 "$S/verify")"; printf '%s\tscrub\tmd0\t/media/Family\n' "$k" >"$S/verify-now"
is "a power cut: the good word of the one before does not stay" "$(lasts)" '["check,md0,unknown,,null,false","scrub,md0,warn,unfinished,null,false"]'
is "the unit tidies up after it" "$(night tidy_verify_rest) $(cut -f4 "$S/verify") $(here "$S/verify-now")" "0 unfinished 0"
printf 'x\tcheck\tmd0\t\n' >"$S/verify-now"; echo check >"$T/sys/block/md0/md/sync_action"; echo 307200 >"$T/sys/block/md0/md/sync_min"; night tidy_verify_rest >/dev/null; is "what is left of the check of an array is ended, and the next one of anybody begins at the start" "$(cat "$T/sys/block/md0/md/sync_action" "$T/sys/block/md0/md/sync_min" | xargs)" "idle 0"
printf 'x\tcheck\tmd0\t\n' >"$S/verify-now"; md 1 recover; night tidy_verify_rest >/dev/null; is "a rebuild never is" "$(cat "$T/sys/block/md0/md/sync_action")" recover
printf 'x\tcheck\t../../x\t\n' >"$S/verify-now"; is "nonsense in that file" "$(night tidy_verify_rest) $(here "$S/verify-now")" "0 0"

# Left out
verify_server; on_day 2027-02-05; night verify_since >/dev/null; on_day 2027-03-10; is "never done in the first month: nobody knows" "$(lasts | grep -c overdue)" 0
on_day 2027-03-25; is "never done, and both days have gone by" "$(lasts) $(faults | grep ever)" '["check,md0,warn,overdue,null,false","scrub,md0,warn,overdue,null,false"] Family: no full check of it was ever finished
Family: no full check of it was ever finished'
on_day 2027-02-08; full >/dev/null; on_day 2027-03-25; is "the last one is old" "$(faults | grep 'days old')" "Family: its last full check is 45 days old"
rm -f "$S/verify-since"; night tidy_run >/dev/null; is "a whole night notes since when it is wanted" "$(cat "$S/verify-since")" "$TIDYHOME_NOW"
echo VERIFY=0 >"$H/settings.conf"; night verify_since >/dev/null; is "nobody wants it any more: nothing is said of it" "$(lasts) $(here "$S/verify-since")" "[] 0"
verify_server; on_day 2027-04-08; full >/dev/null; on_day 2027-02-08; is "done in the future: the clock was wrong" "$(lasts | grep -o 'scrub[^"]*')" "scrub,md0,unknown,,null,false"
printf 'x\n\t\t\t\n%s\tscrub\tx\tok\t0\n' "$(cut -f1 "$S/verify")" >"$S/verify.1"; mv "$S/verify.1" "$S/verify"; is "nonsense in the file: nobody knows" "$(lasts | grep -o 'scrub[^"]*') $(full)" "scrub,md0,unknown,,null,false 0"
# Two disks with btrfs, one after the other
verify_server; sed -i 's|/media/Work ext4|/media/Work btrfs|' "$T/proc/mounts"; on_day 2027-02-08; is "each disk with btrfs in its turn" "$(full) $(asked_btrfs)" "0 scrub start -B -c3 /media/Family;scrub start -B -c3 /media/Work;"
: >"$T/enabled"; cp "$H/tidyhome-tidy.timer" "$T/units/"; is "in the status" "$(night verify_line >/dev/null; cat "$T/said")" "The full check of the disks: its timer does not run. Try: sudo /etc/tidyhome/tidyhome tidy on"
printf 'VERIFY=1\nHEALTH=0\n' >"$H/settings.conf"; is "in the status: HEALTH=0" "$(night verify_line >/dev/null; says HEALTH=0)" 1
}

# --- the copy of the settings
as_root() { # a made-up "stat" that calls the one who runs the test root, and what is named in $T/stat.foreign somebody else's. $T/no-rights: a disk that keeps none
  printf '%s\n' '#!/bin/bash' 'p="${*: -1}"' 'if [ "$1" = -f ]; then if [[ "$*" = *%b* ]]; then echo "100 50 10000000000"; exit; fi; exec '"$(command -v stat)"' "$@"; fi' \
    'said="$('"$(PATH="${PATH#*:}"; command -v stat)"' "$@")" || exit 1' '[[ "$*" = *"%u %a %F"* ]] || { printf "%s\n" "$said"; exit; }' 'who=0; ! grep -qxF "$p" "$T/stat.foreign" 2>/dev/null || who=1000' 'said="$who ${said#* }"' \
    '[ ! -e "$T/no-rights" ] || [[ "$p" != */.tidyhome ]] || said="0 755 directory"' 'printf "%s\n" "$said"' >"$T/bin/stat"; chmod +x "$T/bin/stat"; }
copy_server() {
  health_server; as_root; chmod 755 "$T" "$T/root"; rm -f "${T:?}"/{no-rights,stat.foreign,journal,heard}
  mkdir -p "$R"/media/{Family,Stick,Work,Cloud} "$R"/mnt/overlay/upper_etc/{samba,tidyhome/state,tidyhome.old} "$R"/var/lib/casaos/{db,conf,appstore/big}
  echo 'hash-of-a-password' | tee "$R/mnt/overlay/upper_etc/shadow" "$R/mnt/overlay/upper_etc/shadow-" >"$R/mnt/overlay/upper_etc/gshadow"; echo 'share' >"$R/mnt/overlay/upper_etc/samba/smb.conf"
  echo old >"$R/mnt/overlay/upper_etc/tidyhome.old/x"; echo 'very-secret' >"$R/var/lib/casaos/conf/rclone.conf"; chmod 600 "$R/var/lib/casaos/conf/rclone.conf"; echo picture >"$R/var/lib/casaos/appstore/big/x"
  printf 'services: {a: {image: x, environment: [PASSWORD=very-secret]}}\n' | app one; printf 'services: {b: {image: y}}\n' | app two
  sqlite3 "$R/var/lib/casaos/db/user.db" "pragma journal_mode=wal; create table u(n); insert into u values('anna');" >/dev/null; chmod 640 "$R/var/lib/casaos/db/user.db"
  echo 'not one of SQLite' >"$R/var/lib/casaos/db/odd.db"; echo 'SETTINGS_COPY=/media/Family' >"$H/settings.conf"; printf 'gdrive: /media/Cloud fuse.rclone rw 0 0\n' >>"$T/proc/mounts"
}
copies() { night copy_settings; }
copied_to() { echo "$R/media/Family/.tidyhome/settings"; }
copy_says() { json '.items[] | select(.kind == "copy") | [.state, (.words | join(" ")), .last > 0]'; }
not_copied() { night eval 'copy_settings || echo "$WHY"' >/dev/null; cat "$T/said"; }
rsync_bad() { # LINE: how the made-up rsync behaves
  mkdir -p "$T/ill"; printf '#!/bin/bash\n%s\n' "$1" >"$T/ill/rsync"; chmod +x "$T/ill/rsync"; ( PATH="$T/ill:$PATH"; not_copied ); rm -f "${T:?}/ill/rsync"; }
group_copy() {
need_jq "the copy of the settings" || return 0
command -v sqlite3 >/dev/null && command -v rsync >/dev/null || { echo "skip  the copy of the settings: it needs sqlite3 and rsync"; return 0; }
steps="one"; health_tools; at 0
printf '%s\n' '#!/bin/bash' 'echo "${*:4}" >>"$T/journal"' >"$T/bin/logger"; chmod +x "$T/bin/logger"
copy_server; : >"$H/settings.conf"; is "nobody has asked for it: nothing is copied, and nothing said" "$(copies) $(find "$R/media" -name .tidyhome) $(copy_says)" "0  "
copy_server; is "asked for, and not made yet: nobody knows" "$(copy_says)" '["unknown","",false]'
is "it is made" "$(copies) $(cat "$T/said")" "0 "
c="$(copied_to)"; is "what is in it" "$(cd "$c" && find . -type f | sort | xargs)" "./SHA256SUMS ./casaos/apps/one/docker-compose.yml ./casaos/apps/two/docker-compose.yml ./casaos/conf/rclone.conf ./casaos/db/odd.db ./casaos/db/user.db ./copied ./etc/samba/smb.conf ./system.txt"
is "the database is whole" "$(sqlite3 -readonly "$c/casaos/db/user.db" 'pragma integrity_check; select n from u' | xargs) $(stat -c %a "$c/casaos/db/user.db")" "ok anna 640"
is "the sums are right" "$(cd "$c" && sha256sum -c --quiet SHA256SUMS && wc -l <SHA256SUMS | xargs)" 8
is "nobody else can look in" "$(stat -c '%a' "$R/media/Family/.tidyhome" "$c" "$c/casaos/conf/rclone.conf" | xargs)" "700 700 600"
is "when" "$(cat "$c/copied") $(copy_says) $(night tidy_health >/dev/null; grep 'copy of the' "$T/said")" "$TIDYHOME_NOW [\"ok\",\"\",true]   ok  The copy of the settings: less than a day old"
echo later >"$R/mnt/overlay/upper_etc/new"; mv "$R/mnt/overlay/upper_etc/samba/smb.conf" "$T/smb.conf.off"; at "$DAY"; copies >/dev/null; is "the next one: as it is now, and only that" "$(ls "$c/etc" | xargs) $(here "$c/etc/samba/smb.conf") $(ls -A "$R/media/Family/.tidyhome")" "new samba tidyhome 0 settings"
is "no secret is ever said" "$(night tidy_status >/dev/null; cat "$T/said" "$T/journal" "$S"/* 2>/dev/null | grep -cE 'secret|hash-of')" 0

# What keeps it from being made, and then the one before stays
was="$(cat "$c/copied")"; at $((2 * DAY)); is "rsync ends with an error" "$(rsync_bad 'exit 23')" "/etc could not be copied as a whole"
is "the one before stays, and it is told" "$(cat "$c/copied") $(copy_says) $(faults)" "$was [\"warn\",\"uncopied\",true] The copy of the settings could not be made, the last one is 1 day old. Why: sudo /etc/tidyhome/tidyhome tidy status"
is "why, in the status" "$(night copy_line >/dev/null; cat "$T/said")" "The settings of this server were copied 24 h ago to /media/Family/.tidyhome/settings
The last copy of the settings could not be made: /etc could not be copied as a whole"
at $((9 * DAY)); is "for a week" "$(copy_says) $(faults)" '["bad","outdated",true] The copy of the settings is 8 days old. Why: sudo /etc/tidyhome/tidyhome tidy status'
is "and half a copy is not left there" "$(ls -A "${c%/*}")" settings
# The disk goes wrong at the very step. An empty reason would pass for a good copy.
for i in "mv|settings.new*settings|the new copy could not take the place of the one before" "mkdir|settings.new|the folder for it could not be made"; do
  IFS='|' read -r tool on why <<<"$i"; mkdir -p "$T/ill"; printf '#!/bin/bash\n[[ "$*" != *%s ]] || exit 1\nexec %s "$@"\n' "$on" "$(command -v "$tool")" >"$T/ill/$tool"; chmod +x "$T/ill/$tool"
  is "$tool fails: why, and it is no good one" "$( (PATH="$T/ill:$PATH"; not_copied)) $(copy_says | cut -c1-18) $(cat "$c/copied")" "$why [\"bad\",\"outdated\", $was"; rm -f "${T:?}/ill/$tool"
done
is "a failure without a reason is told as one" "$(night eval 'copy_made() { WHY=""; return 1; }; copy_settings' >/dev/null; cut -f3 "$S/copy")" "it did not come to its end"
is "an app is missing in it" "$(rsync_bad "exec $(command -v rsync) --exclude=two \"\$@\"")" "the compose file of an app is missing in it"
mv "$c" "${c%/*}/settings.old"; is "a power cut between the two names: the one before is found again" "$(rsync_bad 'exit 1' >/dev/null; cat "$c/copied")" "$was"
copies >/dev/null; is "and a good one ends it" "$(copy_says)" '["ok","",true]'
mv "$R/var/lib/casaos/db" "$T/db.off"; is "the folder of ZimaOS is elsewhere" "$(not_copied)" "the settings of ZimaOS are not where they were in ZimaOS 1.8"; mv "$T/db.off" "$R/var/lib/casaos/db"
mv "$R/var/lib/casaos/apps" "$T/apps.off"; is "the folder of the apps is gone: the copy that has them stays" "$(not_copied) $(ls "$c/casaos/apps" | xargs)" "the folder of the apps is gone, and the copy before has it one two"; mv "$T/apps.off" "$R/var/lib/casaos/apps"
printf 'SQLite format 3\0broken' >"$R/var/lib/casaos/db/bad.db"; is "a database that is broken" "$(not_copied)" "a database of ZimaOS could not be copied: dbbad.db"; rm -f "${R:?}/var/lib/casaos/db/bad.db"
printf '%s\n' '#!/bin/bash' 'printf "Filesystem 1024-blocks Used Available Capacity Mounted\n/dev/x 9 9 1000 99%% /x\n"' >"$T/bin/df"; chmod +x "$T/bin/df"; is "the disk is almost full" "$(not_copied)" "there is not enough free room there"; rm -f "${T:?}/bin/df"

# Where it may lie
copy_server; echo 'SETTINGS_COPY=/media/Gone' >"$H/settings.conf"; is "no such folder" "$(not_copied)" "/media/Gone is not there"
is "said the same night, though there was never one" "$(faults)" "The copy of the settings could not be made, and there is none yet. Why: sudo /etc/tidyhome/tidyhome tidy status"
mkdir "$R/media/Off"; echo 'SETTINGS_COPY=/media/Off' >"$H/settings.conf"; is "its disk is not there, only the empty folder" "$(not_copied) $(ls -A "$R/media/Off")" "/media/Off is on no disk that is open now "
echo 'SETTINGS_COPY=/media/Cloud' >"$H/settings.conf"; is "a cloud" "$(not_copied) $(ls -A "$R/media/Cloud")" "/media/Cloud is on no disk that is open now "
echo '/dev/sdd /media/Same ext4 rw 0 0' >>"$T/proc/mounts"; mkdir "$R/media/Same"; echo 'SETTINGS_COPY=/media/Same' >"$H/settings.conf"; is "the system disk itself" "$(not_copied) $(ls -A "$R/media/Same")" "/media/Same is on the same disk as /DATA "
echo '/dev/sdc /media/Shut ext4 ro 0 0' >>"$T/proc/mounts"; mkdir "$R/media/Shut"; echo 'SETTINGS_COPY=/media/Shut' >"$H/settings.conf"; is "nothing can be written there" "$(not_copied) $(ls -A "$R/media/Shut")" "nothing can be written to /media/Shut "
echo 'SETTINGS_COPY=/media/Work' >"$H/settings.conf"; : >"$T/no-rights"; is "a disk that keeps no rights of files: refused, and nothing is left there" "$(not_copied) $(ls -A "$R/media/Work")" "the disk of /media/Work keeps no rights of files: everybody could read the passwords in it "; rm -f "${T:?}/no-rights"
mkdir "$R/media/Work/.tidyhome"; chmod 755 "$R/media/Work/.tidyhome"; : >"$R/media/Work/.tidyhome/mine"; is "a folder of somebody else has that name: it is left alone" "$(not_copied) $(ls -A "$R/media/Work/.tidyhome")" "/media/Work/.tidyhome is not a folder of root alone mine"
mv "$R/media/Work/.tidyhome" "$T/not-ours"; ln -s "$T" "$R/media/Work/.tidyhome"; is "a link is not followed" "$(not_copied) $(ls -d "$T"/settings* 2>/dev/null)" "/media/Work/.tidyhome is not a folder of root alone "; rm -f "${R:?}/media/Work/.tidyhome"
mkdir "$R/media/Work/Anna's disk"; echo "SETTINGS_COPY=/media/Work/Anna's disk" >"$H/settings.conf"; is "a folder with an apostrophe and a blank" "$(copies) $(sqlite3 -readonly "$R/media/Work/Anna's disk/.tidyhome/settings/casaos/db/user.db" 'select n from u')" "0 anna"
mkdir "$R/media/Work/deep"; echo 'SETTINGS_COPY = /media/Work/deep/ ' >"$H/settings.conf"; is "a folder on the disk, with a / at its end" "$(copies) $(ls -A "$R/media/Work/deep/.tidyhome")" "0 settings"
copy_server; copies >/dev/null; echo 'SETTINGS_COPY=/media/Work' >"$H/settings.conf"; is "another disk is named now: what was told of the first does not count" "$(copy_says)" '["unknown","",false]'
for i in media/Family /DATA/x /media /media/ /media/../etc "/media/a/../b" /media//x; do echo "SETTINGS_COPY=$i" >"$H/settings.conf"; is "not a folder on a disk: $i" "$(not_copied) $(copy_says)" 'SETTINGS_COPY in settings.conf is not a folder on a disk, as /media/DISK ["warn","uncopied",false]'; done
is "and in the status" "$(night copy_line >/dev/null; head -n 1 "$T/said")" "SETTINGS_COPY in settings.conf is not a folder on a disk, as /media/DISK: the settings are not copied."
copy_server; rm -r "${R:?}/var/lib/casaos/apps"; is "a server on which no app was ever installed" "$(copies) $(ls "$(copied_to)/casaos" | xargs) $(copy_says)" '0 conf db ["ok","",true]'
# A copy that settings.conf does not name any more: there are passwords in it, so it is not forgotten
places() { night copies_at >/dev/null; tr '\t\n' ' ;' <"$T/said"; }
old_ones() { night copy_line >/dev/null; grep -o 'earlier copy.* with' "$T/said" | sed 's/.* in //; s/, with//' | xargs; }
copy_server; copies >/dev/null; is "the one of now is no earlier one" "$(places) $(old_ones)" "here /media/Family/.tidyhome/settings; "
echo 'SETTINGS_COPY=/media/Work' >"$H/settings.conf"; copies >/dev/null; copies >/dev/null; is "another disk is named: both are known, each once" "$(places) $(old_ones)" "here /media/Family/.tidyhome/settings;here /media/Work/.tidyhome/settings; /media/Family/.tidyhome/settings"
: >"$H/settings.conf"; copies >/dev/null; is "switched off: both are named" "$(places) $(old_ones)" "here /media/Family/.tidyhome/settings;here /media/Work/.tidyhome/settings; /media/Family/.tidyhome/settings /media/Work/.tidyhome/settings"
mv "$R/media/Work/.tidyhome" "$T/off.1"; sed -i '/ \/media\/Work /d' "$T/proc/mounts"; is "its disk is unplugged: it may be there" "$(places)" "here /media/Family/.tidyhome/settings;away /media/Work/.tidyhome/settings;"
for i in new old; do mkdir "$R/media/Family/.tidyhome/settings.$i"; is "beside a whole one lies settings.$i: the folder above is named" "$(places | cut -d';' -f1)" "here /media/Family/.tidyhome"; rmdir "$R/media/Family/.tidyhome/settings.$i"; done
mv "$R/media/Family/.tidyhome/settings" "$R/media/Family/.tidyhome/settings.new"; is "half a copy has passwords in it too" "$(places | cut -d';' -f1)" "here /media/Family/.tidyhome"
rm -r "${R:?}/media/Family/.tidyhome"; is "deleted by hand, and the disk is there: nothing more of it" "$(places)" "away /media/Work/.tidyhome/settings;"; rm -r "${T:?}/off.1"
copy_server; echo HEALTH=0 >>"$H/settings.conf"; copies >/dev/null; is "HEALTH=0: the status says that nobody will be told" "$(night copy_line >/dev/null; says HEALTH=0)" 1
# By hand, and in the night
copy_server; is "by hand" "$(night tidy_copy) $(head -n 1 "$T/said")" "0 8 files with the settings of this server were copied to /media/Family/.tidyhome/settings"
echo 'SETTINGS_COPY=/media/Gone' >"$H/settings.conf"; is "by hand: not made" "$(night tidy_copy) $(cat "$T/said")" "1 Not copied: /media/Gone is not there."
: >"$H/settings.conf"; is "by hand: nowhere to" "$(night tidy_copy) $(says 'names no disk')" "1 1"
copy_server; night tidy_run >/dev/null; is "a night makes it, and looks at it" "$(cat "$(copied_to)/copied") $(copy_says)" "$TIDYHOME_NOW [\"ok\",\"\",true]"
}

# --- the battery of a UPS, as zima-nut judges it
group_battery() {
need_jq "the battery of a UPS" || return 0
steps="one"; health_tools; at 0; health_server; as_root; chmod 755 "$T" "$T/root"
u="$R/DATA/AppData/zima-nut"; mkdir -p "$u" "$R/etc"; chmod 1777 "$R/DATA/AppData"; chmod 755 "$u" "$R/DATA" "$R/etc" "$R"
ups() { rm -f "${T:?}/ran"; printf '%s\n' "$1" >"$u/upssched-cmd.sh"; chmod 755 "$u/upssched-cmd.sh"; }
battery() { json '.items[] | select(.kind == "ups") | [.state, (.words | join(" ")), .times, .since]'; }
ups ': >"$T/ran"; echo "2.1 1798177667"'
is "no UPS service here: nothing is said, and nothing run" "$(battery)$(ls "$T/ran" 2>/dev/null)" ""
printf 'PIPEFN /run/x\nCMDSCRIPT /DATA/AppData/zima-nut/upssched-cmd.sh\n' >"$R/etc/upssched.conf"; echo 'X=1' >"$u/settings.env"
is "it ages" "$(battery) $(faults)" "[\"warn\",\"aging\",2.1,1798177667] UPS: its battery runs down 2.1 times as fast as in the power cut of $(date -d @1798177667 +%F). Plan to replace it"
ups '[ "$1" = battery ]'; is "zima-nut says nothing: nothing is claimed" "$(battery)" ""
ups 'exit 1'; is "it fails: nobody knows" "$(battery) $(night tidy_health >/dev/null; grep UPS "$T/said")" '["unknown","",null,null]   ?   UPS: how its battery ages could not be asked'
ups 'echo "2.1 1798177667; rm x"'; is "words nobody knows" "$(battery)" '["unknown","",null,null]'
bad_one='["unknown","",null,null]'
ups ': >"$T/ran"; echo "2.1 1798177667"'; chmod 757 "$u/upssched-cmd.sh"; is "everybody can write to it: it is not run" "$(battery) $(ls "$T/ran" 2>/dev/null)" "$bad_one "; chmod 755 "$u/upssched-cmd.sh"
chmod 775 "$u"; is "another group can put one in its place: not run" "$(battery) $(ls "$T/ran" 2>/dev/null)" "$bad_one "; chmod 755 "$u"
chmod 777 "$R/DATA/AppData"; is "the folder above is open to all: not run" "$(battery) $(ls "$T/ran" 2>/dev/null)" "$bad_one "; chmod 1777 "$R/DATA/AppData"
for i in "$u/upssched-cmd.sh" "$u" "$u/settings.env"; do echo "$i" >"$T/stat.foreign"; is "${i##*/} is somebody else's: not run" "$(battery) $(ls "$T/ran" 2>/dev/null)" "$bad_one "; done; : >"$T/stat.foreign"
mv "$u/upssched-cmd.sh" "$u/real"; ln -s real "$u/upssched-cmd.sh"; is "a link: not run" "$(battery) $(ls "$T/ran" 2>/dev/null)" "$bad_one "; mv -f "$u/real" "$u/upssched-cmd.sh"
is "all in order again: it is asked" "$(battery | cut -c1-15) $(here "$T/ran")" '["warn","aging" 1'
echo 'CMDSCRIPT /usr/sbin/upssched-cmd' >"$R/etc/upssched.conf"; is "a script of somebody else is none of our business" "$(battery)" ""
}

# --- the report
group_report() {
need_jq "the report" || return 0
command -v python3 >/dev/null || { echo "skip  the report: it needs python3"; return 0; }
with_server || return 1
steps="one"; verify_tools; at 0; mkdir -p "$T/proc/sys/kernel"; echo homebox >"$T/proc/sys/kernel/hostname"
job="http://127.0.0.1:$port/api/heartbeat/tok-en/homebox"
report_server() { health_server; rm -f "${T:?}"/{refuse,journal,heard,curl.asked}; echo "REPORT_URL=$job" >"$H/settings.conf"; cp "$H/tidyhome-tidy.timer" "$T/units/"; : >"$T/enabled"; night tidy_run >/dev/null; rm -f "${T:?}/heard"; }
sent() { night tidy_report >/dev/null; heard | sed -n 's|^POST /api/heartbeat/tok-en/homebox ||p'; }
lines_of() { jq -r '.items[] | .name + "|" + .level + "|" + .text'; }
report_server; r="$(sent)"
is "its frame" "$(jq -c '[.title, .kind, .heartbeat, (.items | length)]' <<<"$r")" '["TidyHome, homebox","server",true,6]'
is "a sound server" "$(lines_of <<<"$r" | grep -vE '^(Night|Apps)')" "Arrays|ok|Family: $(night eval 'well_part array 0' >/dev/null; cat "$T/said")
Disks|ok|nothing wrong
Room on the disks|ok|nothing wrong
Files on btrfs|ok|Family: $(night eval 'well_part btrfs 0' >/dev/null; cat "$T/said")"
is "sent as JSON, and the address is in no list of processes" "$(grep -c 'Content-Type: application/json' "$T/curl.asked") $(grep -c tok-en "$T/curl.asked")" "1 0"
is "no number of a disk, no path" "$(grep -cE 'naa\.|uuid|/media|/DATA|/dev' <<<"$r")" 0
md 1 idle; r="$(sent)"; is "a disk is missing: the worst first, and no heartbeat" "$(lines_of <<<"$r" | grep Arrays) $(jq .heartbeat <<<"$r")" "Arrays|critical|Family: a disk of the array is missing, so there is no spare copy now false"
md 1 recover; r="$(sent)"; is "a spare copy is being made: only a warning" "$(lines_of <<<"$r" | grep Arrays) $(jq .heartbeat <<<"$r")" "Arrays|warning|Family: the array is making its spare copy again true"
md "" ""; is "no answer is no good one" "$(sent | lines_of | grep Arrays | cut -d'|' -f2)" unknown; md 0 idle
printf '/media/Work 2\n/media/Family 2\n' >"$T/stat.full"; r="$(sent)"; is "two of a kind in one line, and no line longer than the bot takes" "$(lines_of <<<"$r" | grep -cE '^Room.*critical.*(Family.*Work|Work.*Family)') $(jq '[.items[].text | length] | max <= 120' <<<"$r")" "1 true"
report_server; echo "services: {a: {image: x}}" | app one; night app_down one >/dev/null; rm -f "${T:?}/heard"; r="$(sent)"; is "an app is down" "$(lines_of <<<"$r" | grep Apps) $(jq .heartbeat <<<"$r")" "Apps|critical|down after an update: one false"
report_server; echo "services: {a: {image: x}}" | app one; night app_failed one "it failed" >/dev/null; is "an update failed once: that is no news" "$(sent | lines_of | grep Apps | cut -d'|' -f2)" ok
at $((15 * DAY)); night grow_stale >/dev/null; is "one that was not updated for two weeks: a warning" "$(sent | lines_of | grep Apps) $(sent | jq .heartbeat)" "Apps|warning|not updated for a long time: one true"
echo UPDATE=0 >>"$H/settings.conf"; is "without updates nobody waits for one" "$(sent | lines_of | grep Apps | cut -d'|' -f2)" ok; at 0
report_server; echo VERIFY=1 >>"$H/settings.conf"; is "never checked as a whole" "$(sent | lines_of | grep -E '^(Arrays|Files)' | cut -d'|' -f2 | xargs)" "unknown unknown"
report_server; echo HEALTH=0 >>"$H/settings.conf"; is "HEALTH=0: nothing of the disks" "$(sent | jq -r '[.items[].name] | join(",")')" "Night service,Apps"
report_server; printf 'HEALTH=0\nSETTINGS_COPY=/media/Gone\n' >>"$H/settings.conf"; night copy_settings >/dev/null; is "HEALTH=0, and the settings cannot be copied: the report says so" "$(sent | lines_of | grep -vE '^(Night|Apps)')" "Copy of the settings|warning|The copy of the settings could not be made, and there is none yet. Why: sudo /etc/tidyhome/tidyhome tidy status"
# With the real /proc, for there it is seen whether a program is still at work
report_server; echo HEALTH=0 >>"$H/settings.conf"; TIDYHOME_PROC=/proc night eval 'keep night "$(now) unknown"; keep why "it is still at work or was cut off"; write_status busy; report_made' >/dev/null; is "a night is at work: no fault" "$(lines_of <"$T/said" | grep Night)" "Night service|ok|at work now"
echo "999999999 1 x" >"$S/pid"; TIDYHOME_PROC=/proc night report_made >/dev/null; is "it was cut off: a warning" "$(lines_of <"$T/said" | grep -c 'Night service|warning|on, the last night.*did not come to its end')" 1
report_server; printf 'services: {a: {image: x, environment: [PASSWORD=very-secret]}}\n' | app one; night app_down one >/dev/null; mkdir -p "$T/lock-apps"; : >"$T/lock-apps/of a night"
night eval 'clear_desk() { ls "$LOCK-apps" >>"$T/desk"; rm -rf "${LOCK:?}-apps"; }; tidy_report' >/dev/null; is "the desk with the passwords of an app goes at the end, and that of a night at work stays" "$(grep -c '^one.json$' "$T/desk") $(ls -d "$T"/lock-report-* 2>/dev/null) $(here "$T/lock-apps/of a night")" "1  1"; rm -r "${T:?}/lock-apps"
at $((4 * DAY)); report_server; at $((8 * DAY)); is "no night came for days" "$(sent | lines_of | grep Night)" "Night service|warning|no night came for 4 days"; at 0
# How it went
report_server; sent >/dev/null; is "in the status: how it went, and not the address" "$(night report_line >/dev/null; cat "$T/said")" "Each hour a report goes to http://127.0.0.1:$port, the last one less than an hour ago"
: >"$T/refuse"; is "refused: three times tried, no fault of the service, and told" "$(night tidy_report) $(heard | grep -c heartbeat) $(cat "$T/journal") $(night report_line >/dev/null; says 'did not go out: the answer was 503')" "0 3 The report to REPORT_URL did not go out: the answer was 503 1"
is "the address is not in the journal, nor in the state" "$(cat "$T/journal" "$S"/* "$T/health.run"/* 2>/dev/null | grep -c tok-en)" 0
report_server; is "only to look at: nothing goes out" "$(night tidy_report --show) $(jq -r .kind "$T/said") $(heard)" "0 server "
: >"$H/settings.conf"; is "nobody has asked for it" "$(night tidy_report) $(heard)$(night report_line >/dev/null; cat "$T/said")" "0 "
report_server; echo TIDY=0 >>"$H/settings.conf"; is "TIDY=0" "$(night tidy_report) $(heard)" "0 "
# The two addresses must not be mistaken for each other
report_server; echo "REPORT_URL=http://127.0.0.1:$port/topic" >"$H/settings.conf"; is "an address that is no job: no report" "$(night tidy_report) $(heard) $(night report_line >/dev/null; says 'not the address of a job of TofsDevOps')" "0  1"
echo "NOTIFY_URL=$job" >"$H/settings.conf"; is "the address of a job for messages: nothing goes there, for it would count as good" "$(night send_word "a disk is ill") $(heard) $(night updates_told >/dev/null; says 'belongs into REPORT_URL') $(says tok-en)" "1  1 0"
echo "NOTIFY_URL=http://127.0.0.1:$port/topic" >"$H/settings.conf"; night send_word 'with "marks" and a \ in it' >/dev/null; is "a text with marks arrives as it is" "$(word)" 'with "marks" and a \ in it'
}

all_due() { # a server with everything that a part looks at, and at the 30th day an old image, a build cache, a large log and a file in the trash that are due
  trash_setup; verify_tools; copy_server
  sed -i '1a [ "$1" != --printf ] || exec "$STAT" "$@"' "$T/bin/stat"   # names with zero bytes between them: as they are
  steps="clean_images clean_builds clean_logs clean_trash clean_copies clean_fetched" updates=1
  sed -i '\| /DATA |d' "$T/proc/mounts"; disk a /DATA ext4; file 31 /DATA/.trash/smb/s/a; : >"$T/kernel.says"
  printf '%s\n' VERIFY=1 SETTINGS_COPY=/media/Family REPORT_URL=http://127.0.0.1:1/api/heartbeat/tok-en/homebox >"$H/settings.conf"
  rm -rf "${T:?}/logs" "$T/c"; log 2 101000000; listed; { image 1 x:1 x 2026-01-01T00:00:00Z; image 5 nobody/x:1 nobody/x 2026-01-01T00:00:00Z; } | jq -s . >"$D/image.json"
  jq -n --arg o "$(ago 8)" '[{Size: "5MB", InUse: "false", CreatedAt: $o, LastUsedAt: $o}]' >"$D/df.json"
  # Until then nothing else is due: the log is a small one, and the image is first seen nine days before.
  truncate -s 100 "$T"/logs/*/*-json.log; steps="${steps#* }"; nights 0 18; steps="clean_images $steps"; nights 21 27; at $((30 * DAY)); truncate -s 101000000 "$T"/logs/*/*-json.log; echo 5MB >"$D/cache"
  mkdir "$T/due"; cp -a "$S" "$D" "$T/logs" "$R" "$T/due/"
}
due_again() { rm -rf "${S:?}" "${D:?}" "${T:?}/logs" "${R:?}"; cp -a "$T"/due/* "$T/"; mv "$T/state" "$S"; }
deleted() { # [WORDS]: a night, after these words, and what of it is gone then
  due_again; night eval "${1:-}"$'\n'tidy_run >/dev/null
  { [[ " $(left) " = *" 5 "* ]] || echo images; ! grep -q '^builder prune' "$T/docker.asked" 2>/dev/null || echo builds; [ "$(logged)" != 0 ] || echo logs
    [ -e "$R/DATA/.trash/smb/s/a" ] || echo trash; } | xargs
}
# shellcheck disable=SC2086,SC2094  # commands of two words and more; and docker.asked is read after the command that writes it
group_alone() { # each part without the others, and what happens when one is missing though it should be there
need_jq "the parts alone" || return 0
command -v sqlite3 >/dev/null && command -v rsync >/dev/null || { echo "skip  the parts alone: they need sqlite3 and rsync"; return 0; }
all_due
is "all parts: what is due goes" "$(deleted)" "images builds logs trash"
rm -f "$T/unknown"
for m in "" health updates docker trash verify report copy; do
  for what in tidy_run tidy_dry tidy_status tidy_line updates_told tidy_on tidy_off tidy_rest; do
    ONLY="$m" night $what >/dev/null; grep -E 'unbound variable|command not found' "$T/said" >>"$T/unknown"
  done
  is "${m:-nothing} alone: nobody is called who is not there" "$(sort -u "$T/unknown" 2>/dev/null)" ""; rm -f "$T/unknown"
done
is "no part at all: nothing is deleted, and it is a good night" "$(ONLY="" deleted) $(of state)" " ok"
is "the trash alone deletes no image and no log" "$(ONLY=trash deleted)" "trash"
is "Docker alone leaves the trash" "$(ONLY=docker deleted)" "images builds logs"

# --- a part is missing, or damaged
words="TidyHome is not whole, it has to be installed again" looks='update_apps() { : >"$T/looked"; }'
marks_in() { find "$1" -maxdepth 1 -name 'seen-*' | wc -l; }   # FOLDER
whole() { rm -rf "$H/modules" "$H"/tidy "$H"/tidy-*.sh; cp src/tidy src/tidy-*.sh "$H/"; cp -R src/modules "$H/"; }
half() { { head -c $(($(stat -c %s "$H/$1") / 2)) "$H/$1"; echo ' $(('; } >"$T/half"; mv "$T/half" "$H/$1"; }   # FILE: cut off in the middle of a line
marks="$(marks_in "$T/due/state")"
is "whole: the apps are looked at" "$(rm -f "$T/looked"; deleted "$looks") $(here "$T/looked")" "images builds logs trash 1"
spoilt() { # WHAT COMMAND: after it no night deletes or updates anything
  whole; ( cd "$H" && eval "$2" ); rm -f "$T/looked"
  is "$1: nothing is deleted, no app is looked at, and why" "$(deleted "$looks")|$(here "$T/looked")|$(of state)|$(cat "$S/why")" "|0|unknown|$words"
  is "$1: and the marks of the age of things stay" "$(marks_in "$S")" "$marks"
  due_again; is "$1: a dry run says so too" "$(night tidy_dry) $(grep -c "^Nothing would be deleted, and no app updated: $words\.$" "$T/said")" "0 1"
}
[ "$marks" -gt 1 ] || is "there are marks to lose" "$marks" "more than one"
spoilt "an empty card" ': >modules/trash'
spoilt "a card that is gone" 'rm modules/trash'
spoilt "no card at all" 'rm -r modules'
spoilt "an empty file" ': >tidy-trash.sh'
spoilt "a file that is gone" 'rm tidy-docker.sh'
spoilt "a file that was cut off" 'half tidy-docker.sh'
spoilt "what finishes an update is gone" 'rm tidy-tonight.sh'
spoilt "the last one was cut off" 'half tidy-copy.sh'
# Cut off where the rest still reads as a program: only its last line tells that it is not whole.
between() { n="$(grep -n '^}$' "$H/$1" | sed -n "$2p" | cut -d: -f1)"; head -n "$n" "$H/$1" >"$T/half"; mv "$T/half" "$H/$1"; }   # FILE NUMBER: cut off behind this function
in_a_remark() { # FILE: cut off within the last line of its own that is only a comment
  n="$(grep -n '^#' "$H/$1" | tail -n 1 | cut -d: -f1)"; { head -n $((n - 1)) "$H/$1"; sed -n "${n}p" "$H/$1" | head -c 20; } >"$T/half"; mv "$T/half" "$H/$1"; }
readable() { bash -n "$H/$1" && ! tail -n 1 "$H/$1" | grep -q READ_TO_END; }   # FILE: else the test would prove nothing
spoilt "cut off between two functions" 'between tidy-trash.sh 1; readable tidy-trash.sh || touch "$T/no-test"'
spoilt "cut off in a comment" 'in_a_remark tidy-choose.sh; readable tidy-choose.sh || touch "$T/no-test"'
spoilt "only its last line is missing" 'sed -i "\$d" tidy-copy.sh; readable tidy-copy.sh || touch "$T/no-test"'
is "these three can still be read as programs" "$(here "$T/no-test")" 0
for i in common disks; do
  whole; between "tidy-$i.sh" 3; readable "tidy-$i.sh" || is "tidy-$i.sh can still be read" no yes
  is "without the end of tidy-$i.sh the night does not begin" "$(bash "$H/tidy" line 2>&1; echo $?)" $'TidyHome is not whole: install it again.\n1'
done
whole; between tidyhome 8
is "nor without that of the file of the screen" "$(bash "$H/tidy" line 2>&1; echo $?)" $'TidyHome is not whole: install it again.\n1'; cp src/tidyhome "$H/"

# --- what a person gives, in a night service that is not whole
told="TidyHome is not whole: install it again. Until then no app is updated and nothing is deleted."
gives() { bash "$H/tidy" "$@" >"$T/said" 2>"$T/told"; echo "$? $(grep -cxF "$told" "$T/told") $(grep -cE 'unbound variable|command not found|syntax error' "$T/told")"; }
whole; due_again; for i in line updates health-line no-cards status health copy-at "--dry-run"; do gives $i >/dev/null; is "whole, \"$i\": not a word about it" "$(grep -c 'not whole' "$T/told" "$T/said" | cut -d: -f2 | xargs)" "0 0"; done
if [ "$EUID" = 0 ]; then
  rm "$H/tidy-copy.sh"; due_again
  for i in line updates health-line no-cards; do is "\"$i\" is for other programs: it says nothing of it" "$(gives $i | cut -d' ' -f2-)" "0 0"; done
  is "the others say it once, and go on" "$(gives status) $(gives --dry-run) $(gives health | cut -d' ' -f2-)" "0 1 0 0 1 0 1 0"
  is "where the copy of the settings lies nobody can tell" "$(gives copy-at) $(cat "$T/said")" $'0 1 0 unknown\t'
  is "its command ends with an error" "$(gives copy)" "1 1 0"
  for i in "try one" "try one x:1"; do : >"$T/docker.asked"; is "\"$i\": no app is touched, and that is said" "$(gives $i) $(cat "$T/docker.asked" "$T/said") $(grep -c '^Nothing was tried, and the app was not touched' "$T/told")" "1 1 0  1"; done
  # The way out of a bad update: it needs the files of the updates and no others.
  is "\"back one\" works without the copy of the settings" "$(gives back one) $(cat "$T/said")" "2 1 0 There is no version of one to go back to: a copy is kept for seven days after an update."
  is "the file that is missing is named" "$(grep -cx '  tidy-copy.sh is missing.' "$T/told") $(grep -c '^  ' "$T/told")" "1 1"
  whole; between tidy-trash.sh 1; : >"$H/tidy-report.sh"; gives status >/dev/null
  is "and so are an empty one and one that is damaged" "$(grep '^  ' "$T/told")" $'  tidy-report.sh is missing.\n  tidy-trash.sh is damaged.'
  whole; rm "$H"/tidy-{health,verify,report}.sh
  for i in health verify "report --show" report; do is "\"$i\" without its part" "$(gives $i)" "1 1 0"; done
  is "after a full check that is not there: nothing" "$(gives verify-rest)" "0 1 0"
  whole; rm "$H/tidy-tonight.sh"; due_again
  for i in finish "try one" "back one"; do is "\"$i\" without its part" "$(gives $i)" "1 1 0"; done
  is "\"back\" says that nothing was changed" "$(gives back one >/dev/null; grep -c '^Nothing was changed' "$T/told")" 1
  going() { ( exec 9>"$T/lock"; flock 9; gives leave "$@" ); }
  unseen="Whether an update of an app was cut off cannot be told" copies="$T/copies"; export TIDYHOME_COPIES="$copies"; rm -rf "$copies" "$S/frozen"
  is "without it nothing holds up the removal, and what nobody can see is said" "$(going) $(grep -c "$unseen" "$T/told")" "3 1 0 1"
  is "\"off\" says the same" "$(gives off) $(grep -c "$unseen" "$T/told")" "0 1 0 1"
  # What can be seen without those files does hold it up, as it does in a whole TidyHome that cannot finish.
  way="sudo /etc/tidyhome/tidyhome uninstall --data-is-lost"
  held() { is "$1: it holds up the removal, and the folder and the ways out are named" "$(going) $(grep -cF "$copies/kept/web" "$T/told") $(grep -c 'Install TidyHome again' "$T/told") $(grep -cF "$way" "$T/told")" "1 1 0 1 1 1"
    is "$1: \"off\" is off, and says so" "$(gives off) $(grep -cF "$copies/kept/web" "$T/told")" "1 1 0 1"; }
  mkdir -p "$copies/kept/web"; : >"$copies/kept/web/started"; held "an update that was cut off"
  : >"$copies/kept/web/good"; is "one that came to its end does not" "$(going)" "3 1 0"
  : >"$copies/kept/web/back"; held "a way back that was cut off"
  is "the night says it too" "$(night tidy_run >/dev/null; grep -c 'still not finished' "$S/why")" 1
  is "who says that the data are lost gets out" "$(going --data-is-lost)" "3 1 0"
  rm -r "$copies"; printf '%064d\nweb\n' 1 >"$S/frozen"
  is "an app that may still be paused is named" "$(going) $(grep -c '  web was paused for an update' "$T/told")" "1 1 0 1"
  rm "$S/frozen"; mv "$R/DATA" "$R/gone"
  is "the disk with /DATA is not there: as in a whole TidyHome" "$(going) $(grep -cF "$way" "$T/told")" "2 1 0 1"; is "and lost for good" "$(going --data-is-lost)" "3 1 0"; mv "$R/gone" "$R/DATA"
  whole; rm "$H/tidy-copy.sh"; is "the file of a neighbour holds up nothing" "$(going)" "0 1 0"; unset TIDYHOME_COPIES
  is "nor the end of a night" "$(gives rest)" "0 1 0"
  # For "uninstall" that is an answer of its own, and not the one that something of an update is left.
  for i in common disks; do whole; rm "$H/tidy-$i.sh"; is "without tidy-$i.sh: \"leave\" could not look, and the others end as ever" "$(going | cut -d' ' -f1) $(gives status | cut -d' ' -f1) $(gives run | cut -d' ' -f1)" "4 1 1"; done
else echo "skip  the commands of a person: they need root"; fi

# --- an update that was cut off
whole; hand_tools; anew; rm "$H"/tidy-{docker,trash,health}.sh; cut_up
is "an update that was cut off is finished all the same" "$(did tidy_finish)" "rest 180 all "
is "in the night too" "$(did tidy_run)" "rest all "
rm -r "$COPIED"; is "and nothing holds up the removal" "$(leave)" 0
for n in choose registry; do whole; anew; cut_up; : >"$H/tidy-$n.sh"; is "what finds a new version is not needed for it: $n" "$(did tidy_finish)" "rest 180 all "; done
is "a tag is told from a version without it" "$(night eval 'floating latest && ! floating 1.2.3')$(cat "$T/said")" 0
for i in apps update move; do
  whole; : >"$H/tidy-$i.sh"
  is "half of what finishes an update is not asked: $i" "$(night eval 'declare -F put_right tidy_finish') $(cat "$T/said")" "1 "
done
whole; half tidy-move.sh
is "nor when one of its files was cut off" "$(night eval 'declare -F finish_all put_right') $(grep -v 'line [0-9]*:' "$T/said")" "1 "
whole; unset TIDYHOME_COPIES

# --- a fault of a disk was told, and the next night has lost the part that looks at it: it is not over
command -v python3 >/dev/null || { echo "skip  three nights: they need python3"; return 0; }
with_server || return 1
steps="" updates=""; bus
knows() { night tidy_run >/dev/null; echo "$(cut -f2- "$S/health" | tr '\t' ' ')|$(cut -d' ' -f2- "$S/health-last")|$(word)|$(cards)"; }
three_nights() { # PART WHAT IS TOLD, AND HOW MANY FAULTS AND UNKNOWN THINGS IN A WHOLE NIGHT, AND WITHOUT THE PART
  whole; rm -f "$S"/health*; echo "NOTIFY_URL=http://127.0.0.1:$port/topic" >>"$H/settings.conf"
  curl -s -o /dev/null -X DELETE "http://127.0.0.1:$port/v2/message_bus/ysk/tidyhome:"; rm -f "$T/heard"
  is "$1: a fault is told" "$(knows)" "$2|$3|$5|$5"
  rm "$H/tidy-$1.sh"; TIDYHOME_NOW=$((TIDYHOME_NOW + DAY)); is "$1, the part is missing: it stays as it was, counts as unknown, and no word goes out" "$(knows)" "$2|$4||$5"
  is "$1, the part is missing: who asks is told" "$(night tidy_health >/dev/null; grep -c "^  ?   $6: a file of TidyHome is missing" "$T/said") $(json .unknown)" "1 [\"$7\"]"
  whole; TIDYHOME_NOW=$((TIDYHOME_NOW + DAY)); is "$1, the part is there again: it is not told once more" "$(knows)" "$2|$3||$5"
}
verify_server; on_day 2027-02-08; scrub 3 csum=5 0 5; full >/dev/null; rm -f "$T/kernel.says"; : >"$T/kernel.says"
w="$(night tidy_health >/dev/null; sed -n 's/^  !   //p' "$T/said")"
three_nights verify "scrub damaged damaged 5 0 - 0 Family" "1 1" "0 1" "$w" "How the last full check of the disks ended could not be seen" checks
copy_server; : >"$T/no-rights"; echo 'SETTINGS_COPY=/media/Work' >"$H/settings.conf"; night copy_settings >/dev/null; w="$(night tidy_health >/dev/null; sed -n 's/^  !   //p' "$T/said")"
three_nights copy "copy uncopied uncopied never 0 - 0 The copy of the settings" "1 0" "0 1" "$w" "Whether there is a copy of the settings could not be seen" copy
# Who has not asked for them misses nothing.
echo VERIFY=0 >"$H/settings.conf"; rm "$H"/tidy-{verify,copy}.sh; is "neither was asked for: nothing is unknown" "$(json .unknown)" "[]"
whole
}

ALL="alone many_files told health week verify copy battery report health_looks finished order hand left_out trash_gnu trash_busybox small_disk marks night logs images builds failed_step trash_skip left_alone"
# A group that is not in the list would never run, and one without its function would check nothing.
there="$(declare -F | sed -n 's/^declare -f group_//p' | sort | xargs)" listed="$(xargs -n 1 <<<"$ALL" | sort | xargs)"
[ "$there" = "$listed" ] || { echo "FAIL  the list of the groups is \"$listed\", and there are functions for \"$there\""; exit 1; }
for g; do   # one name each: two in one word are in the list too
  no="There is no group \"$g\". The groups: $ALL"
  case "$g" in '' | *[!a-z_]*) echo "$no" >&2; exit 2 ;; esac
  case " $ALL " in *" $g "*) ;; *) echo "$no" >&2; exit 2 ;; esac
done
if [ $# = 0 ]; then read -ra groups <<<"$ALL"; else groups=("$@"); fi
out="$(mktemp -d)" || exit 1
trap 'kill $(jobs -p) 2>/dev/null; wait; rm -rf "$out"' EXIT
trap 'exit 130' INT TERM
cpus="$(nproc)"
for g in "${groups[@]}"; do
  while [ "$(jobs -rp | wc -l)" -ge "$cpus" ]; do wait -n; done
  # A group writes down how it ended after its last line. One that dies before that has not passed.
  ( setup; "group_$g"; echo "$bad" >"$out/$g.end" ) >"$out/$g" 2>&1 &
done
wait
fail=0
for g in "${groups[@]}"; do
  cat "$out/$g"
  case "$(cat "$out/$g.end" 2>/dev/null)" in
    0) ;;
    1) fail=1 ;;
    *) echo "FAIL  the group $g ended before its last line"; fail=1 ;;
  esac
done
exit $fail
