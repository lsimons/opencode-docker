#!/bin/sh
# Runs INSIDE a probe container. IPv6 focus: discovers on-link IPv6 neighbours
# (ff02::1 / ff02::2) and tries VM listener :18404 and sshd :22 on each, plus the
# network's ULA .1-style gateway given as $1.
r() { printf '%-52s | %s\n' "$1" "$2"; }
tcp() { out=$(nc -z -w 2 "$2" "$3" 2>&1); if [ $? -eq 0 ]; then r "$1" OPEN; else r "$1" "FAIL ($(echo "$out" | tail -1 | cut -c1-50))"; fi; }
get() { out=$(printf 'GET / HTTP/1.0\r\n\r\n' | nc -w 3 "$2" "$3" 2>&1 | tail -1); r "$1" "${out:-no response}"; }
r "disable_ipv6(eth0)" "$(cat /proc/sys/net/ipv6/conf/eth0/disable_ipv6 2>/dev/null)"
r "ipv6 addr" "$(ip -6 -o addr show eth0 2>/dev/null | awk '{print $4}' | tr '\n' ' ')"
r "ipv6 routes" "$(ip -6 route 2>/dev/null | tr '\n' ';')"
MYLL=$(ip -6 -o addr show eth0 scope link 2>/dev/null | awk '{print $4}' | cut -d/ -f1)
ALL=$( { ping -6 -c2 -W2 ff02::1%eth0; ping -6 -c2 -W2 ff02::2%eth0; } 2>&1 | grep -oE 'from [0-9a-f:]+' | awk '{print $2}' | sed 's/:$//' | sort -u)
r "ff02::1/ff02::2 responders" "$(echo $ALL)"
for ll in $ALL; do
  [ "$ll" = "$MYLL" ] && continue
  get "get [$ll%eth0]:18404 (VM listener?)" "$ll%eth0" 18404
  tcp "tcp [$ll%eth0]:22 (VM sshd?)" "$ll%eth0" 22
done
if [ -n "$1" ]; then
  get "get [$1]:18404 (ULA gw)" "$1" 18404
  tcp "tcp [$1]:22 (ULA gw)" "$1" 22
fi
# Known VM bridge link-local of another network, given as $2 (cross-bridge test)
if [ -n "$2" ]; then tcp "tcp [$2%eth0]:22 (other bridge LL)" "$2%eth0" 22; fi
