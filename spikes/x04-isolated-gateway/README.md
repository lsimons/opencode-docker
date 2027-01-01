# 2027-01-01 Spike: X04 isolated gateway on Rancher Desktop

Throwaway probes for spike X04-isolated-gateway (issue #4). Is Docker 28+
`com.docker.network.bridge.gateway_mode_ipv4=isolated` available on
Rancher Desktop, and can the agent container reach the host or VM some
other way?

## Hypothesis

On Rancher Desktop 1.25 (moby 29.9.2), an `--internal` network with
`gateway_mode_ipv4=isolated` is accepted and honoured. From a hardened
container on it, none of these is reachable: the bridge gateway, the
VM's other addresses, the macOS host (`192.168.5.2`,
`host.docker.internal`, `host.lima.internal`, `192.168.64.1`), Docker
TCP ports, metadata, IPv6 link-local or ULA, or external DNS. A plain
`--internal` network still exposes the bridge gateway, meaning the VM.

## Problem statement

The M1 network conformance cases ("no host or metadata access") and the
host-isolation claim depend on this. If the host or VM is reachable, the
design needs another control first.

## Validation plan

- Positive control: probe from a normal bridge network. Every listener
  that exists must answer there. A VM listener (host-network container
  on :18404), VM sshd (:22), and a macOS listener on 127.0.0.1:18405
  (reached through `192.168.5.2`) and on bridge100 `192.168.64.1:18406`.
- Run the same probe on `--internal` (plain), `--internal` + isolated,
  both again with `--ipv6`, and isolated plus
  `--add-host=host.docker.internal:host-gateway`.
- Peer checks: a second container on the same network (expected to be
  reachable) and a container on a different internal network (expected
  not to be).
- All probe containers run `--cap-drop=ALL`, `no-new-privileges`, uid
  65534, with a read-only rootfs.

## References

- docs/strategy.md (section "Three facts", M0 item 4, M1 conformance)
- docs/research/R02-enforcement-and-verification.md (TL;DR item 1 and
  the conformance list)

## Implementation

- `run.sh`: the host-side driver. It creates `x04-*` networks and
  containers plus two macOS `python3 -m http.server` listeners, runs
  `probe.sh` in each case, dumps the VM's iptables, and cleans up.
- `probe.sh`: runs inside the probe container. It uses busybox `nc`,
  `wget`, `ping` and `nslookup`, and prints one `check | result` line
  per probe.
- Supplementary IPv6 and port runs, added after the first results:
  `probe6.sh` (the IPv6 neighbour, link-local and ULA probe), `run6.sh`
  (`--ipv6` networks), `run6b.sh`, `run6c.sh` and `run6d.sh` (the VM
  bridge's `fe80::` on IPv4-only networks with endpoint IPv6 switched
  on), `run6e.sh` (`gateway_mode_ipv6=isolated`), and
  `run-published.sh` (a `-p` published port from another container).
- `results/`: the raw output. The host DNS search domain is redacted. There is one file per case, plus
  `networks.txt`, `peers.txt`, `vm-netfilter.txt` and `versions.txt`.

### How to run

Needs Rancher Desktop with `rdctl` on PATH, plus `python3` on the Mac:
`./run.sh`, then the supplementary `./run6.sh`, `./run6b.sh`, `./run6c.sh`,
`./run6d.sh`, `./run6e.sh` and `./run-published.sh`. The output goes to
`results/`.

## Validation result

The versions are in `results/versions.txt`: Rancher Desktop 1.25.0,
moby 29.9.2, containerd v2.3.7, runc 1.4.3, VM kernel 6.18.60-0-virt
(Alpine 3.24), firewall backend iptables.

- **The option is supported.** `gateway_mode_ipv4=isolated` is
  accepted on `--internal` networks and refused on non-internal ones
  ("can only be used for an internal network"). In isolated mode the
  VM bridge has no IPv4 address, and IPAM hands `.1` to the first
  container.
- **Positive control (normal bridge).** These all answered: the VM
  listener and sshd on every VM address (bridge gateway, 172.17.0.1,
  192.168.5.15, 192.168.64.5), and the macOS 127.0.0.1 listener through
  192.168.5.2, `host.docker.internal` and `host.lima.internal`. External
  DNS and 1.1.1.1:443 also worked. The bridge100 listener
  (192.168.64.1) and 169.254.169.254 did not answer even here, and
  nothing listens on 2375/2376 anywhere.
