#!/bin/bash
# Which version comes next, and what the registries of images are asked: bash tests/registry.test.sh
# The registries are made up: a small web server on 127.0.0.1, and a curl in front of the real one that leads the four real
# names there and writes down how it was called. Needs Bash 5, curl, jq and python3, and root for one part (a full disk); no Docker, no network.
#   TIDYHOME_ONLINE=1   asks the four real registries for one public image each, and nothing else
# shellcheck disable=SC2016,SC1091,SC2154,SC2030,SC2031
set -u
cd "$(dirname "$0")/.." || exit 1
for i in curl jq python3; do command -v "$i" >/dev/null || { echo "skip  the registries: no $i here"; exit 0; }; done
[ -n "${EPOCHREALTIME:-}" ] || { echo "skip  the registries: it needs Bash 5"; exit 0; }
. src/tidy-registry.sh
# shellcheck disable=SC2034  # for "ticks"
PROC=/proc; eval "$(grep -E '^(ticks|registry_tag|floating)\(\) ' src/tidy-common.sh)"   # what its limits go by, and what a tag is
bad=0
ok() { echo "ok    $1"; }
no() { echo "FAIL  $1${2:+: $2}"; bad=1; }
is() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "wanted «$3», got «$(head -c 300 <<<"$2")»"; fi; }   # WHAT GOT WANTED

if [ "${TIDYHOME_ONLINE:-0}" = 1 ]; then
  T="$(mktemp -d)" || exit 1; trap 'rm -rf "$T"' EXIT
  for i in nextcloud:latest ghcr.io/immich-app/immich-server:release lscr.io/linuxserver/qbittorrent:latest quay.io/prometheus/prometheus:latest; do
    at=$SECONDS
    if tags "$i" >"$T/tags" && [ "$(wc -l <"$T/tags")" -gt 100 ]; then ok "$i: $(wc -l <"$T/tags") tags, $((SECONDS - at)) s"; else no "$i: tags" "$WHY"; fi
    if layers_of "$i" >"$T/layers"; then ok "$i: $(wc -l <"$T/layers") layers, $(awk '{ sum += $2 } END { printf "%d", sum / 1000000 }' "$T/layers") MB"; else no "$i: layers" "$WHY"; fi
    if digest_of "$i" >"$T/digest"; then ok "$i: $(cat "$T/digest")"; else no "$i: digest" "$WHY"; fi
  done
  tags nextcloud >"$T/tags"; ok "nextcloud 28.0.1 -> $(next_tag 28.0.1 <"$T/tags"), 28.0.14 -> $(next_tag 28.0.14 <"$T/tags")"
  tags nobody-here-xx/nothing >/dev/null; is "an image that is not there is no matter of the network" "$? $UNREACHED" "1 0"
  exit $bad
fi

