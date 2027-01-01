# Agent Instructions for opencode-docker

> This file (`AGENTS.md`) is the canonical agent configuration. `CLAUDE.md` is a symlink to this file.

opencode-docker runs [OpenCode](https://opencode.ai) in a hardened Docker
sandbox on an Apple Silicon Mac. It is a clean-room successor to
`schubergphilis/claude-docker`, for OpenCode only. A Go launcher (`ocd`)
renders a compose project per session; the agent container has no route
out except through a proxy sidecar, and the model key never enters it. A
black-box pytest conformance suite proves each security claim from
inside the agent container.

**Status:** project skeleton. Nothing is implemented yet. Read
[`docs/strategy.md`](docs/strategy.md) before any design work: it holds
the architecture, milestones (M0 spikes, M1 thin path, M2 first usable
version, ...) and the decisions already made. Do not re-open a decision
listed in its section 7 without the maintainer.

## Quick Reference

Fresh clone: `mise install`, then `mise run install`.

| Task | What it does |
| ---- | ------------ |
| `mise run install` | Install Python deps; may update `uv.lock` |
| `mise run install-frozen` | Install, failing on a stale lock; what CI runs |
| `mise run lint` / `format` / `test` | Go and Python |
| `mise run typecheck` / `build` | Python (basedpyright) / Go |
| `mise run ci` | Full gate: lint + typecheck + test + build (offline) |
| `mise run gha:lint` | actionlint + shellcheck over workflows |
| `mise run audit` | zizmor over `.github/`; needs a GitHub token |
| `mise run vuln` | osv-scanner + govulncheck; network, no token |
| `mise run gh:labels` | Apply `.github/labels.yml` to GitHub |
| `mise run ci-watch` | Watch the GitHub Actions run for this branch |

Tasks are namespaced `<lang>:<verb>`: `go:test`, `py:lint`. `mise tasks`
lists them all. Use the mise-pinned tools (`go`, `uv`, `bun`, ...), not
whatever is on the host `PATH`.

## Structure

```
packages/
├── opencode-docker-go/               # the `ocd` launcher (Go module in go.work)
│   ├── cmd/ocd/
│   └── internal/
└── opencode-docker-conformance-py/   # black-box conformance suite (uv workspace member)
docs/
├── strategy.md       # direction, architecture, milestones, decisions
├── spec/             # S*   specs (S01 explains the ID kinds)
├── requirements/     # FR*, NFR*, SEC*
├── threats/          # T*
├── tests/            # C*   conformance cases
├── spikes/           # X*   spike questions and results
├── research/         # R*   research notes
└── agents/           # how agents work here (issue tracker, spikes)
```

## Guidelines

**Specs first.** Design changes go into `docs/spec` before the code
(S01-spec-based-development). When code and spec disagree, fix one of
them in the same change.

**Security:**

- Never weaken a control to make something work: no extra capabilities,
  no host network, no published OpenCode ports, no credentials in the
  agent container, no widening of the egress allowlist as a workaround.
- Every security claim gets a conformance case with a positive control.
  A claim without a passing case is not made in docs.
- Fail closed: an unknown value, a failed check or a missing config
  refuses to start rather than falling back.
- Do not build on an unanswered spike (X00-index). Spikes follow
  `docs/agents/spikes.md`.

**Go:** `gofumpt`-formatted, imports ordered as golangci-lint's
`goimports` formatter expects; `golangci-lint run` at zero issues; table-driven stdlib tests.

**Python:** full type annotations, basedpyright strict at 0 errors; ruff
lint + format at 100 chars; coverage floor 80%.

**Cross-cutting:**

- No bare `# noqa`, `# type: ignore` or `//nolint`. Narrow it and name
  the reason on the same line. Prefer fixing the cause.
- Never weaken a check to make it pass: no lowered coverage floors, no
  unpinned actions, tools or images, no deleted tests.
- `mise run ci` and the CI workflow must cover the same ground.
- No `NOTICE` file until something requires one. Copyright and lineage
  are in `README.md`.

**Supply chain:**

- Every lockfile is committed: `uv.lock`, `mise.lock`, and each
  `go.sum` once a Go module has dependencies.
- Every `.mise.toml` tool is exact-pinned; Renovate keeps pins current
  after a 7-day cooldown. Container images will be pinned by digest.
- `mise run vuln` must be clean. Fix a finding by moving the dependency,
  never by narrowing the scan.
- Pin GitHub Actions to full-length commit SHAs (the commit, not an
  annotated tag object).

## Agent skills

### Git remote

Use GitHub with `gh`. The repository is `lsimons/opencode-docker`.

### Issue tracker

Use GitHub issues. See `docs/agents/issue-tracker.md`.

### Triage labels

Use needs-triage, needs-info, ready-for-agent, ready-for-human; close
rejected issues with wontfix.
See `docs/agents/issue-tracker.md`.

## Commit Message Convention

[Conventional Commits](https://conventionalcommits.org/):
`type(scope): description`, with `go` or `py` as the scope where it
helps.

**Types:** `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `build`, `ci`, `perf`, `revert`, `improvement`, `chore`

## Session Completion

Work is not complete until every change is committed, pushed, and CI passes.

1. `mise run ci` (or the tasks that changed)
2. Commit everything; do not leave the working tree dirty
3. `git pull --rebase && git push`
4. `mise run ci-watch`; on failure `gh run view --log-failed`, fix, repeat
