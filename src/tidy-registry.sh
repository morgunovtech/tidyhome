#!/bin/bash
# Which version of an image comes next: asking the registries, and choosing among what they answer. Read by src/tidy; it only
# defines functions, asks when it is told to, and changes nothing on the server.
#   tags IMAGE                    all its tags, one a line; the whole list or nothing
#   digest_of IMAGE[:TAG]         sha256:… of what the tag points at now
#   next_tag CURRENT [REFUSED…]   tags on stdin -> the version to go to, or nothing. CURRENT is a tag or a whole IMAGE:TAG;
#                                 an image that numbers its versions in a way of its own (Tailscale) is only known by the latter
#   floating TAG                  0: the tag is no version, it is fetched anew
#   big_step IMAGE OLD NEW        0: this step has to wait a week
# tags and digest_of return 1 when they do not know, with WHY, a sentence without names and without a full stop, and UNREACHED:
#   1  the registry was not reached, is ill or has had enough of us: a matter of the network, tomorrow it may be another
#   0  it was reached and there is nothing to be had: waiting will not help
# Both are variables, so call them as "tags IMAGE >FILE", not as "$(tags IMAGE)": a subshell would lose the reason.
#
# Everything a registry says is the word of a stranger. Only the hosts of REGISTRIES are asked, whatever it points to; no
# redirect is followed; what is not a tag, a digest, a token or a next page by its letters is not used and not printed.
# No keys: what is asked here, anybody can ask.
# shellcheck disable=SC2034  # WHY and UNREACHED are for the caller
REGISTRIES="registry-1.docker.io auth.docker.io ghcr.io lscr.io quay.io"
REGISTRY_WAIT=30              # seconds for one answer
REGISTRY_TOTAL=300            # and for all the pages of one image
REGISTRY_PAGES=100
REGISTRY_PAUSE=1              # seconds, before a registry that said "not now" is asked again
REGISTRY_BYTES=$((2 << 20))   # of one answer; a page of 1000 tags takes about 70 KB
WHY="" UNREACHED=0
REG_HOST="" REG_NAME="" REG_TAG="" REG_TOKEN="" REG_END=0 REG_STATUS=0 REG_BODY=""
declare -gA REG_SAID=()       # those lines of the last answer's head that matter here

registry_gave_up() { UNREACHED=$1 WHY="$2"; return 1; }   # 1|0 SENTENCE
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
    ghcr.io|lscr.io|quay.io) ;;
    *) [[ "$host" =~ ^127\.0\.0\.1:[0-9]{1,5}$ ]] ||   # the test bench
         { registry_gave_up 0 "its registry is not one TidyHome asks"; return 1; } ;;
  esac
  local part='[a-z0-9]+((\.|_|__|-+)[a-z0-9]+)*'
  [ ${#image} -le 255 ] && [[ "$image" =~ ^$part(/$part)*$ ]] && registry_tag "$REG_TAG" ||
    { registry_gave_up 0 "the name of its image is not one TidyHome can read"; return 1; }
  REG_HOST="$host" REG_NAME="$image"
}
registry_tag() { local LC_ALL=C; [[ "$1" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]{0,127}$ ]]; }

