#!/usr/bin/env bash
# X03: the write set of OpenCode 2.7, from `docker diff` of a writable-root container
# (fresh state, run + bash tool call + TUI start), then checked against the ro layout.
cd "$(dirname "$0")"
docker rm -f x03-writeset >/dev/null 2>&1
docker run --name x03-writeset --user 1000:1000 --init --cap-drop ALL --security-opt no-new-privileges:true \
  --entrypoint bash x03-opencode:2.7.0 -c '
cd /workspace
opencode --standalone run --auto "Use your bash tool to run exactly: echo hi ; then reply done" >/dev/null 2>&1
opencode run "reply ok" >/dev/null 2>&1
sleep 20 | TERM=xterm-256color timeout -s INT 8 script -qfc "opencode --standalone" /dev/null >/dev/null 2>&1
true' >/dev/null
docker diff x03-writeset | grep -E "^[AC]" | awk "{print \$2}" \
 | sed -E "s#(/snapshot|/shell|/pty|/opencode-pty)/.*#\1/...#; s#\.bun-1000-[^/]+#.bun-1000-*#; s#/0\.6\.1-[^/]+.*#/<ver>/...#" \
 | sort -u
docker rm x03-writeset >/dev/null
