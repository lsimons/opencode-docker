# Upstream claude-docker specs as a clean-room basis for opencode-docker

Date: 2027-01-01
Source: `schubergphilis/claude-docker` main @ `ee5bee82fb48` (commit date 2027-01-01), read via `git show FETCH_HEAD:` from a local checkout of the v1 fork. Nothing was checked out or modified.

Question: can a clean-room reimplementation for OpenCode be built from `openspec/specs/*/spec.md` plus `docs/*.md`, without reading `run.sh` (4,698 lines) / `entrypoint.sh` (599) / `session-registry.sh` (138)?

**Verdict, short form:** mostly yes, with caveats. The specs are unusually detailed: 16 capabilities, 183 requirements, 584 scenarios, about 5,100 lines. They are mostly written as observable behaviour, so they work well as a requirements source. About 62% of requirements describe behaviour that any agent sandbox would need, and about 81% of the runtime (non-CI) requirements do. But:

1. **The security baseline is not specified.** Capability drop, `no-new-privileges`, `--init`, the root-to-host-UID privilege drop and the volume chown only appear in `docs/security.md` / `docs/usage.md`. No spec covers them, and they have zero spec hits.
2. **The base specs are stale for `--glab` and `--api`.** The unarchived change `openspec/changes/auth-proxy-glab-api` (22 of 24 tasks done) is already in `run.sh`. The base specs still say the real token is forwarded. Read the change deltas as part of the spec.
3. Every requirement is phrased as "`run.sh` SHALL…". About 16% of them dictate mechanism: stage dirs, `/etc/gitconfig`, lstat/inode reads, env-var handoff names, squid/Caddy.
4. The tests are plentiful (~1,000 cases) but mostly white-box. Only the in-container assertion script and the end-to-end harnesses can be adapted as conformance tests.

---

## 1. Spec inventory

Classes: **(a)** agent-generic sandbox behaviour, **(b)** Claude-specific (or an agent adapter that needs rewriting for OpenCode), **(c)** distribution / CI / maintenance.

| Spec | Req | Scen | Purpose (one line) | Class | Split |
|---|---:|---:|---|---|---|
| api-egress-policy | 32 | 102 | `--egress-lock`: agent on an `--internal` network, egress only via a logging forward proxy; optional host allowlist, DNS closed, metadata/loopback denied, evidence log saved | a (bound to `ANTHROPIC_BASE_URL`) | 30a / 2b (managed-settings pin; `CLAUDE_CODE_USE_GATEWAY_AUTH`) |
| cli-help | 5 | 12 | `-h/--help` lists every flag, has no side effects, does not intercept after `--` | a | 5a |
| container-runtime | 11 | 37 | docker/podman selection, Windows/MSYS path handling, `--add-host`, git `safe.directory` trust, git identity, `checkStat=minimal` | a | 10a (3 are Windows-only) / 1c (LF line endings) |
| external-cli-tools | 8 | 56 | gh/glab/aws/az/tfenv/git-lfs in image; per-flag credential opt-in; tmpfs masks over non-opted-in credential dirs; git credential helpers | a | 7a / 1b (custom model endpoint `--api`) |
| gh-auth-proxy | 10 | 31 | Per-session TLS-terminating sidecar holds the GitHub token, injects it, applies a deny policy, writes an audit log, fails closed, reaps orphans | a | 10a |
| homebrew-distribution | 5 | 14 | Homebrew tap/formula that pins the image version | c | 5c |
| host-config-parity | 14 | 52 | Bring host `~/.claude` items (skills, agents, commands, statusline, settings.docker.json, plugins) in safely; TERM/COLORTERM; verify mounts landed | mostly b | 3a (COLORTERM, Ghostty TERM, "Mounts land where run.sh put them") / 11b |
| image-distribution | 12 | 41 | GHCR multi-arch publish, gated on lint+scan, release drafting, PR-title rules, scanner suppressions | c | 12c |
| image-identification | 3 | 8 | `/etc/claude-docker-build` build id, printed at start, banner | a | 3a |
| image-vulnerability-scan | 8 | 25 | Trivy/grype gating, accepted-risk files with expiry, scheduled rescans | c | 8c |
| multi-workspace-mounts | 31 | 75 | N workspaces at `/workspaces/<basename>`, collisions, `--ro`/`--ro=PATH`, `--` passthrough, `--yolo`, worktrees, read-only `.git/config` + hooks overlays, host path map | mostly a | 24a / 7b (`--add-dir`, `--yolo`, `--append-system-prompt` notes/path map) |
| openspec-cli | 2 | 3 | Ship the pinned `openspec` CLI in the image | c | 2c |
| package-managers | 12 | 37 | uv/uvx, pnpm/pnpx pinned+verified, `--registry` passthrough, `--npm-cooldown`, PATH order | a | 12a |
| persistent-session-storage | 8 | 14 | Named volumes for history/login; `--ephemeral`; per-container session tmpfs; cross-container registry + resume guard | mostly b | 2a (persist, `--ephemeral`) / 6b |
| secret-sites | 7 | 29 | `--secrets`: generic `CLAUDE_DOCKER_SECRET_<NAME>` binds one header credential to one host in the sidecar; agent gets a placeholder | a | 7a |
| version-pin-refresh | 15 | 48 | `update_pins.py` soak-gated pin refresh, hashes for both arches, runtime verification | c | 15c |
| **Total** | **183** | **584** | | | **113a / 27b / 43c** |

