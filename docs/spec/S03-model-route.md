# S03 - Model route

**Purpose:** How OpenCode reaches LiteLLM, and why the agent container
reaches nothing else and never holds the key.

**Requirements:** SEC07-internal-network-only, SEC08-host-isolation,
SEC09-no-external-dns, SEC10-ipv6-off, SEC11-key-never-in-agent,
SEC12-key-only-in-authorization, SEC13-no-key-metadata-in-responses,
SEC14-fail-closed-route, FR02-model-route, FR03-key-from-host,
FR04-offline-opencode, NFR03-streaming-route
**Tests:** none yet; the network and credential cases are planned in
#14.

## Design

In M1 the sidecar is one Caddy route. It takes plain HTTP from the
agent container, adds the LiteLLM key, and forwards to one fixed HTTPS
upstream. The agent container has no other way off its network. These
mechanisms are the security property, so this spec names them.

### The agent network

- **Internal only** (SEC07-internal-network-only). The agent container
  is attached to one network, created per session with `--internal`.
  It has no default route, and a connection to any address off that
  network fails, whether it is dialled by name or by IP. Its only peer
  is the sidecar, which is reached by container name. Nothing assumes
  the first address of the subnet is a gateway (X04-isolated-gateway).
- **Isolated gateway** (SEC08-host-isolation). The network is created
  with `gateway_mode_ipv4=isolated`. On a plain `--internal` network
  the Docker VM is the bridge gateway, and every service it binds on
  all addresses is one hop away. With the isolated gateway the agent
  can't reach the Docker VM, the macOS host, the Docker API or cloud
  metadata at any address. The launcher adds no `host-gateway` or
  `host.docker.internal` entry. This is claimed only for the tested
  engine setup (T07-untested-engines).
- **No external DNS** (SEC09-no-external-dns). External names don't
  resolve in the agent container. The container's DNS search list is
  empty, so the host's search domains don't leak into it, and a failed
  name isn't retried under them (X01).
- **IPv6 off** (SEC10-ipv6-off). The agent network is IPv4 only, and
  IPv6 is off on the agent's interface. With IPv6 on, the VM is
  reachable over the bridge's link-local address even with the
  isolated gateway (X04, condition 2). The agent can't turn it on,
  because `/proc/sys` is read-only to it. The launcher refuses to start
  when the engine reports IPv6 on the agent network.
- **Drift.** A Docker or Rancher upgrade could change any of this
  without notice. The startup self-test runs the network probes before
  OpenCode starts, and refuses to start when one succeeds
  (T08-engine-drift).

### The route

- **One route, one upstream** (FR02-model-route). OpenCode's provider
  `baseURL` points at `http://<sidecar>:<port>/v1`. The sidecar
  forwards each request to the one HTTPS upstream the user configured,
  keeping the upstream's path prefix, and verifies its certificate. The
  route has no path or method rules, so the agent can call any endpoint
  the key allows (T02-model-gateway).
- **Streaming** (NFR03-streaming-route). Streamed responses
  (`text/event-stream`) pass through without buffering, so OpenCode
  shows tokens as they arrive.
- **Where the key comes from** (FR03-key-from-host). The launcher reads
  the LiteLLM key on the host, from 1Password or from the environment
  of `ocd`, and hands it to the sidecar only. An empty or missing key,
  or a missing upstream URL, refuses the start.
- **The key never enters the agent container**
  (SEC11-key-never-in-agent). It is not in the agent's environment,
  files, `/proc`, image or container config. The agent's provider
  config holds a fixed placeholder.
- **The key goes in one place** (SEC12-key-only-in-authorization). The
  sidecar sets `Authorization: Bearer <key>` on every upstream request
  with a single set, which replaces whatever the agent sent. It removes
  `x-api-key`, `api-key` and `Proxy-Authorization` from the request. An
  upstream sees the key in that one header only, and never sees the
  agent's placeholder.
- **No key metadata in responses**
  (SEC13-no-key-metadata-in-responses). The sidecar removes every
  response header whose name starts with `X-Litellm-Key-`, such as the
  key's spend and budget (X01). These describe the key, and the agent
  has no need of them.
- **Fail closed** (SEC14-fail-closed-route). If the sidecar fails to
  start, or isn't ready within the startup timeout, the launcher stops
  the session before the agent container starts. It never gives the
  key to the agent instead. If the sidecar stops during a session, the
  agent reaches nothing.

### OpenCode without the internet

FR04-offline-opencode: the agent profile sets
`OPENCODE_DISABLE_MODELS_FETCH=1` and `OPENCODE_DISABLE_AUTOUPDATE=1`,
and the seeded config sets `autoupdate: false` and
`share: "disabled"`. The model catalog and any plugins are baked into
the image at build time: the catalog file is pointed at with
`OPENCODE_MODELS_PATH`, and M1 configures no plugins (X01). So OpenCode
makes no request that needs a route other than the model route. A
lookup it still tries fails closed, and never widens egress.

### What is left

The gateway sees every prompt, and a compromised session can spend the
key through the route while it runs (T02-model-gateway). The gateway
is the only destination in M1, so it is the only channel out
(T01-allowed-channels). The sidecar can read the key, and a bug in it
is T13-trusted-components.

## Alternatives considered

- **A placeholder key swapped for the real one in the sidecar.** It
  lets the agent send the key anywhere in a request, and swapping is
  where the real key keeps getting echoed back (docs/strategy.md,
  section 2, fact 2). A fixed header set has nothing to swap.
- **An `HTTPS_PROXY` to the upstream with TLS interception.** It needs
  a CA in the agent container for the one credential that matters
  today. X05-proxy-choice keeps the model route on plain Caddy.
- **Keeping the `X-Litellm-Key-*` headers.** They let a session read
  the key's budget and spend, which helps it plan spending the key.
  OpenCode doesn't read them.
- **`--network none` with a Unix socket to the sidecar.** OpenCode's
  provider config speaks HTTP over TCP, and the M2 egress proxy needs a
  network anyway.
- **An audit log of model requests in the sidecar.** Caddy can log
  method, path and status. It is not needed for a claim in M1, and is
  left for M2, with the egress log.

**Status:** Draft
