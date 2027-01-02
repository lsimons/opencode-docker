# S04 - Workspace mount

**Purpose:** How the host directory the agent works in is mounted, what
of it stays writable, and why.

**Requirements:** FR05-workspace-mount, FR06-workspace-ownership,
FR14-git-without-local-config, SEC15-read-only-git-config,
SEC05-no-host-exposure, SEC19-no-workspace-over-launcher-files
**Tests:** C04-workspace, C03-hardening (C03.13)

## Design

The workspace is the one host directory the agent can write
(T00-index, boundary 4). It is not a one-way boundary: files in it that
the host later runs are ordinary writable files from inside
(T03-workspace-host-exec). This spec keeps the launcher from widening
that, and makes two git files read-only as hygiene.

### The mount

FR05-workspace-mount:

- `ocd [dir]` mounts one directory read-write, `dir` or the current
  directory. More than one workspace, and `--ro`, come in M5
  (docs/strategy.md, section 5).
- The launcher resolves the directory to its physical path, with every
  symbolic link resolved, and mounts that. When the physical path
  differs from the path given, it prints the directory it mounts,
  because a session could have repointed a link on the way.
- The mount is at `/workspaces/<name>`, where `<name>` is the basename
  of the physical path. OpenCode starts with that as its working
  directory. The path stays the same across sessions, so OpenCode files
  its sessions for the directory under one project.
- The launcher refuses, before it starts anything, a path that isn't an
  existing directory, an empty basename (`/`), and a path with a
  control character. A refusal names the path, escaped. Any other name
  is accepted, spaces, `:` and non-ASCII included.
- It refuses a workspace that is, contains or lies inside a directory
  the launcher owns or runs from: its state directory
  (S05-session-state) and the user's Docker config directory. It also
  refuses one that is or contains the home directory. Paths are
  compared by device and inode, after resolving links. There is no
  override (SEC19-no-workspace-over-launcher-files). Otherwise a
  session could write the `DOCKER_CONFIG` or CLI plugins the next
  `ocd` runs on the host, or the copies it mounts read-only.
- It refuses a workspace that is, contains or lies inside the
  workspace of another running session, and names that session. A
  compromised session could otherwise swap `.git` for a link between
  this launcher's check and the engine's mount (below). Run a second
  session on a clone in its own directory.

### Ownership

FR06-workspace-ownership: files the agent creates in the workspace are
owned on the host by the user who ran `ocd`, with that user's group.
The agent runs as the host UID and GID for that reason
(S02-hardening-baseline), not as a fixed image user. Nothing in the
launcher or the container changes the owner of an existing file.

The agent runs as the host UID, so git in the container should see the
workspace as its own, and the launcher sets no `safe.directory`. Whether
a bind mount from macOS shows the files with that UID is part of
X06-host-uid.

### Read-only git parts

SEC15-read-only-git-config: when the workspace's `.git` is a directory
and neither part below is a link, `.git/hooks` and `.git/config` are
read-only from inside the agent container. A session can't add, change or remove a hook there, and
can't set `core.fsmonitor`, `core.hooksPath` or an alias in that file.
The host's copies stay as the user left them.

- The launcher copies the two into a directory it owns on the host,
  outside every workspace, and mounts the copies read-only over the
  originals. The host files are never mounted.
- `.git` is mounted on its own as well, so it is a mount point that
  the agent can't rename or remove. Otherwise it could move `.git`
  aside, with the read-only parts inside it, and put a writable one in
  its place. Conformance case C04.03 tries exactly that.
- If the copy fails, the launch stops. It never goes on with a copy
  that lacks some hooks, or with no read-only parts.
- Git in the container can't write its config, so `git config --local`
  fails. FR14-git-without-local-config: the image's system git config
  sets `branch.autoSetupMerge = false`, so creating a branch doesn't
  try to save tracking. Push with an explicit refspec. Repository
  settings are changed on the host.
- A missing `.git/hooks` is created on the host, empty, as the user,
  so the mount has a place to go.
- A workspace whose `.git` is a file (a worktree or a submodule), or
  that has no `.git`, gets no read-only parts. `ocd` says so at start,
  and SEC15-read-only-git-config makes no claim for it.

This covers those two files only. The rest of `.git` and the rest of
the workspace stay writable, and T03-workspace-host-exec lists the
routes to host execution that stay open, among them a repository the
session creates or nests.

### No planted links

The read-only parts must not become a way to the rest of the host
(SEC05-no-host-exposure). A session can plant a link for the next
launch to follow, for example `.git/config` pointing at
`~/.ssh/id_ed25519`. So the launcher never mounts, copies or reads a
host file through a symbolic link in the workspace:

- It opens `.git`, `.git/config` and `.git/hooks` one step at a time,
  without following links, and copies only from what it opened. If
  `.git` is a link, the workspace is treated as having no `.git`, and
  `ocd` warns. If `.git/config` or `.git/hooks` is a link, the launch
  stops, as for a failed copy: the session would otherwise run with a
  writable config or hooks in their place. A link swapped in while it
  reads gives the workspace's own file, or no copy.
- The engine mounts `.git` by its host path, and resolves that path
  again after the launcher's check. No other session can have the
  workspace mounted at that point (above), so nothing in the agent's
  reach can swap it in between.
- It copies a link inside `.git/hooks` as a link, never reading
  through it. A relative link that stays in the workspace is kept, and
  an absolute one into the workspace is rewritten to the same file
  under `/workspaces/<name>`. Any other link is left out, with a
  warning.
- The copies live under the launcher's state directory, outside every
  workspace (S05-session-state).

## Alternatives considered

- **Mount the host `.git/config` and `.git/hooks` read-only directly.**
  Simpler, but the engine follows a link there, and would mount any
  host file a previous session pointed it at. Host git also replaces
  its config by rename, which leaves a direct file mount stale.
- **Rewrite the host's `.git/config`**, for example to add
  `relativeWorktrees`. The host file is the user's, and older tools
  refuse a repository with unknown extensions.
- **Make all of `.git` read-only.** Commits, branches and stashes then
  fail in the session, which is the main thing the agent does with git.
- **Tell OpenCode that the repository config is read-only.** Useful,
  so the agent doesn't try to fix the error. It needs seeded
  instructions, which come with host config in M4.
- **`/workspace` as a fixed path.** Shorter, but every repository then
  becomes the same OpenCode project, and M5 needs one path per
  workspace anyway.

**Status:** Draft
