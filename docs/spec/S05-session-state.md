# S05 - Session state and the terminal

**Purpose:** Where OpenCode keeps its state between sessions, how a
session starts and ends, and how the terminal is attached.

**Requirements:** FR07-persistent-state, FR08-ephemeral-session,
FR09-private-server, FR12-session-cleanup, FR13-one-session-per-volume,
FR15-sidecar-exit-reported,
FR10-terminal-attach, SEC17-terminal-env-allowlist,
SEC18-no-clipboard-read, FR11-terminal-reset, NFR04-startup-time
**Tests:** C05-session-state, C06-terminal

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
- The image creates `/home/agent/.local` as a mount point (X03,
  finding 3). X03 made it for UID 1000, and a new volume copied that
  owner. With no root phase, nothing can change the owner later. How
  the volume is made writable for another host UID, such as the
  reference Mac's 501, is open: X06-host-uid.
- Config and cache are tmpfs (S02-hardening-baseline), and nothing
  else of the home directory survives.
- **The seeded config.** At each start the launcher writes OpenCode's
  config (the provider, the placeholder key, `autoupdate`, `share`) to
  a file in its state directory, mounted read-only, with
  `OPENCODE_CONFIG` pointing at it. It holds no key.

FR08-ephemeral-session: `--ephemeral` puts a tmpfs where the volume
goes. Nothing the session writes to its state survives it, and it
can't read any earlier session's state. It is the mode for a
repository you don't trust (T03-workspace-host-exec).

### Private server mode

FR09-private-server: OpenCode runs with `--standalone`. Without it, it
records a shared background server on the volume, and the next
container spends about 5 s trying that dead server (X03, finding 4).
The server's port is never published (T06-opencode-server).

### One session per volume

FR13-one-session-per-volume: a second session on a state volume that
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
- `--ephemeral` sessions have no volume, so the volume check never
  refuses them. Run a second session with `--ephemeral`, on another
  workspace (S04-workspace-mount).
- This protects the state from a second, benign launch, not from the
  adversary: a session owns the lock file and the database, and can
  remove or corrupt them (T04-state-persistence).

### The launcher's state directory

`ocd` keeps what it writes on the host in one directory,
`$XDG_STATE_HOME/opencode-docker` (by default
`~/.local/state/opencode-docker`): the `DOCKER_CONFIG` below, the
seeded config, and the copies of `.git/config` and `.git/hooks`
(S04-workspace-mount). Each session has its own subdirectory, removed
when the session ends. `ocd` refuses to start when the directory is a
link, or is not a directory the user owns. No workspace may overlap it
(SEC19-no-workspace-over-launcher-files).

### Start and end

- The launcher renders the compose project, starts the sidecar, waits
  until its route answers, runs the startup self-test, and then
  attaches the terminal to the agent container.
- When OpenCode exits, the session ends: the agent container, the
  sidecar, the network, any tmpfs and the session's subdirectory of the
  state directory go. Only the state volume stays. The same holds when
  `ocd` is interrupted or the terminal closes.
- FR12-session-cleanup: each container and network of a session is
  labelled with the session ID, host name and `ocd` PID. If `ocd` is
  killed, the next `ocd` removes what that session left, except its
  volume, once no agent container of it runs and its PID is not
  running on this host. It never removes a live session's resources,
  and keeps what it can't decide on. An agent container left running
  counts as live; `ocd` names it.
- FR15-sidecar-exit-reported: if the sidecar exits during a session,
  `ocd` says so once, with
  what stops working, and prints its exit code and last log lines at
  the end. It never restarts it.
- NFR04-startup-time: the wait for the sidecar and the self-test each
  have a 30 s limit, and the start is refused when one passes it. On
  the reference Mac, with the images present, `ocd` attaches the
  terminal within 5 s. OpenCode's own start is not bounded: `ocd` sees
  nothing of the TUI. X01 saw it hang 3 times in 31 runs, cause
  unknown; the user then interrupts.

### The terminal

FR10-terminal-attach: the terminal is attached with
`docker compose run --rm`, not a relay in `ocd` (X02-rex-tty).

- `docker compose` runs with a `DOCKER_CONFIG` in the state directory,
  rebuilt each run, with `detachKeys` `ctrl-@,ctrl-]`. Docker's
  default, `Ctrl+P Ctrl+Q`, swallows OpenCode's `Ctrl+P`. It keeps the
  user's context and credential helper, and takes contexts and CLI
  plugins from the user's Docker config directory.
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
clipboard (SEC18-no-clipboard-read). That is a property of the tested
Rex version, not ours, and the conformance case keeps it checked.

## Alternatives considered

- **A volume per workspace.** It would keep one repository's
  conversations from a session in another. But OpenCode then can't
  resume across workspaces, and a compromised session can still write
  its own workspace's volume (T04-state-persistence). `--ephemeral` is
  the stronger answer for a repository you don't trust.
- **The whole home directory on the volume.** That carries shell
  configs and other files a later session runs. Only OpenCode's data
  and state need to survive.
- **`up` plus `attach`, or a PTY relay in `ocd`.** Not needed for keys
  or resize (X02). A relay is what a terminal-stream filter would need,
  and that is a later decision.
- **Letting two sessions share a volume.** SQLite serialised the writes
  in a short test, but nothing in OpenCode is meant for it, and a lost
  or mixed-up session is hard to see.

**Status:** Draft
