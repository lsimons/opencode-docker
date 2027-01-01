# X03 - Read-only root filesystem with OpenCode state on a volume

**Purpose:** The result of spike X03-readonly-rootfs-state (issue #3).

- **Question:** Does OpenCode 2.7 work with a read-only root filesystem
  plus tmpfs, with its SQLite state on a named volume, and is it fast
  enough?
- **Answer:** Yes, with conditions. Nothing in OpenCode writes outside
  its XDG directories, `TMPDIR` and `/tmp`. A read-only root adds no
  measurable cost, and state survives a container restart. The
  conditions are listed below. One of them is that the launcher must
  enforce "one session per state volume" itself, because OpenCode does
  not.
- **Spike code:** [`spikes/x03-readonly-rootfs-state` at 7525745](https://github.com/lsimons/opencode-docker/tree/7525745175769eb997026f73b0cd44d9ad6f320d/spikes/x03-readonly-rootfs-state)
  on branch `spike/x03-readonly-rootfs-state`. The raw results are in the
  `*-results*.txt` files there.

## Environment

| | |
|---|---|
| Host | Apple Silicon Mac |
| Rancher Desktop | 1.25.0 (`rdctl` v1.25.0) |
| Docker | Engine 29.9.2, client 29.9.3-rd; VM Alpine 3.24, kernel 6.18.60, overlayfs |
| OpenCode | 2.7.0, `opencode-linux-arm64.tar.gz` from opencode.ai, sha256 `15ed34eb…b498a` (the anomalyco/tap `opencode-v2` formula) |
| Base image | `debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979` |
| Hardening | `read_only`, `user: 1000:1000`, `cap_drop: [ALL]`, `no-new-privileges`, `init`, `pids_limit: 512`, `mem_limit: 2g`. Checked in the container: `CapEff 0`, `NoNewPrivs 1`, `Seccomp 2` |

The spike containers were on the default compose network, so they had
internet access. That let `opencode run` reach OpenCode's free default
model (`opencode/big-pickle`) without any credential. The model route on
an `--internal` network is X01's question, not this one. Because the
model round-trips went over the internet, the `run` timings below show
network variance, not storage cost.

## Layout tested

| Path | Mount | Why |
|---|---|---|
| `/` | read-only | |
| `/home/agent/.local` (`XDG_DATA_HOME` and `XDG_STATE_HOME`) | named volume | The SQLite DB, logs, snapshots, shell output and TUI state |
| `/home/agent/.config` (`XDG_CONFIG_HOME`) | tmpfs, noexec | OpenCode writes only `service.json` here; M4 seeds config |
| `/home/agent/.cache` (`XDG_CACHE_HOME`) | tmpfs, **exec** | OpenCode extracts its `opencode-pty` helper binary here and runs it |
| `TMPDIR` (`/tmp` in the main runs) | tmpfs, **exec** | Bun extracts native `.so`/`.node` libraries here and `dlopen`s them |
| `/workspace` | named volume (a bind mount in M1) | |

A separate run moved `TMPDIR` to its own exec tmpfs and kept `/tmp` as
`noexec`. That also worked, with no errors.

## Write set

This was taken from `docker diff` of a writable-root container with
fresh state, after `opencode run` with a bash tool call, a run through the
background service, and a TUI start (`write-set-results.txt`). The same
list was found with `find -newer` in the read-only layout. No write hit the
root filesystem. The only changed file outside these paths is
`/usr/sbin/docker-init`, which is Docker's own `--init` mount.

- `$XDG_DATA_HOME/opencode/`: `opencode.db` (+ `-wal`, `-shm`), `log/`,
  `snapshot/` (a git object store per project), `shell/`, `repos/`
- `$XDG_DATA_HOME/opentui/tree-sitter/`
- `$XDG_STATE_HOME/opencode/`: `service.json`, `locks/`, `pty/`,
  `latest/tui/highlights.json`, `latest/locks/`
- `$XDG_CONFIG_HOME/opencode/service.json`
- `$XDG_CACHE_HOME/opencode/bin/opencode-pty/<ver>/opencode-pty`, which is
  executed
- `$TMPDIR/.bun-1000-*.so` and `.node`, which are `dlopen`ed;
  `$TMPDIR/opencode/`
- `/tmp/opencode-pty-1000/*.sock` (hardcoded `/tmp`, not `TMPDIR`)

`strace -f` under `cap_drop: ALL` hung the Bun process, so it was
dropped in favour of the two filesystem diffs above.

## Findings

1. **Works on a read-only root.** `opencode --version`, `session
   list|export|import`, `stats`, `run` with a bash tool call, `serve`,
   and the TUI all work. The TUI was started under `script` with a pty;
   it rendered "Ask anything" and the Build agent with 361 MB peak memory
   and no OOM. No EROFS error appeared anywhere.
2. **`noexec` tmpfs degrades OpenCode without an error.** Docker's
   default tmpfs options include `noexec`: compose's short `tmpfs:` syntax
   without `exec` produced `noexec` mounts. With `TMPDIR` and
   `XDG_CACHE_HOME` on `noexec`:
   - `watcher backend not supported` (ERROR): the native inotify watcher
     library can't be loaded, and OpenCode falls back to a polling
     backend;
   - `process daemon unavailable; spawning shell command instead` (WARN,
     `EACCES` on `posix_spawn` of `opencode-pty`): bash tool calls still
     work, but without the pty daemon.

   Everything the spike tried still worked. With `exec` on those two
   mounts only, both messages go away.
3. **Mount points must exist in the image, owned by the agent user.** If
   `/home/agent/.local` isn't in the image, Docker creates the named-volume
   mount point as `root:root` and OpenCode can't write its state. When the
   image pre-creates it as `1000:1000 0700`, a new volume copies up that
   ownership.
4. **The background service makes every restart about 5 s slower.** By
   default (without `--standalone`), the CLI starts or joins a background
   server and records it in `$XDG_STATE_HOME/opencode/service.json`. That
   file is on the volume, so it survives the container. The next container
   then tries the dead server, which costs about 5.3 s before every first
   command (`stale-service.sh`, `bench-results-default-service.txt`):

   | first `session list` in a new container | time |
   |---|---|
   | default, stale `service.json` on the volume | 5382 ms |
   | `--standalone` | 472 ms |
   | default, `service.json` removed first | 440 ms |

   This happens with any persistent state volume, read-only root or not.
   A bind mount behaves the same way. M1's "private server mode" (the
   `--standalone` flag in 2.7) avoids it, so that is what the remaining
   measurements use.
5. **Performance is the same as a writable root.** Each `list` and
   `version` figure is 10 runs of `docker compose run --rm` timed from
   the host. `inner` and `sqlite` are 3 runs inside one container. `run`
   goes over the internet to the free model, so it is noise
   (`bench-results-standalone.txt`):

   | median | rw (state in container layer) | rw + volume | **ro + volume** | ro + macOS bind |
   |---|---|---|---|---|
   | start + `--version` | 274 ms | 289 ms | **284 ms** | 272 ms |
   | start + `session list` | 534 ms | 503 ms | **503 ms** | 574 ms |
   | `session list`, warm container | 236 ms | 238 ms | **271 ms** | 281 ms |
   | 500 fsync'd SQLite WAL transactions | 289 ms | 301 ms | **124 ms** | 141 ms |
   | `run` one short prompt (internet model) | 2.6 s | 3.0 s | 3.9 s | 2.6 s |

   Rancher Desktop's named volumes (ext4 on `/dev/vda1` in the VM) are not
   a bottleneck for OpenCode's SQLite use.
6. **State survives a restart.** A session created in one container was
   listed by the next container on the same volume (`state-tests-results.txt`).
7. **OpenCode doesn't detect two instances on one volume.** Two
   containers ran `opencode serve` on the same state volume at the same
   time, and both started. A third container then ran `opencode run`
   against the volume while the first was serving. It succeeded, and both
   sessions were written. SQLite in WAL mode serialises the writes, so
   nothing was corrupted in this short test, but nothing refuses the second
   instance either. Two launcher-side checks both work across containers
   on Rancher's volume driver:
   - `flock -n` on a lock file on the volume: the second holder got rc 1,
     and after the holder exited it got rc 0;
   - `docker ps --filter volume=<name>` lists the containers that are using
     the volume.

## Implications

- **M1 hardening baseline.** Keep the read-only root. The agent profile
  needs these settings:
  - the XDG directories and `TMPDIR` pointed at known paths, and those
    paths created in the image as the agent UID;
  - `XDG_DATA_HOME` and `XDG_STATE_HOME` on the state volume;
  - `XDG_CONFIG_HOME` on a tmpfs;
  - `XDG_CACHE_HOME` and a dedicated `TMPDIR` tmpfs with `exec`;
  - `/tmp` as a noexec tmpfs.

  The `hardening-baseline` spec should state which tmpfs mounts are
  `exec`, and why. The conformance suite checks the mount flags.
- **Maintainer decision (2027-01-01): exec tmpfs.** `XDG_CACHE_HOME`
  and the dedicated `TMPDIR` tmpfs are mounted `exec`, so the file
  watcher and the pty helper work. These mounts let the agent run files
  it writes itself. The workspace already allows that, so they add no
  capability. `/tmp` and `XDG_CONFIG_HOME` stay `noexec`. The degraded
  `noexec` mode in finding 2 is not used.
- **`session-state` spec.**
  - Run OpenCode with `--standalone` (private server mode). Without it,
    a persistent volume makes every start about 5 s slower.
  - `--ephemeral` is the same layout with a tmpfs where the volume was.
    The spike ran that layout, and it works.
  - "One session per state volume, refused otherwise" has to be enforced
    by the launcher: a `docker ps --filter volume=` check before start,
    plus a `flock` held by the container on a lock file on the volume.
    OpenCode itself allows a second instance. Add a conformance case for
    it.
- No requirement is dropped. M1 can build on this result.

## Not covered

- A long session with many messages. Per-transaction cost was measured,
  but not a large DB.
- Model latency through the M1 route; X01 covers it.
- A workspace bind-mounted from macOS. The spike used a named volume for
  `/workspace`. The bind-mount column above is the state directory on a
  bind mount, included for contrast.