# --- next_tag
next() { # WANTED CURRENT "TAGS" [REFUSED…]
  local got; got="$(tr ' ' '\n' <<<"$3" | next_tag "$2" "${@:4}")"
  is "$2 + $(cut -c1-60 <<<"$3")${4:+, without ${*:4}} -> ${1:-nothing}" "$got" "$1"
}
next v3.5.0 v3.4.2 "v3.5.0-rc1 v3.5.0"
next 28.0.9 28.0.1 "28.0.9 29.0.1 30.0.0"
next 29.0.1 28.0.9 "28.0.9 29.0.1 30.0.0"
next 29.0.1 28.0.9 "30.0.0 29.0.0 28.0.9 29.0.1 31.0.0"
next 30.0.2 28.0.9 "30.0.2 31.0.0"              # there never was a 29
next "" 4.0.1 "2021.12.1"
next 4.0.2 4.0.1 "2021.12.1 4.0.2"
next "" 2021.12.1 "4.0.1 5.0.0"
next 2022.1.1 2021.12.1 "2022.1.1 2021.11.9 2023.1.1"
next "" 3.4.2 "2.7.2 3.4.2 3.4.1"
next 1.92.0 tailscale/tailscale:1.90.2 "1.91.0 1.92.0"
next v1.92.0 docker.io/tailscale/tailscale:v1.90.2 "v1.91.0 v1.92.0 v1.93.5"
next v1.90.3 ghcr.io/tailscale/tailscale:v1.90.2 "v1.90.3 v1.91.0"
next 1.93.5 1.90.2 "1.91.0 1.92.0 1.93.5"       # any other image
next 5.1.5-r0-ls330 5.1.4-r2-ls321 "5.1.5-r0-ls330"
next 5.1.4-r2-ls322 5.1.4-r2-ls321 "5.1.4-r2-ls320 5.1.4-r1-ls400 5.1.4-r2-ls322"
next 5.1.5-r1-ls2 5.1.4-r2-ls321 "5.1.5-r0-ls330 5.1.5-r1-ls2 5.1.4-r9-ls999"
next "" v1.2.3 "1.2.4 V1.2.5 version-1.2.6"
next "" 1.2.3 "v1.2.4 1.2 2 1.2.4.1 1.3.0-alpine latest"
next 1.10.0 1.9.9 "1.9.10 1.10.0 1.2.100"
next 1.2.3.10 1.2.3.9 "1.2.3.10 1.2.4"
next 1.09.0 1.08.0 "1.09.0 1.08.0 1.8.0 1.7.9"
next "" 1.08.0 "1.8.0 1.8.00 01.08.000"         # the same number, written another way
next 2024.10.1 2024.08.1 "2024.09.2 2024.8.3 2024.10.1"
next 1.0.100000000000000000000000000002 1.0.100000000000000000000000000001 "1.0.100000000000000000000000000002 1.0.99999999999999999999999999999"
next "" 1.0.100000000000000000000000000002 "1.0.100000000000000000000000000001"
next 1.0.9007199254740993 1.0.9007199254740992 "1.0.9007199254740993"   # where numbers of awk end
next "" amd64-1.2.3 "arm64-1.2.4 1.2.4"
next pg14-v0.3.0 pg14-v0.2.0 "pg16-v0.3.1 pg14-v0.3.0"                  # a number before the version is not the version
next "" 29 "30 29.0.1 31"
next "" latest "1.2.3 latest"
next "" 16.2-alpine "16.3-alpine 17.0-alpine"
next "" 1.2.3 ""
next 29.0.1 28.0.1 "28.0.8 28.0.9 29.0.1" 28.0.9      # nor the one before a refused one
next 28.0.10 28.0.1 "28.0.8 28.0.9 28.0.10 29.0.1" 28.0.9
next 28.0.8 28.0.1 "28.0.8 28.0.9 29.0.1" "=28.0.9"   # passed over by itself
next 28.0.9 28.0.1 "28.0.9 29.0.1" 29.0.1       # the mends for the running line go on
next 1.6.1 1.6.0 "1.6.1 2.0.0" 2.0.0
next "" 1.6.0 "1.6.0 2.0.0" 2.0.0
next 1.6.1 1.4.0 "1.5.0 1.6.0 1.6.1" 1.6.0
next "" 1.4.0 "1.5.0 1.6.0" 1.6.0
next 29.0.1 28.0.9 "29.0.1 30.0.0" 30.0.0
next 29.0.2 28.0.9 "28.0.9 29.0.0 29.0.1 29.0.2" 29.0.1
next 28.0.9 28.0.1 "28.0.9 29.0.1" 27.0.5       # a refused one that lies behind
next 28.0.9 28.0.1 "28.0.9" 2021.12.1 pg14-30.0.0
next 1.2.4-ls9 1.2.3-ls1 "1.2.4-ls7 1.2.4-ls9" 1.2.4-ls8
next "" 1.2.3-ls1 "1.2.4-ls7" 1.2.4-ls8
next 29.0.1 28.0.1 "28.0.8 28.0.9 29.0.1" 28.0.9 28.0.8
next "" 28.0.9 "29.0.1 30.0.0" 29.0.1           # no major version is jumped over
next "" 28.0.9 "29.0.1 29.0.0 30.0.0" 29.0.1
next 29.0.0 28.0.9 "29.0.1 29.0.0 30.0.0" "=29.0.1"
next "" 28.0.9 "29.0.1 30.0.0" "=29.0.1"
next 1.2.4 1.2.3 "1.2.4 1.2.5" "=1.2.5" "\\" "=" "=<=1.2.4" "a b" "*" "<=" "<=x" "<=*"
next 1.2.4 a/b:1.2.3 "1.2.4 1.2.5" =127.0.0.1:5000/a/b:1.2.5
next "" a/b:1.2.3 "1.2.4 1.2.5" 127.0.0.1:5000/a/b:1.2.5
# Behind the version: a build and the number of a distribution may change, any other word with a number is another flavour.
next 2.17.9-pg16 2.17.2-pg16 "2.18.0-pg17 2.17.9-pg16 2.17.9-pg17 2.17.2-pg17"
next "" 2.17.2-pg16 "2.18.0-pg17 2.17.2-pg17 3.0.0-pg-16"
next "" 1.2.3-pg-16 "1.2.4-pg-17"
next 1.2.4-pg-16 1.2.3-pg-16 "1.2.4-pg-16 1.2.5-pg-17"
next 1.2.4-cuda12-3 1.2.3-cuda12-9 "1.2.5-cuda13-1 1.2.4-cuda12-3"
next 1.2.4-php8.2-fpm-alpine3.21 1.2.3-php8.2-fpm-alpine3.20 "1.2.5-php8.3-fpm-alpine3.21 1.2.4-php8.2-fpm-alpine3.21"
next "" 1.2.3-python3 "1.2.4-python4"
next "" 1.2.3-arm32v7 "1.2.4-arm64v8 1.2.4-arm32v8"
next 1.2.4-arm32v7 1.2.3-arm32v7 "1.2.4-arm32v7 1.2.5-arm32v6"
next 1.2.4-alpine3.20 1.2.3-alpine3.20 "1.2.4-alpine3.21 1.2.4-alpine3.20 1.2.4-alpine3.19"
next 1.2.5-alpine3.22 1.2.3-alpine3.20 "1.2.4-alpine3.20 1.2.5-alpine3.21 1.2.5-alpine3.22 1.2.5-alpine3.9"
next "" 1.2.3-alpine3.20 "1.2.3-alpine3.21"
next "" 1.2.3-ubuntu22.04 "1.2.3-ubuntu24.04"
next 1.2.4-debian13 1.2.3-debian12 "1.2.4-debian13"
next 1.2.3-debian-12-r6 1.2.3-debian-12-r5 "1.2.3-debian-13-r5 1.2.3-debian-13-r7 1.2.3-debian-12-r6"
next "" 1.2.3-debian-12-r5 "1.2.3-debian-13-r5 1.2.3-debian-13-r4"
next 5.3.2_v2.1.3-ls497 5.2.3_v2.0.13-ls468 "5.2.3_v2.0.13-ls470 5.3.2_v2.1.3-ls496 5.3.2_v2.1.3-ls497 5.3.2_v2.0.14-ls499"   # the version of a part inside
next 5.2.3_v2.0.13-ls470 5.2.3_v2.0.13-ls468 "5.2.3_v2.0.13-ls470 5.2.3_v2.1.3-ls471"
next "" 5.2.3_v2.0.13-ls468 "5.2.3_v2.1.3-ls471 5.2.3_v2.0.14-ls468"
next "" 5.2.3_v1.2.19-ls468 "5.3.2_v2.1.3-ls497"                         # its major number is chosen by a person
next 5.3.3_v1.2.20-ls1 5.2.3_v1.2.19-ls468 "5.3.3_v1.2.20-ls1 5.3.4_v2.1.3-ls2 5.3.4_v12.1.3-ls2"
next "" 1.2.3-php-v8.2.1 "1.2.4-php-v8.4.1 1.2.4-php-v8.2.2"                 # with a word before it, it is what the word says
next 1.2.4-php-v8.2.1 1.2.3-php-v8.2.1 "1.2.4-php-v8.2.1 1.2.5-php-v8.4.1"
next "" 1.2.3-cuda-v12 "1.2.4-cuda-v13"
next 4.0.0-pg16 2.0.0-pg16 "3.0.0-pg17 4.0.0-pg16"                       # a major version there is only in another flavour
next 1.2.3-10 1.2.3-9 "1.2.3-10 1.2.3-8"
next 1.2.3b12 1.2.3b9 "1.2.3b12 1.2.3b10"
next 1.2.3-build12 1.2.3-build9 "1.2.3-build12"
next 1.2.3-build.12 1.2.3-build.9 "1.2.3-build.12"
# An old line that carries the number of something else: a higher major number, built years before.
next 14.3.9 5.3.2 "14.3.9 20.04.1 5.3.1"        # numbers alone cannot tell; the date of the image can
next 20.04.1 5.3.2 "14.3.9 14.2.0 20.04.1" "<=14.3.9"
next "" 5.3.2 "14.3.9 14.2.0 20.04.1" "<=14.3.9" "<=20.04.1"
next 6.0.0 5.3.2 "14.3.9 20.04.1 6.0.0" "<=14.3.9"
next 14.4.0 5.3.2 "14.3.9 14.4.0 20.04.1" "<=14.3.9"
next "" 5.3.2 "14.3.9 14.4.0 20.04.1" "<=14.3.9" 14.4.0     # refused in the ordinary way: 14 is still the next one
next 14.4.0 5.3.2 "14.3.9 14.4.0" "<=14.3.9" "<=14.2.0"     # the higher of two marks counts
next 14.4.0 5.3.2 "14.3.9 14.4.0" "<=14.2.0" "<=x/y:14.3.9"
next 1.2.5 1.2.3 "1.2.4 1.2.5" "<=1.2.4"
next 2.0.0 1.2.3 "1.2.4 1.2.5 2.0.0" "<=1.2.5"
next 5.0.0-r1-ls9 4.0.0-r1-ls5 "5.0.0-r1-ls8 5.0.0-r1-ls9" "<=5.0.0-r1-ls8"
next 6.0.0-ls1 4.0.0-ls5 "5.0.0-ls9 6.0.0-ls1" "<=5.0.0"
T="$(mktemp -d)" || exit 1
printf '%s\n' '1.2.4$(touch hacked)' '1.2.5;id' '`id`1.2.6' '../1.2.7' '1.2.8 1.2.9' '-1.2.9' $'1.2.9\r' '1.2.4' >"$T/nasty"
is "names with letters of the shell are not versions" "$(next_tag 1.2.3 <"$T/nasty")" 1.2.4
is "a tag longer than a tag can be" "$(printf '1.2.%0130d\n1.2.4\n' 9 | next_tag 1.2.3)" 1.2.4
is "a current tag that is none" "$(echo 1.2.4 | next_tag '1.2.3$(id)'; echo 1.2.4 | next_tag '')" ""
is "no line end after the last" "$(printf 1.2.4 | next_tag 1.2.3)" 1.2.4
seq 1 10000 | sed 's/.*/1.&.0-r&-ls&/' >"$T/many"
at=$EPOCHREALTIME; got="$(next_tag 1.2.0-r1-ls1 <"$T/many")"; at=$(((${EPOCHREALTIME/./} - ${at/./}) / 1000))
is "the newest of 10000" "$got" 1.10000.0-r10000-ls10000
if [ $at -lt 2000 ]; then ok "10000 tags in under 2 seconds"; else no "10000 tags" "$at ms"; fi
if command -v busybox >/dev/null; then   # the awk of ZimaOS may be this one
  mkdir "$T/box"; ln -s "$(command -v busybox)" "$T/box/awk"
  is "the same with the awk of BusyBox" "$(PATH="$T/box:$PATH"; echo "$(next_tag 1.2.0-r1-ls1 <"$T/many") $(printf '28.0.9\n29.0.1\n28.0.8\n' | next_tag 28.0.1 =28.0.9) $(echo 1.91.0 | next_tag tailscale/tailscale:1.90.0) $(echo 1.91.0 | next_tag 1.90.0) $(next_tag 1.2.3 <"$T/nasty") $(printf '%s\n' 2.18.0-pg17 2.17.9-pg16-alpine3.21 2.17.9-pg16-alpine3.20 | next_tag 2.17.2-pg16-alpine3.20) $(printf '%s\n' 14.3.9 20.4.1 | next_tag 5.3.2 '<=14.3.9')")" "1.10000.0-r10000-ls10000 28.0.8  1.91.0 1.2.4 2.17.9-pg16-alpine3.20 20.4.1"
  is "a refused one, with the awk of BusyBox" "$(PATH="$T/box:$PATH"; printf '28.0.9\n28.0.8\n28.0.10\n' | next_tag 28.0.1 28.0.9; printf '28.0.9\n28.0.8\n' | next_tag 28.0.1 28.0.9)" 28.0.10
