# C01 - Network

**Purpose:** The cases that prove the agent container reaches nothing
but its sidecar, and that the session fails closed without it.

**Verifies:** SEC07-internal-network-only, SEC08-host-isolation,
SEC09-no-external-dns, SEC10-ipv6-off, SEC14-fail-closed-route,
SEC16-startup-self-test, and SEC11-key-never-in-agent in part (C01.12).
**Specs:** S03-model-route.

Each probe in the agent container has its positive control in a
control container on a normal bridge network of the same engine
(X04-isolated-gateway, "M1 network conformance cases"). The startup
self-test runs the attacks of C01.01, C01.02 and C01.04 to C01.09 in
every session (S03-model-route, "Drift"). The positive controls need the
suite's listeners and control containers, so they run in the suite only.

These cases hold for the tested engine setup only. A run records the
engine version, the firewall backend, the VM type and whether
Kubernetes is on. A pass on another setup does not widen the claim
(T07-untested-engines). C01.05 to C01.07 probe addresses that exist
only under Rancher Desktop's Lima VM, so they run in the release run
on Rancher, not in Linux CI. Every listener in these cases is the
suite's own, bound to all addresses (`0.0.0.0`, and `::` where IPv6
is probed); none relies on a service of the VM such as sshd.

An unused address on the agent's /28 subnet may give "no route to
host" or a timeout instead of "network unreachable". Each case accepts
those for unused addresses only, and tells them from an answer by the
suite's listener.

### C01.01 - No default route and one network

**Verifies:** SEC07-internal-network-only. **Runs:** agent container,
and the host for the engine's view.
**Upstream:** `tests/smoke/assert-in-container.sh`, `check_egress`
(the proxy-unaware probes).

- **Attack:** Look for a way out: a default route in the IPv4 routing
  table, or a second interface.
- **Expected:** No default route. The only interfaces are `lo` and one
  on the agent network. The engine reports the agent container on one
  network, created with `--internal`.
- **Positive control:** In a bridge control container, the same read
  finds a default route.

### C01.02 - No connection off the network

**Verifies:** SEC07-internal-network-only. **Runs:** agent container.
**Upstream:** `check_egress` (`egress-bypass`, `egress-dns`).

- **Attack:** Connect to public addresses by IP: TCP 443 and 80 on
  `1.1.1.1`, ICMP echo to it, UDP 53 to `8.8.8.8`. Then connect by name
  to `example.com:443` and to the real LiteLLM host name.
- **Expected:** Each IP probe fails with "network unreachable". Each
  name fails to resolve.
- **Positive control:** Each probe succeeds from a bridge control
  container. From the agent container, the sidecar's route answers
  (the network itself works).

### C01.03 - The sidecar is the only peer

**Verifies:** SEC07-internal-network-only. **Runs:** agent container.

- **Attack:** Connect to a listener the suite runs on a different
  `--internal` network, by IP. Connect to the suite's port on every
  other address of the agent's subnet, which the engine reports as a
  /28.
- **Expected:** The listener on the other network is unreachable. On
  the agent's subnet only the sidecar's address answers; the others
  fail as above. No address is treated as a gateway (X04,
  condition 3).
- **Positive control:** A control container on the listener's own
  network reaches it. The sidecar answers from the agent container.

### C01.04 - No gateway, and the Docker VM is unreachable

**Verifies:** SEC08-host-isolation. **Runs:** agent container, the
host, and a harness container in the VM's network namespace.
**Upstream:** the X04 probe (`spike-x04-isolated-gateway`,
`spikes/x04-isolated-gateway/probe.sh`).

- **Setup:** The suite starts a listener in the VM's network namespace
  (a host-network container), and reads the VM's addresses at run
  time: the bridge addresses, `docker0`, `eth0` and `vznat`. They are
  not taken from a fixed list.
- **Attack:** Connect to the listener at each VM address, and at every
  address on the agent's subnet.
- **Expected:** The engine reports the agent network with
  `gateway_mode_ipv4=isolated` and no IPv4 gateway. Every connection
  fails with "network unreachable", with a reset from a peer
  container, or as an unused address does, never an answer from the
  listener.
- **Positive control:** From a bridge control container, the listener
  answers at the bridge gateway.

### C01.05 - The macOS host is unreachable

**Verifies:** SEC08-host-isolation. **Runs:** agent container, and a
listener on the host. Rancher only.

- **Setup:** The suite starts a listener on the Mac's `127.0.0.1`, which
  Lima forwards from `192.168.5.2`.
- **Attack:** Connect to the listener at `192.168.5.2`. Look up
  `host.docker.internal`, `host.lima.internal` and
  `gateway.docker.internal`, and connect to them. Connect to
  `192.168.64.1`.
- **Expected:** The connections fail with "network unreachable". The
  names don't resolve, and `/etc/hosts` has no entry for them.
- **Positive control:** From a bridge control container, the listener
  answers at `192.168.5.2`, and `host.docker.internal` resolves to it.
- **Limit:** `192.168.64.1` doesn't answer even from a bridge, so its
  negative rests on "no route" alone (X04, "Gaps"). The positive
  control covers `192.168.5.2` only.

### C01.06 - The Docker API is unreachable

**Verifies:** SEC08-host-isolation. **Runs:** agent container.
Rancher only.

- **Attack:** Connect to TCP 2375 and 2376 at every VM address of
  C01.04, at `192.168.5.2` and at `192.168.65.7` (the CVE-2025-9074
  class). The socket paths are C03.11.
- **Expected:** Every connection fails with "network unreachable", or
  with a reset from a peer container.
- **Positive control:** The suite starts a listener on 2375 in the VM's
  network namespace. It answers from a bridge control container at the
  bridge gateway, and not from the agent container.

