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
- agent config and instructions: `AGENTS.md`, `CLAUDE.md`,
  `opencode.json`, `.opencode/`, `.claude/`, read by agents run on the
  host and by the next session on this workspace
  (T04-state-persistence);
- pre-commit configs and any script those files point at.

Host tools can also write through a link the session planted. For
example `build/out.log -> ~/.zshenv`: a build, editor, formatter,
`cp -r` or archive tool that writes to `build/out.log` on the host
writes `~/.zshenv` instead (R02-enforcement-and-verification,
section 7, pattern 1). The launcher itself follows no such link
(S04-workspace-mount); host tools do.

The same mount also exposes everything in the workspace for reading,
including secrets such as `.env` files (T01-allowed-channels).

## What the read-only `.git` parts cover

When the workspace's `.git` is a directory, and neither `.git/config`
nor `.git/hooks` is a link, those two are mounted read-only
(SEC15-read-only-git-config). So the session can't plant a hook there,
or set `core.fsmonitor`, `core.hooksPath` or an alias in that file. A
workspace whose `.git` is a file (a worktree or a submodule), a link,
or missing gets no read-only parts, and `ocd` says so at start.

This is hygiene, not a boundary. The rest of `.git` stays writable, and
these routes stay open, each of which a plain `git status` on the host
can trigger:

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
  there: it has its own `.git/config` with no read-only mount;
- a repository rebuilt inside the `.git` mount itself: the session can
  remove `objects/`, `refs/`, `HEAD` and `index` and write its own.

## What to do

- For a repository you don't trust, use `--ephemeral`
  (T04-state-persistence), and review its changes as below.
- After a session, inspect what changed before running git or any
  tool above in the workspace on the host. Use `ls -la` (plain `ls`
  hides dotfiles), `find . -type l` for planted links, and `less`,
  which escapes control characters, or `cat -v`. Plain `cat` puts the
  agent's bytes on the host terminal (T09-terminal-stream).
- In M1 the session can't push, so there is no copy of its work that
  avoids the workspace's `.git`. Getting one, for example by cloning
  the workspace, runs host git against it. Until `--ro` exists, review
  with the tools above first.
- A read-only workspace mode (`--ro`) is planned for M5
  (docs/strategy.md, section 5). Until then there is none.

## Not claimed

No conformance case proves that the host is safe to run anything in a
workspace after a session, or to write into it. The M1 cases prove only
that `.git/hooks` and `.git/config` are read-only from inside the agent
container when `.git` is a directory, and that the launcher follows no
planted link.
