#!/bin/bash
# What a test can ask of the machine from the inside: in_it NAME app_at 1.0.0. Anything that is not a function here is run as a command.
set -uo pipefail
# A line of "sh" is a word of the test, and it may use what ZimaOS has not. All else sees only what a server has too.
[ "${1:-}" != sh ] || PATH="$PATH:/bench/extra"
APPS=/var/lib/casaos/apps DATA=/DATA/AppData/probe/data IMAGE=127.0.0.1:5000/probe
VERSIONS="1.0.0 1.1.0 1.2.0 1.3.0 1.4.0 1.5.0 1.6.0 2.0.0"
# /root is read-only as on ZimaOS, so a plugin of Docker that writes down its settings needs another folder. Only for the
# functions here, not for the commands a test runs. "compose up" does without one, there and here: that the night service
# forgot its own is not seen on this bench.
bench_docker() { DOCKER_CONFIG=/run/bench-docker docker "$@"; }

ready() { # the machine has started: its registry and its Docker answer, and Docker has started again what it should
  local _
  for _ in {1..300}; do
    if curl -fs -o /dev/null http://127.0.0.1:5000/v2/ && docker info >/dev/null 2>&1; then return 0; fi
    sleep 0.2
  done
  tail -5 /var/log/dockerd.log /var/log/registry.log >&2; return 1
}
make_versions() { # once, when the image of the machine is made: every version of the app goes into the registry
  local v
  for v in $VERSIONS; do
    DOCKER_BUILDKIT=0 bench_docker build -q --build-arg "VERSION=$v" -t "$IMAGE:$v" /bench/probe >/dev/null 2>/run/said &&
      bench_docker push -q "$IMAGE:$v" >/dev/null 2>/run/said || { cat /run/said >&2; return 1; }
  done
  latest_is 1.0.0 && truncate -s 0 /var/log/messages /var/log/dockerd.log /var/log/registry.log
}
latest_is() { # VERSION: latest in the registry points at it from now on. Nothing changes in the Docker of the machine
  local type=application/vnd.docker.distribution.manifest.v2+json at=http://127.0.0.1:5000/v2/probe/manifests
  curl -fsS -H "Accept: $type" -o /run/manifest "$at/$1" && curl -fsS -X PUT -H "Content-Type: $type" --data-binary @/run/manifest "$at/latest"
}

page_code() { curl -s -m 5 -o /dev/null -w '%{http_code}' "http://${1:-127.0.0.1}:8080/"; }   # [ADDRESS] -> 200, 500, or 000 for no answer
version_now() { # the version the page names; 1 when the app does not work
  curl -fs -m 5 http://127.0.0.1:8080/ | sed -n 's/.*<p>version \([^<]*\)<.*/\1/p' | grep .
}
fill() { # files that are easy to lose: odd names, owners, modes, a link to nowhere, one file under two names, an attribute, an empty folder
  mkdir -p "$DATA/files/of a person" "$DATA/files/empty" && cd "$DATA/files" || return 1
  echo one >'of a person/with a space'; echo two >$'a new\nline'; echo three >./-rf; echo four >'Ünïcödé'; echo five >$'broken \xff letter'
  : >nothing; head -c 3000000 /dev/zero | tr '\0' x >large; ln -s /nowhere/at/all link
  chmod 600 ./-rf; chmod 4755 large; chmod 700 'of a person'; chown -R 1000:1001 'of a person'; chown -h 1000:1000 link
  ln large twin; python3 -c 'import os; os.setxattr("nothing", "user.note", b"kept")'
}
app_at() { # VERSION: the app as ZimaOS installs it, or moved to this version by hand. 1 when it does not answer at all
  local new=0 _
  mkdir -p "$APPS/probe"
  if [ ! -e "$DATA" ]; then new=1; ( fill ) || return 1; fi
  sed "s/@VERSION@/$1/" /bench/docker-compose.yml >"$APPS/probe/docker-compose.yml"
  ( cd "$APPS/probe" && AppID=probe bench_docker compose up -d --quiet-pull 2>/run/said ) || { cat /run/said >&2; return 1; }
  for _ in {1..150}; do
    if [ "$(page_code 127.0.0.1)" != 000 ]; then
      [ $new = 0 ] || sqlite3 "$DATA/probe.db" "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 1000) INSERT INTO things(name) SELECT 'thing ' || i FROM n"
      return
    fi
    [ "$(docker inspect -f '{{.RestartCount}}' probe 2>/dev/null)" = 0 ] || return 1
    sleep 0.2
  done
  return 1
}
data_sum() { # [FOLDER]: one checksum over all bytes, names, kinds, links (hard ones too), modes, owners, attributes, ACLs and times to the second
  # Without the folder, or when tar could not read all of it, there is no checksum: that of nothing looks like any other.
  local at="${1:-$DATA}" sum
  [ -d "$at" ] && [ ! -L "$at" ] || { echo "data_sum: $at is no folder" >&2; return 1; }
  sum="$(tar -C "$at" --sort=name --numeric-owner --xattrs --xattrs-include='*' --acls --format=posix \
    --pax-option='exthdr.name=%d/%f,delete=atime,delete=ctime,delete=mtime' -cf - . | sha256sum)" || { echo "data_sum: $at could not be read whole" >&2; return 1; }
  echo "${sum%% *}"
}
data_says() { # [FOLDER]: whether the database is whole, and at which step: "whole, step 2", or "spoilt"
  local at="${1:-$DATA}/probe.db" said
  [ -f "$at" ] || { echo "data_says: no database in ${1:-$DATA}" >&2; return 1; }
  if said="$(sqlite3 -readonly "$at" 'PRAGMA quick_check; PRAGMA user_version' 2>/dev/null)" && [[ "$said" = ok$'\n'* ]]; then echo "whole, step ${said##*$'\n'}"; else echo spoilt; fi
}
"$@"
