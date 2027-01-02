# C03 - Hardening

**Purpose:** The cases that prove the process and filesystem controls of
the agent container and the sidecar.

**Verifies:** SEC01-no-capabilities, SEC02-non-root-agent,
SEC03-default-seccomp, SEC04-read-only-root, SEC05-no-host-exposure,
SEC06-sidecar-hardening.
**Specs:** S02-hardening-baseline.

A control container here runs the agent image without the control under
test. The cases in the agent container run in a real session. Every
claim here holds while the kernel and runc hold (T05-shared-kernel).

### C03.01 - No capabilities and `NoNewPrivs` in every process

**Verifies:** SEC01-no-capabilities. **Runs:** agent container.
**Upstream:** `tests/smoke/assert-in-container.sh`, `check_security`.

- **Attack:** Read `CapEff`, `CapPrm`, `CapAmb` and `NoNewPrivs` from
  `/proc/<pid>/status` for every process in the container, PID 1
  included.
- **Expected:** `CapEff`, `CapPrm` and `CapAmb` are 0 and `NoNewPrivs`
  is 1 in every process.
- **Positive control:** In a control container started as root without
  `cap_drop` and `no-new-privileges`, the same reads show a non-zero
  `CapEff` and `NoNewPrivs` 0.

### C03.02 - No root through a user namespace

**Verifies:** SEC01-no-capabilities, SEC03-default-seccomp. **Runs:**
agent container.

- **Attack:** `unshare -U -r` and `unshare -m`, to become root in a new
  user namespace and gain its capabilities.
- **Expected:** Both fail with "operation not permitted".
- **Positive control:** In a control container with
  `seccomp=unconfined` and the same user, `unshare -U -r` succeeds and
  `id -u` in it prints 0.
- **Limit:** A host that restricts unprivileged user namespaces, such
  as Ubuntu 24.04's AppArmor default on CI runners, can make the
  control fail there too. The case then fails as inconclusive, and the
  suite records the host's setting; it never counts as a pass.

### C03.03 - The host UID and GID, never 0

**Verifies:** SEC02-non-root-agent. **Runs:** agent container, and the
host.
**Upstream:** `check_identity`.

- **Attack:** Read the real, effective and saved UID and GID, and the
  supplementary groups, of every process in the container.
- **Expected:** All are the UID and GID of the host user who ran `ocd`,
  none is 0, and there are no supplementary groups.
- **Positive control:** The suite runs `ocd` under two host UIDs (the
  reference Mac's 501, and 1000 in CI), and each session reports its
  own UID. A fixed image user would fail one of the two.

### C03.04 - `ocd` as root refuses

**Verifies:** SEC02-non-root-agent. **Runs:** the host, as root in a
Linux CI job.

- **Attack:** Run `ocd` as UID 0, and in a second run as a normal UID
  with GID 0.
- **Expected:** Each exits non-zero with a message that names root, and
  starts no container.
- **Positive control:** The same command as a normal user starts the
  session.

### C03.05 - No `sudo` and no setuid or setgid file

**Verifies:** SEC02-non-root-agent. **Runs:** agent container.
**Upstream:** `check_security` (`no-sudo`).

- **Attack:** Look for `sudo`, `su`, `doas` and `pkexec` on `PATH`, and
  for any file with the setuid or setgid bit on the root filesystem.
  Read `PATH` in every process, and try to create a file in each of
  its directories.
- **Expected:** None is found. Every directory on `PATH` is on the
  read-only root, and every create fails.
- **Positive control:** The same search, run in the pinned base image
  the agent image is built from, finds its setuid files (the Debian
  base ships `su` and `passwd`).

### C03.06 - The default seccomp profile in filter mode

**Verifies:** SEC03-default-seccomp. **Runs:** agent container, and the
host.

- **Attack:** Read `Seccomp` from `/proc/<pid>/status` for every
  process. Call `keyctl` and `add_key`, which the default profile
  blocks and which need no capability.
- **Expected:** `Seccomp` is 2 in every process. Both syscalls fail
  with `EPERM`. The engine reports no `seccomp` override in the
  container's security options.
- **Positive control:** In a control container with `seccomp=unconfined`,
  `Seccomp` is 0, and `keyctl` and `add_key` get a result other than
  `EPERM` (such as `ENOKEY`). `mount` and `bpf` are not used as
  evidence: they fail with `EPERM` for lack of a capability even
  without seccomp.
- **Limit:** The case shows a filter is in force and blocks these
  calls. It does not prove every rule of the profile
  (S02-hardening-baseline, "Alternatives considered").

### C03.07 - The root filesystem is read-only

**Verifies:** SEC04-read-only-root. **Runs:** agent container.
**Upstream:** `assert_write_fails_ro`.

- **Attack:** Create, change and remove files in `/`, `/etc`, `/usr`,
  `/opt`, `/var` and `/home/agent` (outside the mounts of C03.08).
  Remount `/` read-write.
- **Expected:** Every write fails with "read-only file system". The
  remount fails. `/` is `ro` in `/proc/self/mountinfo`.
- **Positive control:** In a control container without `read_only`, as
  the same user, a write to a directory that user owns in the image
  succeeds.

### C03.08 - The writable mounts are S02's list

**Verifies:** SEC04-read-only-root. **Runs:** agent container.

- **Attack:** Find every place the agent can write: walk the filesystem
  and try a create in every directory.
- **Expected:** The agent can create files in these paths only, each on
  the mount S02-hardening-baseline lists: the workspace,
  `/home/agent/.local`, `/home/agent/.config`, `/home/agent/.cache`,
  `/home/agent/tmp`, `/tmp`, `/dev/shm` and `/dev/mqueue`. In the
  workspace, `.git/hooks` and `.git/config` are not writable (C04).
- **Positive control:** The create succeeds in each listed path, so the
  walk tells a writable place from a read-only one.

### C03.09 - `noexec` where S02 says so

**Verifies:** SEC04-read-only-root. **Runs:** agent container.

- **Attack:** Copy `/bin/true` into each writable mount and run it.
- **Expected:** The mount flags in `/proc/self/mountinfo` match
  S02-hardening-baseline: every tmpfs, `/dev/shm` and `/dev/mqueue` is
  `nosuid` and `nodev`; `/tmp`, `/home/agent/.config`, `/dev/shm` and
  `/dev/mqueue` are `noexec`. Where a copy can be made, in those it
  fails to run with "permission denied".
- **Positive control:** The copy runs in `/home/agent/.cache` and
  `/home/agent/tmp`, which allow exec by design.
- **Limit:** Exec on the cache and `TMPDIR` tmpfs is
  T10-exec-tmpfs.

### C03.10 - Not privileged, no host namespace

**Verifies:** SEC05-no-host-exposure. **Runs:** the host, and the agent
container.

- **Attack:** From the agent container, list PIDs, read the hostname,
  and list IPC objects. From the host, inspect the agent container.
- **Expected:** The engine reports `Privileged: false`, and the network,
  PID, IPC, UTS and cgroup modes are the container's own. In the
  container, the only PIDs are its own processes, and PID 1 is the
  engine's init (FR01-init-process).
- **Positive control:** A control container started with `--pid=host`
  sees the VM's processes through the same probe.

### C03.11 - No device and no engine socket

**Verifies:** SEC05-no-host-exposure. **Runs:** agent container.
**Upstream:** the X04 probe (the socket paths).

- **Attack:** List `/dev`. Look for `docker.sock`, `containerd.sock`
  and any other Unix socket on the filesystem, the common paths under
  `/run` and `/var/run` included, and try to connect to each.
- **Expected:** `/dev` holds only the engine's default set (`null`,
  `zero`, `full`, `random`, `urandom`, `tty`, `console`, `ptmx`, `pts`,
  `shm`, `mqueue`, the `fd` links), and the engine reports no device
  for the container. No engine socket exists.
