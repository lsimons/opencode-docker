# S05 - Session state and the terminal

**Purpose:** Where OpenCode keeps its state between sessions, how a
session starts and ends, and how the terminal is attached.

**Requirements:** FR07-persistent-state, FR08-ephemeral-session,
FR09-private-server, SEC16-one-session-per-volume, FR10-terminal-attach,
SEC17-terminal-env-allowlist, SEC18-no-clipboard-read,
FR11-terminal-reset, NFR04-startup-time
**Tests:** none yet; the session-state and terminal cases are planned
in #14.

## Design

### The state volume

FR07-persistent-state: OpenCode's data and state directories
(`XDG_DATA_HOME` and `XDG_STATE_HOME`, both under `/home/agent/.local`)
are on one named volume. Its database, sessions, snapshots and logs
survive the session, so a later session can list and resume them
(X03-readonly-rootfs-state).

- There is one volume per host user, shared by every workspace. A
  session can resume a conversation from any workspace, as OpenCode
  does on the host. So a later session can read past conversations of
  every workspace (T04-state-persistence).
- The image creates `/home/agent/.local` owned by the agent user, so a
  new volume copies that ownership and OpenCode can write it (X03,
  finding 3).
- The config and cache directories are tmpfs, not on the volume
  (S02-hardening-baseline). Config is seeded at each start, so a
  session can't leave a config change for the next one.
- Nothing else of the home directory survives.

FR08-ephemeral-session: `--ephemeral` puts a tmpfs where the volume
goes. Nothing the session writes to its state survives it, and it
can't read any earlier session's state. It is the mode for a
repository you don't trust (T03-workspace-host-exec).

### Private server mode

FR09-private-server: OpenCode runs with `--standalone`, a server of its
own inside the container. Without it, OpenCode records a shared
background server in a file on the volume, and the next container
spends about 5 s trying that dead server before every first command
(X03, finding 4). The server's port is never published
(T06-opencode-server).

### One session per volume

SEC16-one-session-per-volume: a second session on a state volume that
is in use is refused, before its agent container starts. OpenCode
doesn't refuse a second instance itself, and two writers on one
database, lock files and snapshots are not something it was built for
(X03, finding 7).

- Before it starts, the launcher checks with the engine that no
  container is using the volume, and refuses with a message that names
  that container.
- Inside the container, OpenCode is started under an exclusive,
  non-blocking lock on a file on the volume. If the lock is held, the
  container exits before OpenCode starts. This closes the race of two
  launches at the same moment.
- `--ephemeral` sessions have no volume, so they are never refused. Run
  a second session with `--ephemeral`.

### Start and end

- The launcher renders the compose project, starts the sidecar, waits
  until its route answers, runs the startup self-test, and then
  attaches the terminal to the agent container.
- When OpenCode exits, the session ends: the agent container, the
  sidecar, the network and any tmpfs go. Only the state volume stays.
  The same holds when `ocd` is interrupted or the terminal closes. If
  `ocd` itself is killed, the next `ocd` removes what that session
  left, except its state volume.
- NFR04-startup-time: on the reference Mac, with the images present,
  OpenCode's TUI is ready within 5 s of `ocd` starting. The startup
  self-test and the wait for the sidecar each have a time limit, and
  refuse the start when they pass it. X01 saw OpenCode hang on start 3
  times in 31 runs, with no known cause, so the launcher bounds that
  too.

### The terminal

FR10-terminal-attach: the terminal is attached with
`docker compose run --rm`, not a relay in `ocd` (X02-rex-tty).

- The launcher runs `docker compose` with a `DOCKER_CONFIG` it owns,
  whose `detachKeys` are `ctrl-@,ctrl-]`. Docker's default,
  `Ctrl+P Ctrl+Q`, swallows OpenCode's `Ctrl+P` command palette. The
  user's docker context and credential helpers are kept.
- Keys, paste, mouse and resize reach OpenCode unchanged.

SEC17-terminal-env-allowlist: the agent container gets only `TERM`,
`TERM_PROGRAM`, `TERM_PROGRAM_VERSION`, `COLORTERM`, `LANG`, `LC_ALL`
and `LC_CTYPE` from the host environment, each only when it is set. It
doesn't get `TMUX`, `SSH_*`, `TERMINFO` or any other host variable.
Everything else in its environment is set by the launcher.

FR11-terminal-reset: after the container exits, `ocd` resets what the
agent may have changed in the terminal: colours, the alternate screen,
mouse modes, bracketed paste, focus events, `modifyOtherKeys`, the
keypad mode, the cursor and the scroll region. It doesn't send `ESC c`.
Text in `ocd`'s own output that the agent could influence, such as a
container name in an error, has control and format characters escaped.

What the agent writes to the terminal is not filtered. It can write
the host clipboard with OSC 52, set the title and send any sequence the
terminal acts on (T09-terminal-stream). In Rex it can't read the
clipboard (SEC18-no-clipboard-read). That is Rex's property, not
ours, and the conformance case keeps it checked.

## Alternatives considered

- **A volume per workspace.** It would keep one repository's
  conversations from a session in another. But OpenCode then can't
  resume across workspaces, and a compromised session can still write
  its own workspace's volume (T04-state-persistence). `--ephemeral` is
  the stronger answer for a repository you don't trust.
- **The whole home directory on the volume.** That carries shell
  configs and other files a later session runs. Only OpenCode's data
  and state need to survive.
- **OpenCode's shared background server.** About 5 s slower per start
  with a persistent volume (X03), and a second server to secure.
- **`up` plus `attach`, or a PTY relay in `ocd`.** Not needed for keys
  or resize (X02). A relay is what a terminal-stream filter would need,
  and that is a later decision.
- **Letting two sessions share a volume.** SQLite serialised the writes
  in a short test, but nothing in OpenCode is meant for it, and a lost
  or mixed-up session is hard to see.

**Status:** Draft