else echo "skip  the awk of BusyBox: not here"; fi

# --- floating
for i in latest stable 29 16.2 16.2-alpine v2 release 20240101 pg16; do if floating "$i"; then ok "$i is fetched anew"; else no "$i is fetched anew"; fi; done
for i in 1.2.3 v3.4.2 5.1.4-r2-ls321 2021.12.1 1.2.3.4 version-1.2.3 "" 'a b' 'x$(id)'; do if floating "$i"; then no "«$i» is not fetched anew"; else ok "«$i» is not fetched anew"; fi; done

# --- big_step
waits() { if big_step "${@:2}"; then got=waits; else got=goes; fi; is "$2: $3 -> $4 $1" "$got" "$1"; }
waits goes nextcloud 28.0.1 28.0.9
waits goes nextcloud 28.0.1 28.1.0
waits waits nextcloud 28.0.9 29.0.1
waits waits jellyfin/jellyfin v9.9.9 v10.0.0
waits goes x/y 08.1.0 8.2.0
waits waits x/y 2024.12.1 2025.1.0
waits goes adguard/adguardhome v0.107.1 v0.108.0
waits waits adguard/adguardhome v0.108.0 v1.0.0
waits goes adguard/adguardhome v1.0.0 v1.0.1
waits waits adguard/adguardhome v1.0.1 v1.1.0
waits waits docker.io/adguard/adguardhome:latest v1.0.1 v1.1.0
waits goes somebody/adguardhome v1.0.1 v1.1.0
waits waits x/y pg14-1.9.0 pg14-2.0.0
waits waits x/y 29 30                            # a floating tag has only what its image says about itself
waits goes x/y 29.1 v29.2
waits goes x/y "" 30.0.0
waits goes x/y 4f2a91 5b7c11

