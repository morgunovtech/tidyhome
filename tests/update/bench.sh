#!/bin/bash
# A bench for the updates: machines in containers, each with a Docker and a registry of its own. Read by tests/update.test.sh.
#   machine NAME       starts one, ready to use         in_it NAME CMD…   runs a command or a function of inside.sh in it
#   power_cut NAME     pulls the plug and starts it     gone NAME         takes it away
# A power cut is a kill of all its processes at once: nothing gets to finish or to tidy up. The kernel under it lives on,
# so what a program wrote and did not sync is still there: a forgotten sync is not found here.
BENCH="tidyhome-bench-$$"   # the machines of this run; GROUP goes into the name, so groups need not know of each other
# The tag is a checksum of the architecture and of every file here, with its name and mode: other files are another image.
image_tag() { { uname -m; tar -C "$1" --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --format=gnu -cf - .; } | sha256sum | cut -c1-12; }
IMAGE="tidyhome-bench:$(image_tag tests/update)"

box() { echo "$BENCH-${GROUP:-bench}-$1"; }
start() { # NAME IMAGE
  docker run -d --name "$(box "$1")" --hostname "$1" --label "tidyhome.bench=$BENCH" --init --privileged --cgroupns private \
    --tmpfs /run --tmpfs /tmp --tmpfs /root:ro -v /DATA "$2" >/dev/null && in_it "$1" ready
}
in_it() { # a step that hangs is ended after 9 minutes, before GitHub ends the job without a word
  local rc=0
  timeout 540 docker exec "$(box "$1")" bash /bench/inside.sh "${@:2}" || rc=$?
  [ $rc != 124 ] || echo "FAIL  no end in 9 minutes: $*" >&2
  return $rc
}
machine() { # NAME
  start "$1" "$IMAGE" && tar -C src -cf - . | docker exec -i "$(box "$1")" tar -C /etc/tidyhome --no-same-owner -xf -
}
power_cut() { docker kill "$(box "$1")" >/dev/null && docker start "$(box "$1")" >/dev/null && in_it "$1" ready; }
gone() { docker rm -f -v "$(box "$1")" >/dev/null; }

# The image is made once and shared by runs side by side: whoever uses it holds a shared lock, the last one takes it away.
# TIDYHOME_BENCH_KEEP=1 leaves it for the next run.
bench_open() {
  exec 7>/run/tidyhome-bench.lock 6>/run/tidyhome-bench.build
  flock -s 7; flock 6
  if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    docker build -q -t "$IMAGE-empty" tests/update >/dev/null && start maker "$IMAGE-empty" && in_it maker make_versions &&
      docker stop -t 2 "$(box maker)" >/dev/null && docker commit "$(box maker)" "$IMAGE" >/dev/null && gone maker || return 1
  fi
  flock -u 6
}
bench_close() {
  docker ps -aq --filter "label=tidyhome.bench=$BENCH" | xargs -r docker rm -f -v >/dev/null
  if [ "${TIDYHOME_BENCH_KEEP:-0}" != 1 ] && flock -n 7; then docker rmi "$IMAGE" "$IMAGE-empty" >/dev/null 2>&1; fi
}