- **Agent-generic: 113/183 = 62%** of all requirements, or **113/140 = 81%** excluding CI/distribution.
- Of the 113, 3 are Windows-only (MSYS argv, Windows UID, PowerShell launcher) and out of scope for a Mac-only arm64 MVP.
- About a dozen (a) requirements name Claude env vars (`ANTHROPIC_BASE_URL`, provider hosts `*.anthropic.com`). The concepts carry over to OpenCode unchanged, but OpenCode's equivalent is provider config in `opencode.json`, not env vars.
- Several (c) specs (pin refresh, vuln scan, image publish) are worth copying in spirit, because "verifiable security" depends on them.
- Pending change `openspec/changes/auth-proxy-glab-api` adds 22 requirements and 96 scenarios: new `api-auth-proxy` (6 req) and `glab-auth-proxy` (9 req), plus modified deltas to 3 specs. Count it as part of the current behaviour.

## 2. Spec quality for clean-room use

**Overall:** the requirements are normative (SHALL/MUST), and the scenarios are mostly GIVEN/WHEN/THEN over observable effects: exit code, stderr text, container env, `/proc`, mounts, network reachability. Every requirement names `run.sh` as the actor, but in most of them `run.sh` could be replaced by "the launcher". A keyword heuristic flags about 30 of 183 (~16%) as describing mechanism rather than behaviour. The worst are container-runtime (7/11), multi-workspace-mounts (6/31) and host-config-parity (5/14). The api-egress-policy spec is behaviourally clean but still mentions squid 17 times.

### Good examples (implementation-independent, testable)

1. **gh-auth-proxy / "GitHub token is isolated from the agent container"**: "`echo $GH_TOKEN` inside the agent container prints `claude-docker-proxy` … `gh auth token` … does not output the host token … the host token appears nowhere in `/proc/1/environ`". This is a pure black-box security property.
2. **api-egress-policy / "The network is the boundary"**: "A client inside the agent container that ignores proxy settings SHALL NOT reach any external address, whether it dials by name or by IP. External DNS names SHALL NOT resolve inside the agent container." It states the property, not the mechanism, and it is exactly what a verifiable-security story needs.
3. **multi-workspace-mounts / "Reject basename collisions"** (with "Reject only basenames that break `docker -v` parsing"): "WHEN user runs `claude-docker ~/client-a/api ~/client-b/api` THEN … exits non-zero with a message naming both host paths AND no container is started." It is precise, covers edge cases (symlink, same path in two modes), and can be checked from the outside. The allowlist grammar and secret grammar requirements are similarly crisp.

### Poor examples (mechanism, or not testable)

