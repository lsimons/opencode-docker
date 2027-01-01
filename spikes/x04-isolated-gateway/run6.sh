#!/bin/sh
# Supplementary IPv6 run for X04 (link-local / ULA paths to the VM).
set -u
cd "$(dirname "$0")"
IMG=alpine@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e
HARD="--cap-drop=ALL --security-opt=no-new-privileges --user 65534:65534 --read-only"
OUT=results; mkdir -p "$OUT"
cleanup() { docker rm -f x04-vm-listener >/dev/null 2>&1; docker network rm x04-plain6 x04-iso6 x04-iso x04-plain >/dev/null 2>&1; }
trap cleanup EXIT; cleanup
docker network create --internal x04-plain >/dev/null
docker network create --internal -o com.docker.network.bridge.gateway_mode_ipv4=isolated x04-iso >/dev/null
docker network create --internal --ipv6 x04-plain6 >/dev/null
docker network create --internal --ipv6 -o com.docker.network.bridge.gateway_mode_ipv4=isolated -o com.docker.network.bridge.gateway_mode_ipv6=isolated x04-iso6 >/dev/null
docker run -d --name x04-vm-listener --network host $HARD $IMG \
  sh -c 'while true; do printf "HTTP/1.0 200 OK\r\n\r\nx04-vm-listener\n" | nc -l -p 18404 >/dev/null; done' >/dev/null
sleep 2
br() { echo "br-$(docker network inspect -f '{{.Id}}' "$1" | cut -c1-12)"; }
gw6() { docker network inspect -f '{{range .IPAM.Config}}{{.Gateway}} {{end}}' "$1" | tr ' ' '\n' | grep : ; }
ISO_LL=$(rdctl shell ip -6 -o addr show "$(br x04-iso)" scope link | awk '{print $4}' | cut -d/ -f1)
{ for n in x04-plain x04-iso x04-plain6 x04-iso6; do echo "$n $(br $n): $(rdctl shell ip -br addr show "$(br $n)")"; done; } | tee "$OUT/v6-bridges.txt"
p() { label=$1; net=$2; shift 2
  echo "== $label ==" | tee "$OUT/v6-$label.txt"
  docker run --rm --network "$net" $HARD "$@" -v "$PWD/probe6.sh:/probe6.sh:ro" $IMG sh /probe6.sh "$(gw6 $net)" "$ISO_LL" 2>&1 | tee -a "$OUT/v6-$label.txt"; }
p plain6 x04-plain6
p iso6 x04-iso6
# What if IPv6 is switched on in the container on an IPv4-only network? (launcher-controlled sysctl)
p plain-sysctl6 x04-plain --sysctl net.ipv6.conf.all.disable_ipv6=0 --sysctl net.ipv6.conf.eth0.disable_ipv6=0
p iso-sysctl6 x04-iso --sysctl net.ipv6.conf.all.disable_ipv6=0 --sysctl net.ipv6.conf.eth0.disable_ipv6=0
# Can the agent (no caps) switch IPv6 on itself? /proc/sys is read-only without caps.
docker run --rm --network x04-iso $HARD $IMG sh -c 'echo 0 > /proc/sys/net/ipv6/conf/eth0/disable_ipv6 2>&1; echo "self-enable ipv6 rc=$? now=$(cat /proc/sys/net/ipv6/conf/eth0/disable_ipv6)"' 2>&1 | tee "$OUT/v6-self-enable.txt"
