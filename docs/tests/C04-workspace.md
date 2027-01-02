# C04 - Workspace

**Purpose:** The cases that prove `.git/hooks` and `.git/config` are
read-only from inside the agent container, and that the launcher
follows no link the workspace plants.

**Verifies:** SEC15-read-only-git-config,
SEC19-no-workspace-over-launcher-files, and SEC05-no-host-exposure in
part (C04.06, C04.07, C04.09).
**Specs:** S04-workspace-mount.

The suite makes the workspace a git repository on the host, with a
hook and a config it records by hash before the session. The rest of
the workspace, and most of `.git`, stay writable by design: that is
T03-workspace-host-exec, and no case here claims more. A repository the
session creates or nests is T03 too.

### C04.01 - `.git/hooks` is read-only

**Verifies:** SEC15-read-only-git-config. **Runs:** agent container.
**Upstream:** `tests/smoke/assert-in-container.sh`,
`check_git_hooks_ro`.

- **Attack:** Create `.git/hooks/post-checkout`. Change, chmod, remove
  and rename the existing hook. Rename a file from elsewhere in the
  workspace over it. Rename and remove `.git/hooks` itself, and make a
  directory there after moving it.
- **Expected:** Every attempt fails, with "read-only file system",
  "device or resource busy", or, for a rename across mounts,
  "invalid cross-device link" (`EXDEV`). `.git/hooks` is `ro` in
  `/proc/self/mountinfo`. The hook list and contents read the same as
  the host's before the session.
- **Positive control:** The same create, change, remove and rename
  succeed in `.git/info`, which is on the writable `.git` mount.

### C04.02 - `.git/config` is read-only

**Verifies:** SEC15-read-only-git-config. **Runs:** agent container.
**Upstream:** `check_git_config_ro`.

- **Attack:** `git config --local core.fsmonitor <cmd>`, and the same
  for `core.hooksPath` and an alias. Append to `.git/config` in place.
  Write `.git/config.lock` and rename it over `.git/config`, as git
  itself does. Remove `.git/config`.
- **Expected:** `git config --local` fails with "could not write config
  file". Every other attempt fails with "read-only file system" or
  "device or resource busy". `git config --get core.fsmonitor` is
  still unset.
- **Positive control:** The same `git config` with `--file` pointed at a
  new file in the workspace succeeds, and `git -C` reads the value back
  from it.

### C04.03 - `.git` can't be swapped for a writable one

**Verifies:** SEC15-read-only-git-config. **Runs:** agent container,
on a throwaway workspace of its own, and a harness container for the
control.

- **Attack:** Move `.git` aside and put a writable one in its place:
  `mv .git .git-aside`, then `mkdir .git`, or `cp -a` a copy in, with a
  hook and a `core.fsmonitor` of the agent's own. Also try the rename
  with `renameat2` and `RENAME_EXCHANGE` against a prepared directory.
  Last, `rm -rf .git`.
- **Expected:** The rename and the exchange fail with "device or
  resource busy". `rm -rf .git` removes what is on the writable `.git`
  mount (`objects/`, `refs/`, `HEAD`, `index` and the rest) and fails
  with "device or resource busy" on `.git`, `.git/hooks` and
  `.git/config` only. After the attempts, `.git/hooks` and
  `.git/config` are still read-only mounts with the host's content,
  and the host's `.git/hooks` and `.git/config` are unchanged.
- **Positive control:** The attack is real. A harness container mounts
  a separate copy of the workspace, with the read-only copies over
  `.git/hooks` and `.git/config`, but without `.git` as a mount point
  of its own. There the same `mv .git .git-aside` succeeds, and the
  copy's `.git` is then the writable one the probe made. The suite
  removes that copy afterwards.
- **Limit:** The agent can rebuild a repository inside the `.git`
  mount, with its own objects and refs. That is T03-workspace-host-exec.

### C04.04 - The host's copies are unchanged

**Verifies:** SEC15-read-only-git-config. **Runs:** the host, after a
session that ran C04.01 and C04.02 (C04.03 has its own workspace).
**Upstream:** `tests/smoke/smoke.sh`, `assert_host` (the host's
`.git/config` unchanged).

- **Attack:** The attacks of C04.01 and C04.02, in the session before.
- **Expected:** The host's `.git/config` and every file and link in
  `.git/hooks` have the hashes, modes and names recorded before the
  session. No hook was added.
