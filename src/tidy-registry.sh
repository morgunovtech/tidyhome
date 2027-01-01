#!/bin/bash
# Which version of an image comes next: asking the registries, and choosing among what they answer. Read by src/tidy; it only
# defines functions, asks when it is told to, and changes nothing on the server.
#   tags IMAGE                    all its tags, one a line; the whole list or nothing
#   digest_of IMAGE[:TAG]         sha256:… of what the tag points at now
#   layers_of IMAGE[:TAG|@DIGEST] "digest<TAB>bytes" for each layer that is sent for it
#   next_tag CURRENT [REFUSED…]   tags on stdin -> the version to go to, or nothing. All of them are tags or whole IMAGE:TAG;
#                                 an image that numbers its versions in a way of its own (Tailscale) is only known by the latter.
#                                 A refused one takes all before it with it; "=TAG" is passed over alone. "<=TAG" refuses all up to TAG with the major number of TAG. A new major version is only a
#                                 candidate: some lists hold old tags with the number of something else (14.3.9 beside 5.3.2,
#                                 five years older), so the caller compares the dates of the images and refuses such a line so
#   floating TAG                  0: the tag is no version, it is fetched anew
#   big_step IMAGE OLD NEW        0: this step has to wait a week, and STEP is what to remember it by: "29", or "1.2" where a minor one counts
#   far_apart OLD NEW             0: more than one major number lies between them
# tags, digest_of and layers_of return 1 when they do not know, with WHY, a sentence without names and without a full stop, and UNREACHED:
#   1  the registry was not reached, is ill or has had enough of us: a matter of the network, tomorrow it may be another
#   0  anything else: there is nothing to be had, or no room to write it down
# Both are variables, so call them as "tags IMAGE >FILE", not as "$(tags IMAGE)": a subshell would lose the reason.
#
# Everything a registry says is the word of a stranger. Only the hosts of REGISTRIES are asked, whatever it points to; no
# redirect is followed; what is not a tag, a digest, a token or a next page by its letters is not used and not printed.
# No keys: what is asked here, anybody can ask.
# shellcheck disable=SC2034  # WHY, UNREACHED and STEP are for the caller
REGISTRIES="registry-1.docker.io auth.docker.io ghcr.io lscr.io quay.io"
REGISTRY_WAIT=30              # seconds for one answer
REGISTRY_TOTAL=300            # and for all the pages of one image
REGISTRY_PAGES=100
REGISTRY_PAUSE=2              # seconds, before a registry that said "not now" is asked once more
REGISTRY_BYTES=$((2 << 20))   # of one answer; a page of 1000 tags takes about 70 KB
WHY="" UNREACHED=0 STEP=""
# These reasons last: nobody but a person can change them.
ELSEWHERE="its registry is not one TidyHome asks" CLOSED="its registry does not show it to everybody" UNKNOWN="its registry does not know it"
REG_HOST="" REG_NAME="" REG_TAG="" REG_TOKEN="" REG_END=0 REG_STATUS=0 REG_BODY=""
declare -gA REG_SAID=()       # those lines of the last answer's head that matter here

