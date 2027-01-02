# S02 - Hardening baseline

**Purpose:** The process and filesystem controls of the agent container
and the sidecar, in every session.

**Requirements:** SEC01-no-capabilities, SEC02-non-root-agent,
SEC03-default-seccomp, SEC04-read-only-root, SEC05-no-host-exposure,
SEC06-sidecar-hardening, FR01-init-process, NFR02-resource-limits,
NFR01-apple-silicon-docker
**Tests:** none yet; the hardening cases are planned in #14.

## Design

The adversary of T00-index runs code as the agent user. This spec keeps
that user from gaining privileges in the container, and limits where it
can write and run files. Every control here is fixed: no flag or config
turns one off (AGENTS.md, "Security").

### The agent process

- **No capabilities** (SEC01-no-capabilities). The agent container
  drops every capability and adds none. Its processes have an empty
  effective, permitted and ambient set. `no-new-privileges` is set, so
  a setuid or file-capability binary gains nothing.
- **No root phase.** The container starts as the agent user. No
  entrypoint runs as root first and drops to a user later, so no setup
  capability is ever held in the container.
- **Non-root** (SEC02-non-root-agent). The agent user has the host
  user's UID and GID (FR06-workspace-ownership), and that UID is never
  0: `ocd` refuses to start when it runs as root. The image has no
  `sudo` and no other setuid or setgid file.
- **Default seccomp** (SEC03-default-seccomp). The engine's default
  seccomp profile is in force, in filter mode. The launcher never sets
  `seccomp=unconfined` and ships no profile of its own.
- **An init process** (FR01-init-process). PID 1 is the engine's init
  (`--init`). It reaps orphaned children and passes signals on, so the
  tool processes OpenCode starts don't pile up as zombies.

### The filesystem

The root filesystem is read-only (SEC04-read-only-root). The agent can
write only to the mounts below. The mount flags are part of the
control, and the conformance suite checks them.

| Path | Mount | Exec | Why it is writable |
|---|---|---|---|
| `/` | image, read-only | yes | |
| `/workspaces/<name>` | bind mount (S04-workspace-mount) | yes | the agent's work |
| `/home/agent/.local` (`XDG_DATA_HOME`, `XDG_STATE_HOME`) | state volume or tmpfs (S05-session-state) | yes | OpenCode's database, logs and snapshots |
| `/home/agent/.config` (`XDG_CONFIG_HOME`) | tmpfs | **no** | OpenCode writes `service.json`; the launcher seeds config |
| `/home/agent/.cache` (`XDG_CACHE_HOME`) | tmpfs | yes | OpenCode unpacks and runs its `opencode-pty` helper |
| `/home/agent/tmp` (`TMPDIR`) | tmpfs | yes | Bun unpacks and loads native libraries |
| `/tmp` | tmpfs | **no** | OpenCode's pty sockets, at a hardcoded path |
| `/dev/shm` | the engine's default | **no** | |

- Every tmpfs mount is `nosuid` and `nodev`.
- Exec on the cache and `TMPDIR` tmpfs was decided on 2027-01-01
  (X03-readonly-rootfs-state). Without it OpenCode loses its file
  watcher and pty helper, and shows no error. The agent can run files
  it writes there, as it can in the workspace: T10-exec-tmpfs.
- The state volume allows exec; X03 did not test it `noexec`. What a
  session leaves there is T04-state-persistence.
- Each of these paths exists in the image, writable by the agent user,
  so the engine never creates a mount point owned by root (X03,
  finding 3).
- `HOME` is `/home/agent`. The rest of the home directory is read-only.

### No way to the host

SEC05-no-host-exposure: the agent container is never privileged and
shares no host namespace (network, PID, IPC or UTS). It gets no device,
no Docker or containerd socket, and no host path other than the
workspace and the launcher's read-only copies (S04-workspace-mount). It
publishes no port, so OpenCode's own server is reachable only from
inside the container (T06-opencode-server).

### The sidecar

SEC06-sidecar-hardening: the sidecar holds the LiteLLM key and parses
every byte the agent sends it, so it gets the same baseline: no
capabilities, `no-new-privileges`, a non-root user, a read-only root
filesystem, the default seccomp profile and no published port. It
listens on an unprivileged port, so it needs no `NET_BIND_SERVICE`. A
proxy bug that gives the adversary code execution in the sidecar gives
it the key too: T13-trusted-components.

### Resource limits

NFR02-resource-limits: the agent container has a pids limit of 1024 and
a memory limit of 4 GiB, swap included. Its tmpfs mounts count against
that limit. This keeps a runaway build or fork loop from taking the
Docker VM down with it. It is hygiene, not a claim
(T11-resource-exhaustion). X03 measured OpenCode's TUI at 361 MB.

### What is left

All of this holds only while the kernel and runc hold
(T05-shared-kernel). The agent can still run anything it writes to an
exec mount, and use all the CPU the Docker VM has.

## Alternatives considered

- **Start as root, fix ownership, then drop to the host UID.** This is
  the usual way to make bind-mounted files come out owned by the host
  user. It needs `CHOWN`, `SETUID` and `SETGID` at start, and a
  privileged entrypoint that walks the state volume. Starting as the
  host UID needs neither.
- **Root runs with no capabilities.** Possible, but every
  file-permission check in the container becomes moot. `ocd` refuses
  instead.
- **`noexec` on the cache and `TMPDIR` tmpfs.** OpenCode then degrades
  without saying so (X03, finding 2). Rejected by the maintainer.
- **A custom seccomp profile.** It needs a list of the syscalls
  OpenCode, Bun and every tool they run use, and it breaks quietly when
  that list changes. The default profile already blocks `mount`, `bpf`,
  `keyctl` and new user namespaces for a process without capabilities.
  Revisit with gVisor (docs/strategy.md, "Later").
- **User-namespace remapping.** It needs engine configuration the
  launcher doesn't own, and the agent is already non-root.
- **A larger memory limit, or none.** OpenCode fits well inside 4 GiB,
  and the limit keeps the Docker VM usable for the sidecar and the
  user's other containers.

**Status:** Draft