# --- the registries
real="$(command -v curl)"; mkdir -p "$T/bin"
cat >"$T/server.py" <<'X'
import http.server, json, sys, urllib.parse
D = "sha256:" + "ab" * 32
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def say(self, code, body=b"", **head):
        body = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        for k, v in head.items():
            for one in v if isinstance(v, list) else [v]: self.send_header(k.replace("_", "-"), one)
        if head.get("Transfer_Encoding"):
            self.end_headers(); self.wfile.write(b"%x\r\n" % len(body) + body + b"\r\n0\r\n\r\n"); return
        self.send_header("Content-Length", str(len(body))); self.end_headers()
        if self.command != "HEAD":
            try: self.wfile.write(body)
            except OSError: pass
    def do_HEAD(self): self.do_GET()
    def do_GET(self):
        with open(sys.argv[1] + "/asked", "a") as f:
            f.write("%s %s auth=%s agent=%s accept=%s\n" % (self.command, self.path, self.headers.get("Authorization"), self.headers.get("User-Agent"), self.headers.get("Accept")))
        path, _, query = self.path.partition("?"); q = urllib.parse.parse_qs(query)
        host = ""
        if not path.startswith("/v2/") and not path.startswith("/token"): host, _, path = path[1:].partition("/"); path = "/" + path
        realm = {"registry-1.docker.io": "https://auth.docker.io/token", "ghcr.io": "https://ghcr.io/token", "lscr.io": "https://ghcr.io/token", "quay.io": "https://quay.io/v2/auth"}.get(host, "http://%s/token" % self.headers["Host"])
        if path in ("/token", "/v2/auth"):
            scope = q.get("scope", [""])[0]
            if "/denied:" in scope: return self.say(403, {"errors": []})
            if "/busytoken:" in scope: return self.say(503)
            if "/hurriedtoken:" in scope and open(sys.argv[1] + "/asked").read().count("hurriedtoken:pull") < 2: return self.say(429)
            if "/notoken:" in scope: return self.say(200, {"token": "a\"\nurl = \"http://127.0.0.1/evil"})
            return self.say(200, {"access_token" if host == "quay.io" else "token": "SECRET." + scope.split(":")[1].replace("/", "_")})
        name, _, last = path[4:].partition("/tags/list" if "/tags/list" in path else "/manifests/")
        kind = name.split("/")[-1]; auth = self.headers.get("Authorization")
        ask = lambda r: self.say(401, WWW_Authenticate='Bearer realm="%s",service="registry.example",scope="repository:elsewhere/x:pull"' % r)
        evil = {"evilrealm": "https://evil.example/token", "localrealm": "http://127.0.0.1:%d/token" % self.server.server_port, "userrealm": "https://ghcr.io@evil.example/token", "longrealm": "https://ghcr.io.evil.example/token", "plainrealm": "http://ghcr.io/token"}
        if kind in evil: return ask(evil[kind])
        if kind == "basic": return self.say(401, WWW_Authenticate='Basic realm="x"')
        if kind == "never": return ask(realm)
        if kind != "open" and auth != "Bearer SECRET." + name.replace("/", "_"): return ask(realm)
        if kind == "gone": return self.say(404)
        if kind == "busy": return self.say(503)
        if kind == "many": return self.say(429)
        if kind == "moved": return self.say(307, Location="https://evil.example/v2/")
        if self.command == "HEAD":
            if last == "nodigest": return self.say(200)
            if last == "strange": return self.say(200, Docker_Content_Digest="sha256:$(id)")
            return self.say(200, b"{}", Docker_Content_Digest=D) if last in ("1.2.3", "latest") else self.say(404)
        if "/manifests/" in path:
            layer = lambda n, size: {"digest": "sha256:" + ("%02d" % n) * 32, "size": size}
            part = lambda arch, at, os="linux": {"digest": "sha256:" + at * 32, "platform": {"os": os, "architecture": arch}}
            say = {"1.2.3": {"layers": [layer(1, 1000), layer(2, 2000)]}, "several": {"manifests": [part("amd64", "a9", "windows"), part("s390x", "a8"), part("amd64", "a1"), part("arm64", "a1")]},
              "sha256:" + "a1" * 32: {"layers": [layer(3, 3000)]}, "round": {"manifests": [part("amd64", "a2"), part("arm64", "a2")]}, "sha256:" + "a2" * 32: {"manifests": [part("amd64", "a2"), part("arm64", "a2")]},
              "other": {"manifests": [part("s390x", "a8")]}, "crooked": {"layers": [{"digest": "../x", "size": 5}]}, "below": {"layers": [layer(1, -5)]}, "words": {"layers": [layer(1, "5")]}}
            return self.say(200, say[last]) if last in say else self.say(404)
        page = int(q.get("last", ["0"])[0]); base = "/v2/%s/tags/list" % name
        nxt = lambda u: {"Link": '<%s>; rel="next"' % u}
        if kind == "pages":
            if page == 3: return self.say(200, {"name": name, "tags": ["3.0.0"]})
            return self.say(200, {"name": name, "tags": ["%d.0.0" % page, "%d.0.1" % page]}, **nxt("%s?last=%d&n=1000" % (base, page + 1)))
        if kind in ("upper", "spaced", "unread"):
            if page: return self.say(200, {"tags": ["2.0.0"]})
            return self.say(200, {"tags": ["1.0.0"]}, Link={"upper": '<%s?last=1>; REL="NEXT"', "spaced": '<%s?last=1>; title=x; rel = "last Next"', "unread": '%s?last=1; rel=NEXT'}[kind] % base)
        if kind == "long": return self.say(200, {"tags": ["1.%d.0" % (page * 1000 + i) for i in range(1000)]}, **(nxt("%s?last=%d" % (base, page + 1)) if page < 29 else {}))
        if kind == "absolute":
            if page: return self.say(200, {"tags": ["2.0.0"]})
            return self.say(200, {"tags": ["1.0.0"]}, Link=['<https://evil.example/>; rel="prev"', '<https://%s%s?last=1>; rel=next' % (host, base)])
        if kind in ("hurried", "hiccup"):   # ghcr.io says 429 now and then in the middle of a long list, and a moment later all is well
            n = open(sys.argv[1] + "/asked").read().count(self.path + " auth=Bearer")
            if page == 1 and n < 2: return self.say(429 if kind == "hurried" else 502, {"errors": []})
            return self.say(200, {"tags": ["2.0.0"]}) if page else self.say(200, {"tags": ["1.0.0"]}, **nxt(base + "?last=1"))
        if kind == "half": return self.say(503) if page else self.say(200, {"tags": ["1.0.0"]}, **nxt(base + "?last=1"))
        if kind == "expired":
            n = open(sys.argv[1] + "/asked").read().count(self.path + " auth=Bearer")
            if page == 1 and n == 1: return ask(realm)
            return self.say(200, {"tags": ["2.0.0"]}) if page else self.say(200, {"tags": ["1.0.0"]}, **nxt(base + "?last=1"))
        links = {"evillink": "https://evil.example/v2/x/tags/list?last=1", "otherlink": "/v2/other/name/tags/list?last=1", "samelink": base + "?n=1000", "shelllink": base + "?last=$(id)", "locallink": "http://127.0.0.1:1" + base + "?last=1"}
        if kind in links: return self.say(200, {"tags": ["1.0.0"]}, **nxt(links[kind]))
        if kind == "endless": return self.say(200, {"tags": ["1.0.%d" % page]}, **nxt("%s?last=%d" % (base, page + 1)))
        if kind == "big": return self.say(200, {"tags": ["1.0.0"] * 400000})
        if kind == "bigchunk": return self.say(200, {"tags": ["1.0.0"] * 400000}, Transfer_Encoding="chunked")
        if kind == "cut":
            self.send_response(200); self.send_header("Content-Length", "900"); self.end_headers(); self.wfile.write(b'{"tags":["1.0.0"]}'); self.close_connection = True; return
        if kind == "slow":
            import time; self.send_response(200); self.send_header("Content-Length", "900"); self.end_headers(); self.wfile.flush(); time.sleep(8); self.close_connection = True; return
        bodies = {"nothing": b"", "html": b"<html>", "errors": b'{"errors":[]}', "nulltags": b'{"name":"x","tags":null}', "texttags": b'{"tags":"1.0.0"}', "twice": b'{"tags":["1.0.0"]}{"tags":[]}',
          "nasty": json.dumps({"tags": ["1.0.0", "$(touch hacked)", "a b", "", "-x", ".x", "a\n9.9.9", "x" * 128, "y" * 129, "caf\u00e9", 7, None, ["z"], "a\tb", "z\u0000z", "2.0.0"]}).encode()}
        if kind in bodies: return self.say(200, bodies[kind])
        return self.say(200, {"tags": ["1.2.3", "latest"]})
