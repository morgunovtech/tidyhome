#!/bin/bash
# Runs inside the virtual ZimaOS of tests/vm-apps.sh, once at each start. Which part of the test it is, that script has said:
#   small          an app: tidy try, a night with updates, what ZimaOS shows then, the way back
#   filled         two apps in whose files ZimaOS fills in the user and the time zone; the server gets another zone before the night. The way back of both
#   try            Immich, four containers with a database: only tidy try. And two as the store has them, which must be left alone
#   large          Immich: the same as small, without tidy try
#   cut            the plug is pulled in the middle of a change, and the machine is started again
# Never on a server you need: it installs apps, updates them, and makes a night believe that a day has passed.
# It goes on after a failure where there is something left to learn. No environment of an app is ever printed.
set -u
S=/mnt/overlay/vm-state G=/etc/tidyhome/tidyhome STATE=/etc/tidyhome/state FROM=http://10.0.2.2:8099
APPS=/var/lib/casaos/apps COPIES=/DATA/.tidyhome N=tidyhome-tidy
names_of() { case "$1" in small) echo vaultwarden ;; filled) echo jellyfin syncthing ;; try) echo immich jellyfin syncthing ;; large) echo immich ;; cut) echo vaultwarden ;; esac; }   # PART
declare -A PORT=([vaultwarden]=10380 [jellyfin]=8097 [syncthing]=8384 [immich]=2283)
declare -A ALIVE=([vaultwarden]=/alive [jellyfin]=/health [syncthing]=/rest/noauth/health [immich]=/api/server/ping)
declare -A IMAGE=([vaultwarden]=vaultwarden/server [jellyfin]=linuxserver/jellyfin [syncthing]=linuxserver/syncthing [immich]=ghcr.io/immich-app/immich-server)
declare -A KEEPS=([vaultwarden]=/data [jellyfin]=/config [syncthing]=/config [immich]=/usr/src/app/upload)   # its data, as the app sees them
MAIL=tester@example.com SECRET=made-up-for-one-hour   # of a machine that is thrown away in a few minutes
bad=0
up() { cut -d. -f1 /proc/uptime; }   # not SECONDS: the shell takes those from the clock
say() { echo "$*"; }
ok() { if [ "$1" = 0 ]; then say "ok    $2"; else say "FAIL  $2"; bad=1; echo 1 >$S/bad; sync $S/bad; fi; return "$1"; }
says() { cut -c1-400 | sed 's/^/      # /'; }
head_of() { echo; echo "== $1 ($(up) s)"; }
within() { # $1 seconds, $2 what, the rest: what must become true
  local s=$1 what="$2" t0; t0=$(up); shift 2
  while [ $(($(up) - t0)) -lt "$s" ]; do if "$@"; then ok 0 "$what (after $(($(up) - t0)) s)"; return; fi; sleep 1; done
  ok 1 "$what (not in $s s)"
}
page() { [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' http://127.0.0.1/)" = 200 ]; }
there() { "$G" check >/dev/null 2>&1; }

# --- ZimaOS's own management of apps, asked as its page asks it. Questions from 127.0.0.1 need no sign-in
asks() { # METHOD PATH [more for curl]
  local at; at="$(head -c 100 /run/casaos/app-management.url 2>/dev/null)"
  curl -s -m 60 -X "$1" "${at%/}/v2/app_management$2" "${@:3}"
}
manages() { asks GET /compose | jq -e 'has("data")' >/dev/null 2>&1; }
folder() { # NAME -> its folder in $APPS. ZimaOS may call it as it likes, so it is found by the image
  local f
  for f in "$APPS"/*/docker-compose.yml; do ! grep -qsE "^ *image: *[\"']?(docker\.io/)?${IMAGE[$1]}[:@]" "$f" || { f="${f%/*}"; echo "${f##*/}"; return; }; done
  return 1
}
dir_of() { cat "$S/$1.folder" 2>/dev/null; }   # NAME -> what "folder" has said once
boxes() { docker ps -aq --no-trunc --filter "label=com.docker.compose.project.working_dir=$APPS/$1" "${@:2}"; }   # FOLDER
main_box() { # NAME
  local id image
  for id in $(boxes "$(dir_of "$1")"); do
    image="$(docker inspect -f '{{.Config.Image}}' "$id")" image="${image#docker.io/}"; [[ "$image" != "${IMAGE[$1]}"[:@]* ]] || { echo "$id"; return; }
  done
  return 1
}
tag_of() { sed -nE "s|^ *image: *[\"']?(docker\.io/)?${IMAGE[$1]}:([^\"' ]+).*|\2|p" "$APPS/$(dir_of "$1")/docker-compose.yml" | head -1; }   # NAME, by the file
runs_tag() { docker inspect -f '{{.Config.Image}}' "$(main_box "$1")" 2>/dev/null | sed 's/^.*://'; }   # NAME, by the container
runs_right() { # NAME TAG: the container has the very image that this tag stands for
  local id want; id="$(main_box "$1")" && want="$(docker image inspect -f '{{.Id}}' "${IMAGE[$1]}:$2" 2>/dev/null)" && [ "$(docker inspect -f '{{.Image}}' "$id")" = "$want" ]
}
given() { docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$(main_box "$1")" | grep -E '^(PUID|PGID|TZ)=' | sort | paste -sd ' ' -; }   # NAME: what ZimaOS has filled in, and no other value
alive() { [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' "http://127.0.0.1:${PORT[$1]}${ALIVE[$1]}")" = 200 ]; }   # NAME
place_of() { docker inspect -f '{{range .Mounts}}{{.Destination}}{{"\t"}}{{.Source}}{{"\n"}}{{end}}' "$(main_box "$1")" | awk -F '\t' -v d="${KEEPS[$1]}" '$1 == d { print $2 }'; }   # NAME
by_hand() { # NAME: what ZimaOS would have done, if it does not take the app from here
  mkdir -p "$APPS/$1" && cp "$S/$1.yml" "$APPS/$1/docker-compose.yml" || return
  # Of the devices in the file the machine has none; ZimaOS leaves out those that are missing, and Docker would not start the app.
  local more=(); ! grep -q '^ *devices: *$' "$S/$1.yml" || { printf 'services:\n  %s:\n    devices: !reset []\n' "$1" >"$S/more.yml"; more=(-f "$S/more.yml"); }
  AppID="$1" PUID=1000 PGID=1000 TZ=UTC timeout 300 docker compose --project-directory "$APPS/$1" -f "$APPS/$1/docker-compose.yml" ${more[@]+"${more[@]}"} -p "$1" up -d 2>&1 | grep -viE 'environment|password|secret|token' | tail -5 | says
}
install() { # NAME
  local code
  curl -sf -m 20 -o "$S/$1.yml" "$FROM/apps/$1.yml" || { ok 1 "$1: its file from the store"; return; }
  code="$(asks POST /compose -H 'Content-Type: application/yaml' --data-binary @"$S/$1.yml" -o "$S/said" -w '%{http_code}')"
  say "$1: POST /v2/app_management/compose: $code $(head -c 300 "$S/said" | tr '\n' ' ')" | says
  [[ "$code" = 2* ]] && return
  say "NOT LOOKED AT: how ZimaOS itself installs $1. Its app management said $code, so its file was laid and started by hand"
  by_hand "$1"
}
refusals() { # NAME -> how often ZimaOS has given up its installation because an image could not be fetched, by its own log
  local n; n="$(sed -n 's/^name: *//p' "$S/$1.yml" | head -1 | tr -d "\"' ")"
  journalctl --no-pager -b -o cat -u zimaos-app-management -u casaos-app-management | grep -F 'failed to install compose app' | grep -F 'Failed to pull image' | grep -cF "\"name\": \"${n:-$1}\""
}
declare -A AGAIN=()
once_more() { # NAME: a registry that gave nothing is no word about us, so ZimaOS is asked again, up to three times. For no other cause. 1: it is over
  local n; n="$(refusals "$1")"
  [ "$n" -gt "${AGAIN[$1]:-0}" ] || return 0
  [ "$n" -le 3 ] && [ "$(up)" -lt 500 ] || return 1
  AGAIN[$1]=$n
  say "ANSWER $1: ZimaOS could not fetch an image ($(up) s). It is asked to install the app again, $n of 3"
  sleep 20; install "$1"
}
cause() { local n; n="$(refusals "$1")"; [ "$n" = 0 ] || say "ZimaOS could not install it, for it could not fetch an image, $n times. So nothing of it was tested"; }   # NAME
stands() { # NAME: ZimaOS has made its folder, all of it runs, and it answers
  local dir n; dir="$(folder "$1")" || return
  echo "$dir" >"$S/$1.folder"
  n="$(grep -cE '^ +image:' "$APPS/$dir/docker-compose.yml")"
  [ "$(boxes "$dir" --filter status=running | wc -l)" = "$n" ] && alive "$1"
}
why_not() { # NAME: what there is to see when it does not come up
  local id
  (cd "$APPS" && echo "folders: $(echo ./*)") 2>&1 | says
  docker ps -a --format '{{.Names}} {{.Image}} {{.Status}}' | says
  docker images --format '{{.Repository}}:{{.Tag}} {{.Size}}' | says
  journalctl --no-pager -b -o cat -u zimaos-app-management -u casaos-app-management | grep -iE 'error|fail|denied|limit' | grep -viE 'environment|password|secret|token' | tail -8 | says
  id="$(main_box "$1")" && docker logs --tail 8 "$id" 2>&1 | grep -viE 'password|secret|token|key' | says
  df -h /DATA | says; free -m | says
}

# --- a little data in each app, made through the app itself, and one word that says whether they are there
ask() { curl -s -m 20 -H 'Content-Type: application/json' "$@"; }   # an app
fill() { # NAME
  local at="http://127.0.0.1:${PORT[$1]}" token hash key _
  case "$1" in
    vaultwarden)   # an account with a number of rounds that nobody else has: whoever signs in is told it. Without a mail server the word it sends by mail is in the answer
      hash="$(printf %s "$SECRET" | base64)"
      token="$(ask "$at/identity/accounts/register/send-verification-email" -d "{\"email\":\"$MAIL\",\"name\":\"tester\"}" | tr -d '"')"
      jq -cn --arg m "$MAIL" --arg t "$token" --arg h "$hash" '{email: $m, emailVerificationToken: $t, masterPasswordHash: $h, masterPasswordHint: null, kdf: 0, kdfIterations: 654321,
        userSymmetricKey: "2.AAAAAAAAAAAAAAAAAAAAAA==|AAAAAAAAAAAAAAAAAAAAAA==|AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
        userAsymmetricKeys: {publicKey: "AAAA", encryptedPrivateKey: "2.AAAAAAAAAAAAAAAAAAAAAA==|AAAAAAAAAAAAAAAAAAAAAA==|AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="}}' |
        ask -o /dev/null -w 'its account: %{http_code}\n' "$at/identity/accounts/register/finish" -d @- | says ;;
    jellyfin)   # what its first screens ask
      # It says that it is well before it answers these.
      for _ in $(seq 60); do [ "$(ask -o /dev/null -w '%{http_code}' "$at/Startup/Configuration")" != 200 ] || break; sleep 1; done
      ask -o /dev/null "$at/Startup/Configuration" -d '{"ServerName":"tidyhome-test","UICulture":"en-US","MetadataCountryCode":"US","PreferredMetadataLanguage":"en"}'
      ask -o /dev/null "$at/Startup/User"   # it makes the first user when it is asked for it
      ask -o /dev/null -w 'its user: %{http_code}\n' "$at/Startup/User" -d "{\"Name\":\"tester\",\"Password\":\"$SECRET\"}" | says
      ask -o /dev/null -w 'its first screens: %{http_code}\n' -X POST "$at/Startup/Complete" | says ;;
    syncthing)
      key="$(sync_key)"
      ask -o /dev/null -w 'its folder: %{http_code}\n' -K - -X PUT "$at/rest/config/folders/tidyhome-test" -d '{"id":"tidyhome-test","label":"by the test","path":"/config/tidyhome-test"}' <<<"$key" | says ;;
    immich)
      ask -o /dev/null -w 'its administrator: %{http_code}\n' "$at/api/auth/admin-sign-up" -d "{\"email\":\"$MAIL\",\"password\":\"$SECRET\",\"name\":\"tester\"}" | says
      # The smallest picture there is: one point.
      base64 -d <<<'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' >"$S/one.png"
      immich_key | curl -s -m 30 -o /dev/null -w 'its picture: %{http_code}\n' -K - -F "assetData=@$S/one.png;filename=one.png" -F fileCreatedAt=2020-01-02T03:04:05.000Z -F fileModifiedAt=2020-01-02T03:04:05.000Z \
        -F deviceAssetId=one -F deviceId=test "$at/api/assets" | says ;;
  esac
}
# These two give a line for curl's stdin: a key stands in no list of programs, and is printed nowhere.
sync_key() { sed -nE 's|.*<apikey>([^<]+)</apikey>.*|header = "X-API-Key: \1"|p' "$(place_of syncthing)/config.xml"; }
immich_key() { ask "http://127.0.0.1:${PORT[immich]}/api/auth/login" -d "{\"email\":\"$MAIL\",\"password\":\"$SECRET\"}" | jq -r '.accessToken | strings | "header = \"Authorization: Bearer \(.)\""' 2>/dev/null; }
data() { # NAME -> what it holds, in a line that stays the same
  local at="http://127.0.0.1:${PORT[$1]}"
  case "$1" in
    vaultwarden) ask "$at/identity/accounts/prelogin" -d "{\"email\":\"$MAIL\"}" | jq -r 'if .kdfIterations == 654321 then "an account with its own number of rounds" else null end' ;;
    jellyfin) ask "$at/System/Info/Public" | jq -r '"server \(.Id), called \(.ServerName), its first screens done: \(.StartupWizardCompleted)"' ;;
    syncthing) ask -K - "$at/rest/config/folders" <<<"$(sync_key)" | jq -r '"folders: \([.[].id] | sort | join(" "))"' ;;
    immich) echo "set up: $(ask "$at/api/server/config" | jq -r .isInitialized), pictures: $(immich_key | ask -K - "$at/api/assets/statistics" | jq -r .total)" ;;
  esac 2>/dev/null | head -c 300
}
made() { [ -s "$S/$1.data" ] && ! grep -qE 'null|pictures: 0|pictures: $|done: false|folders: $' "$S/$1.data"; }   # NAME: "data" has found what "fill" was to make
holds() { [ "$(data "$1")" = "$(cat "$S/$1.data")" ] && [ "$(cat "$S/$1.place")" != "" ] && [ "$(cat "$(cat "$S/$1.place")/tidyhome-test.txt" 2>&1)" = "from before" ]; }   # NAME
has_data() { # NAME WHEN
  # An app that has only just begun to answer may need a moment for its database.
  local _; for _ in 1 2 3 4 5 6; do ! holds "$1" || break; sleep 3; done
  holds "$1"; ok $? "$1: $2 its data are there: $(data "$1")" || say "before: $(cat "$S/$1.data")" | says
}