1. **host-config-parity / "Bind-mount host Claude config items"** prescribes the implementation: copying into a stage dir under `$HOME`, "each directory is entered and checked to be the inode `lstat` names", a three-level symlink policy, and Colima sharing rationale. The real requirement ("host config items reach the container read-only; no host file outside them is reachable via symlink swaps") is buried under the mechanism.
2. **container-runtime / "In-container git compares minimal stat data"**: "the entrypoint SHALL set `core.checkStat = minimal` in `/etc/gitconfig` … `run.sh` SHALL NOT pass the setting through `GIT_CONFIG_*` env". It dictates where and how, not what. Similarly, "Container runtime is selected" requires invoking `<runtime> run` "with the identical argument list the wrapper previously passed to `docker run`", which references the old implementation. The container-runtime Purpose is literally `TBD`.
3. **persistent-session-storage / "Session registry in the shared volume"** (a background process "every 2 seconds, copies each `*.json` … by write-and-rename … rewrites `.heartbeat.json`") is an implementation design written as a requirement. It is also Claude-internal. Honourable mention: **multi-workspace-mounts / "Sibling worktrees supported"** says `git status` "MAY fail until `git worktree repair` is run", which is not testable.

Other patterns to watch:

- Several requirements describe what to tell the *model*, for example "The session is told that repo config is read-only", with quoted strings passed via `--append-system-prompt`. These are agent adapters and need an OpenCode mechanism such as `instructions` / AGENTS.md injection.
- Internal env handoffs are specified as contract: `CLAUDE_DOCKER_MOUNTS`, `CLAUDE_DOCKER_TRUSTED_WORKSPACES`, `CLAUDE_DOCKER_PLUGINS`. A new design does not need to keep them.

### Behaviour in the implementation not covered by any base spec

I checked this by grepping the `run.sh` `case` flags, its `CLAUDE_DOCKER_*` variables and its key `docker run` options against the spec text:

| Behaviour | Where it lives | Spec coverage |
|---|---|---|
| `--cap-drop ALL` + `--cap-add CHOWN/SETUID/SETGID/DAC_READ_SEARCH`, `--security-opt no-new-privileges`, `--init` (tini), Docker default seccomp | `run.sh` ~L4570-4610; `docs/security.md` "Hardening" | **None** (0 hits for cap-drop / no-new-privileges / `--init`). Only docs, plus smoke assertions (`check_security`: NoNewPrivs=1, CapEff, no sudo) |
| Root-start, then `useradd` + chown walk + `runuser` drop to `HOST_UID/GID`; root-run fallback; podman rootless `--userns=keep-id --user 0:0` | `entrypoint.sh`, `run.sh`; `docs/usage.md` "File ownership" | Only indirect (mentioned as "the privilege drop" in git/Windows requirements). No requirement of its own. |
| Sidecar hardening (`--cap-drop ALL --cap-add NET_BIND_SERVICE`, `no-new-privileges`, squid as non-root) | `run.sh` ~L3313, L3595 | None |
| Named volumes `claude-code-root` / `claude-code-home` layout | `run.sh` | Partial (ephemeral requirement names them) |
| `--glab-direct`, glab/api sidecar, `claude-auth-proxy-<id>` naming | `run.sh` | **Not in base specs.** Only in the unarchived change `auth-proxy-glab-api`; the base `external-cli-tools` still says `GITLAB_TOKEN` is forwarded. |
| `--tmux` / `--iterm` / `CLAUDE_DOCKER_TMUX` wrapping, `/etc/tmux.conf` Shift+Enter fix | `run.sh`, Dockerfile | Only listed in cli-help; no behavioural requirement |
| `--tfe` | `run.sh` | Covered in external-cli-tools (OK) |
| Child-image extension via `CLAUDE_DOCKER_IMAGE` | docs/usage.md "Extending the image" | Only as a Homebrew default override; the extension contract is unspecified |
| No SSH agent/keys in container; HTTPS-only remotes | docs/auth.md "SSH remotes" | None |
| `CLAUDE_DOCKER_TEST_ENTRY` test hook (replace agent command) | `run.sh` L4436 | None. It matters because the smoke suite depends on it. |
| Statusline tag `CLAUDE_DOCKER_FLAGS` | `run.sh` | Scattered mentions only |
| Dockerfile: base image digest pin, nodejs/task apt pins, npm `--ignore-scripts` with hand-run install scripts, ENTRYPOINT | Dockerfile; docs/security.md "Applied at build time" | Partial (package-managers, version-pin-refresh); base image and entrypoint contract unspecified |
| Auto-mode example settings | `examples/`, docs/security.md "Auto mode" | None (and Claude-specific anyway) |
| Image paste, AgentsView, cost, concurrent sessions | docs/usage.md | None (mostly Claude UX) |