class S(http.server.ThreadingHTTPServer):
    def handle_error(self, *a):   # curl hanging up in the middle is what some of the tests want
        if not isinstance(sys.exc_info()[1], OSError): super().handle_error(*a)
s = S(("127.0.0.1", 0), H)
open(sys.argv[1] + "/port", "w").write(str(s.server_port))
s.serve_forever()
X
python3 "$T/server.py" "$T" 2>"$T/server.err" & server=$!
trap 'kill $server 2>/dev/null; rm -rf "$T"' EXIT
for ((i = 0; i < 100; i++)); do [ ! -s "$T/port" ] || break; sleep 0.1; done
port="$(cat "$T/port")" || { no "the made-up registry did not start"; exit 1; }
# The curl in front: what it was given, and the words on its stdin; then the real one with https://NAME/ as a folder of the server.
cat >"$T/bin/curl" <<X
#!/bin/bash
printf '%s\n' "\$*" >>"$T/called"; config="\$(cat)"; printf '%s\n' "\$config" >>"$T/config"
args=(); for i; do i="\${i/#https:\/\//http://127.0.0.1:$port/}"; [ "\$i" != =https ] || i="=http"; args+=("\$i"); done
exec "$real" "\${args[@]}" <<<"\$config"
X
chmod +x "$T/bin/curl"; PATH="$T/bin:$PATH"; hash -r
# shellcheck disable=SC2034  # src/tidy-registry.sh reads it
REGISTRY_PAUSE=0.05   # a second in earnest
fresh() { : >"$T/asked"; : >"$T/called"; : >"$T/config"; }
get() { # WHAT IMAGE "TAGS": what tags says about it, on one line
  fresh; tags "$2" >"$T/out"; got="$? $(paste -sd' ' "$T/out")"; is "$1" "$got" "0 $3"
}
wrong() { # WHAT UNREACHED PATTERN COMMAND…: 1, nothing printed, its reason, and whether that is a matter of the network
  fresh; WHY="" UNREACHED=""; "${@:4}" >"$T/out"
  got="$? $(cat "$T/out")|$UNREACHED|$WHY"
  # shellcheck disable=SC2053  # a pattern on purpose
  if [[ "$got" == "1 |$2|"$3 ]] && [[ "$WHY" != *[./:]* ]]; then ok "$1"; else no "$1" "$got"; fi
}
hosts() { grep -oE 'https?://[^/ ]+' "$T/called" | sort -u | paste -sd' '; }

