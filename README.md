# opencode-docker

Run [OpenCode](https://opencode.ai) in a hardened Docker sandbox on your
Mac, with verifiable security claims.

> **Status: experiment, not implemented yet.** This repository holds the
> design, research and project skeleton. Do not use it as a security
> boundary. See [docs/strategy.md](docs/strategy.md).

opencode-docker is a clean-room successor to
[`schubergphilis/claude-docker`](https://github.com/schubergphilis/claude-docker)
for OpenCode. The goal is parity with claude-docker's agent-generic
features, built on a simpler design:

- a small Go launcher, `ocd`, that renders a Docker Compose project per
  session; no daemon;
- an agent container with no capabilities, a read-only root filesystem
  and only an internal network, so it has no route out;
- a proxy sidecar (Caddy and Squid) as the only egress: it adds the model
  API key on the way out, so the key never enters the agent container,
  and it enforces a host allowlist for everything else;
- a black-box conformance suite (pytest) that probes each security claim
  from inside the agent container, with a positive control per case, and
  a parity matrix against the upstream requirements.

It targets Apple Silicon macOS with a local Docker engine (Rancher
Desktop is the reference).

## Getting started

There is nothing to run yet beyond `ocd version`. The milestones are in
[docs/strategy.md, section 5](docs/strategy.md#5-milestones): M0 is a set
of spikes, M1 the thin path (OpenCode reaches the model and nothing
else), M2 the first daily-usable version.

## Docs

- [docs/strategy.md](docs/strategy.md): direction, architecture,
  milestones, decisions.
- [docs/spec/](docs/spec/S00-index.md): specs;
  [S01](docs/spec/S01-spec-based-development.md) explains the document
  kinds and IDs.
- [docs/requirements/](docs/requirements/),
  [docs/threats/](docs/threats/T00-index.md),
  [docs/tests/](docs/tests/C00-index.md): requirements, threat model,
  conformance cases.
- [docs/spikes/](docs/spikes/X00-index.md): open questions for M0.
- [docs/research/](docs/research/R00-index.md): survey of other agent
  sandboxes, enforcement practice and known escapes, and the upstream
  specs.

## Development Commands

```bash
mise trust
mise install
mise run install
mise run test
mise run lint
mise run typecheck
mise run format
mise run build
mise run ci
```

`mise run audit` and `mise run vuln` need network access. `mise tasks`
lists every task.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). AI agents see [AGENTS.md](AGENTS.md).

## Security

See [SECURITY.md](SECURITY.md).

## Lineage

This is new code, written from specifications rather than copied.

- [`schubergphilis/claude-docker`](https://github.com/schubergphilis/claude-docker)
  (Apache-2.0, Copyright 2026 Schuberg Philis) is the upstream whose
  requirements this project aims to reach for OpenCode. Its specs are
  read as requirements; its implementation is not reused.
- [`dtump/opencode-docker`](https://github.com/dtump/opencode-docker), by
  Dick Tump, adapted claude-docker for OpenCode, and its
  [pull request 5](https://github.com/dtump/opencode-docker/pull/5)
  (an upgrade to OpenCode 2) inspired this rewrite.
- The spec-based development harness (docs structure, issue forms,
  labels) is adapted from `lsimons/mdd2`.

## License

Copyright 2027 Schuberg Philis

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.

See [LICENSE](LICENSE) for the full text.

OpenCode is a project of [anomalyco](https://github.com/anomalyco/opencode);
Claude and Claude Code are products of Anthropic. This project is not
affiliated with or endorsed by either.