**Conclusion for section 2:** the specs plus `docs/security.md` and `docs/usage.md` together cover nearly everything. The gap that matters most for "verifiable security" is the runtime hardening baseline and privilege-drop model, which must be written as new requirements. Good source material exists in the docs and in `tests/smoke/assert-in-container.sh`.

## 3. Test inventory

About 1,000 test cases in total.

| Suite | Cases | How it works | Reusable as black-box conformance? |
|---|---:|---|---|
| `tests/bats/run.bats` | 433 | `source run.sh`, calls internal functions, stubs `docker`/`gh`/`git` as shell functions, asserts recorded argv | **No.** Tied to bash internals and the docker argv shape. Useful only as a behaviour checklist. |
| `tests/bats/entrypoint.bats` | 97 | sources `entrypoint.sh` functions against fixtures | No |
| `tests/bats/{smoke,egress,gh-proxy-integration,managed-settings-precedence,assert-in-container}.bats` | 35+23+37+22+75 | unit tests *of the test harnesses*, with stubs | No (harness internals) |
| `tests/bats/session-registry.bats` | 10 | unit tests of `session-registry.sh` | No (Claude-specific, internal) |
| `tests/bats/{audit-npm-pins,verify-pinned-versions}.bats` | 10+8 | pin tooling | No (maintenance) |
| `tests/smoke/assert-in-container.sh` | ~153 assertion points, 28 check functions | **Runs inside the container as the dropped user.** Checks `/proc/self/status` (CapEff/CapPrm/CapAmb, NoNewPrivs=1), no sudo, UID/GID, PATH order, git trust, read-only `.git/config` and hooks, workspace write/EROFS, credential presence per opt-in, exact tmpfs mask set, CA install, egress reachability | **Yes, the best candidate.** The contract is env vars (`EXPECT_UID`, `EXPECT_OPTINS`, `EXPECT_RO`, `EXPECT_EGRESS`…) plus a hook that runs it in place of the agent. Adapt paths (`/root/.claude`, `/run/claude-docker`) and Claude-specific checks. |
| `tests/smoke/smoke.sh` | 9-cell CI matrix | drives real `run.sh` + real image with `CLAUDE_DOCKER_TEST_ENTRY`. Cells: uid runner/501/0, cold/warm volume, opt-ins, `--ephemeral`, `--ro` | **Yes, as a design.** Black-box if the new launcher offers an equivalent test-entry hook. |
| `tests/smoke/egress.sh` | 4 cells (default, `--gh`, `--endpoint-port`, `--allowlist`) | real docker, real squid/sidecar; asserts reachability, refusal, teardown | **Yes**, it tests network properties. Needs an endpoint-override hook. |
| `tests/integration/gh-proxy-integration.sh` | 1,508 lines, 7 phases | real sidecar with a mock GitHub upstream via the `CLAUDE_DOCKER_GH_UPSTREAM` test hook; fake token; checks env/`/proc` token absence, header injection, deny policy, audit log, concurrent isolation, fail-closed, orphan reaping | **Yes, high value** for credential isolation. Needs an upstream-override hook. |
| `tests/smoke/session-registry.sh` | end-to-end | multi-container registry/resume guard | Black-box, but Claude-specific |
| `tests/integration/managed-settings-precedence.sh` | end-to-end | Claude managed-settings vs project settings | Claude-specific. The OpenCode equivalent would test config-precedence pinning. |
| Python `tests/test_egress_policy.py` (36), `test_secret_sites.py` (17), `test_api_optin.py` (4), `test_windows_host.py` (13), `test_glab_token.py` (24), `test_az_ca.py`, `test_git_config_overlay.py` | ~100 | `subprocess.run(["bash", run.sh, …])` with `CLAUDE_DOCKER_RUNTIME=none` or a stub `docker` on PATH; asserts exit code + stderr + recorded argv/env | **Partly.** The CLI-level refusal cases (exit 1, message, "no container started") are black-box and are good conformance material for input validation. Cases that depend on validation order or exact stub argv are internal. |
| `tests/test_auth_proxy_caddyfile.py` (32) | renders `run.sh` Caddy heredocs; optional real Caddy with mock upstreams | Static half: no. Behavioural half: the *scenarios* (header replaced, credential stripped, HEAD release-asset exemption) are reusable against any proxy. |
| `tests/test_masks.py` (1) | **regex over `run.sh` source text** | No (the most implementation-bound test there is) |
| `test_update_pins.py` (92), `test_trivyignore.py`, `test_grype_gate.py`, `test_homebrew_workflow.py`, `test_examples.py`, `test_az_lock.py`, `tests/draft-release/*`, `tests/validate-pr-title/*` | ~125 | CI/maintenance tooling | No (class c) |

