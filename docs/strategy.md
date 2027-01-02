# opencode-docker: strategy for a new implementation with a path to parity

Date: 2027-01-01. Status: direction agreed 2027-01-01 (see section 7).
Nothing is implemented yet.

This replaces two earlier plans written for the v1 fork (since
deleted): an upstream-port plan in that fork's issue #1, and an in-place
MVP plan that had no route to parity.

Evidence is in [`research/`](research/):

- [R01-container-sandboxes](research/R01-container-sandboxes.md): 14 projects and five design approaches.
- [R02-enforcement-and-verification](research/R02-enforcement-and-verification.md): egress, credentials, hardening, verification
  practice, and known escapes from 2025–2026.
- [R03-upstream-specs](research/R03-upstream-specs.md): whether claude-docker's specs can drive a new
  implementation.

## 1. Recommendation

Build a new, small, compiled launcher. It starts two containers per
session:

- **The agent container** holds OpenCode. It has no capabilities and
  sits only on an `--internal` Docker network.
- **A proxy sidecar** is the only way out. It holds every credential.

Take the *requirements* from claude-docker's specs and security docs, not
its code. Prove every security claim with a black-box conformance suite
that attacks from inside the agent container. Measure parity as "this
upstream requirement has a passing conformance test", and generate that
report from test results rather than maintaining it by hand.

Get there in thin milestones, each ending with a working end-to-end path.
M1 is the development baseline: OpenCode in Rex, talking to LiteLLM, with
*nothing else* reachable and no key in the container. M2 adds allowlisted
egress and is the first version useful for daily work.

Scope is OpenCode only. Claude Code stays on claude-docker. "Parity" means
the agent-generic claude-docker requirements, implemented for OpenCode.

### Why not the alternatives

- **Porting onto upstream `run.sh`:** 4,698 lines of bash with 454
  mentions of Claude. The tests source the script and stub docker, so they
  verify the bash rather than the behaviour. Every upstream change means
  another merge.
- **Upgrading the current fork in place:** quick, but it never catches up.
  That's the objection to the previous plan.
