#!/bin/sh
# The app of the bench. What is wrong with a version is decided here:
#   1.0.0 good                          1.4.0 answers 500
#   1.1.0 good, changes the database    1.5.0 spoils the database and answers 500
#   1.2.0 ends at once                  1.6.0 good on a copy, answers 500 in place
#   1.3.0 ends after 40 seconds         2.0.0 good, changes the database once more
# Nothing is written to /data but at the first start and at a step of the database, so the data stay as they are over a restart.
v="$(cat /version)" db=/data/probe.db
if [ "$v" = 1.2.0 ]; then echo "probe $v cannot start" >&2; exit 1; fi
case "$v" in 1.0.0) want=1 ;; 1.*) want=2 ;; *) want=3 ;; esac
has="$(sqlite3 "$db" 'PRAGMA user_version')" || has=damaged   # opened for writing: what a power cut left half done is put right
rm -f /broken   # a container that is started again keeps its files
case "$has" in 0|1|2|3)
  [ "$has" -ge 1 ] || sqlite3 "$db" "BEGIN; CREATE TABLE things(name TEXT); INSERT INTO things VALUES('the first'); PRAGMA user_version=1; COMMIT"
  [ "$has" -ge 2 ] || [ "$want" -lt 2 ] || sqlite3 "$db" "BEGIN; ALTER TABLE things ADD COLUMN since TEXT; INSERT INTO things VALUES('of the second step', '$v'); PRAGMA user_version=2; COMMIT"
  [ "$has" -ge 3 ] || [ "$want" -lt 3 ] || sqlite3 "$db" "BEGIN; CREATE TABLE more(name TEXT); INSERT INTO more VALUES('$v'); PRAGMA user_version=3; COMMIT"
  # As with real apps: an old version does not work with the database of a newer one. A way back without the data is seen by that.
  [ "$has" -le "$want" ] || : >/broken ;;
esac
case "$v" in
  1.4.0) : >/broken ;;
  1.5.0) dd if=/dev/zero of="$db" bs=512 count=8 conv=notrunc 2>/dev/null; : >/broken ;;
  # The real place is known by a way out: a default route. The network of a rehearsal is internal and gives none.
  # A published port would not do: a container cannot see it.
  1.6.0) if awk '$2 == "00000000" { way = 1 } END { exit !way }' /proc/net/route; then : >/broken; fi ;;
esac
httpd -f -p 8080 -h /www &
child=$!
[ ! -e /data/chance ] || httpd -p "$(shuf -i 32768-60999 -n 1)" -h /var   # a page more, on another port at each start
trap 'kill $child; exit 0' TERM INT
if [ "$v" = 1.3.0 ]; then
  sleep 40 & wait $!
  echo "probe $v ends" >&2; exit 1
fi
wait $child