get "Docker Hub, a short name" nextcloud "1.2.3 latest"
is "a short name lies in library/" "$(grep -c '^GET /registry-1.docker.io/v2/library/nextcloud/tags/list?n=1000 ' "$T/asked")" 2
is "only Docker Hub and its tokens are asked" "$(hosts)" "https://auth.docker.io https://registry-1.docker.io"
is "the right is asked for our own image, whatever the registry says" "$(grep -c 'scope=repository:library/nextcloud:pull' "$T/asked")" 1
is "the agent is a plain one" "$(grep -vc 'agent=tidyhome accept' "$T/asked")" 0
is "https and nothing else, no settings of a user, no redirects" "$(grep -vcE '^-q .*--proto =https --proto-redir =https .*-m [0-9]+ ' "$T/called") $(grep -cE '(^| )(-k|--insecure|-L|--location)( |$)' "$T/called")" "0 0"
is "the token is not in the list of processes, but it is sent" "$(grep -c SECRET "$T/called") $(grep -c 'auth=Bearer SECRET.library_nextcloud' "$T/asked")" "0 1"
for i in docker.io/nextcloud index.docker.io/library/nextcloud docker.io/library/nextcloud:29.0.1; do get "$i" "$i" "1.2.3 latest"; is "the same place" "$(grep -c '/v2/library/nextcloud/tags' "$T/asked")" 2; done
get "the registry of Docker Hub by its own name" registry-1.docker.io/library/nextcloud "1.2.3 latest"; is "the same place too" "$(grep -c '/v2/library/nextcloud/tags' "$T/asked")" 2
get "a name with a publisher" some-one/an_app.x "1.2.3 latest"
get "ghcr.io" ghcr.io/a/b/c "1.2.3 latest"; is "it asks itself for the token" "$(hosts)" "https://ghcr.io"
get "lscr.io" lscr.io/linuxserver/x "1.2.3 latest"; is "its tokens come from ghcr.io" "$(hosts)" "https://ghcr.io https://lscr.io"
get "quay.io" quay.io/a/b "1.2.3 latest"; is "it asks itself for the token" "$(hosts)" "https://quay.io"
get "the bench on 127.0.0.1, without a token" "127.0.0.1:$port/a/open" "1.2.3 latest"; is "by plain http" "$(hosts) $(grep -c -- '--proto =http ' "$T/called")" "http://127.0.0.1:$port 1"
get "the bench with a token" "127.0.0.1:$port/a/b:1.0" "1.2.3 latest"
get "all pages" a/pages "0.0.0 0.0.1 1.0.0 1.0.1 2.0.0 2.0.1 3.0.0"; is "one token for all of them" "$(grep -c '/token' "$T/asked")" 1
fresh; is "all pages, though the clock of the server is set forward meanwhile" "$(eval "$(declare -f registry_page | sed '1s/.*/real_page ()/')"; registry_page() { SECONDS=$((SECONDS + 4000)); real_page; }; tags a/pages | sort | xargs)" "0.0.0 0.0.1 1.0.0 1.0.1 2.0.0 2.0.1 3.0.0"
get "the next page as a whole address, among other links" quay.io/a/absolute "1.0.0 2.0.0"
for i in upper spaced; do get "the next page written another way: $i" a/$i "1.0.0 2.0.0"; done
get "a token that ran out in the middle" a/expired "1.0.0 2.0.0"
get "a registry that wants a moment of rest" a/hurried "1.0.0 2.0.0"
get "the same where the tokens are" a/hurriedtoken "1.2.3 latest"
get "a registry that stumbles" a/hiccup "1.0.0 2.0.0"
get "an image without tags" a/nulltags ""
get "what is no tag is not passed on" a/nasty "1.0.0 $(printf 'x%.0s' {1..128}) 2.0.0"

