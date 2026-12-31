# A machine in a container that looks to the night service like ZimaOS 1.8.1: a Docker of its own, of the same version,
# and a registry of its own. tests/update/bench.sh builds and starts it. Every image is named by its checksum.
FROM registry:2.8.3@sha256:a3d8aaa63ed8681a604f1dea0aa03f100d5895b6a58ace528858a7b332415373 AS registry
# The static programs of Docker 27.5.1. download.docker.com publishes no checksums for them; the checksum of Docker's own image covers them.
FROM docker:27.5.1-dind@sha256:aa3df78ecf320f5fafdce71c659f1629e96e9de0968305fe1de670e0ca9176ce AS docker
# What the app of the bench stands on: the Alpine of the registry without the registry. Made here and not in the machine,
# so that nothing is fetched from outside again each time the machine is made: Docker Hub counts, and refuses after some.
FROM registry AS probe
RUN apk add --no-cache -q sqlite busybox-extras && rm /bin/registry

FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      busybox ca-certificates curl dnsutils iptables jq procps python3 rsync sqlite3 >/dev/null && rm -rf /var/lib/apt/lists/*
COPY --from=docker /usr/local/bin/docker /usr/local/bin/dockerd /usr/local/bin/docker-init /usr/local/bin/docker-proxy \
  /usr/local/bin/containerd /usr/local/bin/containerd-shim-runc-v2 /usr/local/bin/runc /usr/local/bin/
COPY --from=registry /bin/registry /usr/local/bin/registry
RUN set -eu; a="$(uname -m)"; case "$a" in \
      x86_64) sum=ed1917fb54db184192ea9d0717bcd59e3662ea79db48bff36d3475516c480a6b ;; \
      aarch64) sum=0c4591cf3b1ed039adcd803dbbeddf757375fc08c11245b0154135f838495a2f ;; \
    esac; \
    p=/usr/local/lib/docker/cli-plugins; mkdir -p "$p"; \
    curl -fsSL --retry 3 -o "$p/docker-compose" "https://github.com/docker/compose/releases/download/v2.32.4/docker-compose-linux-$a"; \
    echo "$sum  $p/docker-compose" | sha256sum -c --quiet; chmod 755 "$p/docker-compose"
# On ZimaOS find is the one of BusyBox, sed and awk may be, and /DATA is a disk of its own with a second name.
RUN for i in find sed awk; do ln -s /bin/busybox "/usr/local/bin/$i"; done; mkdir -p /DATA /etc/docker /etc/tidyhome /media /var/lib/casaos/apps && ln -s /DATA /media/ZimaOS-HD
COPY daemon.json /etc/docker/daemon.json
COPY systemctl /usr/local/bin/systemctl
COPY boot.sh inside.sh moves.sh docker-compose.yml /bench/
COPY probe /bench/probe
COPY --from=probe / /bench/probe/root/
CMD ["bash", "/bench/boot.sh"]
