Thank you for investing your time in contributing to our project!

Any contributions you make are governed by our [License](LICENSE).

Please follow our [Code of Conduct](CODE_OF_CONDUCT.md) to keep our community approachable and respectable.

You could read the [GitHub Docs Contributing Guide](https://github.com/github/docs/blob/main/CONTRIBUTING.md) for general advice on how to contribute.

This is a small experiment maintained on a best-effort basis, so your contribution may not be noticed for a while. Sorry!

## Getting set up

A Go launcher plus a Python conformance suite in one repository.
[`mise`](https://mise.jdx.dev/) installs every pinned toolchain and runs
every repo task.

```bash
mise trust        # allow this repo's .mise.toml
mise install      # install the exact pinned toolchains
mise run install  # install the Python dependencies
```

## Before you open a pull request

```bash
mise run ci       # lint + typecheck + test + build, Go and Python
mise run audit    # zizmor supply-chain audit (needs `gh auth login`)
mise run vuln     # scan every lockfile for known vulnerabilities
```

`ci` is deliberately offline; `audit` and `vuln` both need network, which
is why they are separate. CI runs all three.

`mise.lock` pins a checksum for every tool on each platform listed in
`lockfile_platforms` in `.mise.toml`. If an install adds or changes
`mise.lock` entries, commit them.

If you touched only one language, `mise run go:test` or `mise run
py:test` (and the matching `:lint`) are faster, but run the full gate
before pushing.

Design changes start in the docs: [docs/strategy.md](docs/strategy.md)
for direction, [docs/spec/](docs/spec/S00-index.md) for decisions.
A change never weakens a security requirement
([SEC00-index](docs/requirements/SEC00-index.md)) to make something
work.

Commit messages follow [Conventional Commits](https://conventionalcommits.org/),
with the language as the scope where it helps: `feat(go): ...`,
`test(py): ...`. Open the pull request against `main`.

## Reporting a security problem

Do not open a public issue for a vulnerability. See [SECURITY.md](SECURITY.md).

## Working with agents

[AGENTS.md](AGENTS.md) is the canonical instruction file for coding
agents (`CLAUDE.md` is a symlink to it). Keep it current when you change
the toolchain or the task list.
