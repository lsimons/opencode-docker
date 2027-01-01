# X02 raw results (automated part)

Host: Apple Silicon Mac, Rex 1.0.2 app, rdctl 1.25.0, Docker server 29.9.2 / client 29.9.3-rd,
Compose v5.7.0, OpenCode 2.7.0 (linux-arm64 binary). Host TERM=xterm-256color,
COLORTERM=truecolor, TERM_PROGRAM=rex.

Driven from the agent's own Rex session with `rex run`, `rex send-key`, `rex send`,
`rex api call block.event` (paste), `rex capture`, `rex block call ... modes/size/process`.

## Bytes seen inside the container (`keylog` under `docker compose run --rm agent`)

| key sent by Rex | bytes in container |
|---|---|
| a / shift+a / enter / tab / backspace / escape | 61 / 41 / 0d / 09 / 7f / 1b |
| up down left right | 1b5b41 1b5b42 1b5b44 1b5b43 |
| home end pageup delete | 1b5b48 1b5b46 1b5b357e 1b5b337e |
| f1 f5 | 1b4f50 1b5b31357e |
| ctrl+x ctrl+a ctrl+c ctrl+z | 18 01 03 1a |
| alt+b alt+enter | 1b62 1b0d |
| shift+enter / ctrl+enter | 1b5b32373b323b31337e / 1b5b32373b353b31337e (xterm modifyOtherKeys) |
| ctrl+left shift+tab | 1b5b313b3544 1b5b5a |
| é (text) | c3a9 |
| ctrl+p then a | 10 61 |
| ctrl+p then ctrl+q (default detachKeys) | nothing: swallowed by docker CLI; container keeps running, pane keeps docker attached |
| ctrl+p ctrl+q with DOCKER_CONFIG detachKeys=ctrl-@,ctrl-] | 10 11 |

Signals: ctrl+c arrives as byte 03 (raw mode), not as a signal to the docker CLI.

## Size / resize

- `compose run`: first `stty size` inside the container is `0 0`, becomes correct ~200 ms later
  (3/3 runs). `docker run -it`: correct from t=0 (3/3 runs).
- When the Rex app took ownership of the pane size, the container got SIGWINCH with
  `43 167`, matching the pane. `rex block call resize` from the CLI is ignored while the app owns
  the pane (documented Rex behaviour), so live drag-resize needs a human check.

## OpenCode TUI

- Starts through `compose run` with network_mode none, cap_drop ALL, no-new-privileges, init,
  uid 1000. Modes set: alternate screen (1049), SGR mouse (1000/1002/1003/1006), focus events
  (1004), bracketed paste (2004).
- Typing + arrow editing in the prompt works ("hello wrld" fixed to "hello world").
- ctrl+x m (leader) opens the model picker; esc closes it. ctrl+p opens the command palette.
- Bracketed multi-line paste via block.event paste shows "[Pasted ~3 lines]".
- Exit (ctrl+c twice / ctrl+d): exit code 0, pane back on primary screen with no modes left set,
  container removed (`--rm`).