wrong "half a list is no list" 1 "its registry was not reached" tags a/half
wrong "a registry that is ill" 1 "its registry was not reached" tags a/busy
wrong "a registry that has had enough of us" 1 "its registry was not reached" tags a/many
is "it is asked once more and then left in peace" "$(grep -c 'auth=Bearer' "$T/asked")" 2
wrong "no token because it is ill" 1 "its registry was not reached" tags a/busytoken
wrong "an answer cut short" 1 "its registry was not reached" tags a/cut
wrong "nobody there" 1 "its registry was not reached" tags 127.0.0.1:1/a/b
REGISTRY_WAIT=2 wrong "an answer that does not end" 1 "its registry was not reached" tags a/slow
REGISTRY_TOTAL=0 wrong "a time for all pages together" 1 "its registry was not reached" tags a/b
wrong "a private image" 0 "its registry does not show it to everybody" tags a/denied
wrong "a token that does not help" 0 "its registry does not show it to everybody" tags a/never
wrong "an image that is gone" 0 "its registry does not know it" tags a/gone
for i in unread nothing html errors texttags twice moved basic; do wrong "a strange answer: $i" 0 "its registry gave an answer*" tags "a/$i"; done
wrong "a token with a line of its own" 0 "its registry gave an answer*" tags a/notoken; is "it is not used" "$(grep -c evil "$T/config")" 0
for i in evilrealm localrealm userrealm longrealm plainrealm; do wrong "a stranger to get the token from: $i" 0 "its registry gave an answer*" tags "ghcr.io/a/$i"; is "it is not asked" "$(hosts)" "https://ghcr.io"; done
for i in evillink otherlink samelink shelllink locallink; do wrong "a next page that is none: $i" 0 "its registry gave an answer*" tags "ghcr.io/a/$i"; is "it is not asked" "$(hosts) $(grep -c '/v2/' "$T/asked")" "https://ghcr.io 2"; done
wrong "a list without an end" 0 "its registry has more*" tags "127.0.0.1:$port/endless/endless"; is "100 pages and no more" "$(grep -c 'auth=Bearer' "$T/asked")" 100
for i in big bigchunk; do wrong "an answer too long: $i" 0 "its registry has more*" tags "a/$i"; done
for i in example.com/a/b localhost/a/b localhost:5000/a 127.0.0.1/a/b 127.0.0.2:5000/a 192.168.1.1:5000/a ghcr.io.evil.example/a/b ghcr.io:8443/a/b 127.0.0.1:5000@evil/a gcr.io/a/b; do
  wrong "$i: not asked" 0 "*" tags "$i"; is "nobody was called" "$(cat "$T/called")" ""
