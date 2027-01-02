#!/bin/bash
# The parts of the night service, and how its core calls them: bash tests/modules.test.sh
# Needs Bash 5 and GNU tools; no Docker, no ZimaOS and no root.
# shellcheck disable=SC2016,SC2030,SC2031,SC2034,SC2329  # what src/tidy reads and calls, in a subshell for each question; and words that must not be run
set -u
cd "$(dirname "$0")/.." || exit 1
[ -n "${EPOCHREALTIME:-}" ] || { echo "skip  the parts of the night: they need Bash 5"; exit 0; }
bad=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: \"$2\", not \"$3\""; bad=1; fi; }
# shellcheck source=src/tidy
. src/tidy

# --- a part is called through one door, and may be missing
yes() { return 0; }; three() { return 3; }; said() { echo "$*"; }
is "a step of a module that is not there is no failure" "$(if_there nobody a b; echo $?)" 0
is "one that is there answers for itself" "$(if_there three; echo $?) $(if_there said a 'b c')" "3 a b c"
is "a question to a module that is not there is a no" "$(there_and nobody; echo $?)" 1
is "and to one that is there its own answer" "$(there_and yes; echo $?) $(there_and three; echo $?)" "0 3"

# --- the health of the disks: since when a full check is wanted is noted before they are looked at
looked() { ( verify_since() { echo since; }; health_night() { echo night; }; able() { :; }; eval "$1"; health_now | xargs ); }   # WHAT IS ELSE SO
is "first since when a full check is wanted, then the look at the disks" "$(looked HEALTH=1)" "since night"
is "HEALTH=0: nothing is noted, and the night clears away what was told" "$(looked HEALTH=0)" "night"
is "a program does not work: nothing is noted, for what was noted may only look lost" "$(looked 'HEALTH=1; able() { return 1; }')" "night"
is "without the full check the disks are looked at" "$(looked 'HEALTH=1; unset -f verify_since')" "night"
is "without the health a full check is still noted" "$(looked 'HEALTH=1; unset -f health_night')" "since"

# --- what each part says of itself, in a file of its own. Each group of questions has a fresh copy of them, which it may spoil
T="$(mktemp -d)" || exit 1; trap 'rm -rf "$T"' EXIT
fresh() { rm -rf "$T/src"; cp -R src "$T/src"; HERE="$T/src"; }
fresh
is "the modules, in their order" "$(modules | xargs)" "screen health updates docker trash verify report copy"
is "a word of one" "$(of_module updates risk)|$(of_module updates key)" "changes apps|UPDATE"
is "a line that is not there" "$(of_module updates nobody; echo $?)" 1
is "a line with nothing behind it is there" "$(of_module docker key; echo $?)" $'\n0'
is "nothing is missing" "$(bash "$HERE/tidyhome" files 2>&1 >/dev/null; echo $?)" 0
is "and everything that lies there is named, once" "$({ echo modules; bash "$HERE/tidyhome" files; } | sort)" "$(cd "$HERE" && printf '%s\n' * | sort)"
is "the files of the night: those of the parts, and no others" "$(night_files | sort)" "$(cd "$HERE" && printf '%s\n' tidy-*.sh | grep -vxE 'tidy-(common|disks)\.sh' | sort)"
is "in the order of the parts" "$(night_files | sed -n '1,2p;8,$p' | xargs)" "tidy-health.sh tidy-apps.sh tidy-docker.sh tidy-trash.sh tidy-verify.sh tidy-report.sh tidy-copy.sh"
cp "$HERE/modules/updates" "$HERE/modules/updates~"; cp "$HERE/modules/updates" "$HERE/modules/updates.bak"
is "a copy an editor has left is no module" "$(modules | grep -c updates) $(night_files | sort | uniq -d | wc -l)" "1 0"
: >"$HERE/modules/trash"
is "an empty card: the others are there, and it is said" "$(modules | xargs; modules >/dev/null; echo $?)" $'screen health updates docker verify report copy\n1'
is "the files of the others too" "$(night_files | grep -c .; night_files >/dev/null; echo $?)" $'11\n1'
is "and which one it is" "$(bash "$HERE/tidyhome" files 2>&1 >/dev/null)" "modules/trash cannot be read."
fresh; rm "$HERE/tidy-docker.sh"
is "a file that is missing is named" "$(bash "$HERE/tidyhome" files 2>&1 >/dev/null)" "tidy-docker.sh is missing."
: >"$HERE/tidy-docker.sh"; is "an empty one is no better" "$(night_files >/dev/null; echo $?)" 1
is "and is not one of those to load" "$(night_files | grep -c docker)" 0
# Cut off where the rest still reads as a program: who installs it or packs it is told. With an empty line behind its end it is whole.
named() { { bash "$HERE/tidyhome" files >/dev/null; } 2>&1; echo $?; }
for i in tidy tidy-common.sh tidy-copy.sh; do
  fresh; sed -i '$d' "$HERE/$i"; is "$i without its last line: it can still be read, and is named" "$(bash -n "$HERE/$i"; echo $?) $(named)" "0 $i is damaged."$'\n1'
  fresh; printf '\n \n' >>"$HERE/$i"; is "$i with empty lines behind it is whole" "$(named)" 0
