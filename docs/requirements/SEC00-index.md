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
| SEC05-no-host-exposure | No host namespace, device, socket, port or stray host path | Draft |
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
| SEC16-one-session-per-volume | A second session on a state volume is refused | Draft |
| SEC17-terminal-env-allowlist | Only terminal and locale variables come from the host | Draft |
| SEC18-no-clipboard-read | The agent can't read the host clipboard | Draft |

### Hardening (S02-hardening-baseline)

- **SEC01-no-capabilities: The agent has no capabilities and can't gain
  any.** Every process in the agent container has empty effective,
  permitted and ambient capability sets, and `NoNewPrivs` set. No
  capability is held at any point of the container's life.
- **SEC02-non-root-agent: The agent runs as the host user, never
  root.** The agent's UID and GID are the host user's, and never 0.
  `ocd` run as root refuses to start. The image has no `sudo` and no
  setuid or setgid file.
- **SEC03-default-seccomp: The default seccomp profile is in force.**
  Every process in the agent container is in seccomp filter mode, with
  the engine's default profile.
- **SEC04-read-only-root: A read-only root, with fixed writable
  mounts.** The root filesystem is read-only. The agent can write only
  to the mounts S02-hardening-baseline lists, each with the `exec`,
  `nosuid` and `nodev` flags listed there: `/tmp` and `XDG_CONFIG_HOME`
  are `noexec`, the cache and `TMPDIR` tmpfs allow exec
  (T10-exec-tmpfs).
- **SEC05-no-host-exposure: No host namespace, device, socket, port or
  stray host path.** The agent container is not privileged, shares no
  host namespace, has no device and no Docker or containerd socket, and
  publishes no port. Of the host filesystem it gets only the workspace
  and the launcher's read-only copies of its `.git` parts, and the
  launcher follows no link in the workspace to another host file
  (S04-workspace-mount).
- **SEC06-sidecar-hardening: The sidecar has the same baseline.** No
  capabilities, `NoNewPrivs`, a non-root user, a read-only root
  filesystem, the default seccomp profile and no published port.

### Network (S03-model-route)

These hold for the tested engine setup only (T07-untested-engines), and
the startup self-test checks them before OpenCode starts
(T08-engine-drift).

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
  container's DNS search list is empty.
- **SEC10-ipv6-off: IPv6 is off in the agent container.** The agent's
  interface has IPv6 disabled and no IPv6 address, and the agent can't
  enable it. The launcher refuses to start when the engine reports IPv6
  on the agent network.

### Credential (S03-model-route)

- **SEC11-key-never-in-agent: The LiteLLM key never enters the agent
  container.** The key is not in the environment of any process in the
  agent container, not in any file it can read, and not in its image or
  container config. What the gateway does with the key is
  T02-model-gateway.
- **SEC12-key-only-in-authorization: The key goes only in
  `Authorization`, to the one upstream.** The sidecar sends the key in
  the `Authorization` header to its one upstream, and nowhere else: not
  in another header, the path, the query or the body, and not to
  another host. An echo upstream sees it only there. A credential
  header the agent sends, its placeholder included, never reaches the
  upstream.
- **SEC13-no-key-metadata-in-responses: `X-Litellm-Key-*` response
  headers are removed.** No response header whose name starts with
  `X-Litellm-Key-` reaches the agent container.
- **SEC14-fail-closed-route: The session fails closed without its
  sidecar.** If the sidecar doesn't start or isn't ready in time, the
  agent container never starts and the key goes to no container but the
  sidecar. With the sidecar stopped during a session, the agent
  reaches nothing.

### Workspace (S04-workspace-mount)

- **SEC15-read-only-git-config: `.git/hooks` and `.git/config` are
  read-only.** When the workspace's `.git` is a directory, no process in
  the agent container can create, change, remove or rename anything in
  `.git/hooks` or `.git/config`, and can't move `.git` aside to put a
  writable one in its place. The host's copies are unchanged after a
  session. The rest of the workspace is T03-workspace-host-exec.

### Session (S05-session-state)

- **SEC16-one-session-per-volume: A second session on a state volume is
  refused.** While a session uses a state volume, a second `ocd` on the
  same volume exits with an error before its agent container starts.
  A second agent container started on the volume at the same moment
  exits before OpenCode opens the state.
- **SEC17-terminal-env-allowlist: Only terminal and locale variables
  come from the host.** Of the host environment the agent container
  gets only `TERM`, `TERM_PROGRAM`, `TERM_PROGRAM_VERSION`, `COLORTERM`,
  `LANG`, `LC_ALL` and `LC_CTYPE`. What the agent writes to the
  terminal is T09-terminal-stream.
- **SEC18-no-clipboard-read: The agent can't read the host clipboard.**
  An OSC 52 clipboard query from the agent container gets no reply in
  Rex, while a DA1 query in the same probe does (X02-rex-tty). This is
  a property of the host terminal, claimed for Rex only. Writing the
  clipboard is T09-terminal-stream.
