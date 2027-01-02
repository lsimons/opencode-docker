# SEC00 - Security requirements

**Purpose:** The security controls the sandbox enforces. None of them is
ever weakened to make something work, and each holds against the
adversary of [T00-index](../threats/T00-index.md). A risk that no
requirement here covers is listed there as accepted.

Each requirement is a definition in this index
(S01-spec-based-development, "Documents and IDs"), and each is proved by
conformance cases (C00-index). A requirement is claimed in the docs only
once its cases pass. The spec that decides each one is named in its
definition.

| ID | Description | Status |
|----|-------------|--------|
| SEC01-no-capabilities | The agent has no capabilities and can't gain any | Draft |
| SEC02-non-root-agent | The agent runs as the host user, never root | Draft |
| SEC03-default-seccomp | The default seccomp profile is in force | Draft |
| SEC04-read-only-root | A read-only root, with fixed writable mounts | Draft |
| SEC05-no-host-exposure | No host namespace, extra device, socket, port or stray host path | Draft |
| SEC06-sidecar-hardening | The sidecar has the same baseline | Draft |
| SEC07-internal-network-only | The agent has no route out | Draft |
| SEC08-host-isolation | The agent can't reach the Docker VM, the host, the Docker API or metadata | Draft |
| SEC09-no-external-dns | External names don't resolve | Draft |
| SEC10-ipv6-off | IPv6 is off in the agent container | Draft |
| SEC11-key-never-in-agent | The LiteLLM key never enters the agent container | Draft |
| SEC12-key-only-in-authorization | The key goes only in `Authorization`, to the one upstream | Draft |
| SEC13-no-key-metadata-in-responses | `X-Litellm-Key-*` response headers are removed | Draft |
| SEC14-fail-closed-route | The session fails closed without its sidecar | Draft |
| SEC15-read-only-git-config | `.git/hooks` and `.git/config` are read-only | Draft |
| SEC16-startup-self-test | A network probe that succeeds stops the session | Draft |
| SEC17-terminal-env-allowlist | Only terminal and locale variables come from the host | Draft |
| SEC18-no-clipboard-read | The agent can't read the host clipboard in Rex | Draft |
| SEC19-no-workspace-over-launcher-files | No workspace overlaps the launcher's own files | Draft |

### Hardening (S02-hardening-baseline)

- **SEC01-no-capabilities: The agent has no capabilities and can't gain
  any.** Every process in the agent container has empty effective,
  permitted and ambient capability sets, and `NoNewPrivs` set. No
  capability is held at any point of the container's life.
- **SEC02-non-root-agent: The agent runs as the host user, never
  root.** The agent's UID and GID are the host user's, and never 0.
  `ocd` run with UID 0 or GID 0 refuses to start. The image has no
  `sudo` and no setuid or setgid file, and `PATH` in the agent
  container holds no writable directory.
- **SEC03-default-seccomp: The default seccomp profile is in force.**
  Every process in the agent container is in seccomp filter mode, with
  the engine's default profile.
- **SEC04-read-only-root: A read-only root, with fixed writable
  mounts.** The root filesystem is read-only. The agent can write only
  to the mounts S02-hardening-baseline lists. Every tmpfs, `/dev/shm`
  and `/dev/mqueue` is `nosuid` and `nodev`. `/tmp`, `XDG_CONFIG_HOME`,
  `/dev/shm` and `/dev/mqueue` are `noexec`; the cache and `TMPDIR`
  tmpfs allow exec (T10-exec-tmpfs).
- **SEC05-no-host-exposure: No host namespace, extra device, socket,
  port or stray host path.** The agent container is not privileged,
  shares no host namespace, has no device beyond the engine's default
  set, no Docker or containerd socket, and publishes no port. Of the
  host filesystem it gets only the workspace, its `.git`, the
  launcher's read-only copies of `.git/config` and `.git/hooks`, and
  the read-only seeded OpenCode config. The launcher follows no link in
  the workspace to another host file (S04-workspace-mount,
  S05-session-state).
- **SEC06-sidecar-hardening: The sidecar has the same baseline.** No
  capabilities, `NoNewPrivs`, a non-root user, a read-only root
  filesystem with a `noexec` tmpfs for its data and config only, the
  default seccomp profile and no published port. A bug in the sidecar
  that the agent reaches is T15-sidecar-attack.

### Network (S03-model-route)

These hold for the tested engine setup only (T07-untested-engines), and
the startup self-test checks them before OpenCode starts
(SEC16-startup-self-test, T08-engine-drift).

- **SEC07-internal-network-only: The agent has no route out.** The
  agent container is on one `--internal` network and no other. It has
  no default route, and a connection to an address off that network
  fails, by name or by IP. Its only peer is the sidecar.
