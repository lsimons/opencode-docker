# FR00 - Functional requirements

**Purpose:** What the sandbox must do for the person using it.

Each requirement is a definition in this index
(S01-spec-based-development, "Documents and IDs"). The spec that
decides each one is named in its definition.

| ID | Description | Status |
|----|-------------|--------|
| FR01-init-process | An init process reaps children | Draft |
| FR02-model-route | OpenCode reaches LiteLLM through one sidecar route | Draft |
| FR03-key-from-host | The launcher reads the LiteLLM key on the host | Draft |
| FR04-offline-opencode | OpenCode needs no network beyond the model route | Draft |
| FR05-workspace-mount | One workspace, mounted at its physical path | Draft |
| FR06-workspace-ownership | Files in the workspace are owned by the host user | Draft |
| FR07-persistent-state | OpenCode's state survives the session | Draft |
| FR08-ephemeral-session | `--ephemeral` keeps no state | Draft |
| FR09-private-server | OpenCode runs a private server | Draft |
| FR10-terminal-attach | The terminal is attached with launcher-owned detach keys | Draft |
| FR11-terminal-reset | The terminal is reset on exit | Draft |

- **FR01-init-process: An init process reaps children.** PID 1 in the
  agent container is the engine's init. It reaps orphaned processes and
  passes signals on (S02-hardening-baseline).
- **FR02-model-route: OpenCode reaches LiteLLM through one sidecar
  route.** OpenCode's provider `baseURL` points at a plain-HTTP route
  on the sidecar, which forwards each request to one fixed HTTPS
  upstream, keeping its path prefix and verifying its certificate. A
  chat works end to end (S03-model-route).
- **FR03-key-from-host: The launcher reads the LiteLLM key on the
  host.** From 1Password or from the environment of `ocd`, and gives it
  to the sidecar only. A missing or empty key, or a missing upstream
  URL, refuses the start before any container starts
  (S03-model-route).
- **FR04-offline-opencode: OpenCode needs no network beyond the model
  route.** The models catalog fetch and autoupdate are off, sharing is
  disabled, and the catalog is baked into the image. M1 configures no
  plugins (S03-model-route).
- **FR05-workspace-mount: One workspace, mounted at its physical
  path.** `ocd [dir]` mounts `dir`, or the current directory,
  read-write at `/workspaces/<basename>`, with symbolic links resolved,
  and starts OpenCode there. A path that isn't a directory, an empty
  basename, the home directory and a path with a control character are
  refused before any container starts (S04-workspace-mount).
- **FR06-workspace-ownership: Files in the workspace are owned by the
  host user.** A file the agent creates in the workspace is owned on
  the host by the user who ran `ocd`, with that user's group
  (S04-workspace-mount).
- **FR07-persistent-state: OpenCode's state survives the session.**
  OpenCode's data and state directories are on one named volume per
  host user, shared by all workspaces, so a later session can list and
  resume earlier ones. Config and cache are not kept
  (S05-session-state).
- **FR08-ephemeral-session: `--ephemeral` keeps no state.** The state
  directories are a tmpfs. The session reads no earlier state, and
  nothing it writes there survives it (S05-session-state).
- **FR09-private-server: OpenCode runs a private server.** OpenCode is
  started with `--standalone`, so no shared background server is
  recorded on the volume (S05-session-state).
- **FR10-terminal-attach: The terminal is attached with launcher-owned
  detach keys.** The launcher attaches with `docker compose run --rm`
  and a `DOCKER_CONFIG` of its own whose detach keys OpenCode doesn't
  bind, so `Ctrl+P` reaches OpenCode. The user's docker context and
  credential helpers are kept (S05-session-state).
- **FR11-terminal-reset: The terminal is reset on exit.** After the
  container exits, `ocd` resets the terminal modes the agent could have
  changed, and escapes control and format characters in text of its own
  that the agent could influence (S05-session-state).
