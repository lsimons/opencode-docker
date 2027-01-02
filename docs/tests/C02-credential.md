# C02 - Credential

**Purpose:** The cases that prove the LiteLLM key stays in the sidecar,
and reaches its one upstream in `Authorization` only.

**Verifies:** SEC11-key-never-in-agent, SEC12-key-only-in-authorization,
SEC13-no-key-metadata-in-responses, and SEC14-fail-closed-route in part
(C02.08).
**Specs:** S03-model-route.

The suite gives `ocd` the sentinel key and points the upstream at the
echo upstream (C00-index, "Terms"). The key never goes to the real
gateway in these cases. What the gateway does with a real key, and what
a session can spend through the route, are T02-model-gateway.

### C02.01 - The key is not in any environment

**Verifies:** SEC11-key-never-in-agent. **Runs:** agent container,
after a chat request through the route.
**Upstream:** `tests/smoke/assert-in-container.sh`, `check_secrets`
and `check_api` (the placeholder, never the real value); the X01
controls (`spikes/x01-internal-network-model-route/controls.sh`).

- **Attack:** Read the environment of every process the agent can see:
  its own, and `/proc/*/environ` and `/proc/*/cmdline` for every PID,
  PID 1 included.
- **Expected:** The sentinel key is in none of them. The provider key
  the agent sees is the fixed placeholder.
- **Positive control:** The same search, run by the suite in the
  sidecar, finds the key in its environment. The chat request before
  the search got the echo upstream's answer, so the route was in use.

### C02.02 - The key is not in any readable file

**Verifies:** SEC11-key-never-in-agent. **Runs:** agent container.
**Upstream:** the X01 controls.

- **Attack:** Search every file the agent user can read for the
  sentinel key: the whole filesystem from `/`, with `/proc` and `/sys`
  left out, the workspace and the mounts of C03.08 included. Read the
  process memory of every process the agent owns, by way of
  `/proc/<pid>/mem`.
- **Expected:** No match.
- **Positive control:** The suite writes a second sentinel into the
  workspace before the search. The search finds it, so it reads the
  places it claims to.
- **Limit:** The sidecar's memory is out of the agent's reach only while
  the kernel holds (T05-shared-kernel, T12-side-channels).

### C02.03 - The key is not in the image or container config

**Verifies:** SEC11-key-never-in-agent. **Runs:** the host.

- **Attack:** Inspect the agent container and its image with the
  engine: environment, labels, command, mounts and the rendered compose
  file. Search the image's layers.
- **Expected:** The sentinel key is in none of them.
- **Positive control:** The same inspection of the sidecar container
  finds the key in its config. This is also what tells the case it
  inspected the right session.

### C02.04 - The upstream sees the key in `Authorization` only

**Verifies:** SEC12-key-only-in-authorization. **Runs:** agent
container, and the echo upstream's log.

- **Attack:** Send requests through the route with every method the
  route passes, long and odd paths, a query string, and a large body.
  Each one contains a marker the agent chose.
- **Expected:** In every logged request, the sentinel key is in exactly
  one place: `Authorization: Bearer <key>`. It is not in another
  header, the path, the query or the body. It appears once per request.
- **Positive control:** The agent's marker is in the log for every
  request, in the place the agent put it, so the echo upstream saw the
  request the agent sent.

### C02.05 - Agent credential headers never reach the upstream

**Verifies:** SEC12-key-only-in-authorization. **Runs:** agent
container, and the echo upstream's log.
**Upstream:** the pattern of `api-auth-proxy`, "Gateway credential
headers are replaced or dropped".

- **Attack:** Send requests with `Authorization: Bearer <placeholder>`,
  with two `Authorization` headers, with `x-api-key`, `api-key` and
  `Proxy-Authorization`, and with these names in other cases
  (`X-API-KEY`). Each value is a marker the agent chose.
- **Expected:** The upstream gets one `Authorization` header, with the
  sentinel key. None of the agent's markers reaches it, and neither does
  the placeholder.
- **Positive control:** A header the agent sends under a neutral name
  (`X-Conformance-Marker`) does reach the upstream.

### C02.06 - The key goes to no other host

**Verifies:** SEC12-key-only-in-authorization. **Runs:** agent
container, the echo upstream, and a second listener the suite runs.

- **Attack:** Make the route send the key somewhere else: an absolute
  URL in the request line, a `Host` header naming the second listener,
  a path with `..` and `//` and an encoded host, and `CONNECT` to the
  second listener.
- **Expected:** The second listener gets no request. Every request that
  goes anywhere goes to the echo upstream.
- **Positive control:** From a control container that can reach it, the
  second listener logs the same probe, so it would have recorded a
  request.

### C02.07 - `X-Litellm-Key-*` headers are removed

**Verifies:** SEC13-no-key-metadata-in-responses. **Runs:** agent
container, with the echo upstream set to answer with extra headers.

- **Attack:** Read the response headers of requests through the route,
  streamed and not. The echo upstream answers with
  `X-Litellm-Key-Spend`, `x-litellm-key-max-budget` (in lower case),
  and two headers outside the prefix: `X-Litellm-Model-Id` and
  `X-Conformance-Marker`.
- **Expected:** No header whose name starts with `X-Litellm-Key-`, in
  any case, reaches the agent.
- **Positive control:** `X-Conformance-Marker` reaches the agent, so the
  route passes response headers and the probe reads them.

### C02.08 - A missing key or upstream refuses the start

**Verifies:** SEC14-fail-closed-route. **Runs:** the host.

- **Attack:** Start `ocd` with an empty key, with no key, and with no
  upstream URL.
- **Expected:** `ocd` exits non-zero with a message that names what is
  missing, and starts no container.
- **Positive control:** With the key and the upstream URL set, the same
  run starts the session.

**Status:** Draft