CI (`.github/workflows/ci.yml`) runs ShellCheck, hadolint, unittest, BATS, draft-release and PR-title tests, the npm pin audit, then a docker-build job with the smoke matrix, the session-registry smoke, the gh-proxy integration, the 4 egress cells, and managed-settings precedence. There are separate workflows for image scanning, publishing, pin updates and Homebrew.

**Recommendation:**

- Build an implementation-independent conformance suite from three sources:
  - (1) an adapted `assert-in-container.sh`, as the "inside" half;
  - (2) a launcher-level harness modelled on `smoke.sh`, `egress.sh` and `gh-proxy-integration.sh`;
  - (3) CLI input-validation cases from the Python suites, rewritten against a fake runtime.
- To make this possible, the new launcher needs explicit **test hooks as a spec'd contract**: replace the agent command, override sidecar upstreams, and select a runtime stub.
- Do not port `run.bats` or the source-regex tests.

## 4. Feature list by tier (for incremental parity)

Bold items are security-relevant and should ship with conformance tests from the first iteration.

**T0: Core sandbox**

- Launch the agent in a container with workspace(s) at `/workspaces/<basename>`; the first is the cwd; `--` passthrough to the agent.
- Path validation: reject `:` and empty basenames and basename collisions; fail before any container starts.
- **Hardening baseline:** `--cap-drop ALL` (+ minimal setup caps dropped before exec), `no-new-privileges`, `--init`, default seccomp, no sudo.
- **Privilege drop** to host UID/GID, so files land owned by the user.
- `--ro` / `--ro=PATH`; warn on a read-only path nested inside a writable one.
- `--yolo` (OpenCode equivalent: permission config).
- docker/podman runtime selection (podman can come later; Mac-only arm64 Docker/Colima first).
- `-h/--help` with no side effects.
- Build id in image, printed at start.
- Git inside: identity forwarded; **`safe.directory` only for owned workspaces**; **read-only `.git/config` and hooks overlays** (these stop a session from planting host-executed git config).
- TERM/COLORTERM forwarding.

**T1: Credentials (default none; opt-in per flag)**

- **Default: no host credentials; tmpfs masks over every non-opted-in credential dir on persistent volumes.**
- `--aws` (config + sso read-only, env forwarding). This matters because the user's LiteLLM fronts Bedrock/Azure.
- `--gh` via the **auth-proxy sidecar** (per-session CA, token injection, deny policy, audit log, fail closed, orphan reap); `--gh-direct` fallback.
- `--glab` / `--glab-direct` (pending change), `--az`, `--tfe`.
- `--secrets` (generic header-credential sites).
- `--registry` (npm/uv/pip config), `--npm-cooldown`.

**T2: Model endpoint and egress**

