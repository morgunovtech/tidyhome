#!/bin/bash
# The rules of CONTRIBUTING.md that a machine can check.
set -u
cd "$(dirname "$0")/.." || exit 1
bad=0
no() { echo "FAIL  $1"; bad=1; }
[ -z "$(awk 'length > 400 { print FILENAME ":" FNR }' src/home.js src/home.css src/tidyhome src/tidy src/tidy-clean.sh src/*.service src/*.timer install.sh)" ] || no "a line over 400 characters: code that cannot be read"
! grep -nE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|\beval\(|new Function' src/home.js || no "text put into the page as code or HTML"
hosts="$(grep -hoE 'https?://[A-Za-z0-9.-]+' src/home.js src/home.css src/tidyhome src/tidy src/tidy-clean.sh src/*.service src/*.timer install.sh | sort -u | grep -vE '^https?://(github\.com|127\.0\.0\.1|www\.w3\.org|(api|geocoding-api)\.open-meteo\.com|open-meteo\.com)$')"
[ -z "$hosts" ] || no "an address that was not there before: $hosts"
! grep -hnE '\b(curl|wget)\b' src/tidyhome src/tidy src/tidy-clean.sh src/*.service src/*.timer | grep -v '127\.0\.0\.1' | grep -vE '^[0-9]+: *#' || no "a service asks somebody outside this server"
! grep -nE 'sudo tidyhome( |$)' src/home.js src/home.css src/tidyhome src/tidy src/tidy-clean.sh src/*.service src/*.timer install.sh || no "a command nobody has: it lies in no PATH, its name is /etc/tidyhome/tidyhome"
[ $bad = 0 ] && echo "ok    the rules"
exit $bad