done
fresh; sed -i '20s/.*/if (/' "$HERE/tidy"; is "tidy, whole at its end, and no program" "$(named)" $'tidy is damaged.\n1'
# Asked by hand: a word and 1, never silence. "check" says it at once and not only after the next night, and to anybody the same.
whole_line="TidyHome is not whole: install it again."
asked() { { bash "$HERE/tidyhome" tidy "$@" >/dev/null; } 2>&1; echo $?; }
checks() { "$@" bash "$HERE/tidyhome" check 2>/dev/null | grep -F "${whole_line%:*}"; }
fresh; is "a whole one: no such line in check" "$(checks)" ""
is "and a word it does not know is answered by the night service, as before" "$(asked nonsense | sed 's/ \[.*//')" $'usage: tidyhome tidy\n2'
for i in "rm tidy" ": tidy" "cut tidy" "half tidy"; do
  fresh; f="$HERE/${i#* }"
  case "$i" in rm*) rm "$f" ;; :*) : >"$f" ;; cut*) sed -i '$d' "$f" ;; *) head -n 200 src/tidy >"$f"; echo 'f() {' >>"$f" ;; esac
  is "$i: what is asked of the night is answered" "$(asked status)" "$whole_line"$'\n1'
  is "$i: and with --dry-run" "$(asked --dry-run)" "$whole_line"$'\n1'
  is "$i: check says it, once" "$(checks | wc -l)" 1
done
for i in "rm tidy-common.sh" "cut tidy-disks.sh" "rm tidy-docker.sh" "cut tidy-copy.sh" "break tidy-trash.sh" "rm modules/updates"; do
  fresh; f="$HERE/${i#* }"
  case "$i" in rm*) rm "$f" ;; cut*) sed -i '$d' "$f" ;; *) sed -i '30s/.*/if (/' "$f" ;; esac
  is "$i: check says it, once" "$(checks | wc -l)" 1
  if [ "$(id -u)" = 0 ]; then chmod -R go=rX "$T"; is "$i: and the same without root" "$(cd /; checks setpriv --reuid 65534 --regid 65534 --clear-groups)" "$(checks)"; else echo "skip  check without root: it needs root to try"; fi