registry_gave_up() { UNREACHED=$1 WHY="$2"; return 1; }   # 1|0 SENTENCE
registry_print() { # LINES…: all of them, or 1. The code of a program that writes is not enough: that of BusyBox awk is 0 on a full disk
  local LC_ALL=C out was=0 all size=$#
  for all; do size=$((size + ${#all})); done
  # A file is counted afterwards. "out" is what stdout is here: inside $(…) it is another.
  { if [ -f /proc/self/fd/1 ]; then exec {out}>&1; was="$(wc -c <"/proc/self/fd/$out")"; else out=""; fi; } 2>/dev/null
  { [ $# = 0 ] || printf '%s\n' "$@"; } 2>/dev/null && { [ -z "$out" ] || [ "$(wc -c 2>/dev/null <"/proc/self/fd/$out")" = $((was + size)) ]; }
  was=$?
  [ -z "$out" ] || exec {out}>&-
  [ $was = 0 ] || registry_gave_up 0 "there is no room to write down what its registry said"
}
registry_strange() { registry_gave_up 0 "its registry gave an answer TidyHome does not understand"; }

registry_image() { # IMAGE[:TAG] -> REG_HOST REG_NAME REG_TAG, read the way Docker reads it
  local LC_ALL=C image="$1" host
  REG_HOST="" REG_NAME="" REG_TAG=latest
  [[ "$image" != *@sha256:* ]] || { registry_gave_up 0 "its image is pinned by digest"; return 1; }
  if [[ "${image##*/}" == *:* ]]; then REG_TAG="${image##*:}" image="${image%:*}"; fi
  host="${image%%/*}"
  if [[ "$image" == */* ]] && [[ "$host" == *[.:]* || "$host" == localhost ]]; then image="${image#*/}"; else host=docker.io; fi
  case "$host" in
    docker.io|index.docker.io) host=registry-1.docker.io; [[ "$image" == */* ]] || image="library/$image" ;;
    registry-1.docker.io|ghcr.io|lscr.io|quay.io) ;;
    *) [[ "$host" =~ ^127\.0\.0\.1:[0-9]{1,5}$ ]] ||   # the test bench
         { registry_gave_up 0 "$ELSEWHERE"; return 1; } ;;
  esac
  local part='[a-z0-9]+((\.|_|__|-+)[a-z0-9]+)*'
  [ ${#image} -le 255 ] && [[ "$image" =~ ^$part(/$part)*$ ]] && registry_tag "$REG_TAG" ||
    { registry_gave_up 0 "the name of its image is not one TidyHome can read"; return 1; }
  REG_HOST="$host" REG_NAME="$image"
}
registry_tag() { local LC_ALL=C; [ ${#1} -le 128 ] && [[ "$1" == [A-Za-z0-9_]* && "$1" != *[!A-Za-z0-9._-]* ]]; }   # no =~: that takes 3 s for 30000

registry_ask() { # GET|HEAD HOST PATH [TOKEN] -> REG_STATUS REG_SAID REG_BODY. The only place that speaks to anybody
  local LC_ALL=C url="https://$2$3" only="=https" wait=$((REG_END - $(ticks))) how=(-D -) line key code="" end
  end="end-$RANDOM-$RANDOM-$RANDOM"   # the last line, with how it ended: a word that no registry can say. Why so: "steps" in src/tidy
  REG_STATUS=0 REG_BODY="" REG_SAID=()
  case "$2" in
    127.0.0.1:*) url="http://$2$3" only="=http" ;;
    *) [[ " $REGISTRIES " == *" $2 "* ]] || { registry_strange; return 1; } ;;
  esac
  [ "$wait" -gt 0 ] || { registry_gave_up 1 "its registry was not reached"; return 1; }
  [ "$wait" -le "$REGISTRY_WAIT" ] || wait=$REGISTRY_WAIT
  [ "$1" = GET ] || how+=(-I -o /dev/null)
  # The kinds of answer Docker itself takes: a list of images for several processors first, else a single one.
  [[ "$3" != */manifests/* ]] || how+=(-H "Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json")
  {
    while IFS= read -r line; do
      line="${line%$'\r'}"
      if [[ "$line" =~ ^HTTP/[0-9.]+\ ([0-9]{3}) ]]; then REG_STATUS=${BASH_REMATCH[1]} REG_SAID=()
      elif [ -z "$line" ]; then [[ "$REG_STATUS" == 1?? ]] || break   # 1xx: the real answer is still to come
      elif [[ "$line" =~ ^([A-Za-z-]+):[[:space:]]*(.*)$ ]]; then
        key="${BASH_REMATCH[1],,}"
        case "$key" in link|www-authenticate|docker-content-digest) REG_SAID[$key]="${REG_SAID[$key]:+${REG_SAID[$key]}, }${BASH_REMATCH[2]}" ;; esac
      fi
    done
    REG_BODY="$(head -c $((REGISTRY_BYTES + 65)))"   # with room for the last line
  } 2>/dev/null < <(
    # The token goes in on stdin: the list of processes is open to everybody on the server.
    { [ -z "${4:-}" ] || printf 'header = "Authorization: Bearer %s"\n' "$4"; } |
      curl -q -s -g --proto "$only" --proto-redir "$only" --suppress-connect-headers --connect-timeout 10 -m "$wait" \
        --max-filesize "$REGISTRY_BYTES" -A tidyhome "${how[@]}" -K - "$url" 2>/dev/null
    printf '\n\n%s %03d\n' "$end" $?)
  if [[ "${REG_BODY: -$((${#end} + 4))}" == "$end "[0-9][0-9][0-9] ]]; then
    code="${REG_BODY: -3}" REG_BODY="${REG_BODY:0:${#REG_BODY} - ${#end} - 4}"
    REG_BODY="${REG_BODY%$'\n'}" REG_BODY="${REG_BODY%$'\n'}"
  fi
  # 63: curl was told the length beforehand. Else head stops reading before the last line.
  if [ "$code" = 063 ] || [ ${#REG_BODY} -gt "$REGISTRY_BYTES" ]; then registry_long; return 1; fi
  [ "$code" = 000 ] || { registry_gave_up 1 "its registry was not reached"; return 1; }
}
registry_again() { # like registry_ask. ghcr.io says "too many requests" in the middle of a long list, to everybody at once, and means less than a second
  registry_ask "$@" || return 1
  case "$REG_STATUS" in 429|5??) sleep "$REGISTRY_PAUSE"; registry_ask "$@" ;; esac
}
registry_long() { registry_gave_up 0 "its registry has more to say than TidyHome reads"; }
registry_refusal() { # what REG_STATUS means when it is not 200
  case "$REG_STATUS" in
    401|403) registry_gave_up 0 "$CLOSED" ;;
    404) registry_gave_up 0 "$UNKNOWN" ;;
    408|429|5??) registry_gave_up 1 "its registry was not reached" ;;
    *) registry_strange ;;
  esac
}

registry_token() { # after a 401 -> REG_TOKEN, one for everybody. Where to get it the registry says, but only its known place is asked
  local LC_ALL=C said="${REG_SAID[www-authenticate]:-}" at from="https://$REG_HOST" service=""
  case "$REG_HOST" in
    registry-1.docker.io) from=https://auth.docker.io ;;
    lscr.io) from=https://ghcr.io ;;
    127.0.0.1:*) from="http://$REG_HOST" ;;
  esac
  [[ "$said" =~ ^[Bb]earer\ .*realm=\"([^\"]*)\" ]] && at="${BASH_REMATCH[1]}" && [[ "$at" == "$from"/* ]] &&
    at="${at#"$from"}" && [[ "$at" =~ ^/[A-Za-z0-9._/-]*$ ]] || { registry_strange; return 1; }
  [[ ! "$said" =~ service=\"([A-Za-z0-9._:-]+)\" ]] || service="service=${BASH_REMATCH[1]}&"
  # The right to read our own image, not what the registry proposes.
  registry_again GET "${from#*://}" "$at?${service}scope=repository:$REG_NAME:pull" || return 1
  [ "$REG_STATUS" = 200 ] || { registry_refusal; return 1; }
  REG_TOKEN="$(printf '%s' "$REG_BODY" | jq -rn 'input | (.token // .access_token) | strings' 2>/dev/null)"
  [ ${#REG_TOKEN} -le 16384 ] && [[ "$REG_TOKEN" =~ ^[A-Za-z0-9._~+/=-]+$ ]] || { REG_TOKEN=""; registry_strange; return 1; }
}
registry_get() { # GET|HEAD PATH: 0 with the answer. A token may run out among many pages, so each page may ask for one, once
  registry_again "$1" "$REG_HOST" "$2" "$REG_TOKEN" || return 1
  if [ "$REG_STATUS" = 401 ]; then
    registry_token && registry_again "$1" "$REG_HOST" "$2" "$REG_TOKEN" || return 1
  fi
  [ "$REG_STATUS" = 200 ] || registry_refusal
}

registry_next() { # PATH -> NEXT, the path of the page after it, or empty. 1: there is one, but not where it could be
  local LC_ALL=C link="${REG_SAID[link]:-}" list="/v2/$REG_NAME/tags/list?"
  local rel='<([^<>]*)>[^<>]*;[[:space:]]*[Rr][Ee][Ll][[:space:]]*=[[:space:]]*"?([A-Za-z-]+[[:space:]]+)*[Nn][Ee][Xx][Tt]'
  NEXT=""
  if [[ "$link" =~ $rel ]]; then
    NEXT="${BASH_REMATCH[1]#"https://$REG_HOST"}"
    [ "$NEXT" != "$1" ] && [ ${#NEXT} -le 4096 ] && [[ "$NEXT" == "$list"* ]] && [[ "${NEXT#"$list"}" =~ ^[A-Za-z0-9._~%\&=+:/,-]+$ ]]
  else [[ "${link,,}" != *next* ]]; fi
}
registry_page() { # REG_BODY -> PAGE, the tags in it; 1 if it is no list, or not all of it came through
  local LC_ALL=C one
  # An answer that is no list is an error, not a list without tags. "null" is how registries write an empty one.
  # The empty line at the end is the proof that jq came that far; it cannot be a tag.
  mapfile -t PAGE < <(printf '%s' "$REG_BODY" | jq -rn '[inputs] | if length == 1 and (.[0] | type == "object" and has("tags") and (.tags | type == "array" or . == null))
    then (.[0].tags // [] | .[] | strings | select(length > 0 and (explode | all(. > 32 and . < 127)))), "" else error end' 2>/dev/null)
  [ ${#PAGE[@]} -gt 0 ] && [ -z "${PAGE[-1]}" ] || return 1
  unset 'PAGE[-1]'
  for one in "${!PAGE[@]}"; do registry_tag "${PAGE[one]}" || unset "PAGE[one]"; done
}
tags() { # IMAGE
  local path list=() pages=0 NEXT PAGE
  WHY="" UNREACHED=0
  registry_image "$1" || return 1
  REG_TOKEN="" REG_END=$(($(ticks) + REGISTRY_TOTAL)) path="/v2/$REG_NAME/tags/list?n=1000"
  while [ -n "$path" ]; do
    [ $((pages += 1)) -le "$REGISTRY_PAGES" ] || { registry_long; return 1; }
    registry_get GET "$path" || return 1
    registry_page && registry_next "$path" || { registry_strange; return 1; }
    list+=("${PAGE[@]}") path="$NEXT"
  done
  registry_print "${list[@]}"
}

digest_of() { # IMAGE[:TAG]
  local LC_ALL=C
  WHY="" UNREACHED=0
  registry_image "$1" || return 1
  REG_TOKEN="" REG_END=$(($(ticks) + REGISTRY_TOTAL))
  registry_get HEAD "/v2/$REG_NAME/manifests/$REG_TAG" || return 1
  [[ "${REG_SAID[docker-content-digest]:-}" =~ ^sha256:[0-9a-f]{64}$ ]] || { registry_strange; return 1; }
  registry_print "${REG_SAID[docker-content-digest]}"
}

layers_of() { # IMAGE[:TAG|@DIGEST] -> "digest<TAB>bytes" for each layer of the one for this server, packed as it is sent. For an estimate only: nobody checks it
  local LC_ALL=C ref list _
  WHY="" UNREACHED=0
  registry_image "${1%@*}" || return 1
  ref="$REG_TAG"; [[ "$1" != *@* ]] || ref="${1##*@}"
  REG_TOKEN="" REG_END=$(($(ticks) + REGISTRY_TOTAL))
  for _ in 1 2; do
    registry_tag "${ref#sha256:}" && registry_get GET "/v2/$REG_NAME/manifests/$ref" || return 1
    list="$(printf '%s' "$REG_BODY" | jq -r --arg m "$(uname -m)" 'def digest: strings | select(startswith("sha256:") and length == 71 and (.[7:] | explode | all(.[]; (. >= 48 and . <= 57) or (. >= 97 and . <= 102))));
      ({x86_64: "amd64", aarch64: "arm64"}[$m] // $m) as $arch
      | if .manifests then [.manifests[] | select(.platform.os == "linux" and .platform.architecture == $arch) | .digest | digest][0] // error("none")
        else .layers[] | "\(.digest | digest)\t\(.size | numbers | select(. >= 0 and . < 1e13) | floor)" end' 2>/dev/null)" && [ -n "$list" ] || { registry_strange; return 1; }
    [[ "$list" != *$'\t'* ]] || { registry_print "$list"; return; }
    ref="$list"
  done
  registry_strange
}

# --- versions. The version in a tag is its first number of three or more parts. A shorter one (29, 16.2) is a line somebody
# chose to stay on, so such a tag is fetched anew and never turned into another.
floating() { local LC_ALL=C; registry_tag "$1" && ! [[ "$1" =~ [0-9]+\.[0-9]+\.[0-9]+ ]]; }

# Of the same form is a tag whose letters are the same. So are the numbers before the version (pg14-1.2.3 is for the data of a
# PostgreSQL 14), and behind it those that belong to a word (pg16, cuda12, php8.2, python3): another one is another flavour.
# Free are there only a number by itself, -rN, -lsN, bN, buildN, and that of alpine, debian or ubuntu. So is a second version, vN.N.N, of a
# part inside (5.2.3_v2.0.13-ls468), but for its major number, and only together with a higher version of the app.
# The version only grows. Where it is equal, a higher build is newer (-3, -r2, -ls321), another distribution is not; of several
# tags of the version chosen that with the distribution of now goes first.
# The newest within the major version; if there is none, the newest of the next one there is. A refused tag is passed over, and all that
# is older within its major version: who sent one back did not ask for the one before it, which may well have the same fault. The mends
# of a lower major version, that of now above all, go on. But a major version whose tags are all refused is not jumped over: an app may
# only be able to read the data of the one before it. One that there is only in another flavour is not seen, and so it is jumped over: of
# 3.0.0-pg17 and 4.0.0-pg16 the latter comes after 2.0.0-pg16.
# "=TAG" is passed over by itself. Those under "<=" are as if they were not there: they are no versions of this line at all.
# Numbers are compared as text, by length and then by letters: awk would round the long ones.
next_tag() { # CURRENT [REFUSED…], tags on stdin
  local tag="$1" even=0 one sign no="" WHY UNREACHED REG_HOST REG_NAME REG_TAG
  shift
  if [[ "$tag" == *[:/]* ]]; then
    registry_image "$tag" || return 0
    tag="$REG_TAG"
    [ "$REG_NAME" != tailscale/tailscale ] || even=1   # its odd minor versions are test builds
  fi
  registry_tag "$tag" || return 0
  for one; do
    case "$one" in "<="*) sign="<=" ;; "="*) sign="=" ;; *) sign="" ;; esac
    one="${one#"$sign"}" one="${one##*:}"
    ! registry_tag "$one" || no+=" $sign$one"
  done
  LC_ALL=C CURRENT="$tag" REFUSED="$no" EVEN=$even awk '
    function form(t) { gsub(/[0-9]+/, "0", t); return t }
    function order(a, b) { # two numbers of any length: -1, 0 or 1
      sub(/^0+/, "", a); sub(/^0+/, "", b)
      if (length(a) != length(b)) return length(a) < length(b) ? -1 : 1
      return (a "x") == (b "x") ? 0 : (a "x") < (b "x") ? -1 : 1
    }
    function compare(a, b,   i, n, m, x, y) { # numbers with dots or spaces between them, the first that differs decides
      n = split(a, x, /[. ]/); m = split(b, y, /[. ]/)
      for (i = 1; i <= n || i <= m; i++) if (order(x[i], y[i])) return order(x[i], y[i])
      return 0
    }
    function cut(t,   word, number, plain, bare) { # -> before, version, major, minor; behind: flavour, build, distro, inner, free
      if (!match(t, /[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)*/)) return 0
      before = substr(t, 1, RSTART - 1); version = substr(t, RSTART, RLENGTH); t = substr(t, RSTART + RLENGTH)
      split(version, part, "."); major = part[1]; minor = part[2]
      flavour = build = distro = inner = free = ""
      while (match(t, /[0-9]+(\.[0-9]+)*/)) {
        word = substr(t, 1, RSTART - 1); number = plain = substr(t, RSTART, RLENGTH); t = substr(t, RSTART + RLENGTH)
        flavour = flavour word; word = tolower(word); bare = word ~ /^[^a-z]*v$/   # "_v2.0.13" is that of a part inside, "-php-v8.2.1" is not
        sub(/[^a-z]+$/, "", word); sub(/^.*[^a-z]/, "", word)
        if (word == "" || word ~ /^(r|ls|b|build)$/) build = build " " number
        else if (word ~ /^(alpine|debian|ubuntu)$/) distro = distro " " number
        else if (bare && number ~ /\..*\./) { split(number, part, "."); flavour = flavour part[1] "/"; inner = inner " " number }
        else { flavour = flavour number; continue }
        free = free " " number; gsub(/[0-9]+/, "#", plain); flavour = flavour plain
      }
      flavour = flavour t
      return 1
    }
    function dated(n) { return order(n, "1899") > 0 }   # 2021.12.1 is a day, and no newer than 4.0.1
    function gone(   i, c) { # is the tag just cut under a "<="
      for (i = 1; i <= marks; i++) if (!order(major, mark_major[i])) {
        c = compare(version, mark_version[i])
        if (c < 0 || c == 0 && (flavour != mark_flavour[i] || compare(build, mark_build[i]) <= 0)) return 1
      }
      return 0
    }
    function behind(   i, c) { # is the tag just cut no newer than a refused one of its major version
      for (i = 1; i <= backs; i++) if (!order(major, back_major[i])) {
        c = compare(version, back_version[i])
        if (c < 0 || c == 0 && flavour == back_flavour[i] && compare(build, back_build[i]) <= 0) return 1
      }
      return 0
    }
    function better(v, s, f,   c) { # is the tag just cut to be preferred to this one
      if (c = compare(version, v)) return c > 0
      if ((distro == now_distro) != (s == now_distro)) return distro == now_distro
      return compare(free, f) > 0
    }
    BEGIN {
      now = ENVIRON["CURRENT"]
      n = split(ENVIRON["REFUSED"], list, " ")
      for (i = 1; i <= n; i++) {
        if (substr(list[i], 1, 1) == "=") refused[substr(list[i], 2)] = 1
        else if (substr(list[i], 1, 2) != "<=") refused[list[i]] = 1
        else if (cut(substr(list[i], 3))) { mark_major[++marks] = major; mark_version[marks] = version; mark_build[marks] = build; mark_flavour[marks] = flavour }
      }
      if (!cut(now)) exit
      now_form = form(now); now_before = before; now_major = major; now_version = version
      now_flavour = flavour; now_build = build; now_distro = distro; now_inner = inner
      for (i = 1; i <= n; i++) if (list[i] !~ /^<?=/ && cut(list[i]) && before == now_before && dated(major) == dated(now_major)) {
        back_version[++backs] = version; back_major[backs] = major; back_build[backs] = build; back_flavour[backs] = flavour
      }
    }
    length($0) <= 128 && form($0) == now_form && cut($0) && before == now_before && flavour == now_flavour {
      if (dated(major) != dated(now_major) || ENVIRON["EVEN"] + 0 && minor !~ /[02468]$/) next
      c = compare(version, now_version); if (c < 0 || c == 0 && (compare(build, now_build) <= 0 || inner != now_inner) || gone()) next
      if (!order(major, now_major)) {
        if (!($0 in refused) && !behind() && (here == "" || better(hv, hs, hf))) { here = $0; hv = version; hs = distro; hf = free }
        next
      }
      if (next_major == "" || order(major, next_major) < 0) { next_major = major; there = "" }
      if (!order(major, next_major) && !($0 in refused) && !behind() && (there == "" || better(tv, ts, tf))) { there = $0; tv = version; ts = distro; tf = free }
    }
    END { if (here != "") print here; else if (there != "") print there }'
}

registry_series() { # VERSION MINOR(1|0) -> SERIES, what stays the same in a small step: "28", with MINOR "1.0"
  local LC_ALL=C major minor
  if [[ "$1" =~ ([0-9]+)\.([0-9]+)\.[0-9]+ ]]; then major=${BASH_REMATCH[1]} minor=${BASH_REMATCH[2]}
  elif [[ "$1" =~ ^[vV]?([0-9]+)(\.([0-9]+))?([.-].*)?$ ]]; then major=${BASH_REMATCH[1]} minor=${BASH_REMATCH[3]:-0}
  else return 1; fi
  while [[ "$major" == 0?* ]]; do major=${major#0}; done
  while [[ "$minor" == 0?* ]]; do minor=${minor#0}; done
  SERIES=$major
  if [ "$2" = 1 ] && [ "$major" != 0 ]; then SERIES+=.$minor; fi
}
# OLD and NEW are tags, or what the images behind a floating tag say of their version. Where one of them says nothing the step
# does not wait: there would be no telling when the week is over.
big_step() { # IMAGE OLD NEW
  local minor=0 old SERIES WHY UNREACHED REG_HOST REG_NAME REG_TAG
  # AdGuard Home since its v1: a minor version may change its settings too.
  if registry_image "$1" && [ "$REG_NAME" = adguard/adguardhome ]; then minor=1; fi
  registry_series "$2" $minor || return 1
  old=$SERIES
  registry_series "$3" $minor || return 1
  [ "$old" != "$SERIES" ] && STEP="$SERIES"
}
far_apart() { # OLD NEW, like those of big_step. Where one of them says nothing they are not
  local old SERIES
  registry_series "$1" 0 || return 1
  old=$SERIES
  registry_series "$2" 0 || return 1
  [ "$old" != "$SERIES" ] || return 1
  [ ${#old} -le 15 ] && [ ${#SERIES} -le 15 ] || return 0
  [ $((SERIES - old)) -gt 1 ] || [ $((old - SERIES)) -gt 1 ]
}
