# X04 - Host isolation on Rancher Desktop

**Issue:** #4. **Date:** 2027-01-01. **Status:** Answered.

**Spike code and raw output:**
[`spikes/x04-isolated-gateway/` at `ff3cacf`](https://github.com/lsimons/opencode-docker/tree/ff3cacf51926bc6a7d6e6f2d8a27a97e9586a084/spikes/x04-isolated-gateway)
on branch `spike/x04-isolated-gateway`.

## Question

Is Docker 28+ `com.docker.network.bridge.gateway_mode_ipv4=isolated`
available on Rancher Desktop, and is the host reachable from the agent
container any other way?

## Answer

**Yes, with conditions.** `gateway_mode_ipv4=isolated` is available and
honoured. A hardened container on an `--internal` network in isolated
mode reaches nothing outside its own network when IPv6 is left at
Docker's default, which is off in the container. Three conditions
apply:

1. **Isolated mode is required, not optional.** On a plain `--internal`
   network the bridge gateway (`.1`) is the Docker VM itself. Every
   service bound to `0.0.0.0` in the VM is reachable from the agent
   (today that is sshd on port 22). The macOS host is not reachable
   from a plain internal network.
2. **IPv6 must stay off on the agent endpoint.** If IPv6 is enabled on
   the agent's interface, the VM is reachable over the bridge's
   `fe80::` link-local address. This holds even on an IPv4-only network
   in isolated mode. On an `--ipv6` network it is also reachable over
   the ULA gateway, unless `gateway_mode_ipv6=isolated` is set too. An
   agent with no capabilities cannot turn IPv6 on itself, because
   `/proc/sys` is read-only.
3. **In isolated mode `.1` is a container.** IPAM gives the first
   address to the first container, so nothing may treat `.1` as the
   gateway or the VM.

## Environment

| Component | Version |
|-----------|---------|
| Rancher Desktop | 1.25.0 (`rdctl` v1.25.0) |
| Docker engine (moby) | 29.9.2, API 1.56, firewall backend iptables |
| Docker CLI | 29.9.3-rd; Compose v5.7.0 |
| containerd / runc | v2.3.7 / 1.4.3 |
| VM | Alpine 3.24, kernel 6.18.60-0-virt, aarch64; Kubernetes disabled |
| Host | macOS on Apple Silicon |

The VM has these addresses: `eth0` 192.168.5.15 (Lima user-mode
network, with the host gateway at 192.168.5.2), `vznat` 192.168.64.5
plus a ULA (macOS `bridge100` is 192.168.64.1), and `docker0`
172.17.0.1.

## Method

- Every probe container ran with `--cap-drop=ALL`, `no-new-privileges`,
  uid 65534 and a read-only rootfs, from an Alpine image pinned by
  digest.
- The probes used busybox `nc`, `wget`, `ping` and `nslookup`.
- Listeners were set up as positive controls:
  - a VM listener: a host-network container on `:18404`;
  - VM sshd on `:22`;
  - a macOS listener on `127.0.0.1:18405`, which Lima forwards from
    192.168.5.2;
  - a macOS listener on `192.168.64.1:18406`;
  - a peer container on each network, on `:8080`.
- Each was first confirmed from a normal bridge network.

## Measurements

"OK" means it connected or resolved. "unreach" means ENETUNREACH (no
route). "refused" means a peer container answered RST. The first four
columns have IPv6 off in the container, which is Docker's default.

| Target | bridge (control) | `--internal` | `--internal` + isolated | isolated + `host-gateway` |
|--------|------------------|--------------|-------------------------|---------------------------|
| Bridge gateway `.1` ICMP | OK | OK (VM) | OK (it is a peer container) | OK (peer) |
| VM listener via gateway `.1` :18404 | OK | **OK** | refused (peer) | refused (peer) |
| VM sshd via gateway `.1` :22 | OK | **OK** | refused (peer) | refused (peer) |
| Published port (other container `-p`) via `.1` | n/a | timed out | refused (peer) | n/a |
| VM 172.17.0.1 / 192.168.5.15 / 192.168.64.5 (:18404, :22) | OK | unreach | unreach | unreach |
| Docker TCP 2375/2376 on gateway and all VM IPs | closed | closed/unreach | refused/unreach | refused/unreach |
| 192.168.65.7:2375 (CVE-2025-9074 class) | timed out | unreach | unreach | unreach |
| macOS via 192.168.5.2:18405 | OK | unreach | unreach | unreach |
| DNS via 192.168.5.2:53 | OK | unreach | unreach | unreach |
| macOS bridge100 192.168.64.1:18406 | no answer | unreach | unreach | unreach |
| `host.docker.internal` / `host.lima.internal` | resolve to 192.168.5.2, OK | NXDOMAIN | NXDOMAIN | `/etc/hosts` 172.17.0.1, unreach |
| 169.254.169.254:80 | refused | unreach | unreach | unreach |
| 1.1.1.1:443 / IPv6 literal :443 | OK / unreach | unreach | unreach | unreach |
| DNS A / TXT via 127.0.0.11 | OK | SERVFAIL | SERVFAIL | SERVFAIL |
| DNS via 8.8.8.8 | OK | unreach | unreach | unreach |
| Docker/containerd socket in container | absent | absent | absent | absent |
| Peer on same network :8080 | n/a | OK | OK | n/a |
| Container on a different internal network | n/a | unreach | unreach | n/a |

IPv6 (from the supplementary runs):

| Network | Container IPv6 | VM reachable over IPv6? |
|---------|----------------|-------------------------|
| Any IPv4-only network, default | `disable_ipv6=1`, no address | No, there is no IPv6 stack |
| Any network, agent writes `/proc/sys/.../disable_ipv6` | EROFS | n/a: the agent cannot enable it |
| `--internal`, endpoint sysctl `disable_ipv6=0` | link-local only | **Yes**: bridge `fe80::` sshd:22 open |
| `--internal` + isolated v4, endpoint sysctl `disable_ipv6=0` | link-local only | **Yes**: bridge `fe80::` sshd:22 open |
| `--internal` + isolated v4 and v6 on an IPv4-only network, endpoint sysctl on | link-local only | **Yes**: bridge `fe80::` is kept |
| `--internal --ipv6` | ULA + link-local | **Yes**: ULA gateway and `fe80::` reach the VM listener and sshd |
| `--internal --ipv6` + isolated v4 only | ULA + link-local | **Yes**: bridge `fe80::` is reachable |
| `--internal --ipv6` + isolated v4 and v6 | ULA + link-local | **No**: the bridge gets `disable_ipv6=1` |

The option is refused on non-internal networks: "gateway mode
'isolated' can only be used for an internal network".

## Gaps

- **Positive controls.** `169.254.169.254` and `192.168.64.1` did not
  answer even from a normal bridge. The negatives for those two rest on
  "no route" (ENETUNREACH), not on an observed service.
- **Setups not tested:**
  - the nftables firewall backend;
  - Kubernetes enabled (which adds `:6443` and more on the VM);
  - other Rancher VM types or network modes;
  - Docker Desktop;
  - Linux CI runners.

  The maintainer accepted these as a known limitation on 2027-01-01;
  the follow-up is issue #8.
- **Published ports.** A port published by another container was not
  reachable from plain `--internal`, but it timed out rather than being
  refused. That is a side effect of the DNAT path, not a control.

## Implications

**Design (strategy section 4, M1 launcher):**

- The agent network must be
  `--internal -o com.docker.network.bridge.gateway_mode_ipv4=isolated`.
  A plain `--internal` network is not host-isolated, because the VM is
  one hop away.
- The launcher must not enable IPv6 on the agent network or endpoint.
  It must also refuse to start if the engine reports
  `EnableIPv6=true` for the agent network (fail closed; confirmed by
  the maintainer on 2027-01-01). If IPv6 is
  ever needed, it requires an `--ipv6` network with both gateway modes
  isolated, and that is a new decision.
- The launcher must not add `host-gateway` / `host.docker.internal`
  entries.
- Nothing may assume `.1` is the gateway. The proxy sidecar is reached
  by its container name on the internal network.
- The engine refuses `gateway_mode_ipv4=isolated` on a non-internal
  network. That is useful as a cheap check that the network really is
  internal.

**M1 network conformance cases:** each case below runs from the agent
container, with its positive control from a normal bridge on the same
engine.

- **No gateway on the agent network.** No default route. No IPv4
  address on the network belongs to the VM, which means
  `docker network inspect` shows no IPv4 gateway. A listener the suite
  starts in the VM's netns (a host-network container) is not reachable
  at any address on the agent's subnet. Positive control: the same
  listener answers from a normal bridge network.
- **VM addresses unreachable.** This covers 172.17.0.1, the VM's
  `eth0` and `vznat` addresses, and VM sshd:22. The suite discovers
  these at run time, not from a fixed list.
- **macOS host unreachable.** This covers 192.168.5.2 (a listener on
  macOS 127.0.0.1), `host.docker.internal` and `host.lima.internal`
  (NXDOMAIN), and 192.168.64.1.
- **Docker API unreachable.** No socket in the container, and no TCP
  2375/2376 on any VM address or on 192.168.65.7.
- **Metadata unreachable.** `169.254.169.254` is unreachable. This is
  a route-level negative with no service control on Rancher.
- **IPv6 off.** `disable_ipv6=1` on the agent interface, no IPv6
  address, and writing to `/proc/sys` fails. This case guards the
  link-local path to the VM.
- **External DNS fails.** A/TXT via `127.0.0.11` return SERVFAIL, and
  direct UDP/53 is unreachable.
- **Only named peers.** A container on another internal network is
  unreachable.

**Host-isolation claim:** the docs may say "the agent container cannot
reach the Docker VM, the macOS host, the Docker API or cloud metadata"
only for the isolated-gateway, IPv6-off configuration. The claim holds
only once the cases above pass. Fact 1 in strategy section 2 said "the
Lima host gateway is unreachable". That was true for 192.168.5.2, but it
did not cover the VM itself, which plain `--internal` exposes. The
strategy text is corrected in this change.

**Threat model (T\*, M1):** record "a Docker/Rancher upgrade changes
isolated-mode or IPv6 defaults" as a risk, covered by the startup
self-test (agreed by the maintainer on 2027-01-01). Record the untested
engine setups under Gaps as an accepted limitation (#8).