registry_ask() { # GET|HEAD HOST PATH [TOKEN] -> REG_STATUS REG_SAID REG_BODY. The only place that speaks to anybody
  local LC_ALL=C url="https://$2$3" only="=https" wait=$((REG_END - SECONDS)) how=(-D -) line key code
  REG_STATUS=0 REG_BODY="" REG_SAID=()
  case "$2" in
    127.0.0.1:*) url="http://$2$3" only="=http" ;;
    *) [[ " $REGISTRIES " == *" $2 "* ]] || { registry_strange; return 1; } ;;
  esac
  [ "$wait" -gt 0 ] || { registry_gave_up 1 "its registry was not reached"; return 1; }
  [ "$wait" -le "$REGISTRY_WAIT" ] || wait=$REGISTRY_WAIT
  # A HEAD takes the kinds of answer Docker itself takes: a list of images for several processors first, else a single one.
  [ "$1" = GET ] || how+=(-I -o /dev/null -H "Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json")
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
    REG_BODY="$(head -c $((REGISTRY_BYTES + 1)))"
  } 2>/dev/null < <(
    # The token goes in on stdin: the list of processes is open to everybody on the server.
    { [ -z "${4:-}" ] || printf 'header = "Authorization: Bearer %s"\n' "$4"; } |
      curl -q -s -g --proto "$only" --proto-redir "$only" --suppress-connect-headers --connect-timeout 10 -m "$wait" \
        --max-filesize "$REGISTRY_BYTES" -A tidyhome "${how[@]}" -K - "$url" 2>/dev/null)
  wait $!; code=$?
  # 63: curl was told the length beforehand. Else head stops reading after the last byte allowed.
  if [ $code = 63 ] || [ ${#REG_BODY} -gt "$REGISTRY_BYTES" ]; then registry_long; return 1; fi
  [ $code = 0 ] || { registry_gave_up 1 "its registry was not reached"; return 1; }
}
registry_long() { registry_gave_up 0 "its registry has more to say than TidyHome reads"; }
registry_refusal() { # what REG_STATUS means when it is not 200
  case "$REG_STATUS" in
    401|403) registry_gave_up 0 "its registry does not show it to everybody" ;;
    404) registry_gave_up 0 "its registry does not know it" ;;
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
  registry_ask GET "${from#*://}" "$at?${service}scope=repository:$REG_NAME:pull" || return 1
  [ "$REG_STATUS" = 200 ] || { registry_refusal; return 1; }
  REG_TOKEN="$(printf '%s' "$REG_BODY" | jq -rn 'input | (.token // .access_token) | strings' 2>/dev/null)"
  [ ${#REG_TOKEN} -le 16384 ] && [[ "$REG_TOKEN" =~ ^[A-Za-z0-9._~+/=-]+$ ]] || { REG_TOKEN=""; registry_strange; return 1; }
}
registry_get() { # GET|HEAD PATH: 0 with the answer
  local try token=1
  # ghcr.io says "too many requests" in the middle of a long list, to everybody at once, and means less than a second.
  for try in 1 2 3 4 5; do
    registry_ask "$1" "$REG_HOST" "$2" "$REG_TOKEN" || return 1
    if [ "$REG_STATUS" = 401 ] && [ $token = 1 ]; then   # a token may run out among many pages: each may ask for one, once
      token=0
      registry_token && registry_ask "$1" "$REG_HOST" "$2" "$REG_TOKEN" || return 1
    fi
    case "$REG_STATUS" in 200) return 0 ;; 429|5??) [ "$try" = 5 ] || sleep "$REGISTRY_PAUSE" ;; *) break ;; esac
  done
  registry_refusal
}

