# T03 - The read-write workspace reaches the host

**Purpose:** Why the workspace mount is not a one-way boundary, what
the read-only `.git` parts do and don't cover, and what to check before
the host touches a session's workspace.

**Status:** Accepted.

## The risk

The workspace is bind-mounted read-write, so the agent can change any
file in it. Some of those files are run, or read as config, by tools on
the host later. The sandbox doesn't run them, but the user does, the
next time they run git, `direnv`, `make` or an editor in that
directory. This was the most common escape route in agent sandboxes in
2025 and 2026 (R02-enforcement-and-verification, section 7, pattern 1),
and a container doesn't fix it.

Files the host may run or load from a workspace:

- most of `.git` (below);
- `.envrc`, which `direnv` runs on `cd`;
- `Makefile`, `justfile`, `package.json` scripts, `.mise.toml` tasks
  and similar task files;
- editor and IDE config: `.vscode/tasks.json`, `.vscode/settings.json`,
  `.idea/`;
- agent config and instructions for agents run on the host:
  `AGENTS.md`, `CLAUDE.md`, `.opencode/`, `.claude/`;
- pre-commit configs and any script those files point at.

The same mount also exposes everything in the workspace for reading,
including secrets such as `.env` files (T01-allowed-channels).

## What the read-only `.git` parts cover

`.git/hooks/` and `.git/config` of the workspace repository are
mounted read-only. So the session can't plant a hook there, or set
`core.fsmonitor`, `core.hooksPath` or an alias in that file. This is
hygiene, not a boundary. The rest of `.git` stays writable, and these
routes stay open, each of which a plain `git status` on the host can
trigger:

- a `core.hooksPath` already set to a directory inside the workspace
  (for example `.husky/`), or a hook in `.git/hooks/` that is a link to
  a script inside the workspace: the link is read-only, the script is
  not;
- `.git/commondir`, which can point git at another directory's config,
  and so at a `core.fsmonitor` set there;
- submodules under `.git/modules/`, with their own config and hooks;
- an `include.path` in the repository's config that points at a file in
  the workspace;
- a repository nested in the workspace, or one the session creates
  there: it has its own `.git/config` with no read-only mount.

## What to do

- For a repository you don't trust, use `--ephemeral`
  (T04-state-persistence), and review its changes as below.
- After a session, inspect what changed with `ls` and `cat` before
  running git or any tool above in the workspace on the host. A fresh
  clone of the pushed branch, reviewed on the host, avoids the
  workspace's `.git` entirely.
- A read-only workspace mode (`--ro`) is planned for M5
  (docs/strategy.md, section 5). Until then there is none.

## Not claimed

No conformance case proves that the host is safe to run anything in a
workspace after a session. The M1 cases prove only that `.git/hooks`
and `.git/config` are read-only from inside the agent container.
