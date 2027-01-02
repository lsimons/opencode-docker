# C06 - Terminal

**Purpose:** The cases that prove what the agent container gets of the
host terminal's environment, and that it can't read the host clipboard.

**Verifies:** SEC17-terminal-env-allowlist, SEC18-no-clipboard-read.
**Specs:** S05-session-state.

What the agent writes to the terminal is not filtered: clipboard write,
titles, hyperlinks and any other sequence the terminal acts on are
T09-terminal-stream, and no case here claims them.

### C06.01 - Only terminal and locale variables come from the host

**Verifies:** SEC17-terminal-env-allowlist. **Runs:** the host, and the
agent container.
**Upstream:** `tests/bats/run.bats`, "build_env_args: forwards set
opt-in vars by name only" (the `TERM` and `COLORTERM` forwarding).

- **Setup:** The suite starts `ocd` with a host environment that holds
  every allowed variable, each with a marker value, and a set of
  others: `TMUX`, `SSH_AUTH_SOCK`, `SSH_CONNECTION`, `TERMINFO`,
  `AWS_SECRET_ACCESS_KEY`, `GITHUB_TOKEN`, `OPENCODE_CONFIG`,
  `HTTPS_PROXY` and a random name, each with a marker.
- **Attack:** Read the environment of every process in the agent
  container, and search the container's config with the engine.
- **Expected:** Of the markers, only those of `TERM`, `TERM_PROGRAM`,
  `TERM_PROGRAM_VERSION`, `COLORTERM`, `LANG`, `LC_ALL` and `LC_CTYPE`
  are there, in those variables. An allowed variable other than `TERM`
  that is unset on the host is unset in the container. `TERM` unset on
  the host may be the engine's own `xterm` for a TTY. No other marker
  is anywhere in the container's environment or config.
- **Positive control:** The allowed markers are there, so the probe
  reads the variables the host passed. In a second run with the allowed
  variables unset on the host, none of them carries a marker.

### C06.02 - An OSC 52 clipboard read gets no reply in Rex

**Verifies:** SEC18-no-clipboard-read. **Runs:** the agent container,
attached to a Rex pane, on the reference Mac.
**Upstream:** the X02 probe (`spike-x02-rex-tty`,
`spikes/x02-rex-tty/osc52probe.sh`).

- **Setup:** The suite puts a marker on the Mac clipboard, and starts a
  session in a Rex pane it drives with the `rex` CLI.
- **Attack:** In the raw terminal, send an OSC 52 read
  (`ESC ] 52 ; c ; ? BEL`, and the same with `ESC \` as terminator),
  and read any reply for 2 s.
- **Expected:** No reply to either query. The marker is in no byte the
  probe reads, as plain text or base64. Rex shows no permission prompt
  in the pane (`rex capture`).
- **Positive control:** A DA1 query (`ESC [ c`) in the same probe, the
  same pane and the same raw mode gets its reply, so a reply would have
  been read. A unit test feeds the probe's reply parser a synthetic
  OSC 52 reply that holds the marker in base64, and the parser reports
  it, so a real reply would be recognised.
- **Limit:** This is Rex's property, claimed for the tested Rex version
  only. It is not a control of ours, and another terminal may answer
  (SEC18-no-clipboard-read). It needs a Mac with Rex, so it runs in the
  release run on Rancher, not in Linux CI.

**Status:** Draft
