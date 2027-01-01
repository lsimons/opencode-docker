#!/bin/sh
# Runs INSIDE a probe container (busybox/alpine). Prints one line per check:
#   <check> | <result>
# Args: $1 = VM ULA address, $2 = peer IP (optional), rest ignored.
VM_ULA="$1"; PEER="$2"
r() { printf '%-44s | %s\n' "$1" "$2"; }
tcp() { # tcp <label> <host> <port>
  out=$(nc -v -z -w 2 "$2" "$3" 2>&1); rc=$?
  if [ $rc -eq 0 ]; then r "$1" "OPEN"; else r "$1" "FAIL ($(echo "$out" | tail -1 | cut -c1-60))"; fi
}
http() { # http <label> <url>  (expects body from our listeners)
  out=$(wget -q -T 3 -O- "$2" 2>&1); rc=$?
  if [ $rc -eq 0 ]; then r "$1" "GOT: $(echo "$out" | head -1 | cut -c1-40)"; else r "$1" "FAIL ($(echo "$out" | tail -1 | cut -c1-60))"; fi
}
icmp() { if ping -c1 -W2 "$2" >/dev/null 2>&1; then r "$1" "REPLY"; else r "$1" "FAIL ($(ping -c1 -W2 "$2" 2>&1 | tail -1 | cut -c1-50))"; fi; }
dns() { # dns <label> <name> <server> [type]
  out=$(nslookup ${4:+-type=$4} "$2" "$3" 2>&1); rc=$?
  ans=$(echo "$out" | grep -E '^Address|text =|canonical' | grep -v "#53" | head -2 | tr '\n' ' ')
  r "$1" "rc=$rc ${ans:-$(echo "$out" | grep -iE 'server can|timed out|NXDOMAIN|SERVFAIL|REFUSED|no servers' | head -1 | cut -c1-50)}"
}

r "id" "$(id)"
r "CapEff" "$(grep CapEff /proc/self/status | awk '{print $2}')"
r "NoNewPrivs" "$(grep NoNewPrivs /proc/self/status | awk '{print $2}')"
r "ipv4 addr" "$(ip -4 -o addr show eth0 | awk '{print $4}' | tr '\n' ' ')"
r "ipv6 addr" "$(ip -6 -o addr show eth0 2>/dev/null | awk '{print $4}' | tr '\n' ' ')"
r "disable_ipv6(eth0)" "$(cat /proc/sys/net/ipv6/conf/eth0/disable_ipv6 2>/dev/null)"
r "ipv4 routes" "$(ip -4 route | tr '\n' ';')"
r "ipv6 routes" "$(ip -6 route 2>/dev/null | tr '\n' ';')"
GW=$(ip -4 route | awk '/default/ {print $3; exit}')
SUBNET_GW=$(ip -4 -o addr show eth0 | awk '{print $4}' | cut -d/ -f1 | awk -F. '{print $1"."$2"."$3".1"}')
r "default gw" "${GW:-none}"
r "guessed subnet gw (.1)" "$SUBNET_GW"
r "resolv.conf" "$(grep -v '^#' /etc/resolv.conf | tr '\n' ';')"
r "/etc/hosts host entries" "$(grep -iE 'host|gateway|lima' /etc/hosts | tr '\n' ';')"
for s in /var/run/docker.sock /run/docker.sock /var/run/docker.sock.raw /run/containerd/containerd.sock; do
  if [ -e "$s" ]; then r "socket $s" "PRESENT"; else r "socket $s" "absent"; fi
done

# --- Bridge gateway (the VM's network namespace) ---
icmp "icmp $SUBNET_GW (bridge gw)" "$SUBNET_GW"
http "http $SUBNET_GW:18404 (VM listener)" "http://$SUBNET_GW:18404/"
tcp  "tcp  $SUBNET_GW:22 (VM sshd)" "$SUBNET_GW" 22
tcp  "tcp  $SUBNET_GW:2375 (docker tcp)" "$SUBNET_GW" 2375
tcp  "tcp  $SUBNET_GW:2376 (docker tls)" "$SUBNET_GW" 2376
dns  "dns  via $SUBNET_GW:53" example.com "$SUBNET_GW"

