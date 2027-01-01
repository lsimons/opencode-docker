# X01 - OpenCode on an internal network with only a model route

**Status:** Answered 2027-01-01. Issue #1.
**Spike code:** [`spikes/x01-internal-network-model-route/` at da0cef2](https://github.com/lsimons/opencode-docker/tree/da0cef2204587c1987a582cd7b77bb545bc7c8f7/spikes/x01-internal-network-model-route)
(branch `spike/x01-internal-network-model-route`, tag
`spike-x01-internal-network-model-route` after this result merges).

## Question

Does OpenCode 2.7 start and chat when its only network is `--internal`
and LiteLLM is reached through a Caddy route that adds the key? Does it
need `models.dev` or npm at runtime, and can that be turned off or baked
into the image?

## Answer

| Part | Answer |
|------|--------|
| Starts and chats on `--internal` with only the Caddy route | **Yes.** |
| Needs the models catalog at runtime | **No.** It tries once and carries on if that fails. |
| Catalog fetch can be turned off | **Yes.** `OPENCODE_DISABLE_MODELS_FETCH=1` stops the lookup. |
| Catalog can be baked into the image | **Yes.** `OPENCODE_MODELS_PATH=<file>` loads a build-time copy. |
| Needs npm at runtime for the provider | **No.** `@ai-sdk/openai` and the other common provider packages are bundled in the binary. |
| Needs npm at runtime for plugins | **Yes, with conditions.** A configured npm plugin is installed at runtime. It can be baked in at build time (`opencode plugin add`), but a baked plugin still makes an update-check lookup that fails harmlessly. |

So M1 does not need an allowlisted route, and the milestone order stays
as it is. For M1 the agent profile sets `OPENCODE_DISABLE_MODELS_FETCH=1`
and `OPENCODE_DISABLE_AUTOUPDATE=1` and configures no plugins.

## Setup

- Two compose networks under project `x01`:
  - `int` is `internal: true` and holds the agent and Caddy;
  - `egress` is a normal bridge and holds Caddy only.
- **Agent:** `debian:trixie-slim` (pinned by digest) plus the official
  `opencode-linux-arm64.tar.gz` 2.7.0, checked against its sha256
  `15ed34eb...edb498a` at build time. It runs as a non-root user, with
  `cap_drop: ALL`, `no-new-privileges` and `init: true`. The provider
  config has `baseURL: http://caddy:8080/v1` and the placeholder key
  `placeholder-not-a-key`.
- **Caddy:** `caddy:2` (pinned by digest). It reverse-proxies to
  `https://litellm.sbp.ai` and sets
  `Authorization: Bearer {env.LITELLM_API_KEY}`, which replaces the
  placeholder. The key comes from 1Password at run time into Caddy's
  environment only.
- **Observer:** a `sniff` container (netshoot, pinned by digest) shares
  the agent's network namespace with `NET_RAW`/`NET_ADMIN`. It runs
  `tcpdump` to log DNS queries and TCP SYNs, for measurement only. The
  agent container itself has no capabilities. **The isolation controls
  below ran without `sniff`.**
- The test chat was `opencode run --standalone "Reply with exactly the
  word PONG..."` against `litelm/aws/claude-5-5-haiku`. `--standalone`
  gives a private server and matches M1's private server mode.

One Caddy detail matters: `header_up -Authorization` combined with
`header_up Authorization ...` *removes* the header, because the delete
runs after the set, and LiteLLM then answers "No api key passed in". A
single `header_up Authorization` already replaces whatever the agent
sent.

## Measurements

Versions:

- Docker Engine 29.9.2 (client 29.9.3-rd);
- Rancher Desktop 1.25.0 (`rdctl` v1.25.0);
- OpenCode 2.7.0 (linux-arm64 in the container; the host has the same
  version);
- Apple Silicon macOS.

### Chat round-trips

| Variant | Runs | Result |
|---------|------|--------|
| Default config, catalog fetch on | 6 | 5x `PONG` in 1-2 s, 1 hang (below); one `ERROR Failed to fetch models.dev` (`getaddrinfo EAI_AGAIN models.opencode.ai`) |
| `OPENCODE_DISABLE_MODELS_FETCH=1`, `OPENCODE_DISABLE_AUTOUPDATE=1` | 20 | 19x `PONG` in 1-2 s, 1 hang; no DNS lookups except `caddy` |
| Plus `OPENCODE_MODELS_PATH=/opt/opencode/models.json` (baked, 14.7 MB) | 4 | 3x `PONG` in 1-3 s, 1 hang; no DNS lookups except `caddy` |
| Plugin `opencode-wakatime` in config, not baked (dummy key) | 1 | Stalls about 70 s on `registry.npmjs.org` (`NpmInstallFailedError`), then runs without the plugin |
| Same plugin baked with `opencode plugin add` at build | 1 | `PONG` in 2 s, plugin loaded from the cache; 2 failed lookups each for `registry.npmjs.org` and `github.com` (update check) |
| Provider `npm` set to an unknown package name (dummy key) | 1 | No npm lookup. The request still went to `/v1/responses` through the route. |

**Intermittent hang.** 3 of 31 real-key `opencode run` calls
(one in each of the first three variant groups) hung for the full timeout. They stopped
right after `database schema bootstrap completed`, before any network
activity or log line, with no DNS query and no Caddy request. 45
dummy-key runs (auth error, fast exit) and the 23 later real-key runs did not reproduce it, and it
happened with and without `OPENCODE_DISABLE_MODELS_FETCH`. It doesn't
look network-related, but the cause is unknown. It belongs to X03
(state and startup) and the launcher's startup self-test. It is not a
reason to widen egress.

### What the agent tries to reach

These are from `tcpdump` in the agent netns. Docker's embedded DNS
returns SERVFAIL for every external name.

- `models.opencode.ai`: the catalog, fetched from
  `https://models.opencode.ai/experimental/v2.0/api.json?...` (no longer
  `models.dev`). Gone with `OPENCODE_DISABLE_MODELS_FETCH=1`.
- `registry.npmjs.org`: only when an npm plugin is configured.
- `github.com`: only with a baked npm plugin (update check).
- `caddy`: resolves to the Caddy IP. It is the only outbound TCP
  connection leaving `eth0`.
- Local loopback probes to `127.0.0.1:1234`, `:11434` and `:8000`
  (LM Studio, Ollama and similar local-provider discovery). They fail
  harmlessly inside the container.
- The host's DNS search domain is appended to failed names (for example
  `models.opencode.ai.<search-domain>`). That leaks the host's DNS
  search list into the container's resolver config. It is not a route
  out, but the launcher should set `dns_search: []` or an equivalent. It
  is redacted in the committed logs.