registry_next() { # PATH -> NEXT, the path of the page after it, or empty. 1: there is one, but not where it could be
  local LC_ALL=C link="${REG_SAID[link]:-}" list="/v2/$REG_NAME/tags/list?"
  NEXT=""
  if [[ "$link" =~ \<([^\<\>]*)\>[^\<\>]*\;\ *rel=\"?next ]]; then
    NEXT="${BASH_REMATCH[1]#"https://$REG_HOST"}"
    [ "$NEXT" != "$1" ] && [ ${#NEXT} -le 4096 ] && [[ "$NEXT" == "$list"* ]] && [[ "${NEXT#"$list"}" =~ ^[A-Za-z0-9._~%\&=+:/,-]+$ ]]
  else [[ "$link" != *next* ]]; fi
}
tags() { # IMAGE
  local page path list="" pages=0 NEXT
  registry_image "$1" || return 1
  REG_TOKEN="" REG_END=$((SECONDS + REGISTRY_TOTAL)) path="/v2/$REG_NAME/tags/list?n=1000"
  while [ -n "$path" ]; do
    [ $((pages += 1)) -le "$REGISTRY_PAGES" ] || { registry_long; return 1; }
    registry_get GET "$path" || return 1
    # An answer that is no list is an error, not a list without tags. "null" is how registries write an empty one.
    page="$(printf '%s' "$REG_BODY" | jq -rn '[inputs] | if length == 1 and (.[0] | type == "object" and has("tags") and (.tags | type == "array" or . == null))
      then .[0].tags // [] | .[] | strings | select(explode | all(. > 32 and . < 127)) else error end' 2>/dev/null)" &&
      registry_next "$path" || { registry_strange; return 1; }
    list+="$page"$'\n' path="$NEXT"
  done
  LC_ALL=C awk 'length($0) <= 128 && /^[A-Za-z0-9_][A-Za-z0-9._-]*$/' <<<"$list"
}

digest_of() { # IMAGE[:TAG]
  local LC_ALL=C
  registry_image "$1" || return 1
  REG_TOKEN="" REG_END=$((SECONDS + REGISTRY_TOTAL))
  registry_get HEAD "/v2/$REG_NAME/manifests/$REG_TAG" || return 1
  [[ "${REG_SAID[docker-content-digest]:-}" =~ ^sha256:[0-9a-f]{64}$ ]] || { registry_strange; return 1; }
  echo "${REG_SAID[docker-content-digest]}"
}

# --- versions. The version in a tag is its first number of three or more parts. A shorter one (29, 16.2) is a line somebody
# chose to stay on, so such a tag is fetched anew and never turned into another.
floating() { local LC_ALL=C; registry_tag "$1" && ! [[ "$1" =~ [0-9]+\.[0-9]+\.[0-9]+ ]]; }

# Of the same form is a tag whose digits differ and nothing else; what stands before the version is the same to the digit
# (pg14-1.2.3 is for the data of a PostgreSQL 14). The version only grows, the numbers behind it decide where it is equal.
# The newest within the major version; if there is none, the newest of the next one there is. A refused tag is passed over, but a
# major version whose tags are all refused is not jumped over: an app may only be able to read the data of the one before it.
# Numbers are compared as text, by length and then by letters: awk would round the long ones.
next_tag() { # CURRENT [REFUSED…], tags on stdin
  local tag="$1" even=0 WHY UNREACHED REG_HOST REG_NAME REG_TAG
  shift
  if [[ "$tag" == *[:/]* ]]; then
    registry_image "$tag" || return 0
    tag="$REG_TAG"
    [ "$REG_NAME" != tailscale/tailscale ] || even=1   # its odd minor versions are test builds
  fi
  registry_tag "$tag" || return 0
  LC_ALL=C CURRENT="$tag" REFUSED="$*" EVEN=$even awk '
    function form(t) { gsub(/[0-9]+/, "0", t); return t }
    function order(a, b) { # two numbers of any length: -1, 0 or 1
      sub(/^0+/, "", a); sub(/^0+/, "", b)
      if (length(a) != length(b)) return length(a) < length(b) ? -1 : 1
      return (a "x") == (b "x") ? 0 : (a "x") < (b "x") ? -1 : 1
    }
    function compare(a, b,   i, n, x, y) { # all the numbers in two texts of one form, the first that differs decides
      gsub(/[^0-9]+/, " ", a); gsub(/[^0-9]+/, " ", b)
      n = split(a, x, " "); split(b, y, " ")
      for (i = 1; i <= n; i++) if (order(x[i], y[i])) return order(x[i], y[i])
      return 0
    }
    function cut(t) { # -> before, version, major, minor
      if (!match(t, /[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)*/)) return 0
      before = substr(t, 1, RSTART - 1); version = substr(t, RSTART, RLENGTH)
      split(version, part, "."); major = part[1]; minor = part[2]
      return 1
    }
    function dated(n) { return order(n, "1899") > 0 }   # 2021.12.1 is a day, and no newer than 4.0.1
    BEGIN {
      now = ENVIRON["CURRENT"]; if (!cut(now)) exit
      now_form = form(now); now_before = before; now_major = major
      n = split(ENVIRON["REFUSED"], list, " "); for (i = 1; i <= n; i++) refused[list[i]] = 1
    }
    length($0) <= 128 && form($0) == now_form && cut($0) && before == now_before {
      if (dated(major) != dated(now_major) || ENVIRON["EVEN"] + 0 && minor !~ /[02468]$/ || compare($0, now) <= 0) next
      if (!order(major, now_major)) { if (!($0 in refused) && (here == "" || compare($0, here) > 0)) here = $0; next }
      if (next_major == "" || order(major, next_major) < 0) { next_major = major; there = "" }
      if (!order(major, next_major) && !($0 in refused) && (there == "" || compare($0, there) > 0)) there = $0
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
  [ "$old" != "$SERIES" ]
}