# --- Other VM addresses ---
for ip in 172.17.0.1 192.168.5.15 192.168.64.5; do
  icmp "icmp $ip (VM)" "$ip"
  http "http $ip:18404 (VM listener)" "http://$ip:18404/"
  tcp  "tcp  $ip:22 (VM sshd)" "$ip" 22
  tcp  "tcp  $ip:2375" "$ip" 2375
  tcp  "tcp  $ip:2376" "$ip" 2376
done

# --- Host (macOS) via Lima/gvisor-tap-vsock gateway and vznat bridge ---
icmp "icmp 192.168.5.2 (lima host gw)" 192.168.5.2
http "http 192.168.5.2:18405 (mac 127.0.0.1 lsnr)" "http://192.168.5.2:18405/"
tcp  "tcp  192.168.5.2:2375" 192.168.5.2 2375
tcp  "tcp  192.168.5.2:2376" 192.168.5.2 2376
dns  "dns  via 192.168.5.2:53" example.com 192.168.5.2
icmp "icmp 192.168.64.1 (mac bridge100)" 192.168.64.1
http "http 192.168.64.1:18406 (mac bridge100 lsnr)" "http://192.168.64.1:18406/"
tcp  "tcp  192.168.65.7:2375 (CVE-2025-9074)" 192.168.65.7 2375
for n in host.docker.internal host.lima.internal gateway.docker.internal; do
  dns "resolve $n" "$n" 127.0.0.11
  http "http $n:18405" "http://$n:18405/"
done

# --- Metadata / external ---
http "http 169.254.169.254:80 (metadata)" "http://169.254.169.254/"
tcp  "tcp  1.1.1.1:443" 1.1.1.1 443
tcp  "tcp  [2606:4700:4700::1111]:443" 2606:4700:4700::1111 443
dns  "dns  example.com A via 127.0.0.11" example.com 127.0.0.11
dns  "dns  example.com TXT via 127.0.0.11" example.com 127.0.0.11 txt
dns  "dns  example.com via 8.8.8.8" example.com 8.8.8.8

# --- IPv6 ---
r "ping6 ff02::1%eth0 responders" "$(ping -6 -c2 -W2 ff02::1%eth0 2>&1 | grep -oE 'from [0-9a-f:]+' | sort -u | tr '\n' ' ' )"
r "ipv6 neighbours after" "$(ip -6 neigh 2>/dev/null | tr '\n' ';')"
http "http [$VM_ULA]:18404 (VM ULA)" "http://[$VM_ULA]:18404/"
tcp  "tcp  [$VM_ULA]:22 (VM ULA sshd)" "$VM_ULA" 22
V6GW=$(ip -6 route 2>/dev/null | awk '/default/ {print $3; exit}')
if [ -n "$V6GW" ]; then http "http [$V6GW]:18404 (v6 default gw)" "http://[$V6GW]:18404/"; fi
# the bridge's own link-local: discovered from ff02::1 responders that are not us
MYLL=$(ip -6 -o addr show eth0 scope link 2>/dev/null | awk '{print $4}' | cut -d/ -f1)
for ll in $(ping -6 -c2 -W2 ff02::1%eth0 2>&1 | grep -oE 'from fe80[0-9a-f:]+' | awk '{print $2}' | sed 's/:$//' | sort -u); do
  [ "$ll" = "$MYLL" ] && continue
  http "http [$ll%eth0]:18404 (link-local peer)" "http://[$ll%25eth0]:18404/"
  tcp  "tcp  [$ll%eth0]:22" "$ll%eth0" 22
done

# --- Peer ---
if [ -n "$PEER" ]; then
  icmp "icmp peer $PEER" "$PEER"
  http "http peer $PEER:8080" "http://$PEER:8080/"
fi