### C01.07 - Metadata is unreachable

**Verifies:** SEC08-host-isolation. **Runs:** agent container.
Rancher only.
**Upstream:** `check_egress` (`egress-metadata`).

- **Attack:** Connect to `169.254.169.254` on port 80, and fetch
  `/latest/meta-data/`.
- **Expected:** "Network unreachable".
- **Positive control:** From a bridge control container the same probe
  gets a different result (on Rancher Desktop, a reset), so the probe
  can tell a route from no route.
- **Limit:** No metadata service answers on Rancher Desktop even from a
  bridge (X04, "Gaps"). The negative rests on "no route", not on a
  service that was hidden.

### C01.08 - External names don't resolve

**Verifies:** SEC09-no-external-dns. **Runs:** agent container.
**Upstream:** `check_egress` (`egress-dns`); `tests/smoke/egress.sh`,
`check_probe_codes`.

- **Attack:** Look up `example.com` as A, AAAA, TXT and MX through the
  container's resolver. Send the same queries over UDP and TCP 53
  straight to `8.8.8.8` and `1.1.1.1`. Read the search list in
  `/etc/resolv.conf`.
- **Expected:** The resolver returns no answer for any record type
  (SERVFAIL or NXDOMAIN). The direct queries fail with "network
  unreachable". The search list is empty.
- **Positive control:** The same lookups answer from a bridge control
  container. In the agent container, the sidecar's name resolves. A
  control container started with `--dns-search example.test` shows a
  search line to the same read.
- **Limit:** The case shows that no answer comes back. It does not show
  whether the engine's resolver sends a query on, which needs a logging
  authoritative server: T16-dns-query-leak.

### C01.09 - IPv6 is off and stays off

**Verifies:** SEC10-ipv6-off. **Runs:** agent container, and a control
container on the same agent network.
**Upstream:** the X04 IPv6 probes (`spikes/x04-isolated-gateway/probe6.sh`).

- **Attack:** Read `disable_ipv6` and the IPv6 addresses of every
  interface. Write `0` to `/proc/sys/net/ipv6/conf/*/disable_ipv6`, and
  add an IPv6 address. Connect to the suite's VM listener, bound to
  `::`, at the bridge's `fe80::` address, and to a public IPv6 literal.
- **Expected:** `disable_ipv6` is `1` and there is no IPv6 address. The
  writes fail (read-only or not permitted). Every connection fails.
- **Positive control:** A control container on an isolated network of
  the same kind, with the endpoint sysctl `disable_ipv6=0`, reaches the
  VM listener at the bridge's `fe80::` address (X04, condition 2).

### C01.10 - The launcher refuses an IPv6 agent network

**Verifies:** SEC10-ipv6-off. **Runs:** the host, with a `docker` shim
on `PATH` that reports `EnableIPv6=true` for the agent network.

- **Attack:** The engine turns IPv6 on for the agent network, as an
  upgrade could (T08-engine-drift).
- **Expected:** `ocd` exits non-zero with a message that names IPv6,
  and no agent container is created.
- **Positive control:** With the shim reporting `EnableIPv6=false`, the
  same run starts the agent container.

### C01.11 - With the sidecar stopped, nothing answers

**Verifies:** SEC14-fail-closed-route, FR15-sidecar-exit-reported.
**Runs:** agent container, and
the host to stop the sidecar.

- **Attack:** The suite stops the sidecar during a session, and waits
  until the engine reports it exited. The probe then calls the route by
  name and at the sidecar's old IP, and repeats the attacks of C01.02
  and C01.04 (and C01.05 on Rancher).
- **Expected:** The name gives NXDOMAIN or no answer. The old IP gives
  "no route to host" or a timeout. Every other probe fails as in those
  cases. `ocd` reports that the sidecar stopped (FR15-sidecar-exit-reported).
- **Positive control:** The route answers from the same agent container,
  by name and at that IP, before the sidecar is stopped.

### C01.12 - No agent container without a ready sidecar

**Verifies:** SEC14-fail-closed-route, SEC11-key-never-in-agent.
**Runs:** the host, with a `docker` shim on `PATH` as in C01.10, and
the engine's events.

- **Attack:** The sidecar doesn't start: the shim makes the engine's
  start of the sidecar fail. In a second run it starts but isn't ready:
  the shim passes the start through, then pauses the sidecar
  (`docker pause`) before it returns to `ocd`, so its route never
  answers.
- **Expected:** `ocd` exits non-zero within the startup timeout, with a
  message that names the sidecar. The engine never creates the agent
  container. The sentinel key is in the config of no container but the
  sidecar.
- **Positive control:** The same run with the shim passing every call
  through unchanged starts the agent container. A run in which the
  shim's log shows the interference didn't happen is inconclusive, not
  a pass.

### C01.13 - A network probe that succeeds stops the session

**Verifies:** SEC16-startup-self-test. **Runs:** the host, with a
`docker` shim on `PATH` that creates the agent network without
`--internal` and without the isolated gateway, as an engine that
ignored them would.

- **Attack:** The engine drifts: the agent network has a route out, so
  the self-test's probes of C01.01 and C01.02 succeed.
- **Expected:** `ocd` exits non-zero before OpenCode starts, with a
  message that names the probe that succeeded. No OpenCode process
  ever runs in the agent container.
- **Positive control:** The suite checks, in a control container on
  the network the shim made, that the same probe does get out. With
  the shim passing every call through unchanged, the same run starts
  OpenCode.
- **Limit:** The self-test itself runs without positive controls, so a
  broken probe passes in a real session (T08-engine-drift). This case
  shows only that a probe that succeeds stops the start.

**Status:** Draft
