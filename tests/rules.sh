#!/bin/bash
# The rules of CONTRIBUTING.md that a machine can check.
set -u
asks=src/tidy-registry.sh   # the one file that may ask somebody outside, see below
cd "$(dirname "$0")/.." || exit 1
bad=0
no() { echo "FAIL  $1"; bad=1; }
[ -z "$(awk 'length > 400 { print FILENAME ":" FNR }' src/home.js src/home.css src/tidyhome src/tidy src/tidy-*.sh src/*.service src/*.timer install.sh)" ] || no "a line over 400 characters: code that cannot be read"
! grep -nE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|\beval\(|new Function' src/home.js || no "text put into the page as code or HTML"
hosts="$(grep -oE 'https?://[A-Za-z0-9.-]+' src/home.js src/home.css src/tidyhome src/tidy src/tidy-*.sh src/*.service src/*.timer install.sh | grep -v "^$asks:" | cut -d: -f2- | sort -u | grep -vE '^https?://(github\.com|127\.0\.0\.1|www\.w3\.org|(api|geocoding-api)\.open-meteo\.com|open-meteo\.com)$')"
[ -z "$hosts" ] || no "an address that was not there before: $hosts"
# The night service asks registries of images which version there is, and nobody else. Who is asked stands in one line of one
# file, and that file speaks in one place, by https; 127.0.0.1 is the test bench. The service of the screen asks nobody at all.
rest=(); for i in src/tidyhome src/tidy src/tidy-*.sh src/*.service src/*.timer; do [ "$i" = $asks ] || rest+=("$i"); done
# One line more goes out: a word or a report to an address that a person wrote into settings.conf, NOTIFY_URL or REPORT_URL. "post_out" of src/tidy
# sends it, nothing else does, and it is called in two places.
# shellcheck disable=SC2016  # the words of the files
word="$(sed -n '/^post_out() {/,/^}/p' src/tidy | grep -E '\bcurl\b' | grep -vE '^ *#')"
# shellcheck disable=SC2016  # the line as it is written there
[ "$(grep -c . <<<"$word")" = 1 ] && grep -qF 'curl -q -s -g --proto =http,https -m 10 -o /dev/null -w '"'%{http_code}'"' -A tidyhome -H "Content-Type: $2" -K - 2>/dev/null)"' <<<"$word" || no "a word or a report is not sent the way agreed on"
# shellcheck disable=SC2016  # the words of the files
[ "$(grep -hE '\bpost_out\b' "${rest[@]}" | grep -vE '^ *#|^post_out\(\)' | grep -oE 'post_out "\$[A-Z_]+"' | sort | xargs)" = 'post_out $NOTIFY_URL post_out $REPORT_URL' ] &&
  [ "$(grep -hE '\bpost_out\b' "${rest[@]}" | grep -cvE '^ *#|^post_out\(\)')" = 2 ] || no "something is sent to another address than NOTIFY_URL and REPORT_URL"
# And one asks the apps themselves. Its address comes from Docker, so the guard before it belongs to it: nothing but 127.0.0.1 and containers.
ask="$(sed -n '/^ask_app() {/,/^}/p' src/tidy-apps.sh | grep -vE '^ *#' | sed '1d;$d')"
# shellcheck disable=SC2016  # the words of the files
[ "$ask" = '  { [ "$2" = 127.0.0.1 ] || private "$2"; } && printf '"'url = \"%s\"\n'"' "$1://$2:$3$4" |
    curl -q -s -k -g -m "$(within 10)" --noproxy '"'*'"' "${@:5}" -K - 2>/dev/null' ] || no "an app is not asked the way agreed on"
# shellcheck disable=SC2016  # the words of the files
grep -qxF 'private() { [[ "$1" =~ ^(10\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])|192\.168)\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; }   # ADDRESS of a container, never one of the internet' src/tidy-apps.sh || no "what counts as the address of a container has changed"
# What stands behind a line as a comment is no address: it is cut off first.
# One line only names the programs that updates need.
# shellcheck disable=SC2016  # the words of the file
! grep -hvxF 'NEEDED=("${WAY_BACK[@]}" curl date sha256sum wc)' "${rest[@]}" | grep -nE '\b(curl|wget)\b|/dev/(tcp|udp)/' | grep -vE '^[0-9]+: *#' | sed 's/  *# .*//' | grep -v '127\.0\.0\.1' | grep -vF -- "$word" | grep -vF -- "${ask##*$'\n'}" || no "a service asks somebody outside this server"
! grep -nE '(^|[^|])\| *keep\b|\bkeep [a-z.-]+ *< *<\(' "${rest[@]}" $asks | grep -vE '^[^:]+:[0-9]+: *#' || no "a state file is written from a pipe: half of it would do if the program is killed"
! grep -nE '\$\{?NOTIFY_URL' "${rest[@]}" | grep -vE '^src/tidy:' || no "NOTIFY_URL is read outside src/tidy"
! grep -nE '\$\{?REPORT_URL' "${rest[@]}" | grep -vE '^src/tidy(-report\.sh)?:' || no "REPORT_URL is read outside src/tidy and src/tidy-report.sh"
[ "$(grep -E '^ *REGISTRIES\+?=' $asks)" = 'REGISTRIES="registry-1.docker.io auth.docker.io ghcr.io lscr.io quay.io"' ] || no "the list of registries is not the one agreed on"
! grep -nE 'REGISTRIES' "${rest[@]}" || no "the list of registries is touched outside its own file"
hosts="$(grep -vE '^ *#' $asks | grep -oE '\b[a-z0-9-]+(\.[a-z0-9-]+)*\.(io|com|org|net|dev|tech|app|sh|me)\b' | sort -u | grep -vxE '((registry-1|auth|index)\.)?docker\.io|(ghcr|lscr|quay)\.io')"
hosts+="$(grep -oE 'https?://[A-Za-z0-9.-]+' $asks | sort -u | grep -vxE 'https://(auth\.docker|ghcr)\.io|http://127\.0\.0\.1')"
[ -z "$hosts" ] || no "a registry that is not on the list: $hosts"
# shellcheck disable=SC2016  # the words of the file itself
[ "$(grep -vE '^ *#' $asks | grep -cE '\b(curl|wget)\b|/dev/(tcp|udp)/')" = 1 ] && grep -qF 'curl -q -s -g --proto "$only" --proto-redir "$only"' $asks || no "the registries are asked in more than one place, or not by https alone"
! grep -nE -- '--insecure|--location|curl.* -[A-Za-z]*[kL]' $asks || no "a registry is believed without its certificate, or followed elsewhere"
# shellcheck disable=SC2016  # the words of the files
! grep -nE '\bwait +"?\$' src/tidyhome src/tidy src/tidy-*.sh install.sh || no "how a program ended is asked with wait, and Bash now and then answers wrong: see \"steps\" in src/tidy"
! grep -nE 'sudo tidyhome( |$)' src/home.js src/home.css src/tidyhome src/tidy src/tidy-*.sh src/*.service src/*.timer install.sh || no "a command nobody has: it lies in no PATH, its name is /etc/tidyhome/tidyhome"
# These files are loaded into one program, the screen's first and src/tidy after all the others: a second function of the same name would take the place of the first without a word.
twice="$(grep -hoE '^ *[a-z_][a-z_0-9]*\(\)' src/tidyhome src/tidy src/tidy-*.sh | tr -d ' ' | sort | uniq -d)"
[ -z "$twice" ] || no "two functions have the same name: $twice"
# A part may be missing, so it calls nothing of another one. What several of them need lies in the core: src/tidyhome, src/tidy, src/tidy-common.sh and
# src/tidy-disks.sh, and that calls a part only by "if_there" and "there_and". The line STEPS=(…) names functions of parts: "steps" looks whether they
# are there. "words" are no calls here: "here" is a variable of awk, the others are text, or commands behind "case" in src/tidy.
# shellcheck disable=SC2016  # a program of awk
across="$(awk -v words=" here nothing put back finish tidy_health tidy_leave tidy_try tidy_back untold " '
  function of_file(f) { sub(/.*\//, "", f); return (f in brings) ? brings[f] : "core" }
  pass == 1 { if (sub(/^files=/, "")) { m = FILENAME; sub(/.*\//, "", m); n = split($0, f, " "); for (i = 1; i <= n; i++) brings[f[i]] = m }; next }
  pass == 2 { if (match($0, /^[a-z_][a-z_0-9]*\(\)/)) whose[substr($0, 1, RLENGTH - 2)] = of_file(FILENAME); next }
  /^ *#|^STEPS=\(/ { next }
  { here = of_file(FILENAME); t = $0
    sub(/(  +|\{ )# .*$/, "", t); gsub(/\047[^\047]*\047/, "", t); gsub(/@\([^()]*\)|\(\([^()]*/, "", t); sub(/^ *[a-z_|-]+\)/, "", t)
    gsub(/(^|[;&|({!`]|[^a-z_](then|do|else|elif|if|while|until|heard)) */, "&\001", t)
    if (here != "core") gsub(/[^a-z_](if_there|there_and) */, "&\001", t)
    n = split(t, part, "\001")
    for (i = 2; i <= n; i++) if (match(part[i], /^[a-z_][a-z_0-9]*/)) {
      w = substr(part[i], 1, RLENGTH)
      if (substr(part[i], RLENGTH + 1) ~ /^([ ;)|&}]|$)/ && (w in whose) && whose[w] != here && whose[w] != "core" && index(words, " " w " ") == 0)
        print FILENAME ":" FNR ": " here " calls " w " of " whose[w] } }' pass=1 src/modules/* pass=2 src/tidyhome src/tidy src/tidy-*.sh pass=3 src/tidyhome src/tidy src/tidy-*.sh)"
[ -z "$across" ] || no "a part calls another one, which may not be there: $across"
# A wrong name behind the door would be a part that is never there, and nobody would hear of it.
# shellcheck disable=SC2013,SC2016  # names, one a line; and one that src/tidy writes with its $
for i in $(grep -hvE '^ *#|^(if_there|there_and)\(\)' src/tidyhome src/tidy src/tidy-*.sh | sed 's/  *# .*//' | grep -oE '\b(if_there|there_and) +"?[a-z_$][a-z_0-9$]*' | sed 's/.* "*//' | sort -u); do
  [ "$i" = 'tidy_$1' ] || grep -qE "^ *$i\(\)" src/tidyhome src/tidy src/tidy-*.sh || no "what is called by \"if_there\" or \"there_and\" is nowhere: $i"
done
# What ZimaOS 1.8.1 has not. A program that is not there does not stop anything here: it is a "no" on every server, and on no other Linux.
scripts=(src/tidyhome src/tidy src/tidy-*.sh install.sh)
absent="$(grep -v '^#' tests/update/not-on-zimaos | tr -s ' ' '\n' | grep -vxE 'host|last|wall' | tr '\n' '|')"   # these three are words of our own too
! grep -nE "(^|[|;&(){]|\b(then|do|else|exec|env|nice|ionice|timeout|heard|sudo)\b)[^|;&(){#\"']* *(${absent%|})( |\$|\))" "${scripts[@]}" | grep -vE '^[^:]+:[0-9]+: *#' || no "a program that ZimaOS has not"
# Its jq is built without regular expressions, and these words of jq end with an error there. In awk sub, gsub, match and split take a comma, in jq a semicolon.
! grep -nE '\b(test|capture|scan|splits)\("|\b(sub|gsub|match|split|test|capture|scan|splits)\("([^"\\]|\\.)*" *;|\bmatch\("([^"\\]|\\.)*" *\)' "${scripts[@]}" || no "a word of jq that needs regular expressions, which the jq of ZimaOS has not"
# What each part is and what belongs to it stands in src/modules: the installer, the packer and docs/GUIDE.md go by that. Read here without src/tidyhome, which needs a newer Bash.
of() { sed -n "s/^$2=//p" "src/modules/$1"; }   # PART KEY
or_dash() { [ -n "$1" ] && echo "$2" || echo "–"; }   # VALUE WHAT TO WRITE IF THERE IS ONE
named="$({ sed -n 's/^CORE="\(.*\)"$/\1/p' src/tidyhome; for i in src/modules/*; do of "${i##*/}" files; done; } | tr ' ' '\n')"
for i in src/*; do
  [ "$i" = src/modules ] || [ "$(grep -cxF "${i#src/}" <<<"$named")" = 1 ] || no "$i is not named exactly once in CORE of src/tidyhome and in src/modules"
done
for i in $named; do
  [ "${i#*/}" = "$i" ] || no "$i is named in CORE of src/tidyhome or in src/modules, and lies in another folder"
  [ -e "src/$i" ] || no "src/$i is named in CORE of src/tidyhome or in src/modules, and is not there"
done
# They are loaded and shown in this order: each has a place, and no two the same one.
cards=(src/modules/*)
orders="$(for i in src/modules/*; do of "${i##*/}" order; done)"
! grep -vxE '[1-9][0-9]{0,2}' <<<"$orders" && [ "$(sort -u <<<"$orders" | wc -l)" -eq ${#cards[@]} ] && [ "$(wc -l <<<"$orders")" -eq ${#cards[@]} ] ||
  no "not each part in src/modules has one number of its own in \"order\""
defaults="$(sed -n '/^by_default() {/,/}$/p' src/tidy | tr -d '";' | tr ' ' '\n')"
for i in src/modules/*; do
  i="${i##*/}"; key="$(of "$i" key)" missing="$(of "$i" missing)" needs="$(of "$i" needs)"
  [ -z "$(tr -d '[:lower:]' <<<"$i")" ] || no "src/modules/$i: the name of a part is made of small letters"
  ! grep -vE '^(name|says|risk|key|missing|files|needs|order)=|^#' "src/modules/$i" || no "src/modules/$i: a line that nobody reads"
  [ -z "$key" ] || grep -qxF "$key=$missing" <<<"$defaults" || no "src/modules/$i: without a line $key src/tidy does not take \"$missing\""
  row="| \`$i\` | $(of "$i" name) | $(of "$i" says) | $(of "$i" risk) | $(or_dash "$key" "\`$key\`") | $(or_dash "$missing" "$missing") | $(or_dash "$needs" "$needs") |"
  [ "$(grep -cxF "$row" docs/GUIDE.md)" = 1 ] || no "docs/GUIDE.md does not have this row once: $row"
done
# shellcheck disable=SC2016  # the marks of the table
[ "$(grep -cE '^\| `[a-z]+` \|([^|]*\|){6}$' docs/GUIDE.md)" -eq ${#cards[@]} ] || no "docs/GUIDE.md tells of a part that is not in src/modules"
# shellcheck disable=SC2016  # the words of the file
grep -F 'cp -R "$SRC/tidyhome"' install.sh | grep -F '"$SRC/modules"' | grep -qF '"$SRC"/tidy-*.sh' || no "install.sh does not copy all files of the night"
[ $bad = 0 ] && echo "ok    the rules"
exit $bad