- **A VM or from-scratch sandbox (Wraithbox):** it stopped after 67 days,
  with 103k lines of Go and 490k words of design, and never ran an agent
  end to end. Its retrospective (Wraith Box's R14-retrospective) is the rulebook for this plan:
  - thin end-to-end path first;
  - run it for real early;
  - status you can read by machine;
  - a bar that follow-ups must clear.

## 2. What the research says

### Five design approaches

| | A. Bash wrapper around `docker run` | B. Devcontainer with in-container firewall | C. Compiled CLI + proxy sidecar + declarative policy | D. Privileged eBPF control plane | E. MicroVM + host proxy |
|---|---|---|---|---|---|
| Small team, one increment at a time, on Docker | good early, poor later | good | **good** | poor | build: poor; buy: good |
| Testability | poor (tests stub docker) | poor | **high**: unit, golden config, black-box | medium | medium |
| Verifiable security | medium (with `--internal`) | weak: the confined container holds `NET_ADMIN`, and DNS is usually open | **high**: topology enforces it | high | high |
| Multi-agent | poor | poor | **good** (adapter per agent) | good | good |
| Rancher Desktop, arm64 | yes | yes | yes | kernel-dependent | n/a (Rancher VM has no `/dev/kvm`) |

Approach C wins on every axis that matters here. The projects behind
each approach are in R01-container-sandboxes. claude-docker is approach
A; Wraithbox was approach E.

### Three facts that shape the design

1. **Egress is enforced by the network layout, with no firewall inside the
   container.** Verified on an Apple Silicon Mac (Rancher Desktop, Docker 29.9,
   2027-01-01): a container on an `--internal` network with all
   capabilities dropped has no default route. Direct connections to
   `1.1.1.1` fail, Docker's DNS returns SERVFAIL for external names, and
   the Lima host gateway is unreachable. On a plain `--internal` network
   the bridge gateway is the Docker VM itself, so the agent network also
   uses `gateway_mode_ipv4=isolated`, and IPv6 stays off on the agent
   endpoint. Spike X04-isolated-gateway showed that with both, neither
   the VM nor the macOS host is reachable. So the agent doesn't need
   `NET_ADMIN`, and there's no window where a firewall hasn't started yet
   and traffic leaks. The risk to watch is the opposite one: a
   Docker/Rancher upgrade that changes this. The conformance suite catches
   that.
2. **Proxy header injection keeps the model credential out entirely.**
   OpenCode's provider `baseURL` points at a plain-HTTP route on the
   sidecar. The sidecar adds the LiteLLM key and forwards to one fixed
   HTTPS upstream. This is upstream's Caddy pattern, and it avoids
   placeholder swapping, which keeps producing bugs where the real key is
   echoed back (a 2026-11-27 advisory in another sandbox, and iron-proxy's
   `replace` mode; R02-enforcement-and-verification, section 7).
3. **Nobody verifies well on macOS Docker.** No surveyed project fuzzes
   its proxy or runs adversarial tests on Docker/Rancher Desktop in CI.
   Two surveyed projects come closest, and neither runs on macOS Docker
   in CI (R01-container-sandboxes). A suite that
   runs hostile probes from inside the agent container, with a positive
   control for every negative, is a genuine differentiator, and it's
   cheap to build.

### The mistakes behind most 2025–2026 escapes

Each is a rule in this design:

- **The host acting on files the sandbox wrote:** `.git/hooks`,
  `core.fsmonitor`, agent settings. This was most of the Claude Code
  escapes.
- **The proxy and the upstream server parsing the same request
  differently.** That's why method, path and MCP rules stay out of the
  early trust boundary.
- **Failing open** when the allowlist is empty or the config doesn't
  parse.
- **An incomplete list of blocked private addresses,** or a name resolved
  before it is checked against the allowlist.
- **Credentials accepted anywhere in a request,** rather than only in one
  header.

## 3. How "clean room" should be read

Legally, a clean room isn't needed. claude-docker and Wraithbox have
the same copyright holder (Schuberg Philis) and author as this project,
so reusing their text, tests and research needs no extra attribution:
the copyright and authorship are already ours (decision 10). That
exemption holds only where copyright and author match. Anything else is
reused under its own license, with the attribution it requires. As an
*engineering* choice a clean room is right: new code and new design, no
`run.sh` reading while designing.

Wraithbox is reference material, not a requirements source. When
writing a spec, read the Wraithbox spec for the same area and reuse
what fits the realistic bar of the threat model. Don't cite it: a
spec's rationale stands on its own, and the maintainer decides.

The requirements come from:

- **Upstream's 16 base specs** (183 requirements, 584 scenarios).
  - 113 of them are agent-generic.
  - 27 are Claude-specific (config and plugins, session registry,
    managed settings).
  - 43 are about distribution.
  - Read the pending `auth-proxy-glab-api` change as current: it moves
    the GitLab and gateway keys into the sidecar.
- **`docs/security.md` and `docs/usage.md`.** The hardening baseline lives
  only there: `cap-drop ALL`, `no-new-privileges`, `--init`, dropping to
  the host UID, and sidecar hardening. **No spec covers it, so write it as
  our first spec.**
- **`tests/smoke/assert-in-container.sh`** (about 153 in-container
  assertions) and the `smoke.sh`/`egress.sh` cells. These are the nearest
  thing upstream has to black-box conformance tests. Port the ideas, not
  the bash.

About 16% of upstream requirements describe mechanism rather than
behaviour, for example the lstat/inode staging steps and the 2-second
registry rewrites. Restate those as behaviour, or drop them.

## 4. Architecture

```
host (macOS)                        Docker VM (Rancher Desktop)
┌────────────────────┐   compose   ┌──────────────────────────────────────────┐
│ ocd (Go binary)    │────────────▶│ net: ocd-<session>-int (--internal,      │
│                    │             │      isolated gateway, no IPv6)          │
│  • reads policy    │             │  ┌────────────────────┐                  │
│  • renders compose │             │  │ agent: opencode    │  no caps, non-root│
│    + proxy config  │             │  │ ro rootfs, tmpfs   │  workspace bind   │
│  • fetches secrets │             │  └─────────┬──────────┘                  │
│    (1Password/env) │             │            │ only route                  │
│  • self-test gate  │             │  ┌─────────▼──────────┐  net: egress     │
└────────────────────┘             │  │ proxy sidecar      │──────────────▶ LiteLLM,
                                   │  │ holds credentials  │   allowlisted hosts
                                   │  └────────────────────┘                  │
                                   └──────────────────────────────────────────┘
```

- **Launcher.** A Go binary. It's a single static file, with strong
  testing and fuzzing. Most surveyed compiled launchers chose Go
  (R01-container-sandboxes), and Wraithbox showed that agents write
  careful Go.
  - It *renders a compose project* per session and runs `docker compose`.
  - The rendered files are the effective policy: reviewable, golden-tested,
    and printable with `ocd explain`.
  - No daemon.
- **Proxy.** Start with what upstream has already validated: **Caddy** for
  the credential-injecting reverse-proxy routes, and **Squid** for the
  CONNECT/SNI allowlist. Both are pinned by digest.
  - iron-proxy (Apache-2.0) was evaluated as a replacement for both in
    X05-proxy-choice. In MITM mode it passed all 19 draft cases and
    Squid + Caddy passed 17, but it needs a CA in the agent, runs open
    when its policy has no allowlist, and has a single maintainer.
    **Squid + Caddy stays** (decided 2027-01-02).
  - Without TLS interception Squid can't see the inner `Host`, so
    domain fronting on an allowed host is an accepted risk. It adds
    nothing beyond "data sent to allowed hosts". Revisit (Squid ssl-bump
    or iron-proxy MITM) if a shared-CDN host is ever allowlisted.
  - Never write our own proxy.
- **Agent profile.** One small declarative file holds everything specific
  to OpenCode:
  - its image;
  - its state directories (OpenCode uses four XDG directories);
  - the hosts it needs (none beyond the model route for M1, with
    `OPENCODE_DISABLE_MODELS_FETCH=1` and `OPENCODE_DISABLE_AUTOUPDATE=1`;
    X01-internal-network-model-route);
  - its credential routes;
  - how its config is seeded.

  Only the OpenCode adapter is in scope. Keep agent-specific values in
  this one file rather than scattered through the launcher, because that
  is what makes the code readable. Don't build a plugin system or a second
  adapter.
- **Policy.** One declarative file, layered: built-in, then user, then
  project (the project layer is ignored unless the repo is trusted). It
  renders the proxy config *and* the conformance cases, so a written
  policy is a tested one.
- **Conformance suite.** pytest, black-box. It drives the real `ocd` on a
  real engine and probes from inside the agent container. It stays
  independent of the launcher's language and internals.
  - Each case: attack, expected denial, positive control.
  - JUnit output feeds the parity report.
  - The launcher ships the probe subset as a **startup self-test**: if any
    escape probe succeeds, OpenCode doesn't start.

## 5. Milestones

Each milestone ends with a working end-to-end path plus the conformance
cases that prove its claims. M1 is a development baseline. From M2 on,
every milestone is a version the maintainer uses daily. M3 to M5 can be reordered; M0
to M2 can't.

### M0 — Spikes (a few days, throwaway code on `spike/x<NN>-<slug>` branches)

Each spike answers one question with a yes or no:

1. OpenCode 2.7 on an `--internal` network, with LiteLLM only through a
   Caddy route. Does it start and chat? Does it need `models.dev` or npm
   at runtime, and can that be turned off or baked into the image?
   **Answered (X01):** yes. It needs neither with
   `OPENCODE_DISABLE_MODELS_FETCH=1`; npm plugins must be baked at build.
2. Rex → `docker compose run` TTY. Do keys, resize and the `Ctrl+X` leader
   work?
3. A read-only root filesystem plus tmpfs with OpenCode's SQLite state on
   a named volume. Does it work, and is it fast enough? Answered: yes, with
   conditions ([X03](spikes/X03-readonly-rootfs-state.md)): exec on the
   cache and `TMPDIR` tmpfs (decided 2027-01-01), `--standalone`, and the
   launcher enforces one session per volume.
4. Is Docker 28+ `gateway_mode_ipv4=isolated` available on Rancher
   Desktop? Is the host reachable any other way?
5. Squid+Caddy vs iron-proxy. Which passes the draft proxy cases with less
   configuration?

### M1 — Thin path: "OpenCode can reach the model and nothing else" (development baseline)

- `ocd [dir]`:
  - workspace bind mount, files owned by the host UID;
  - hardening baseline: no caps, `no-new-privileges`, non-root,
    read-only rootfs, pids/memory limits, `--init`;
  - one persistent state volume and `--ephemeral`;
  - private server mode (the shared OpenCode service disabled,
    `--standalone`; with a persistent volume the shared service adds
    about 5 s to every start, X03);
  - the terminal attached with `docker compose run --rm`, with a
    launcher-owned `detachKeys` so OpenCode's `Ctrl+P` isn't swallowed
    (X02-rex-tty);
  - one session per state volume, refused otherwise (OpenCode doesn't
    refuse a second instance itself, so the launcher does; X03);
  - the LiteLLM key fetched from 1Password by the launcher (the dotfiles
    pattern) and held only by the sidecar.
- `.git/hooks` and `.git/config` mounted read-only (upstream
  `multi-workspace-mounts`).
- Conformance v1:
  - network: no route, no DNS, no host, VM or metadata access, IPv6
    off, fails closed when the sidecar stops (cases listed in
    X04-isolated-gateway);
  - credential: key absent from env, files and `/proc`; an echo server
    never sees it;
  - hardening: `CapEff`, `NoNewPrivs`, Seccomp, read-only root.
- Self-test gate. CI on Linux, with the same suite run locally on Rancher
  before each release.
- First specs: [S02-hardening-baseline](spec/S02-hardening-baseline.md),
  [S03-model-route](spec/S03-model-route.md),
  [S04-workspace-mount](spec/S04-workspace-mount.md) and
  [S05-session-state](spec/S05-session-state.md). The upstream
  requirements they cover are in [`parity.yaml`](../parity.yaml).

### M2 — Allowlisted egress (first daily-usable version)

- Forward-proxy allowlist from the policy file: GitHub, npm, PyPI and
  others. Blocked private, link-local, metadata, NAT64 and IPv4-mapped
  addresses, checked after resolution. Port 443 only. Refuses IP
  literals and a TLS SNI that isn't on the allowlist. Fails closed on an
  empty or invalid policy. Fronting between allowed names (an SNI or
  inner `Host` that differs from the CONNECT host but is itself
  allowlisted or hidden by TLS) is not refused (X05-proxy-choice).
- `ocd explain` prints the effective policy.
- Maps to upstream `api-egress-policy` (32 requirements).

### M3 — GitHub via the sidecar

- `--gh`: the token is injected by the sidecar, the agent gets a
  placeholder identity only, and the upstream GitHub policy rules apply
  (no repository deletion, and so on).
- Maps to upstream `gh-auth-proxy`. Port `gh-proxy-integration.sh` as
  black-box cases against a mock upstream.

### M4 — Host config parity

- `AGENTS.md`, `agents/`, `commands/`, `skills/` and `themes/` mounted
  read-only. `opencode.docker.json` and `cli.docker.json` seeded as
  writable copies.
- Plugin policy: a reviewed allowlist, installed at image build, never
  from the host's `node_modules`.
- Maps to upstream `host-config-parity`, redesigned for OpenCode.

### M5 — Remaining generic parity

- `--ro`, multiple workspaces, `--aws`, `--glab`, `--registry`, the
  package-manager defaults and cooldown, `--tfe`, generic secret sites.
- Each one means an upstream requirement gets a passing case.

### M6 — Switch-over

- Stop using the v1 fork's code (`dtump/opencode-docker`) day to day
  once the parity report is green for every generic requirement the
  maintainer cares about.

### Later (not scheduled)

- gVisor `runsc`: arm64 support is good and it needs no KVM, but it needs
  a Rancher spike.
- SBOM and cosign on the images.
- A scheduled CI canary against the current Docker and Rancher releases.
- Clone/worktree workspace mode for parallel sessions.
- Linux and Podman support claims.
- Publishing and Homebrew.

## 6. Verification and status, made machine-readable

- **Parity matrix** (`parity.yaml`): a list of upstream requirement IDs,
  each with our spec, our conformance case IDs, and a status of `planned`,
  `dropped (reason)` or `claude-only`. A script combines it with the JUnit
  results into `PARITY.md`. Nobody edits status by hand.
- **Threat model** ([`docs/threats/`](threats/T00-index.md),
  T00-index): written in M1. It names the adversary, the assets and
  the boundaries, and lists the risks we accept, among them:
  - data sent to allowed hosts, including by domain fronting through
    an allowed host (X05-proxy-choice);
  - a read-write workspace;
  - a shared kernel with the Docker VM;
  - OpenCode's local server ports, which are never published.
- **Specs** stay small and describe behaviour. A spec is "Implemented"
  only when its cases pass in CI.
- **A bar for follow-ups** (the Wraithbox lesson): a review finding
  becomes an issue only if it's a defect in code that exists, or a
  missing conformance case for a claim already made.

## 7. Decisions

Decided by the maintainer on 2027-01-01:

1. **Repository:** a new repo. The v1 fork's code stays in use until the
   new tool replaces it (M6).
2. **Language:** Go for the launcher, Python (pytest) for the
   conformance suite.
3. **Scope:** OpenCode only. Claude Code stays on claude-docker.
4. **Milestones:** M1 (model route only) is the development baseline. M2
   (allowlisted egress) is the first useful version.
5. **Proxy:** Caddy + Squid as the baseline. iron-proxy is evaluated in
   spike X05-proxy-choice.

Later the same day:

6. **Name and home:** `lsimons/opencode-docker`, a new repository. The
   v1 fork of that name was deleted first; its code survives upstream in
   `dtump/opencode-docker`.
7. **Licensing:** Apache-2.0, "Copyright 2027 Schuberg Philis", as in
   `schubergphilis/claude-docker`. No `NOTICE` file until something
   requires one; lineage is recorded in the README.
8. **Project harness:** the docs structure and ID kinds
   (S01-spec-based-development, `docs/agents/`, issue forms, labels) are
   adapted from the harness of `lsimons/mdd2`, which took them from
   Wraithbox, trimmed to what this project needs.

On 2027-01-02:

9. **Proxy after X05:** decision 5 stands. Squid + Caddy, no TLS
   interception, domain fronting on allowed hosts accepted.
10. **Prior art:** claude-docker and Wraithbox share this project's
    copyright holder and author, so their material is reused without
    extra attribution. Third-party material is reused only under its
    license, with the attribution it requires. `parity.yaml` maps
    claude-docker requirements to measure coverage, not to credit them.
    Specs don't record which of our own projects a requirement or
    decision came from; the maintainer is the decider.
