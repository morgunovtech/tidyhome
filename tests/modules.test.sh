#!/bin/bash
# The parts of the night service, and how its core calls them: bash tests/modules.test.sh
# Needs Bash 5 and GNU tools; no Docker, no ZimaOS and no root.
# shellcheck disable=SC2030,SC2031,SC2034,SC2329  # what src/tidy reads and calls, in a subshell for each question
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

exit $bad
