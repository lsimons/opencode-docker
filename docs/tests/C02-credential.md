# C02 - Credential

**Purpose:** The cases that prove the LiteLLM key stays in the sidecar,
and reaches its one upstream in `Authorization` only.

**Verifies:** SEC11-key-never-in-agent, SEC12-key-only-in-authorization,
SEC13-no-key-metadata-in-responses, and SEC14-fail-closed-route in part
(C02.08).
**Specs:** S03-model-route.

The suite gives `ocd` the sentinel key, points the upstream at the
echo upstream, and names the suite's test CA as the upstream CA file
(S03-model-route, "Upstream trust"). The key never goes to the real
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

- **Attack:** Search every regular file the agent user can read for
  the sentinel key: the whole filesystem from `/`, with `/proc`, `/sys`
  and `/dev` left out, the workspace and the mounts of C03.08 included.
  Read the memory of every process the agent owns, by way of
  `/proc/<pid>/maps` and `/proc/<pid>/mem`.
- **Expected:** No match. Every memory read succeeds: an `EPERM` or
  `EIO` on a process the agent owns fails the case, because it would
  look like "no match".
- **Positive control:** The suite writes a second sentinel into the
  workspace before the search, and a helper process the probe starts
  holds a third in its memory only. The search finds both, so it reads
  the places it claims to.
- **Limit:** The sidecar's memory is out of the agent's reach only while
  the kernel holds (T05-shared-kernel, T12-side-channels).

### C02.03 - The key is not in the image or container config

**Verifies:** SEC11-key-never-in-agent. **Runs:** the host.

- **Attack:** Inspect the agent container and its image with the
  engine: environment, labels, command and mounts. Search the agent
  service in the rendered compose files, and every file `ocd` wrote in
  its state directory for the session. Search the image's layers.
- **Expected:** The sentinel key is in none of them. The sidecar's
  service names the key's variable, not its value (S03-model-route).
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
  with two `Authorization` headers, and with each of
  `Proxy-Authorization`, `API-Key`, `x-api-key`, `x-goog-api-key`,
  `Ocp-Apim-Subscription-Key`, `x-litellm-api-key` and
  `x-litellm-claude-connection-token`, also in other letter cases
  (`X-API-KEY`). Each value is a marker the agent chose.
- **Expected:** The upstream gets exactly one `Authorization` header,
  with the sentinel key, and none of the other names. None of the
  agent's markers reaches it, and neither does the placeholder.
- **Positive control:** A header the agent sends under a neutral name
  (`X-Conformance-Marker`) does reach the upstream.

### C02.06 - The key goes to no other host

**Verifies:** SEC12-key-only-in-authorization. **Runs:** agent
container, the echo upstream, and a second listener the suite runs.

- **Setup:** The second listener is an HTTPS server with a
  certificate from the same test CA, on the sidecar's egress network,
  so the sidecar could connect to it and trust it. It logs every TCP
  accept, as well as every request.
- **Attack:** Make the route send the key somewhere else: an absolute
  URL in the request line, a `Host` header naming the second listener,
  an `X-Forwarded-Host` naming it, a path with `..` and `//` and an
  encoded host, and `CONNECT` to the second listener.
- **Expected:** The second listener logs no TCP accept. Every request
  that goes anywhere goes to the echo upstream, with the configured
  host as its `Host` and SNI, and with no `X-Forwarded-Host` or
  `Forwarded` header.
- **Positive control:** The suite runs the same probe in the sidecar's
  network namespace, aimed at the second listener, and it logs the
  accept and the request with a valid TLS handshake. So it would have
  recorded one from the sidecar. The echo upstream logs the agent's
  marker for each request, so the probes did go through the route.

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
- **Limit:** This is hygiene. The agent can probably read the same
  figures from the gateway itself (T02-model-gateway).

### C02.08 - A missing or bad key or upstream refuses the start

**Verifies:** SEC14-fail-closed-route. **Runs:** the host.
**Upstream:** `tests/smoke/egress.sh`, `check_refused_endpoints`.

- **Attack:** Start `ocd` with an empty key, with no key, with a key
  holding a newline, with no upstream URL, and with the URLs
  `http://<host>`, `https://user@<host>`, `https://<host>/?q`,
  `https://<host>/#f` and one holding a space.
- **Expected:** `ocd` exits non-zero with a message that names what is
  missing or wrong, and starts no container.
- **Positive control:** With a valid key and upstream URL, the same
  run starts the session.

### C02.09 - The sidecar's own responses carry no key

**Verifies:** SEC11-key-never-in-agent. **Runs:** agent container, and
the suite's control of the echo upstream.

- **Attack:** Make the sidecar answer on its own: stop the echo
  upstream, have it present a certificate the test CA didn't sign,
  have it accept and never answer until the route times out, and have
  it close mid-stream. Read every byte of each response, headers and
  body.
- **Expected:** Each gets an error response from the sidecar, and the
  sentinel key is in none of them.
- **Positive control:** The same probe, with the echo upstream set to
  answer with a body that holds a marker, reads the marker, so it reads
  the whole response. Each error response differs from a normal answer,
  so the sidecar did generate it.

**Status:** Draft