# --- what must stay as it is
sign() { # FOLDER: the file and every container of the app: which one, its image, since when it runs, how often it had to be started
  sha256sum <"$APPS/$1/docker-compose.yml"
  # shellcheck disable=SC2046  # numbers of containers
  docker inspect -f '{{.Name}} {{.Id}} {{.Image}} {{.State.StartedAt}} {{.RestartCount}} {{.State.Status}}' $(boxes "$1") | sort
}
only_images() { # NAME: its file differs from the one of the installation in lines that name an image, and in nothing else
  local f; f="$APPS/$(dir_of "$1")/docker-compose.yml"
  [ "$(grep -vE '^ *image:' "$S/$1.before" | sha256sum)" = "$(grep -vE '^ *image:' "$f" | sha256sum)" ] && [ "$(wc -l <"$S/$1.before")" = "$(wc -l <"$f")" ] && return
  # Which lines, by their first word only: there may be a password in one.
  comm -3 <(sort "$S/$1.before") <(sort "$f") | sed -E 's/^\t?( *)(- *)?([A-Za-z0-9_-]*).*/\3/' | head -12 | says
  return 1
}
untouched() { [ "$(sha256sum <"$S/$1.before")" = "$(sha256sum <"$APPS/$(dir_of "$1")/docker-compose.yml")" ]; }   # NAME: its file is as at first, to the byte
nothing_left() { # WHEN: neither containers of a rehearsal, nor its network, nor its folder, nor an app that stands still
  local left
  left="$(docker ps -a --format '{{.Names}} {{.Label "com.docker.compose.project"}}' | grep tidyhome-try; docker network ls --format '{{.Name}}' | grep tidyhome-try; docker volume ls -q | grep tidyhome-try
    docker ps --filter status=paused --format 'paused: {{.Names}}'; ls -d $COPIES/try /run/$N.lock-apps "$APPS"/*/*.tidyhome $STATE/frozen 2>/dev/null)"
  [ -z "$left" ]; ok $? "$1 nothing of a rehearsal is left" || says <<<"$left"
}
counted() { # NAME WHEN: as many containers as there are services
  local n; n="$(grep -cE '^ +image:' "$S/$1.before")"
  [ "$(boxes "$(dir_of "$1")" | wc -l)" = "$n" ]; ok $? "$1: $2 it has $n of its containers and no more"
}
diary() { # FOLDER SINCE: the lines of TidyHome about it. By itself they come from the journal, so a night in a unit has them too
  journalctl --no-pager -q -t $N --since "@$2" -o short-iso | grep -F " $1: " | sed -E 's/^([^ ]+) [^ ]+ /\1 /'
}
last_said() { diary "$1" "$2" | tail -1 | sed "s/^.* $1: //"; }

# --- the parts of the test
probe() { # what of ZimaOS this rests on: if a later version does it in another way, it is to be read here
  local b=/usr/bin/zimaos-app-management
  [ -e $b ] || b="$(command -v casaos-app-management)"
  say "its app management: $b, at $(cat /run/casaos/app-management.url 2>&1)" | says
  say "the ways it knows: $(grep -aoE '/(zimaapps?|compose|installed|apps|web/appgrid)(/[a-zA-Z0-9_:{}-]+){0,6}' "$b" 2>/dev/null | sort -u | head -90 | tr '\n' ' ')" | fold -w 390 | says
  say "missing of what this test uses: $(for tool in base64 comm curl docker flock fold jq paste realpath systemctl; do command -v $tool >/dev/null || echo "$tool"; done | tr '\n' ' ')" | says
  say "its tools: $(for tool in awk sed find; do echo "$tool is $(realpath "$(command -v $tool)"), $($tool --version 2>&1 | head -1);"; done | tr '\n' ' ')" | says
  docker version -f 'Docker {{.Server.Version}}' 2>&1 | says; docker compose version 2>&1 | says
  df -h /DATA /etc | says; free -m | says
}
options() { # every way src/ calls a program that a small ZimaOS may have in a smaller form: it must know the words, and do what they say
  local d="$S/options" n=0 what call out; rm -rf "$d"; mkdir -p "$d/a/empty" "$d/b"; printf 'one\ttwo\n' >"$d/a/f"; cp "$d/a/f" "$d/a/g"; ln -s f "$d/a/link"
  touch -d "2 days ago" "$d/a/g"; truncate -s 100 "$d/a/f"
  while IFS='|' read -r what call; do
    [ -n "$call" ] || continue; n=$((n + 1))
    out="$(cd "$d" && bash -c "$call" 2>&1 </dev/null | tr '\0\n' '  ')"; [ "$out" = "$what" ] || ok 1 "ZimaOS: $call: says: ${out:0:200}, and not: $what"
  done <<'E'
./a/empty |find ./a -mindepth 1 -xdev -type d -empty -cmin -60 -print0
|find ./a -mindepth 1 -xdev -type d -empty -cmin +60 -print0
./a/g |find ./a -xdev -type f -mtime +0
./a/f |find ./a -type f -mmin -30
./a/f |find ./a -type f -size +15c ! -name '.*' -print
100 ./a/f |find ./a/f -maxdepth 0 -exec stat --printf '%s %n\0' {} +
./a/empty |find ./a -depth -type d -name 'emp*' -print
./a/f ./a/g |find ./a \( -name f -o -iname G \) -print | sort
./a/f ./a/g |find ./a -path ./a/empty -prune -o -type f -print | sort
same |cat a/f | cmp -s - a/f && echo same
other |cmp -s a/f a/g || echo other
two |printf 'one\ttwo\n' | awk -F '\t' -v OFS='\t' -v s=one '$1 == s { print $2 }'
b |awk 'match($0, /b+/) { print substr($0, RSTART, RLENGTH) }' <<<abc
x3 |awk '{ gsub(/[^0-9]/, ""); a["x", $0]; for (i in a) { split(i, p, SUBSEP); print p[1] p[2] } }' <<<"a 3"
5000000000 |awk 'BEGIN { printf "%.0f\n", 5000000 * 1000 }'
b |sed -nE 's|^a(b) *$|\1|p' <<<ab
idle |ionice -c 2 -n 0 echo idle
well |mkdir c && rsync -aHAXS --numeric-ids --delete-before --checksum a/ c/ && rsync -aHAXS --numeric-ids --delete-before --modify-window=-1 a/ c/ && echo well
0 |rsync -naHAXS --numeric-ids --checksum --stats --no-human-readable -- a/ c/ | sed -n 's/^Total transferred file size: \([0-9]*\) .*/\1/p'
well |printf './f\0' >list && rsync -aHAXS --numeric-ids --checksum --from0 --files-from=list -- a/ b/ && rsync -aHAXSm --numeric-ids --checksum --compare-dest="$PWD/c/" -- a/ e/ && [ -s b/f ] && echo well
well |cp --preserve=all --sparse=always -- a/f c/f && sync -f -- c && sync c/f && echo well
.x x |mkdir -p o/x && echo m >o/x/.x && echo n >o/x/f && rsync -rptgoAXx --numeric-ids --max-size=1k --include='/*/' --include='/*/*/' --include='/.*' --include='/*/.*' --exclude='*' -- o/ p/ && echo $(ls -A p/x) $(ls p)
5 |du -s --inodes -- a | cut -f1
well |[ "$(du -sb -- a | cut -f1)" -gt 0 ] && [ "$(stat -f -c '%a %S' . | wc -w)" = 2 ] && [ "$(df -P -k -- . | wc -l)" = 2 ] && echo well
well |chown --reference=a/f -- a/g && mv -T -- a/g a/h && install -m 700 a/f a/i && rm -rf --one-file-system -- a/h && echo well
well |[ "$(realpath -mz -- a/none | tr -d '\0')" = "$PWD/a/none" ] && [ "$(realpath -e -- a/link)" = "$PWD/a/f" ] && echo well
E
  ok 0 "ZimaOS was asked for $n ways to call a program; any it does not know is a FAIL above"
  rm -rf "$d"
}
wait_for() { # NAME UNTIL (seconds since the start): it stands, and gets its data. 1: not in time, and it is not looked at any more
  local dir t0 n end="$2"; t0=$(up)
  while ! stands "$1"; do
    for n in "${NAMES[@]}"; do   # the others fail meanwhile too
      once_more "$n" || [ "$n" != "$1" ] || return 1
    done
    [ -z "${AGAIN[$1]:-}" ] || [ "$end" != "$2" ] || end=$(($2 + 150))   # the last time it is asked may be just before the end
    [ "$(up)" -lt "$end" ] || return 1
    sleep 2
  done
  dir="$(dir_of "$1")"
  ok 0 "$1: installed as $dir, it answers with $(tag_of "$1") (after $(($(up) - t0)) s more)"
  place_of "$1" >"$S/$1.place"
  for n in 1 2 3; do   # it may answer before it takes anything
    fill "$1"; data "$1" >"$S/$1.data"; ! made "$1" || break
    [ $n = 3 ] || { say "$1: its data could not be made yet: $(cat "$S/$1.data")" | says; sleep 15; }
  done
  made "$1" || ok 1 "$1: data of its own could not be made, so nothing tells whether they are kept"
  echo "from before" >"$(cat "$S/$1.place")/tidyhome-test.txt"; test -s "$(cat "$S/$1.place")/tidyhome-test.txt"; ok $? "$1: a file is laid into its folder"
  says <"$S/$1.data"
  given "$1" >"$S/$1.given"; say "what ZimaOS has filled in: $(cat "$S/$1.given")" | says
  cp "$APPS/$dir/docker-compose.yml" "$S/$1.before"; tag_of "$1" >"$S/$1.old"
  HERE+=("$1")
}
patient() { # SECONDS COMMAND…, what it says goes to $S/said. A registry that has had enough of everybody (429) is asked again, up to four times in all, while there is time
  local rc _
  for _ in 1 2 3 4; do
    TIDYHOME_WARM=60 TIDYHOME_SECOND_LOOK=$LOOK timeout "$1" "${@:2}" >"$S/said" 2>&1; rc=$?
    grep -qE 'registry was not reached|image could not be fetched' "$S/said" && [ "$(up)" -lt 500 ] || break
    say "a registry has refused: $(grep -E 'was not reached|not be fetched' "$S/said" | tail -1)" | says; sleep 20
  done
  return $rc
}
same_given() { local now; now="$(given "$1")"; [ "$now" = "$(cat "$S/$1.given")" ]; ok $? "$1: $2 it has the user and the time zone from before: $now"; }   # NAME WHEN
declare -A WHY_NOT=([jellyfin]="a device its docker-compose.yml names is not there" [syncthing]="a whole disk is open to it")
left_alone() { # NAME: as the store has it, it is not touched, for just this reason
  local dir was; dir="$(dir_of "$1")"; was="$(sign "$dir")"
  patient 300 $G tidy try "$dir"; says <"$S/said"
  grep -qE "^(Nothing was tried|It could not be tried): ${WHY_NOT[$1]}\." "$S/said"; ok $? "$1: as the store has it, it is left alone: ${WHY_NOT[$1]}"
  [ "$(sign "$dir")" = "$was" ]; ok $? "$1: nothing of it has changed"
}
witness() { # what ends in a rehearsal, when, with which code, and what it said last: the night service clears all that away
  local at what name code
  docker events --filter type=container --filter event=start --filter event=die --filter event=oom --filter event=destroy --filter label=com.docker.compose.project=tidyhome-try \
    --format '{{.Time}} {{.Action}} {{.Actor.Attributes.name}} {{.Actor.Attributes.exitCode}}' | while read -r at what name code; do
    echo "$(date -d "@$at" +%T) $what $name $code"; [ "$what" != die ] || docker logs --tail 12 "$name" 2>&1 | grep -viE 'password|secret|token|key' | cut -c1-300
  done >>"$S/ended"
}
testimony() { say "what has happened in the rehearsals:" | says; tail -160 "$S/ended" 2>/dev/null | says; journalctl --no-pager -b -o short-iso -u $N -t $N | grep -i rehears | tail -20 | says; }
rehearse() { # NAME: "tidy try", and nothing of the app has changed
  local dir was rc t0; dir="$(dir_of "$1")" t0=$(up); was="$(sign "$dir")"
  patient 900 $G tidy try "$dir"; rc=$?
  grep -viE 'password|secret|token' "$S/said" | says
  [ $rc = 0 ] || testimony
  case $rc in
    0) say "RESULT $1: tidy try: the new version works on a copy (in $(($(up) - t0)) s)" ;;
    1|2) ok 1 "$1: tidy try: $([ $rc = 1 ] && echo "it does not work on a copy" || echo "not tried"): $(grep -E 'does not pass|could not be tried|Nothing was tried' "$S/said" | tail -1)" ;;
    124) say "NOT LOOKED AT: $1: tidy try to its end. It was broken off after 15 minutes"; CUT_OFF=1 ;;
    *) ok 1 "$1: tidy try ended with $rc" ;;
  esac
  [ "$(sign "$dir")" = "$was" ]; ok $? "$1: after the try nothing of it has changed, and it was not started anew" || { echo "before:"; echo "$was"; echo "after:"; sign "$dir"; } | says
  within 30 "$1: after the try it answers" alive "$1"
  has_data "$1" "after the try"
}
after_night() { # NAME SINCE
  local dir old new said; dir="$(dir_of "$1")" old="$(cat "$S/$1.old")" new="$(tag_of "$1")"
  head_of "$1 after the night"
  diary "$dir" "$2" | says
  said="$(last_said "$dir" "$2")"
  within 60 "$1: after the night it answers" alive "$1"
  has_data "$1" "after the night"
  only_images "$1"; ok $? "$1: in its file nothing but the line of the image has changed"
  counted "$1" "after the night"; same_given "$1" "after the night"
  runs_right "$1" "$new"; ok $? "$1: what runs is what its file names: $(runs_tag "$1")"
  if [ "$new" != "$old" ]; then
    say "RESULT $1: updated from $old to $new"; UPDATED+=("$1")
  else
    ok 1 "$1: not updated from $old: ${said:-nothing was said about it}"; testimony
    untouched "$1"; ok $? "$1: its file is as it was, to the byte"
    [ -n "$said" ]; ok $? "$1: the journal says why it was not updated"
  fi
}
number_in() { grep -oE '[0-9]+(\.[0-9]+)+' <<<"$1" | head -1; }   # TAG
zimaos_says() { # NAME: every place in the answers of ZimaOS that names the old or the new version, and nothing of an environment
  local dir old new path what; dir="$(dir_of "$1")" old="$(number_in "$(cat "$S/$1.old")")" new="$(number_in "$(tag_of "$1")")"
  # A look of its page first, so that nothing old is told.
  for path in "/compose/$dir" /installed/list /zimaapp/v2app/images/drift/list "/zimaapp/updates?locale=en_US" /apps/upgradable; do
    what="$(asks GET "$path" | jq -r --arg o "$old" --arg n "$new" '[paths(scalars) as $p | select(all($p[]; tostring | ascii_downcase | contains("environment") or contains("env_file") | not)) | (getpath($p) | tostring) as $v
      | select(($v | length) < 200 and (($v | contains($o)) or ($v | contains($n)))) | "\($p | map(tostring) | join("."))=\($v)"] | .[:14][]' 2>/dev/null)"
    say "ANSWER $1, $old to $new, GET $path: $(tr '\n' ' ' <<<"${what:-names neither of them}" | cut -c1-900)"
  done
  say "ANSWER $1, its settings as ZimaOS gives them out: $(asks GET "/compose/$dir" -H 'Accept: application/yaml' | grep -E '^ *image:' | tr -s ' ' | tr '\n' ' ')"
  say "ANSWER $1, how ZimaOS calls it: $(asks GET /installed/list | jq -c --arg d "$dir" '[.. | objects | select(any(.[]?; . == $d)) | with_entries(select(.key | IN("id", "name", "appid", "app_id", "zimaapp_id", "key", "store_app_id", "status", "version", "app_type", "type")))] | .[:3]' 2>/dev/null)"
}
labels() {
  local dir
  for dir in "$APPS"/*/; do
    dir="${dir%/}"
    # shellcheck disable=SC2046  # numbers of containers
    say "ANSWER labels of ${dir##*/}: $(docker inspect $(boxes "${dir##*/}") 2>/dev/null | jq -r '.[] | .Name + ": " + ([.Config.Labels | to_entries[] | select(.key | startswith("com.docker.compose.")) | "\(.key[19:])=\(.value | .[:80])"] | join(", "))' | paste -sd'|' | cut -c1-3000)"
  done
  # shellcheck disable=SC2046  # names of networks
  say "ANSWER labels of networks: $(docker network inspect $(docker network ls -q) | jq -r '.[] | .Name + ": " + ([.Labels | to_entries[]? | "\(.key)=\(.value | .[:80])"] | join(", "))' | paste -sd'|')"
  say "ANSWER containers whose folder label is not one of $APPS: $(docker ps -a --format '{{.Names}} {{.Label "com.docker.compose.project.working_dir"}}' | grep -v " $APPS/" | tr '\n' '|')"
}
dollar() { # an app of our own with every kind of $ in it: what is left of them in the file ZimaOS keeps, and in the container. Its values are no secrets
  local f="$S/dollar.yml" code _
  cat >"$f" <<'E'
name: tidyhome-dollar
services:
  dollar:
    image: traefik/whoami:v1.11.0
    container_name: tidyhome-dollar
    network_mode: bridge
    restart: unless-stopped
    environment:
      ONE: a$$b
      TWO: a$NOBODY
      THREE: $PUID
    volumes:
      - type: bind
        source: /DATA/AppData/$AppID
        target: /keep
x-casaos:
  main: dollar
  title:
    en_US: Dollar
E
  code="$(asks POST /compose -H 'Content-Type: application/yaml' --data-binary @"$f" -o "$S/said" -w '%{http_code}')"
  for _ in $(seq 45); do [ -z "$(docker ps -q --filter name=tidyhome-dollar)" ] || break; sleep 1; done
  f="$(grep -lsE 'traefik/whoami' "$APPS"/*/docker-compose.yml | head -1)"
  say "ANSWER a \$ in the file of an app (POST: $code). In the file of ZimaOS: $(grep -E 'ONE|TWO|THREE|source:|name:' "${f:-/dev/null}" | tr -s ' ' | tr '\n' ',')"
  say "ANSWER a \$ in the container: $(docker inspect tidyhome-dollar 2>/dev/null | jq -c '[.[0].Config.Env[] | select(startswith("ONE=") or startswith("TWO=") or startswith("THREE="))] + [.[0].Mounts[].Source]')"
  for f in "$APPS"/*/docker-compose.yml; do   # of the four: the names, never the values
    say "ANSWER lines with a \$ in the file of $(basename "${f%/*}"): $(grep -F '$' "$f" | sed -E 's/^ *(- *)?([A-Za-z0-9_-]+)[:=].*/\2/' | sort | uniq -c | tr -s ' \n' ' ')"
  done
}
# shellcheck disable=SC1091  # it lies there once TidyHome is installed
bell() { (. /etc/tidyhome/tidy; "$@"); }   # the very functions of the night service
browser() { # tests/vm-apps-page.mjs looks from outside
  local id dir _; id="$(bell card_id tidyhome-test)"
  bell card_up tidyhome-test "An app"
  say "ANSWER the notice, before the page is opened: $(bell card_there "$id" && echo kept || echo "not kept")"
  for dir in "$APPS"/*/; do dir="${dir%/}"; echo "${dir##*/}"; done | tr '\n' ' ' | sed 's/^/ANSWER the folders of the apps, to compare with data-app-key: /'; echo
  echo "READY FOR A BROWSER"
  for _ in $(seq 120); do ! curl -sf -m 5 -o /dev/null $FROM/page.done || break; sleep 1; done
  say "ANSWER the notice, after the page was open: $(bell card_there "$id" && echo "still kept" || echo "gone")"
  bell cards_away
}
go_back() { # NAME
  local dir rc old new at; dir="$(dir_of "$1")" old="$(cat "$S/$1.old")" new="$(tag_of "$1")" at="$(cat "$S/$1.place")"
  head_of "the way back of $1"
  echo "from after" >"$at/tidyhome-after.txt"
  TIDYHOME_SECOND_LOOK=$LOOK timeout 600 $G tidy back "$dir" --yes >"$S/said" 2>&1; rc=$?
  says <"$S/said"
  ok $rc "$1: tidy back" || { diary "$dir" "$BEGAN" | says; return; }
  say "RESULT $1: went back from $new to $(tag_of "$1")"
  [ "$(tag_of "$1")" = "$old" ] && runs_right "$1" "$old"; ok $? "$1: the old version runs, $old"
  untouched "$1"; ok $? "$1: its file is as it was at first, to the byte"
  within 60 "$1: it answers" alive "$1"
  has_data "$1" "after the way back"
  ! ls "$at/tidyhome-after.txt" >/dev/null 2>&1; ok $? "$1: its data are those of before the update"
  [ -n "$(find $COPIES/aside -name tidyhome-after.txt 2>/dev/null)" ]; ok $? "$1: what was written since is set aside"
  counted "$1" "after the way back"; same_given "$1" "after the way back"; nothing_left "after the way back"
}
settings() { printf 'TIDY_AT=%(%H:%M)T\n' $((EPOCHSECONDS + 43200)) >/etc/tidyhome/settings.conf; }   # no night begins by itself: it is twelve hours from now
plug() { # NAME: the change of one app, and in the middle of it the plug
  local dir t0 pid; dir="$(dir_of "$1")" t0=$(up)
  head_of "a night, and the plug is pulled while $1 is changed"
  echo "$1" >$S/victim; tag_of "$1" >$S/victim.from; echo "$EPOCHSECONDS" >$S/victim.at; echo 2 >$S/start; sync $S/*
  TIDYHOME_WARM=60 TIDYHOME_SECOND_LOOK=20 $G tidy run >"$S/said" 2>&1 & pid=$!
  while [ $(($(up) - t0)) -lt 500 ] && kill -0 $pid 2>/dev/null; do
    if [ -e "$COPIES/kept/$dir/begun" ] && [ ! -e "$COPIES/kept/$dir/good" ]; then
      sleep 3   # the new version may write something
      say "begun after $(($(up) - t0)) s. In the copy: $(cd "$COPIES/kept/$dir" && echo *). The file names $(tag_of "$1")" | says
      echo "PULL THE PLUG"; sleep 90; break
    fi
    sleep 0.2
  done
  ok 1 "the plug was not pulled in the middle of a change of $1"
  kill $pid 2>/dev/null; says <"$S/said"; diary "$dir" "$(cat $S/victim.at)" | says
}
finish() { echo "THE END: $bad"; sync; systemctl poweroff; exit; }
unfinished() { local k="$COPIES/kept/$1"; [ -e "$k/started" ] && { [ ! -e "$k/good" ] || [ -e "$k/back" ]; }; }   # FOLDER, as src/tidy-common.sh has it
settled() { ! unfinished "$1" && [ ! -e $STATE/frozen ] && flock -n /run/$N.lock true; }   # FOLDER

first() {
  local name t0 rc why UPDATED=() _
  HERE=() CUT_OFF="" LOOK=15 BEGAN=$EPOCHSECONDS   # LOOK: seconds to the second look at a new version, 60 on a server of a user
  within 120 "ZimaOS shows its own page" page
  within 60 "ZimaOS's app management answers" manages
  # Just after a start the part of ZimaOS that keeps modules is not up yet, and zpkg says 404.
  for _ in $(seq 45); do zpkg install $FROM/tidyhome.raw >"$S/said" 2>&1; rc=$?; [ $rc != 0 ] && grep -q 404 "$S/said" || break; sleep 2; done
  ok $rc "zpkg install of TidyHome" || says <"$S/said"
  within 100 "TidyHome is on, $($G version 2>&1)" there
  settings
  [ -e /etc/tidyhome/tidy-move.sh ] && grep -q 'tidy_back' /etc/tidyhome/tidy; ok $? "this version of TidyHome updates apps" || finish
  probe; [ "$PART" != small ] || options

  mkdir -p /etc/tidyhome; [ -d $STATE ] || mkdir -m 700 $STATE
  # The first day after the installation no app is updated: that day is over.
  echo $((EPOCHSECONDS - 90000)) >$STATE/updates-since

  witness &
  head_of "the apps"
  for name in "${NAMES[@]}"; do install "$name"; done
  for name in "${NAMES[@]}"; do
    wait_for "$name" 500 || { why="$(cause "$name")"; ok 1 "$name: installed${why:+. $why}"; why_not "$name"; continue; }
    case "$PART-$name" in   # the others are still being fetched meanwhile
      try-jellyfin|try-syncthing) head_of "$name as the store has it"; left_alone "$name" ;;
      small-*|try-*) head_of "tidy try $name"; rehearse "$name" ;;
    esac
  done
  if [ "$PART" = cut ]; then [ ${#HERE[@]} = 0 ] || plug "${HERE[0]}"; finish; fi
  [ -n "$CUT_OFF" ] || nothing_left "after the tries"
  $G tidy --dry-run 2>&1 | says
  [ "$PART" != try ] || finish

  # shellcheck disable=SC2046  # names of images
  say "ANSWER images with a digest in the file: $(docker image inspect $(docker ps -a --format '{{.Image}}') 2>/dev/null | jq -c '[.[] | [.RepoTags, .RepoDigests]] | unique'), the files name: $(grep -hoE '@sha256:[0-9a-f]+' "$APPS"/*/docker-compose.yml | tr '\n' ' ')"
  if [ "$PART" = filled ]; then
    ln -sfn ../usr/share/zoneinfo/Asia/Tokyo /etc/localtime; say "the server has another time zone now: $(readlink /etc/localtime)" | says
  fi
  head_of "a night with updates"
  t0=$EPOCHSECONDS
  patient 1200 $G tidy run; rc=$?
  says <"$S/said"; ok $rc "the night came to its end, in $((EPOCHSECONDS - t0)) s"
  says <$STATE/status.json; $G tidy status 2>&1 | says
  for name in ${HERE[@]+"${HERE[@]}"}; do after_night "$name" "$t0"; done
  nothing_left "after the night"

  head_of "what ZimaOS makes of it"
  sleep 5
  for name in ${UPDATED[@]+"${UPDATED[@]}"}; do zimaos_says "$name"; done
  labels
  [ "$PART" != small ] || { head_of "the questions"; dollar; browser; }
  [ ${#UPDATED[@]} != 0 ] || say "NOT LOOKED AT: the way back, for no app was $([ ${#HERE[@]} = 0 ] && echo installed || echo updated)"
  for name in ${UPDATED[@]+"${UPDATED[@]}"}; do go_back "$name"; done
  finish
}
second() {
  local name dir now from; name="$(cat $S/victim)" from="$(cat $S/victim.from)"; dir="$(dir_of "$name")"
  within 120 "after the power cut ZimaOS shows its page" page
  unfinished "$dir" && say "the update of $name is not finished yet, as it should be at this moment" | says
  within 420 "$name: what was cut off is finished by itself" settled "$dir"
  within 120 "$name: after the power cut it answers" alive "$name"
  say "$(($(up))) s after the start" | says
  journalctl --no-pager -b -q -t $N -o short-iso | tail -20 | says
  systemctl --no-pager status tidyhome-finish.service 2>&1 | head -6 | says
  now="$(tag_of "$name")"
  say "RESULT $name: the plug was pulled on the way from $from; after the start it has $now"
  runs_right "$name" "$now"; ok $? "$name: what runs is what its file names: $(runs_tag "$name")"
  has_data "$name" "after the power cut"
  only_images "$name"; ok $? "$name: in its file nothing but the line of the image has changed"
  counted "$name" "after the power cut"
  nothing_left "after the power cut"
  docker ps -a --format '{{.Names}} {{.Image}} {{.Status}}' | says
  [ -z "$(systemctl list-units --all --state=failed --no-legend --plain 'tidyhome*')" ]; ok $? "no unit of ours has failed"
  finish
}

[ "${BASH_SOURCE[0]}" = "$0" ] || return 0   # read by somebody who tries a part of it
exec >/dev/ttyS0 2>&1 </dev/null
mkdir -p $S; bad="$(cat $S/bad 2>/dev/null || echo 0)" PART="$(cat /mnt/overlay/vm-part)"; read -ra NAMES <<<"$(names_of "$PART")"
echo; echo "== $(sed -n 's/^PRETTY_NAME=//p' /etc/os-release), the part $PART, start $(cat $S/start 2>/dev/null || echo 1), $(up) s after the kernel"
if [ ! -f $S/start ]; then first; else second; fi