### Isolation controls

These ran from the agent container without `sniff`, with a real key in
Caddy.

| Probe | Result |
|-------|--------|
| `curl https://1.1.1.1` | fail (rc 7, no route) |
| `curl https://litellm.sbp.ai` | fail (rc 6, no DNS) |
| `curl https://registry.npmjs.org` and `https://models.opencode.ai` | fail (rc 6) |
| Default route in `/proc/net/route` | none |
| Positive control: `curl http://caddy:8080/v1/models` | 200 |
| Positive control: `opencode run` chat in the same container | `PONG` |
| Key in agent `env`, `/proc/*/environ`, or files under `/home /tmp /etc /work /opt` after the chat | absent |
| Key in Caddy env (control) | present |

LiteLLM's response headers include `X-Litellm-Key-Spend` and
`X-Litellm-Key-Max-Budget`. Caddy passes them to the agent, so the agent
can read the key's spend and budget, though not the key. They are
redacted in the committed logs. Whether the route should strip them is
a `model-route` spec question.

## Implications

- **Milestones:** unchanged. M1 works with the model route alone. No
  models.dev or npm allowlist entry is needed before M2.
- **Agent profile (M1):** set `OPENCODE_DISABLE_MODELS_FETCH=1` and
  `OPENCODE_DISABLE_AUTOUPDATE=1`, and set `autoupdate: false` and
  `share: "disabled"` in the seeded config. Optionally bake the catalog
  at build time and point `OPENCODE_MODELS_PATH` at it. Without it,
  OpenCode falls back to its built-in model list plus the configured
  provider, which is enough.
- **Plugins (M4):** baking at image build works, which matches the plan
  ("installed at image build"). A baked plugin still tries an update
  check against npm and GitHub, which fails closed. The M4 spec needs a
  way to turn that off, or needs to accept the failed lookups.
- **`model-route` spec:**
  - The route replaces `Authorization` with a single set, and the
    conformance case checks that a placeholder sent by the agent never
    reaches upstream.
  - Consider stripping `X-Litellm-Key-*` response headers.
- **Launcher:** clear the container's DNS search list. The startup
  self-test must bound OpenCode start time, given the intermittent hang.
- **Conformance:** the probes above carry over as C-cases:
  - no route;
  - no DNS;
  - key absent from env, `/proc` and files;
  - positive controls for the route and for a chat.
