#!/bin/bash
# What the machine does when it is switched on: its registry, its Docker, and then nothing. PID 1 is the init of Docker (--init).
set -eu
# Limits of memory work in a container of a container only when the processes have left the root group of cgroup v2.
g=/sys/fs/cgroup
if [ -f "$g/cgroup.controllers" ]; then
  mkdir -p "$g/init"; on="$(cat "$g/cgroup.controllers")"
  for _ in {1..50}; do
    while read -r p; do echo "$p" >"$g/init/cgroup.procs" || :; done <"$g/cgroup.procs" 2>/dev/null
    { echo "+${on// / +}" >"$g/cgroup.subtree_control"; } 2>/dev/null && break   # in one write, or the kernel refuses
  done
fi
mount --make-rshared /
install -d -m 1777 /DATA/AppData
# As on ZimaOS: the images and what is mounted out of them lie below /DATA, where whoever walks or measures it meets them.
install -d -m 0710 /DATA/.docker /var/lib/docker; mount --bind /DATA/.docker /var/lib/docker
# In a subshell each: they belong to PID 1 then, and a test may stop and start them.
( busybox syslogd -n -O /var/log/messages & )   # what logger says
( REGISTRY_HTTP_ADDR=127.0.0.1:5000 REGISTRY_LOG_LEVEL=error REGISTRY_STORAGE_FILESYSTEM_ROOTDIRECTORY=/var/lib/registry \
  OTEL_TRACES_EXPORTER=none registry serve /dev/stdin >>/var/log/registry.log 2>&1 <<<'{ version: 0.1, storage: { filesystem: {} } }' & )
( dockerd >>/var/log/dockerd.log 2>&1 & )
exec sleep infinity
