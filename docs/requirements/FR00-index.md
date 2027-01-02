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
| FR12-session-cleanup | What a killed session left is removed, and nothing of a live one | Draft |
| FR13-one-session-per-volume | A second session on a state volume is refused | Draft |
| FR14-git-without-local-config | Git works in the session without writing its config | Draft |
| FR15-sidecar-exit-reported | A sidecar that exits during a session is reported | Draft |

- **FR01-init-process: An init process reaps children.** PID 1 in the
  agent container is the engine's init. It reaps orphaned processes and
  passes signals on (S02-hardening-baseline).
- **FR02-model-route: OpenCode reaches LiteLLM through one sidecar
  route.** OpenCode's provider `baseURL` points at a plain-HTTP route
  on the sidecar, which forwards each request to one fixed HTTPS
  upstream, keeping its path prefix. The upstream `Host`, the SNI and
  the certificate check use the configured host. The sidecar trusts its
  image's public roots and, when the user names one, a CA file that
  `ocd` reads on the host. A chat works end to end (S03-model-route).
- **FR03-key-from-host: The launcher reads the LiteLLM key on the
  host.** From 1Password or from the environment of `ocd`, and gives it
  to the sidecar only, by variable name. The upstream URL comes from
  the environment of `ocd`. A missing or empty key, a key with
  whitespace or a control character, a missing URL, or a URL that
  isn't `https://<host>[:<port>][/<path>]` refuses the start before any
  container starts (S03-model-route).
- **FR04-offline-opencode: OpenCode needs no network beyond the model
  route.** With the seeded config, the models catalog fetch and
  autoupdate are off, sharing is disabled, the catalog is baked into
  the image, and there are no plugins. What a workspace `opencode.json`
  adds fails closed (S03-model-route).
- **FR05-workspace-mount: One workspace, mounted at its physical
  path.** `ocd [dir]` mounts `dir`, or the current directory,
  read-write at `/workspaces/<basename>`, with symbolic links resolved,
  and starts OpenCode there. A path that isn't a directory, an empty
  basename and a path with a control character are refused before any
  container starts, and so is a workspace that overlaps another
  running session's. The mounted path is printed when it differs from the one
  given (S04-workspace-mount).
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
  bind, so `Ctrl+P` reaches OpenCode. It lives in the launcher's state
  directory and is rebuilt each run. The user's docker context and
  credential helper are kept (S05-session-state).
- **FR11-terminal-reset: The terminal is reset on exit.** After the
  container exits, `ocd` resets the terminal modes the agent could have
  changed, and escapes control and format characters in text of its own
  that the agent could influence (S05-session-state).
- **FR12-session-cleanup: What a killed session left is removed, and
  nothing of a live one.** The next `ocd` removes the containers and
  network of a session whose `ocd` was killed, once no agent container
  of it runs and its `ocd` PID is gone on this host. It keeps what it
  can't decide on, and the state volume (S05-session-state).
- **FR13-one-session-per-volume: A second session on a state volume is
  refused.** While a session uses a state volume, a second `ocd` on it
  exits with an error before its agent container starts, and a second
  agent container started on it at the same moment exits before
  OpenCode opens the state. This protects against a benign second
  launch, not against the adversary (T04-state-persistence;
  S05-session-state).
- **FR14-git-without-local-config: Git works in the session without
  writing its config.** The image's system git config sets
  `branch.autoSetupMerge = false`, so creating a branch doesn't try to
  write tracking to the read-only `.git/config` (S04-workspace-mount).
- **FR15-sidecar-exit-reported: A sidecar that exits during a session
  is reported.** `ocd` says once that the sidecar stopped and what
  stops working, prints its exit code and last log lines when the
  session ends, and never restarts it (S05-session-state).