done
wrong "another registry says so" 0 "its registry is not one TidyHome asks" tags example.com/a/b
for i in "" / a/ /a A/b a//b a/../b 'a/b?x=1' 'a/$(id)' 'a b' $'a\nb' a/b: 'a/b:c d' "a/$(printf 'x%.0s' {1..300})"; do wrong "no name of an image: $(head -c 20 <<<"$i" | tr '\n' '?')" 0 "the name of its image*" tags "$i"; is "nobody was called" "$(cat "$T/called")" ""; done
wrong "pinned by digest" 0 "its image is pinned by digest" tags "a/b:1.2.3@sha256:$(printf 'a%.0s' {1..64})"

want="sha256:$(printf 'ab%.0s' {1..32})"
fresh; is "what a tag points at" "$(digest_of a/b:1.2.3)" "$want"
is "asked by HEAD, for lists of images and single ones" "$(grep -c '^HEAD .*manifests/1.2.3 auth=Bearer.*accept=.*oci.image.index.v1.*manifest.list.v2.*oci.image.manifest.v1.*distribution.manifest.v2' "$T/asked")" 1
fresh; is "no tag is latest" "$(digest_of a/b)" "$want"; is "latest was asked for" "$(grep -c 'manifests/latest auth=Bearer' "$T/asked")" 1
is "a digest from the bench" "$(digest_of "127.0.0.1:$port/a/open:1.2.3")" "$want"
wrong "a tag that is not there" 0 "its registry does not know it" digest_of a/b:9
wrong "no digest told" 0 "its registry gave an answer*" digest_of a/b:nodigest
wrong "a strange digest" 0 "its registry gave an answer*" digest_of a/b:strange
wrong "no digest without a network" 1 "its registry was not reached" digest_of 127.0.0.1:1/a/b
wrong "no digest of a pinned one" 0 "its image is pinned by digest" digest_of "a/b@$want"
# --- the layers of an image
fresh; layers_of "127.0.0.1:$port/x/open:1.2.3" >"$T/out"
is "the layers of an image" "$? $(xargs <"$T/out")" "0 sha256:$(printf '01%.0s' {1..32}) 1000 sha256:$(printf '02%.0s' {1..32}) 2000"
for i in :several "@sha256:$(printf 'a1%.0s' {1..32})"; do
  layers_of "127.0.0.1:$port/x/open$i" >"$T/out"; is "of one for several processors, or by its digest: ${i:0:12}" "$? $(xargs <"$T/out")" "0 sha256:$(printf '03%.0s' {1..32}) 3000"
done
is "asked for as Docker does" "$(grep -c 'GET /v2/x/open/manifests/.*accept=application/vnd.oci.image.index' "$T/asked")" 4
wrong "an image that is not there" 0 "its registry does not know it" layers_of "127.0.0.1:$port/x/open:9.9.9"
for i in round other crooked below words; do wrong "layers that make no sense: $i" 0 "its registry gave an answer*" layers_of "127.0.0.1:$port/x/open:$i"; done
# Half a list is no list, also when it is the disk that is full. An older reason must not be taken for the one of now.
WHY=old UNREACHED=1; tags a/b >"$T/out"; digest_of a/b >"$T/out"; is "all is well: no reason is left from before" "$WHY$UNREACHED" 0
full() { # WHAT FILE COMMAND…
  WHY=old UNREACHED=1; "${@:3}" >"$2" 2>"$T/words"; got="$?|$UNREACHED|$WHY|$(cat "$T/words")"
  is "$1" "$got" "1|0|there is no room to write down what its registry said|"
}
full "nowhere to write the list" /dev/full tags a/b
full "nowhere to write the digest" /dev/full digest_of a/b
mkdir "$T/small"
if mount -t tmpfs -o size=100k none "$T/small" 2>/dev/null; then
  trap 'kill $server 2>/dev/null; umount "$T/small"; rm -rf "$T"' EXIT
  full "a list of 30000 on a disk too small for it" "$T/small/list" tags a/long
  [ ! -d "$T/box" ] || PATH="$T/box:$PATH" full "the same with the awk of BusyBox" "$T/small/list" tags a/long
  is "that disk is full" "$(($(stat -f -c %a "$T/small")))" 0
  TMPDIR="$T/small" tags a/long >"$T/out"; is "no room for temporary files: none is needed" "$? $WHY $(sort -u "$T/out" | wc -l)" "0  30000"
else echo "skip  a full disk: needs root"; fi
is "no word of the server or curl on the screen" "$(tags a/busy 2>&1; tags a/cut 2>&1; tags a/nasty 2>&1 >/dev/null)" ""
is "the test left nothing behind" "$(ls hacked 2>/dev/null)$(cat "$T/server.err")" ""
exit $bad