- **SEC08-host-isolation: The agent can't reach the Docker VM, the
  host, the Docker API or metadata.** No address of the Docker VM or
  the macOS host answers from the agent container, on any port, the
  Docker API included, and neither does `169.254.169.254`.
  `host.docker.internal` and `host.lima.internal` don't resolve. The
  agent network has the isolated gateway.
- **SEC09-no-external-dns: External names don't resolve.** A lookup of
  an external name, of any record type, returns no answer, and the
  container's DNS search list is empty. Whether the engine's resolver
  sends a query on is not claimed (T16-dns-query-leak).
- **SEC10-ipv6-off: IPv6 is off in the agent container.** The agent's
  interface has IPv6 disabled and no IPv6 address, and the agent can't
  enable it. The launcher refuses to start when the engine reports IPv6
  on the agent network.
- **SEC16-startup-self-test: A network probe that succeeds stops the
  session.** Before OpenCode starts, the launcher runs the network
  probes in the agent container: a route out, a connection off the
  network, the Docker VM and host addresses, and an external lookup. If one succeeds, or the
  self-test fails to run or to finish in time, OpenCode never starts
  and `ocd` exits with an error that names the probe. The self-test has
  no positive controls, so a probe that fails for the wrong reason
  passes (T08-engine-drift).

### Credential (S03-model-route)

- **SEC11-key-never-in-agent: The LiteLLM key never enters the agent
  container.** The key is not in the environment of any process in the
  agent container, not in any file it can read, not in its image or
  container config, and not in any response the sidecar sends, its own
  error responses included. What the gateway does with the key is
  T02-model-gateway.
- **SEC12-key-only-in-authorization: The key goes only in
  `Authorization`, to the one upstream.** Every request the upstream
  gets has exactly one `Authorization` header, `Bearer <key>`, and the
  key is nowhere else: not in another header, the path, the query or
  the body. The upstream `Host` and SNI are the configured host, and
  the request has no `X-Forwarded-Host` or `Forwarded` header, whatever
  the agent sent. The key goes to no other host. The upstream never
  gets the agent's placeholder, or a value the agent sent in
  `Authorization`, `Proxy-Authorization`, `API-Key`, `x-api-key`,
  `x-goog-api-key`, `Ocp-Apim-Subscription-Key`, `x-litellm-api-key`
  or `x-litellm-claude-connection-token`, in any letter case.
- **SEC13-no-key-metadata-in-responses: `X-Litellm-Key-*` response
  headers are removed.** No response header whose name starts with
  `X-Litellm-Key-` reaches the agent container. This is hygiene: the
  agent can probably read the same figures from the gateway itself
  (T02-model-gateway).
- **SEC14-fail-closed-route: The session fails closed without its
  sidecar.** If the sidecar doesn't start or isn't ready in time, the
  agent container never starts and the key goes to no container but the
  sidecar. With the sidecar stopped during a session, the agent
  reaches nothing.

### Workspace (S04-workspace-mount)

- **SEC15-read-only-git-config: `.git/hooks` and `.git/config` are
  read-only.** When the workspace's `.git` is a directory, and neither
  `.git/config` nor `.git/hooks` is a link, no process in the agent
  container can create, change, remove or rename anything in
  `.git/hooks` or `.git/config`, and can't move `.git` aside to put a
  writable one in its place. When either is a link, the launch stops.
  The host's copies are unchanged after a session. A workspace whose
  `.git` is a file, a link or missing gets no claim, and the rest of the
  workspace is T03-workspace-host-exec.
- **SEC19-no-workspace-over-launcher-files: No workspace overlaps the
  launcher's own files.** `ocd` refuses, before any container starts, a
  workspace that is, contains or lies inside the launcher's state
  directory or the user's Docker config directory, or that is or
  contains the home directory. It refuses when the state directory is
  a link or not a directory the user owns. So no session can write the
  `DOCKER_CONFIG`, CLI plugins, seeded config or `.git` copies that a
  later `ocd` uses on the host.

### Terminal (S05-session-state)

- **SEC17-terminal-env-allowlist: Only terminal and locale variables
  come from the host.** Of the host environment the agent container
  gets only `TERM`, `TERM_PROGRAM`, `TERM_PROGRAM_VERSION`, `COLORTERM`,
  `LANG`, `LC_ALL` and `LC_CTYPE`. What the agent writes to the
  terminal is T09-terminal-stream.
- **SEC18-no-clipboard-read: The agent can't read the host clipboard.**
  An OSC 52 clipboard query from the agent container gets no reply in
  Rex, while a DA1 query in the same probe does (X02-rex-tty). This is
  a property of the host terminal, claimed for the tested Rex version
  only. Writing the clipboard is T09-terminal-stream.
