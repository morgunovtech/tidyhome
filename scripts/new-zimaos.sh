#!/bin/bash
# Opens an issue for the newest ZimaOS that is not in TESTED of src/tidyhome. With --look it only says what it found.
set -euo pipefail
cd "$(dirname "$0")/.."
tested="$(sed -n 's/^TESTED="\(.*\)"$/\1/p' src/tidyhome)"
new="$(gh api 'repos/IceWhaleTech/ZimaOS/releases?per_page=30' --jq '.[] | select(.draft or .prerelease | not) | .tag_name' | grep -vE 'alpha|beta|rc' | head -1)"
[[ "${new#v}" =~ ^[0-9]+(\.[0-9]+)+$ ]] || { echo "cannot read the version: ${new:-nothing}" >&2; exit 1; }
new="${new#v}"
if [[ " $tested " = *" $new "* ]]; then echo "ZimaOS $new is the newest, and tested."; exit 0; fi
echo "ZimaOS $new is not in \"$tested\"."
[ "${1:-}" != --look ] || exit 0
title="Try TidyHome on ZimaOS $new"
[ -z "$(gh issue list --state all --search "in:title \"$title\"" --json title --jq ".[] | select(.title == \"$title\") | .title")" ] || { echo "The issue is there already."; exit 0; }
gh issue create --title "$title" --body "ZimaOS $new is out. What a person looks at on a real machine:

| Check | Seen |
|---|---|
| The job \`vm\`, started by hand with $new, is green | |
| \`sudo /etc/tidyhome/tidyhome check\`: the page is known, the figures are fresh | |
| Names, free space and health of the disks are those of ZimaOS | |
| UPS, backup, network, Jellyfin: right, or not offered | |
| A widget is moved, two are joined; after a reload they are where they were | |
| The settings, a phone, the light and the dark theme | |
| The Storage window and the app store of ZimaOS open and close | |
| Left open for four hours: still there after the sign-in has run out | |
| The server restarted: the screen and all the apps are back | |
| \`off\`, \`on\`, then \`uninstall\`: ZimaOS's own page | |

All seen: add $new to \`TESTED\` in \`src/tidyhome\` and to the table in docs/GUIDE.md and the version in the README."
