# X02 - Rex TTY through `docker compose run`

**Question:** Do keys, resize and the `Ctrl+X` leader work in Rex when
OpenCode runs through `docker compose run`?

**Answer: yes, with one condition.** Everything tested works. The one
condition: Docker's default detach sequence `Ctrl+P Ctrl+Q` clashes with
OpenCode's `Ctrl+P` command palette. The launcher must set its own
`detachKeys` in a `DOCKER_CONFIG` that it owns.

The launcher can attach the terminal with `docker compose run --rm`.
It does not need `up` plus `attach`, or a PTY relay in `ocd`.

Spike code and raw results:
[`spikes/x02-rex-tty/` at 31cd791](https://github.com/lsimons/opencode-docker/tree/31cd791bc91fd268744e251a4af1220312be028f/spikes/x02-rex-tty)
(branch `spike/x02-rex-tty`).

## Versions

Apple Silicon Mac. Rex 1.0.2 app. Rancher Desktop (`rdctl` 1.25.0).
Docker server 29.9.2, client 29.9.3-rd, Compose v5.7.0. OpenCode 2.7.0,
the linux-arm64 binary from `opencode.ai/files/bin/2.7.0/` (it is not
on npm; the `opencode-ai` package stops at 1.19.x). The host terminal
environment is `TERM=xterm-256color`, `COLORTERM=truecolor` and
`TERM_PROGRAM=rex`.

## How it was tested

The container ran with no network, all capabilities dropped,
`no-new-privileges`, `init` and a non-root UID. Two methods were used:

- **Automated.** An agent drove Rex from its own session with
  `rex run`, `rex send-key`, `rex send`, `rex api call block.event`
  (paste) and `rex capture`, and read terminal state with
  `rex block call ... modes | size | process`. It checked bytes with a
  raw key logger inside the container, and checked the OpenCode TUI from
  the screen it drew.
- **By hand.** The maintainer checked what the CLI can't drive: live
  resize, Cmd+V, mouse selection and scrolling.

## Results

| Check | Result |
|---|---|
| Letters, Enter, Tab, Backspace, Esc, arrows, Home/End/PgUp/Del, F-keys | correct bytes in the container |
| Ctrl (`x a c z`), Alt (`b`, Enter), Shift+Tab, Ctrl+Left | correct bytes |
| Shift+Enter, Ctrl+Enter | sent as xterm modifyOtherKeys sequences (`CSI 27;2;13~`, `CSI 27;5;13~`) |
| UTF-8 text (`é`) | correct |
| `Ctrl+C` | byte `03` to the app in raw mode, not a signal to the docker CLI |
| OpenCode TUI starts | yes: alternate screen, SGR mouse, focus events, bracketed paste enabled |
| Prompt editing with arrows | works |
| `Ctrl+X` leader (`Ctrl+X m`, model picker) and other follow-ups | works (automated, plus by hand) |
| `Ctrl+P` command palette | works, with a delay (see below) |
| Multi-line paste (bracketed, and Cmd+V by hand) | works |
| Live resize, split and window (by hand) | works, OpenCode redraws |
| Mouse select, OSC 52 copy to the Mac clipboard, scrolling (by hand) | works |
| Exit with `Ctrl+C` twice | exit 0, terminal restored, container removed |

### Findings

1. **Detach keys clash with `Ctrl+P`.** After `Ctrl+P`, the docker CLI
   holds the key back until the next key arrives. `Ctrl+P Ctrl+Q` never
   reaches OpenCode: the CLI swallows it, and the container keeps
   running while the pane still shows docker attached. A
   `DOCKER_CONFIG` with `"detachKeys": "ctrl-@,ctrl-]"` fixes this.
   Both bytes (`10 11`) then arrive. `docker compose run` has no
   `--detach-keys` flag, so the config file is the only control.
2. **Size at startup.** Under `compose run`, the container's TTY reports
   `0 0` for about 200 ms before it gets the real size (3 of 3 runs).
   `docker run -it` has the right size from the start. OpenCode is not
   affected, because it reads the size after that window.
3. **Clipboard: write yes, read no.** OpenCode copies a selection by
   sending OSC 52 through the TTY, so code in the container can *write*
   the host clipboard. A probe that sent an OSC 52 *read* (`52;c;?`,
   with BEL and ST terminators) got no reply. A DA1 query in the same
   probe, the positive control, was answered. Rex does not let the
   container *read* the host clipboard.
4. **Rex is a usable test driver.** An agent can script keys, paste,
   capture and mode inspection from Rex's CLI. It can't script live
   resize while the app owns the pane's size: Rex ignores `resize` from
   another caller until then.

## What it means

- **Launcher (M1).** Attach with `docker compose run --rm`, with a
  launcher-owned `DOCKER_CONFIG` whose `detachKeys` doesn't start with a
  key OpenCode binds. Keep the docker context and credential helper
  settings the user already has.
- **Threat model (T00, M1).** Record two risks. First, OSC 52 clipboard
  *write* from the container is accepted: it is a paste-injection
  vector if the user later pastes into a host shell. Second, clipboard
  *read* must stay impossible. Both depend on the terminal, not on us.
- **Conformance.** Candidate cases: an OSC 52 read probe with a DA1
  positive control; detach keys not swallowed (`Ctrl+P` followed by
  `Ctrl+Q` reaches the app); TTY size correct within 1 s.
- **Strategy.** The launcher design in section 4 doesn't change.

## Terminal security scope

Maintainer decision, 2027-01-01: put basic terminal protections in
place, but don't aim for complete terminal security at first.
Wraithbox's S16-terminal-stream is the full design: an allowlist
filter on every byte the agent writes to the terminal, with counts and
audit. That filter needs `ocd` to relay the PTY, and
`docker compose run` doesn't relay it, so it is out of scope for now.

The basics, all possible without a relay:

- **Reset on exit.** After the container exits, `ocd` resets what the
  agent may have changed: colors, the alternate screen, mouse modes,
  bracketed paste, focus events, `modifyOtherKeys`, the keypad mode,
  the cursor and the scroll region. It does not send `ESC c`. The
  agent can't then hide or fake what `ocd` prints afterwards.
- **Environment allowlist.** The container gets only `TERM`,
  `TERM_PROGRAM`, `TERM_PROGRAM_VERSION`, `COLORTERM`, `LANG`,
  `LC_ALL` and `LC_CTYPE` from the host terminal. It doesn't get
  `TMUX`, `SSH_*`, `TERMINFO` or other host variables.
- **Agent text in `ocd`'s own output is escaped.** Control (Cc) and
  format (Cf) characters, and the Zl and Zp separators, are shown
  escaped or removed. This covers session names, error messages and
  anything else the agent influenced.

Accepted for now and recorded in the threat model: the agent can write
the host clipboard (OSC 52), set the window title, emit hyperlinks,
and send any other sequence the terminal acts on. Rex's parser is in
the trust boundary. Clipboard *read* is covered by the conformance
case above. Adding the stream filter later means moving from
`compose run` to a PTY relay in `ocd`, and that is a new decision.