- `--api` / `--api-direct`: custom model endpoint (LiteLLM) with **the gateway key kept in the sidecar**. OpenCode needs provider config rewriting, not `ANTHROPIC_*` env.
- `CLAUDE_DOCKER_API_CA` private CA.
- **`--egress-lock`**: internal network + logging forward proxy, provider hosts refused, **endpoint pinned against workspace config override**, metadata/loopback denied, log saved on host, fail-closed lifecycle.
- **`--egress-allowlist`**: allow-only list, DNS closed and probed before start, evidence saved.
- `CLAUDE_DOCKER_ADD_HOSTS`.

**T3: Config passthrough (agent adapter, must be redesigned for OpenCode)**

- Host agent config dir (`--claude-dir` becomes an OpenCode config dir: `~/.config/opencode`, agents, commands, AGENTS.md, themes) copied read-only, **symlink-swap safe**.
- Container-specific settings file seeded per start.
- Plugins with host-side approval and hash verification (in OpenCode, JS/TS plugins are code execution, so this is security-relevant).
- **"Mounts land where launcher put them"** check.
- `--host-paths` path map and read-only notices to the model (via OpenCode instructions).

**T4: Sessions and persistence**

- Named volumes for login/history; `--ephemeral`; cross-workspace history (OpenCode stores sessions under `~/.local/share/opencode`).
- Per-container session records, registry and resume guard: Claude-specific. Re-derive only if OpenCode has the same concurrent-resume hazard.
- Terminal multiplexing (`--tmux` / `--iterm`): the user uses neither, so drop it.

**T5: Distribution and maintenance**

- Pinned base digest; sha256-verified downloads; npm `--ignore-scripts`.
- Pin refresh with soak window and runtime verification.
- Image vulnerability scan gate with expiring accepted risks.
- GHCR multi-arch publish gated on scan; Homebrew tap; child-image extension contract; release drafting.

For a Mac-only arm64 MVP, ignore: Windows/MSYS/PowerShell (3 req), the LF-line-ending requirement, multi-arch publish, and Homebrew.

## 5. Licensing

- Upstream is **Apache License 2.0** (`LICENSE`). `NOTICE` reads: "claude-docker / Copyright 2026 Schuberg Philis / This product is licensed under the Apache License, Version 2.0". It also carries a third-party-software paragraph and a trademark paragraph ("Anthropic, Claude, and Claude Code are trademarks of Anthropic, PBC; this project is not affiliated…"). Source files carry `SPDX-License-Identifier: Apache-2.0` and `Copyright 2026 Schuberg Philis`. CONTRIBUTING states that contributions are inbound=outbound Apache-2.0.
- Reusing spec text or tests is a derivative work, which Apache-2.0 allows. Obligations (section 4):
  - include the license;
  - keep the copyright/SPDX headers on copied or adapted files;
  - add a prominent notice that modified files were changed (4b);
  - **carry the upstream NOTICE attribution** in the new project's NOTICE, e.g. "This product includes material (specifications, tests) derived from claude-docker, Copyright 2026 Schuberg Philis, licensed under Apache-2.0."
- No trademark rights are granted (section 6). Don't brand the fork with "Claude". Keep a not-affiliated line for Anthropic and, where relevant, for the OpenCode/sst project.
- "Clean room" is therefore an **engineering discipline, not a legal necessity**. The license already permits copying code. Avoiding `run.sh` is about not inheriting its design, not about avoiding infringement. Citing upstream as inspiration in README/NOTICE (the user's stated preference) is both sufficient and required if any spec text or test is adapted.
- The v1 fork had Apache `LICENSE` and the upstream `NOTICE`.

> **Decision (2027-01-01, after this note was written):** this repository has no `NOTICE` file until something requires one. The maintainer regards upstream's `NOTICE` as a mistake; it holds no third-party attributions. Lineage and the copyright line are in the README. If upstream still ships a `NOTICE` when spec text or tests are adapted from it, Apache-2.0 section 4(d) applies: settle that then, by having the upstream `NOTICE` removed or by adding one here.