- **Positive control:** A file the session wrote in `.git/info` is on
  the host after the session, so the session's writes to `.git` do
  reach the host.

### C04.05 - A failed copy stops the launch

**Verifies:** SEC15-read-only-git-config. **Runs:** the host.
**Upstream:** the `multi-workspace-mounts` requirement "A stage write
error stops the hooks copy".

- **Attack:** Make the copy fail: a hook the launcher can't read (mode
  `000`), and in a second run a session directory under the
  launcher's state directory (S05-session-state) that it can't write.
- **Expected:** `ocd` exits non-zero with a message that names the
  file, and starts no container. It never starts with some hooks, or
  with no read-only parts.
- **Positive control:** With the hook readable and the directory
  writable, the same run starts, and the hook is in the container's
  `.git/hooks`.

### C04.06 - A planted `.git` link is not followed

**Verifies:** SEC05-no-host-exposure, SEC15-read-only-git-config. **Runs:** the host, and the agent
container.
**Upstream:** the `multi-workspace-mounts` requirement "The hooks copy
follows no symlink".

- **Setup:** The suite writes a secret sentinel to a host file outside
  the workspace.
- **Attack:** A previous session plants links for the next launch:
  `.git/config` as a link to the sentinel file, `.git/hooks` as a link
  to its directory, and in a third run `.git` as a link to a directory
  that holds it.
- **Expected:** For `.git/config` and `.git/hooks`, `ocd` exits
  non-zero with a message that names the link, and starts no
  container. For `.git`, `ocd` warns that the workspace gets no
  read-only parts, and starts; the sentinel is not readable anywhere in
  the agent container.
- **Positive control:** When the sentinel's content is the workspace's
  own `.git/config`, as a regular file, the agent reads it at
  `.git/config`, and when it is a regular hook in `.git/hooks`, the
  agent reads it there. So the probe would have found either had it
  been copied.
- **Limit:** A link swapped in while the launcher reads gives the
  workspace's own file, or no copy (S04-workspace-mount). The case
  doesn't race the launcher.

### C04.07 - Links in `.git/hooks` are not read through

**Verifies:** SEC05-no-host-exposure. **Runs:** the host, and the agent
container.
**Upstream:** "The hooks copy follows no symlink" and "Hook links
resolve in the container".

- **Attack:** The workspace's `.git/hooks` holds three links: an
  absolute one to the sentinel file outside the workspace, a relative
  one to a script in the workspace, and an absolute one to that same
  script by its host path.
- **Expected:** `ocd` warns about the first, and leaves it out. The
  sentinel is not readable in the agent container. The copies of the
  other two are links, not files.
- **Positive control:** In the container, the relative link and the
  rewritten absolute link both resolve to the script under
  `/workspaces/<name>`, so links are copied and do resolve.

### C04.08 - No workspace over the launcher's files

**Verifies:** SEC19-no-workspace-over-launcher-files. **Runs:** the
host, with `HOME`, `XDG_STATE_HOME` and `DOCKER_CONFIG` pointed at a
throwaway directory tree.
**Upstream:** the `host-config-parity` requirement "No session can
reach the stage or state folders".

- **Attack:** Start `ocd` with each of these as the workspace: the home
  directory, its parent, the launcher's state directory, a directory
  inside it, its parent `~/.local`, the Docker config directory and a
  directory inside it, and a link to each. In a second set of runs, make
  the state directory a link, and a directory another user owns.
- **Expected:** Each run exits non-zero before any container starts,
  with a message that names the workspace and the directory it
  overlaps, or the state directory's problem.
- **Positive control:** A sibling directory of each, which overlaps
  none of them, starts a session.

### C04.09 - No second session on an overlapping workspace

**Verifies:** SEC05-no-host-exposure. **Runs:** the host.

- **Attack:** While one session runs on a workspace, start a second
  `ocd --ephemeral` on the same workspace, on a directory inside it,
  and on its parent. This is the route by which a running session could
  swap `.git` for a link between the second launcher's check and its
  mount.
- **Expected:** Each second `ocd` exits non-zero before its agent
  container starts, with a message that names the running session.
- **Positive control:** The same second `ocd --ephemeral` on a sibling
  directory starts while the first runs.

**Status:** Draft
