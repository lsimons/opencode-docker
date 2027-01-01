#!/bin/sh
# Supplementary: does gateway_mode_ipv6=isolated remove the VM bridge's fe80::
# address? Tested on an --ipv6 internal net and on an IPv4-only internal net.
set -u
cd "$(dirname "$0")"
IMG=alpine@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e
HARD="--cap-drop=ALL --security-opt=no-new-privileges --user 65534:65534 --read-only"
ISO="-o com.docker.network.bridge.gateway_mode_ipv4=isolated -o com.docker.network.bridge.gateway_mode_ipv6=isolated"
cleanup() { docker rm -f x04-keep-a x04-keep-b >/dev/null 2>&1; docker network rm x04-iso6 x04-iso46 >/dev/null 2>&1; }
trap cleanup EXIT; cleanup
docker network create --internal --ipv6 $ISO x04-iso6 >/dev/null
docker network create --internal $ISO x04-iso46 2>&1 || true
docker run -d --name x04-keep-a --network x04-iso6 $HARD $IMG sleep 300 >/dev/null
docker run -d --name x04-keep-b --network x04-iso46 $HARD $IMG sleep 300 >/dev/null
sleep 5
for n in x04-iso6 x04-iso46; do
  B="br-$(docker network inspect -f '{{.Id}}' $n | cut -c1-12)"
  echo "== $n opts=$(docker network inspect -f '{{json .Options}}' $n) bridge $B"
  rdctl shell sh -c "ip -6 addr show $B; echo bridge disable_ipv6=\$(cat /proc/sys/net/ipv6/conf/$B/disable_ipv6)"
  docker run --rm $HARD --network "name=$n,driver-opt=com.docker.network.endpoint.sysctls=net.ipv6.conf.IFNAME.disable_ipv6=0" \
    -v "$PWD/probe6.sh:/probe6.sh:ro" $IMG sh -c 'sleep 3; sh /probe6.sh'
done