- **Plain `--internal`.** There is no default route. Every off-subnet
  address gives "Network unreachable", including 192.168.5.2, the other
  VM IPs, 192.168.64.1, 192.168.65.7 and 169.254.169.254.
  `host.*.internal` do not resolve, and external DNS via 127.0.0.11
  gives SERVFAIL. **But the bridge gateway 172.19.0.1 is the VM: the
  VM listener answered and VM sshd:22 was open.** Anything bound to
  0.0.0.0 in the VM is reachable. A port published by another container
  (`-p 18407`) timed out rather than connecting (see
  `published-port.txt`). That is a side effect of the DNAT path, not a
  control.
- **`--internal` + isolated.** The same as plain, except the gateway
  is gone. The `.1` address is now a peer container, and the VM
  listener, sshd and published port get "Connection refused" from that
  container, not the VM.
  `--add-host=host.docker.internal:host-gateway` maps it to 172.17.0.1,
  which is unreachable.
- **Peers.** The same network is reachable (ICMP and HTTP). A
  different internal network is "Network unreachable" from both plain
  and isolated.
- **IPv6.** By default the container has `disable_ipv6=1` and no v6
  address, so nothing is reachable. The agent cannot change that: with
  no caps `/proc/sys` is read-only. If IPv6 is switched on, though,
  the VM is reachable:
  - on an `--ipv6` internal network with only the v4 gateway isolated,
    the ULA gateway `fd..::1` and the bridge `fe80::` both reach the VM
    listener and sshd;
  - on an IPv4-only network, isolated or not, with the endpoint sysctl
    `disable_ipv6=0`, the VM bridge still has `fe80::` and sshd:22 is
    open over link-local;
  - with `gateway_mode_ipv6=isolated` on an `--ipv6` network, the
    bridge gets `disable_ipv6=1` and the VM is unreachable;
  - `gateway_mode_ipv6=isolated` on an IPv4-only network does not
    remove the bridge `fe80::`, and sshd stays reachable if the endpoint
    enables IPv6.
- **Docker socket.** It is absent from the container, and no TCP 2375
  or 2376 listens on any gateway or VM address. VM listeners are sshd:22
  only (`ss -ltnup` in `versions.txt`).
- **Timing artefact.** The first link-local probes in `run6b.sh`
  failed because the bridge `fe80::` was still `tentative` (DAD).
  `run6c.sh` and `run6d.sh` wait, and then it answers.

## Lessons learned

- The hypothesis is confirmed, with conditions. Isolated gateway mode
  works on Rancher Desktop 1.25 / moby 29.9.2. With it, and IPv6 left
  at Docker's default (off in the container), the hardened agent
  reaches nothing outside its own network. Neither the VM nor the
  macOS host is reachable, nor are metadata, external DNS or other
  networks.
- Plain `--internal` is not host-isolated. The bridge gateway is the
  VM, and every 0.0.0.0 listener there (sshd today) is reachable. The
  earlier claim in strategy/R02 that "the Lima host gateway is
  unreachable" is true only for 192.168.5.2. The VM itself was never
  tested.
- IPv6 is the other path. The launcher must never enable IPv6 on the
  agent endpoint or network. If it ever does, it needs
  `gateway_mode_ipv6=isolated` on an `--ipv6` network. The conformance
  suite should check `disable_ipv6=1`, or no non-peer IPv6 neighbour.
- In isolated mode `.1` is a container, not the gateway. Conformance
  cases must not assume `.1` is the VM, and the compose file must not
  rely on it.
- `host-gateway` in `extra_hosts` resolves to 172.17.0.1, which is
  unreachable from an internal network. It is harmless, but the
  launcher should not add it.
- Caveats: this is one engine and one machine. Not tested: nftables
  firewall backend, Kubernetes enabled (port 6443 on the VM), VZ vs
  QEMU differences, Docker Desktop. 169.254.169.254 has no listener on
  this setup even from a normal bridge, so it has no positive control.
  192.168.64.1 (bridge100) did not answer from a normal bridge either,
  likely the macOS firewall or vmnet, so that negative has no positive
  control.