done
fresh; rm "$HERE/home.js" "$HERE/modules/screen"; is "a lost file of the screen is no matter of the night" "$(checks)" ""
fresh; is "what finishes an update stands before what finds a new version" "$(night_files | sed -n '2,7p' | xargs)" "tidy-apps.sh tidy-update.sh tidy-move.sh tidy-tonight.sh tidy-registry.sh tidy-choose.sh"
fresh; : >"$HERE/tidy-update.sh"
is "of a part only what stands before it is loaded, and the other parts" "$(night_files | grep -c apps) $(night_files | grep -cE 'update|move|tonight|registry|choose') $(night_files | grep -cE 'docker|copy')" "1 0 2"
is "what stands behind it" "$(behind tidy-update.sh | xargs)" "tidy-move.sh tidy-tonight.sh tidy-registry.sh tidy-choose.sh"
fresh; rm "$HERE/modules/trash"
is "a card that is gone: what it has left tells it" "$(night_files | grep -c trash; night_files >/dev/null; echo $?)" $'0\n1'
fresh; rm "$HERE/tidyhome-tidy.service"; is "the night does not ask for what is copied elsewhere" "$(night_files >/dev/null; echo $?)" 0
fresh
only() { ( TIDYHOME_ONLY="$1"; night_files; echo $? ) | xargs; }   # NAMES: these parts alone, for a test
is "two parts alone" "$(only "docker trash")" "tidy-docker.sh tidy-trash.sh 0"
is "no part at all" "$(only "")" 0
is "one that does not exist" "$(only "docker nobody")" "tidy-docker.sh 1"
spoilt_files() { fresh; sed "$1" src/modules/docker >"$HERE/modules/docker"; }   # HOW
spoilt_files 's/^files=.*/& tidy-trash.sh/'
is "a file that two parts name is loaded once, and it is said" "$(night_files | grep -c trash; night_files >/dev/null; echo $?)" $'1\n1'
fresh; rm "$HERE"/fonts/*; is "a folder with nothing in it is no folder" "$(bash "$HERE/tidyhome" files 2>&1 >/dev/null)" "fonts is missing."
fresh; rm "$HERE/home.js"; mkdir "$HERE/home.js"; : >"$HERE/home.js/x"
is "a folder in the place of a file is no file" "$(bash "$HERE/tidyhome" files 2>&1 >/dev/null)" "home.js is missing."
fresh; echo 'files=../../tmp/x' >>"$HERE/modules/docker"; is "nothing from another folder" "$(night_files | grep -c /)" 0
is "two lines of the same name: it cannot be read" "$(modules | grep -c docker; of_module docker files; echo $?)" $'0\n1'
spoilt() { fresh; sed "$1" src/modules/docker >"$HERE/modules/docker"; modules | grep -c docker; }   # HOW: 0, it is not believed
is "one line alone with a folder in it, a pattern, a hidden file, an option" "$(for i in ../x '*' .x -x; do spoilt "s|^files=.*|files=$i|"; done | xargs)" "0 0 0 0"
is "one that was written only in part" "$(for i in name says risk files order; do spoilt "/^$i=/d"; done | xargs) $(spoilt 's/^order=.*/order=/')" "0 0 0 0 0 0"
is "an order that is no number" "$(spoilt 's/^order=.*/order=a[$(touch "$T"\/ran)]/') $(ls "$T")" "0 src"
is "what stands there is text and is not run" "$(spoilt 's/^says=.*/says=$(touch "$T"\/ran) `id`/') $(of_module docker says) $(ls "$T")" '1 $(touch "$T"/ran) `id` src'
is "the ends of lines of Windows" "$(spoilt $'s/$/\r/') $(of_module docker files)" "1 tidy-docker.sh"
fresh; rm "$HERE/modules/docker"
is "the file of a part is missing: its program belongs to nobody, and that is said" "$(bash "$HERE/tidyhome" files 2>&1 >/dev/null; echo $?)" $'tidy-docker.sh belongs to no part: a file in modules is missing.\n1'
rm "$HERE"/modules/*; is "none at all" "$(modules; echo $?) $(night_files; echo $?) $(bash "$HERE/tidyhome" files 2>&1 >/dev/null)" "1 1 modules is missing."
rmdir "$HERE/modules"; is "not even their folder" "$(modules; echo $?) $(night_files; echo $?) $(bash "$HERE/tidyhome" files 2>&1 >/dev/null)" "1 1 modules is missing."

exit $bad
