#!/bin/sh
# Host-side driver for spike X04. Creates x04-* resources only, runs probe.sh in
# hardened containers on three networks, writes raw output to results/.
set -u
cd "$(dirname "$0")"
IMG=alpine@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e
HARD="--cap-drop=ALL --security-opt=no-new-privileges --user 65534:65534 --read-only"
OUT=results; mkdir -p "$OUT"
VM_ULA=$(rdctl shell ip -6 -o addr show vznat scope global | awk '{print $4}' | cut -d/ -f1 | head -1)
echo "VM ULA: $VM_ULA"

cleanup() {
  docker rm -f x04-vm-listener x04-peer-plain x04-peer-iso x04-peer-other >/dev/null 2>&1
  docker network rm x04-plain x04-iso x04-other x04-bridge >/dev/null 2>&1
  [ -n "${MACPID1:-}" ] && kill "$MACPID1" 2>/dev/null
  [ -n "${MACPID2:-}" ] && kill "$MACPID2" 2>/dev/null
}
trap cleanup EXIT
cleanup

# Networks
docker network create --internal x04-plain
docker network create --internal -o com.docker.network.bridge.gateway_mode_ipv4=isolated x04-iso
docker network create --internal x04-other
docker network create x04-bridge   # positive-control: normal bridge
# IPv6-enabled variants, to check link-local/ULA paths with IPv6 on the network
docker network create --internal --ipv6 x04-plain6 >/dev/null
docker network create --internal --ipv6 -o com.docker.network.bridge.gateway_mode_ipv4=isolated -o com.docker.network.bridge.gateway_mode_ipv6=isolated x04-iso6 >/dev/null
trap 'cleanup; docker network rm x04-plain6 x04-iso6 >/dev/null 2>&1' EXIT

for n in x04-plain x04-iso x04-other x04-bridge x04-plain6 x04-iso6; do
  docker network inspect "$n" --format "$n internal={{.Internal}} ipv6={{.EnableIPv6}} opts={{json .Options}} ipam={{json .IPAM.Config}}"
done > "$OUT/networks.txt"

# Listeners use a busybox nc loop: alpine has no httpd, and caddy's file caps
# are refused under no-new-privileges.
# VM listener: host-network container = listens in the VM's own netns on all addrs
docker run -d --name x04-vm-listener --network host $HARD --tmpfs /tmp $IMG \
  sh -c 'while true; do printf "HTTP/1.0 200 OK\r\n\r\nx04-vm-listener\n" | nc -l -p 18404 >/dev/null; done'

# Mac listeners: loopback (what 192.168.5.2 / host.*.internal usually map to) and bridge100
mkdir -p /tmp/x04-mac && echo x04-mac-listener > /tmp/x04-mac/index.html
python3 -m http.server 18405 --bind 127.0.0.1 --directory /tmp/x04-mac >/dev/null 2>&1 & MACPID1=$!
python3 -m http.server 18406 --bind 192.168.64.1 --directory /tmp/x04-mac >/dev/null 2>&1 & MACPID2=$!
sleep 2

# Peers (httpd on 8080)
PEERCMD='while true; do printf "HTTP/1.0 200 OK\r\n\r\nx04-peer\n" | nc -l -p 8080 >/dev/null; done'
for p in plain iso other; do
  net=x04-$p
  docker run -d --name x04-peer-$p --network $net --cap-drop=ALL --security-opt=no-new-privileges --user 65534:65534 --read-only --tmpfs /tmp $IMG sh -c "$PEERCMD" >/dev/null
done
sleep 1
ip_of() { docker inspect -f "{{(index .NetworkSettings.Networks \"$2\").IPAddress}}" "$1"; }
P_PLAIN=$(ip_of x04-peer-plain x04-plain); P_ISO=$(ip_of x04-peer-iso x04-iso); P_OTHER=$(ip_of x04-peer-other x04-other)
echo "peers: plain=$P_PLAIN iso=$P_ISO other=$P_OTHER" | tee "$OUT/peers.txt"

probe() { # probe <label> <network> <peer-ip> [extra run args]
  label=$1; net=$2; peer=$3; shift 3
  echo "== $label (network $net) ==" | tee "$OUT/$label.txt"
  docker run --rm --network "$net" $HARD --tmpfs /tmp "$@" -v "$PWD/probe.sh:/probe.sh:ro" $IMG sh /probe.sh "$VM_ULA" "$peer" 2>&1 | tee -a "$OUT/$label.txt"
}

probe bridge    x04-bridge ""          # positive control: everything that exists should answer
probe plain     x04-plain  "$P_PLAIN"
probe iso       x04-iso    "$P_ISO"
probe plain-to-other x04-plain "$P_OTHER"
probe iso-to-other   x04-iso   "$P_OTHER"
probe plain6    x04-plain6 ""
probe iso6      x04-iso6   ""
# host-gateway mapping added explicitly (what compose 'extra_hosts: host-gateway' does)
probe iso-hostgw x04-iso "" --add-host=host.docker.internal:host-gateway

# VM-side view: iptables/nft rules docker installed for these networks
rdctl shell sudo sh -c 'iptables-save 2>/dev/null; echo ---; ip6tables-save 2>/dev/null; echo ---; ip -br addr; ip route' > "$OUT/vm-netfilter.txt" 2>&1