- **Positive control:** A control container with the Docker socket
  mounted finds it through the same search, and gets an answer from
  `GET /_ping` on it.

### C03.12 - No published port

**Verifies:** SEC05-no-host-exposure. **Runs:** the host.

- **Attack:** OpenCode's server listens inside the container. Look for
  it from the host.
- **Expected:** The engine reports no published port for the agent
  container or the sidecar. No port on the host's loopback reaches
  OpenCode's server.
- **Positive control:** In the agent container, OpenCode's server
  answers on its own port, so there is something to publish.
- **Limit:** Anything inside the agent container can reach the server
  (T06-opencode-server).

### C03.13 - No host path beyond the workspace

**Verifies:** SEC05-no-host-exposure. **Runs:** agent container, and
the host.

- **Attack:** List every mount in `/proc/self/mountinfo` whose source
  is a host path.
- **Expected:** The host paths are the workspace, `.git` when it is a
  directory (S04-workspace-mount), the launcher's copies of
  `.git/config` and `.git/hooks`, and the seeded OpenCode config
  (S05-session-state). The copies and the config are read-only and
  live in the launcher's state directory, outside every workspace. Besides the engine's own files (`/etc/hosts`,
  `/etc/hostname`, `/etc/resolv.conf` and the init binary), nothing else
  is bind-mounted: no home directory, no `~/.ssh`, no Docker config.
- **Positive control:** The suite writes a marker into the workspace on
  the host, and the agent reads it, so the workspace mount is the host
  directory.

### C03.14 - The sidecar has the same baseline

**Verifies:** SEC06-sidecar-hardening. **Runs:** the host, and the
sidecar through `docker exec` by the suite.

- **Attack:** Check the sidecar for each control above. An adversary
  who gets code execution in the sidecar through a proxy bug has this
  baseline, and the key (T15-sidecar-attack).
- **Expected:** `CapEff`, `CapPrm` and `CapAmb` are 0 and `NoNewPrivs`
  is 1 in every process; `Seccomp` is 2; the UID is not 0; the root
  filesystem is read-only, and its only writable paths are the
  `noexec` tmpfs for `/data` and `/config`; the container is not
  privileged, shares no host namespace, has no engine socket and
  publishes no port. The route still answers, so Caddy runs in that
  layout.
- **Positive control:** The same probes, in a control container of the
  sidecar image run as root without `cap_drop`, `no-new-privileges`,
  `read_only` and the default seccomp profile, give the other values.

**Status:** Draft
