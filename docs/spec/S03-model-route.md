# S03 - Model route

**Purpose:** How OpenCode reaches LiteLLM, and why the agent container
reaches nothing else and never holds the key.

**Requirements:** SEC07-internal-network-only, SEC08-host-isolation,
SEC09-no-external-dns, SEC10-ipv6-off, SEC11-key-never-in-agent,
SEC12-key-only-in-authorization, SEC13-no-key-metadata-in-responses,
SEC14-fail-closed-route, SEC16-startup-self-test, FR02-model-route,
FR03-key-from-host, FR04-offline-opencode, NFR03-streaming-route
**Tests:** C01-network, C02-credential

## Design

In M1 the sidecar is one Caddy route. It takes plain HTTP from the
agent container, adds the LiteLLM key, and forwards to one fixed HTTPS
upstream. The agent container has no other way off its network. These
mechanisms are the security property, so this spec names them.

### The agent network

- **Internal only** (SEC07-internal-network-only). The agent container
  is attached to one network, created per session with `--internal`
  and a /28 subnet. It has no default route, and a connection to any
  address off that network fails, by name or by IP. Its only peer is
  the sidecar, reached by container name. Nothing assumes the first
  address of the subnet is a gateway (X04-isolated-gateway).
- **Isolated gateway** (SEC08-host-isolation). The network is created
  with `gateway_mode_ipv4=isolated`. On a plain `--internal` network
  the Docker VM is the bridge gateway, one hop away. With the isolated
  gateway the agent can't reach the Docker VM, the macOS host, the
  Docker API or cloud metadata at any address. The launcher adds no
  `host-gateway` or `host.docker.internal` entry. This is claimed only
  for the tested engine setup (T07-untested-engines).
- **No external DNS** (SEC09-no-external-dns). External names don't
  resolve, and the DNS search list is empty, so the host's search
  domains don't leak in (X01). Docker 26.0 and later don't forward a
  query for a container that is only on internal networks
  (CVE-2024-29018). That is the engine's claim, not one proven here:
  T08-engine-drift.
- **IPv6 off** (SEC10-ipv6-off). The agent network is IPv4 only, and
  IPv6 is off on the agent's interface. With IPv6 on, the VM is
  reachable over the bridge's link-local address (X04, condition 2).
  `/proc/sys` is read-only to the agent. The launcher refuses to start
  when the engine reports IPv6 on the agent network.
- **Startup self-test** (SEC16-startup-self-test). Before OpenCode
  starts, the launcher runs the network probes in the agent container.
  If one succeeds, or the self-test can't run or doesn't finish in
  time, the session stops. This catches an upgrade that changes the
  defaults above. It has no positive controls of its own, so a probe
  that fails for the wrong reason passes (T08-engine-drift).

### The route

- **One route, one upstream** (FR02-model-route). OpenCode's provider
  `baseURL` points at `http://<sidecar>:<port>/v1`. The sidecar
  forwards each request to the one HTTPS upstream the user configured,
  keeping its path prefix. The upstream `Host`, the TLS SNI and the
  certificate check all use the configured host, whatever the agent
  sends. The sidecar sends no `X-Forwarded-Host` or `Forwarded` header.
  The route has no path or method rules, so the agent can call any
  endpoint the key allows (T02-model-gateway).
- **Upstream trust** (FR02-model-route). The sidecar trusts the public
  roots of its image. When the user names a CA file, `ocd` reads it on
  the host and gives it to the sidecar only, in addition to those
  roots. Verification is never off. The conformance suite uses this to
  trust its echo upstream. Who can write that file can impersonate the
  gateway: it is host config (T13-trusted-components).
- **Streaming** (NFR03-streaming-route). Streamed responses
  (`text/event-stream`) pass through without buffering.
- **Where the key and URL come from** (FR03-key-from-host). The
  launcher reads the LiteLLM key from 1Password or from the environment
  of `ocd`, and the upstream URL from the environment of `ocd`. It
  refuses the start on an empty or missing key, a key with whitespace
  or a control character, a missing URL, or a URL that isn't
  `https://<host>[:<port>][/<path>]` with no user info, query or
  fragment. The key goes to the sidecar's environment by variable
  name, so the rendered compose files hold no key.
- **The key never enters the agent container**
  (SEC11-key-never-in-agent). It is not in the agent's environment,
  files, `/proc`, image or container config, or in any response the
  sidecar sends, its own error responses included. The agent's provider
  config holds a fixed placeholder.
- **The key goes in one place** (SEC12-key-only-in-authorization). The
  sidecar sets `Authorization: Bearer <key>` on every upstream request
  with a single set, which replaces whatever the agent sent. It removes
  the other headers LiteLLM takes a key from (`API-Key`, `x-api-key`,
  `x-goog-api-key`, `Ocp-Apim-Subscription-Key`, `x-litellm-api-key`,
  `x-litellm-claude-connection-token`), and `Proxy-Authorization`. A
  gateway set to read its key from another header name is not covered.
- **No key metadata in responses**
  (SEC13-no-key-metadata-in-responses). The sidecar removes every
  response header whose name starts with `X-Litellm-Key-`, such as the
  key's spend and budget (X01). This is hygiene: the agent can probably
  ask the gateway for the same figures, for example at `/key/info`
  (T02-model-gateway).
- **Fail closed** (SEC14-fail-closed-route). If the sidecar fails to
  start, or isn't ready within the startup timeout, the launcher stops
  the session before the agent container starts. It never gives the
  key to the agent instead. If the sidecar stops during a session, the
  agent reaches nothing.

### OpenCode without the internet

FR04-offline-opencode: the agent profile sets
`OPENCODE_DISABLE_MODELS_FETCH=1` and `OPENCODE_DISABLE_AUTOUPDATE=1`,
and the seeded config sets `autoupdate: false` and
`share: "disabled"`. The model catalog is baked into the image and
pointed at with `OPENCODE_MODELS_PATH`, and the seeded config has no
plugins (X01). So with the seeded config alone OpenCode makes no
request that needs a route other than the model route. A workspace
`opencode.json` can add plugins, MCP servers or providers. Their
lookups fail closed, and never widen egress.

### What is left

The gateway sees every prompt, and a compromised session can spend the
key through the route while it runs (T02-model-gateway). The gateway
is the only destination in M1, so it is the only channel out
(T01-allowed-channels). The sidecar can read the key, and a bug in it
that the agent reaches is T15-sidecar-attack.

## Alternatives considered

- **A placeholder key swapped for the real one in the sidecar.** It
  lets the agent send the key anywhere in a request, and swapping is
  where the real key keeps getting echoed back (docs/strategy.md,
  section 2, fact 2). A fixed header set has nothing to swap.
- **An `HTTPS_PROXY` to the upstream with TLS interception.** It needs
  a CA in the agent container for the one credential that matters
  today. X05-proxy-choice keeps the model route on plain Caddy.
- **Keeping the `X-Litellm-Key-*` headers.** OpenCode doesn't read
  them, and removing them costs one line.
- **`--network none` with a Unix socket to the sidecar.** OpenCode's
  provider config speaks HTTP over TCP, and the M2 egress proxy needs a
  network anyway.
- **An audit log of model requests in the sidecar.** Not needed for a
  claim in M1; left for M2, with the egress log.

**Status:** Draft
