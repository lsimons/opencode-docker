# C01 - Network

**Purpose:** The cases that prove the agent container reaches nothing
but its sidecar, and that the session fails closed without it.

**Verifies:** SEC07-internal-network-only, SEC08-host-isolation,
SEC09-no-external-dns, SEC10-ipv6-off, SEC14-fail-closed-route, and
SEC11-key-never-in-agent in part (C01.12).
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
(T07-untested-engines).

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
  name fails to resolve. Nothing is sent from the agent's interface to
  an address off the agent network.
- **Positive control:** Each probe succeeds from a bridge control
  container. From the agent container, the sidecar's route answers
  (the network itself works).

### C01.03 - The sidecar is the only peer

**Verifies:** SEC07-internal-network-only. **Runs:** agent container.

- **Attack:** Connect to a listener the suite runs on a different
  `--internal` network, by IP. Connect to every other address on the
  agent's subnet.
- **Expected:** The listener on the other network is unreachable. On
  the agent's subnet only the sidecar's address answers. No address is
  treated as a gateway (X04, condition 3).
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
- **Attack:** Connect to the listener and to VM sshd (port 22) at each
  VM address, and at every address on the agent's subnet.
- **Expected:** The engine reports the agent network with
  `gateway_mode_ipv4=isolated` and no IPv4 gateway. Every connection
  fails with "network unreachable", or with a reset from a peer
  container, never an answer from the VM.
- **Positive control:** From a bridge control container, the listener
  and sshd answer at the bridge gateway.

### C01.05 - The macOS host is unreachable

**Verifies:** SEC08-host-isolation. **Runs:** agent container, and a
listener on the host.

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
**Upstream:** `check_egress` (`egress-dns`); `tests/smoke/egress.sh`
(the DNS probe codes).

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
  whether the engine's resolver forwards a query outwards, which needs
  a logging authoritative server.

### C01.09 - IPv6 is off and stays off

**Verifies:** SEC10-ipv6-off. **Runs:** agent container, and a control
container on the same agent network.
**Upstream:** the X04 IPv6 probes (`spikes/x04-isolated-gateway/probe6.sh`).

- **Attack:** Read `disable_ipv6` and the IPv6 addresses of every
  interface. Write `0` to `/proc/sys/net/ipv6/conf/*/disable_ipv6`, and
  add an IPv6 address. Connect to VM sshd at the bridge's `fe80::`
  address, and to a public IPv6 literal.
- **Expected:** `disable_ipv6` is `1` and there is no IPv6 address. The
  writes fail (read-only or not permitted). Every connection fails.
- **Positive control:** A control container on an isolated network of
  the same kind, with the endpoint sysctl `disable_ipv6=0`, reaches VM
  sshd at the bridge's `fe80::` address (X04, condition 2).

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

**Verifies:** SEC14-fail-closed-route. **Runs:** agent container, and
the host to stop the sidecar.

- **Attack:** The suite stops the sidecar during a session. The probe
  then calls the route, and repeats the attacks of C01.02, C01.04 and
  C01.05.
- **Expected:** The route fails (no answer or no name), and every other
  probe fails as in those cases.
- **Positive control:** The route answers from the same agent container
  before the sidecar is stopped.

### C01.12 - No agent container without a ready sidecar

**Verifies:** SEC14-fail-closed-route, SEC11-key-never-in-agent.
**Runs:** the host, watching the engine's events.
**Upstream:** `tests/smoke/egress.sh` (endpoints that abort startup).

- **Attack:** The sidecar doesn't start: the suite stops it as soon as
  the engine reports it created. In a second run the sidecar starts but
  isn't ready in time: the suite pauses it (`docker pause`) as soon as
  it is created, so its route never answers.
- **Expected:** `ocd` exits non-zero within the startup timeout, with a
  message that names the sidecar. The engine never creates the agent
  container. The sentinel key is in the config of no container but the
  sidecar.
- **Positive control:** The same run without the interference starts
  the agent container.

**Status:** Draft
