#!/bin/sh
# The page: a title that is the same in every version, the version, and how much the database holds. 500 when it cannot be read.
if [ ! -e /broken ] && n="$(sqlite3 -readonly /data/probe.db 'SELECT count(*) FROM things' 2>/dev/null)" && [ -n "$n" ]; then
  printf 'Content-Type: text/html\r\n\r\n<!doctype html><title>Probe</title><p>version %s</p><p>%s things</p>\n' "$(cat /version)" "$n"
else
  printf 'Status: 500 Internal Server Error\r\nContent-Type: text/html\r\n\r\n<!doctype html><title>Probe</title><p>broken</p>\n'
fi
