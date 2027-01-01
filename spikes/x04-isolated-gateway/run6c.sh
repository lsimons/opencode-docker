#!/bin/sh
# Supplementary: why is the VM bridge fe80:: unreachable on IPv4-only internal nets?
set -u
cd "$(dirname "$0")"
IMG=alpine@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e
HARD="--cap-drop=ALL --security-opt=no-new-privileges --user 65534:65534 --read-only"
cleanup() { docker rm -f x04-keep-plain >/dev/null 2>&1; docker network rm x04-plain >/dev/null 2>&1; }
trap cleanup EXIT; cleanup
docker network create --internal x04-plain >/dev/null
docker run -d --name x04-keep-plain --network x04-plain $HARD $IMG sleep 300 >/dev/null; sleep 4
B="br-$(docker network inspect -f '{{.Id}}' x04-plain | cut -c1-12)"
rdctl shell sh -c "ip -6 addr show $B; echo disable_ipv6=\$(cat /proc/sys/net/ipv6/conf/$B/disable_ipv6); sudo ip6tables -S | grep -E '$B|DROP' ; sudo ip6tables -t raw -S; sudo nft list ruleset 2>/dev/null | grep -c . "
LL=$(rdctl shell ip -6 -o addr show "$B" scope link | awk '{print $4}' | cut -d/ -f1)
docker run --rm $HARD --network "name=x04-plain,driver-opt=com.docker.network.endpoint.sysctls=net.ipv6.conf.IFNAME.disable_ipv6=0" $IMG \
  sh -c "sleep 3; ip -6 addr; ping -6 -c2 -W2 $LL%eth0; nc -v -z -w2 $LL%eth0 22; ip -6 neigh"
