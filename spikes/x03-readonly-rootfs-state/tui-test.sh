#!/usr/bin/env bash
# X03: start the TUI under a pty (script) with read-only root; capture writes + errors.
cd "$(dirname "$0")"
docker compose run --rm -T --entrypoint bash ro -c '
cd /workspace
touch /tmp/.mark; sleep 1
sleep 20 | TERM=xterm-256color timeout -s INT 12 script -qfc "stty rows 40 cols 120; opencode --standalone" /tmp/tui.out >/dev/null 2>&1
echo "tui exit=$? (124 = killed by timeout, i.e. it kept running)"
echo "tui bytes=$(wc -c </tmp/tui.out)"
sed -E "s/\x1b\[[0-9;?]*[A-Za-z]//g; s/\x1b\][^\x07]*\x07//g" /tmp/tui.out | tr -s " " | grep -aoE "[A-Za-z][A-Za-z .:/-]{3,}" | sort -u | head -30; echo "-- mem:"; cat /sys/fs/cgroup/memory.peak 2>/dev/null; cat /sys/fs/cgroup/memory.events 2>/dev/null | grep oom
echo "-- files written during TUI run:"
find / -xdev -newer /tmp/.mark \( -type f -o -type s \) 2>/dev/null | grep -v ^/proc
find /tmp /home/agent /workspace -newer /tmp/.mark \( -type f -o -type s \) 2>/dev/null | grep -vE "/snapshot/|/\.git/" | sort
echo "-- EROFS/EACCES/ERROR in log:"
grep -hE "EROFS|read-only|EACCES|level=ERROR" /home/agent/.local/share/opencode/log/*.log | grep -F "$(date -u +%Y-%m-%dT%H)" | cut -c1-220 | sort -u | tail
' 2>&1 | grep -v " Container "
