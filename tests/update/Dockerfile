# A machine in a container that looks to the night service like ZimaOS 1.8.1: a Docker of its own, of the same version,
# and a registry of its own. tests/update/bench.sh builds and starts it. Every image is named by its checksum.
FROM registry:2.8.3@sha256:a3d8aaa63ed8681a604f1dea0aa03f100d5895b6a58ace528858a7b332415373 AS registry
# The static programs of Docker 27.5.1. download.docker.com publishes no checksums for them; the checksum of Docker's own image covers them.
FROM docker:27.5.1-dind@sha256:aa3df78ecf320f5fafdce71c659f1629e96e9de0968305fe1de670e0ca9176ce AS docker
# What the app of the bench stands on: the Alpine of the registry without the registry. Made here and not in the machine,
# so that nothing is fetched from outside again each time the machine is made: Docker Hub counts, and refuses after some.
FROM registry AS probe
RUN apk add --no-cache -q sqlite busybox-extras && rm /bin/registry

FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS debian

# The jq of ZimaOS is a 1.8.1 that was built without regular expressions: test, match, capture, scan, split with two words, splits,
# sub and gsub end with an error there. The one of Debian knows them, so what does not work on a server would work here.
FROM debian AS jq
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends ca-certificates curl gcc libc6-dev make >/dev/null
RUN curl -fsSL --retry 3 -o /jq.tar.gz https://github.com/jqlang/jq/releases/download/jq-1.8.1/jq-1.8.1.tar.gz && \
    echo "2be64e7129cecb11d5906290eba10af694fb9e3e7f9fc208a311dc33ca837eb0  /jq.tar.gz" | sha256sum -c --quiet && mkdir /jq && tar -C /jq --strip-components=1 -xzf /jq.tar.gz && \
    cd /jq && { ./configure --without-oniguruma --disable-docs --disable-shared --enable-static && make -j4; } >/dev/null 2>&1 && ./jq --version

FROM debian
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      busybox ca-certificates curl dnsutils iptables procps python3 rsync sqlite3 >/dev/null && rm -rf /var/lib/apt/lists/*
COPY --from=docker /usr/local/bin/docker /usr/local/bin/dockerd /usr/local/bin/docker-init /usr/local/bin/docker-proxy \
  /usr/local/bin/containerd /usr/local/bin/containerd-shim-runc-v2 /usr/local/bin/runc /usr/local/bin/
COPY --from=registry /bin/registry /usr/local/bin/registry
COPY --from=jq /jq/jq /usr/local/bin/jq
RUN set -eu; a="$(uname -m)"; case "$a" in \
      x86_64) sum=ed1917fb54db184192ea9d0717bcd59e3662ea79db48bff36d3475516c480a6b ;; \
      aarch64) sum=0c4591cf3b1ed039adcd803dbbeddf757375fc08c11245b0154135f838495a2f ;; \
    esac; \
    p=/usr/local/lib/docker/cli-plugins; mkdir -p "$p"; \
    curl -fsSL --retry 3 -o "$p/docker-compose" "https://github.com/docker/compose/releases/download/v2.32.4/docker-compose-linux-$a"; \
    echo "$sum  $p/docker-compose" | sha256sum -c --quiet; chmod 755 "$p/docker-compose"
# On ZimaOS these are of BusyBox, and /DATA is a disk of its own with a second name.
RUN for i in find sed awk cmp ionice; do ln -s /bin/busybox "/usr/local/bin/$i"; done; mkdir -p /DATA /etc/docker /etc/tidyhome /media /var/lib/casaos/apps && ln -s /DATA /media/ZimaOS-HD
# The programs that Debian has and ZimaOS 1.8.1 has not go to a folder of their own, where only the tests find them: see inside.sh.
COPY not-on-zimaos /bench/
RUN mkdir /bench/extra; for i in $(grep -v '^#' /bench/not-on-zimaos); do for d in /usr/bin /usr/sbin; do [ ! -e "$d/$i" ] || mv "$d/$i" /bench/extra/; done; done
# What ZimaOS gives the apps, for whoever starts one here by hand. The night service gets none of its own surroundings into an app.
RUN ln -sf ../usr/share/zoneinfo/Europe/London /etc/localtime && test -e /etc/localtime
ENV PUID=1000 PGID=1000 TZ=Europe/London AppID=probe
COPY daemon.json /etc/docker/daemon.json
COPY systemctl /usr/local/bin/systemctl
COPY boot.sh inside.sh moves.sh docker-compose.yml /bench/
COPY probe /bench/probe
COPY --from=probe / /bench/probe/root/
CMD ["bash", "/bench/boot.sh"]
