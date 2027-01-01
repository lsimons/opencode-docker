# Running coding agents in containers: survey of projects and design approaches

**Date:** 2027-01-01
**Question:** How do other projects run coding agents (Claude Code, OpenCode, Codex and others) in containers or
lightweight isolation on a developer laptop? Which design approach should a clean-room OpenCode equivalent of
`schubergphilis/claude-docker` take?
**Scope:** The user wants a fairly simple design that runs on plain Docker or Rancher Desktop on an Apple
silicon Mac. So this survey covers container, sidecar, compose and devcontainer designs in depth. MicroVM and
daemon designs are covered only briefly, for contrast. The earlier macOS VM research (OpenShell, fence,
agent-safehouse, Tart/Softnet, clodpod, chamber, GhostVM) is not repeated here. Only significant changes since
October 2026 are noted. For egzo, iron-proxy, nono, matchlock and DefenseClaw, the October 2026 notes in
[Wraith Box's research](https://github.com/wraithbox/wraithbox/tree/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research) (R01, R04, R05, R06, R07) are the baseline.

## Method and caveats

- Web search was not available in this session: the LiteLLM proxy rejects the server-side search tool. Projects
  were found through `gh search repos` and the "alternatives" pages that egzo and cco maintain, and then read at
  the source.
- The repositories were shallow-cloned locally and read
  with `grep` and `sed`. None of their code was built or run, so every behavior below is as documented or as read
  in the code. None of it was measured.
- Star counts, last push, release and licence come from the GitHub API on 2027-01-01. Line counts come from
  `git ls-files | xargs wc -l`. They are rough and include tests and docs unless stated otherwise.
- Vendor docs (Docker Sandboxes) were read through WebFetch on 2027-01-01.

## Summary table

| Project | Lang / size | Boundary | Egress | Credentials | Verification | Licence / activity |
|---|---|---|---|---|---|---|
| Anthropic devcontainer ref | sh + JSON, ~200 lines | container | iptables + ipset in the container, resolved once at start | in container | self-check `curl example.com` at start | repo licence n/a; last changed 2026-06-30 |
| Trail of Bits claude-code-devcontainer | sh/py, ~1.7k | container | **open** by default | env passthrough | none | Apache-2.0, **archived**; replaced by `coop` (VM) |
| mattolson/agent-sandbox (`agentbox`) | Go CLI + py proxy, ~23k | container + sidecar | mitmproxy sidecar enforces; iptables in the agent container only lets traffic reach the proxy | **proxy injects headers** from a host secret directory | proxy unit and integration tests in CI; ADRs; bypass matrix planned (m18) | MIT, 219★, v0.17.1 (2026-09-06), pushed 2026-10-20 |
| egzo | Go, ~123k | container per agent (+ optional gVisor or Kata) | `--internal` network, proxy sidecar, SNI/TLS, private addresses refused | **placeholder swapped by the proxy** | 118 black-box pytest spec files against a real engine, "assume the agent is hostile"; `known-issues/` | **AGPL-3.0**, v0.24.0 (2026-12-30); **not yet on macOS** |
| clawker | Go, ~257k | container + privileged control plane | eBPF cgroup programs + CoreDNS NXDOMAIN + Envoy MITM, deny by default | git creds forwarded (SSH/GPG agent); harness login inside | adversarial C2 harness; published red-team assessment on Docker Desktop for macOS | MIT, 61★, v2026.12.1 |
| StrongDM Leash | Go | container + privileged manager container | eBPF LSM + MITM proxy, Cedar policy | API keys forwarded as env (proxy header injection available) | e2e tests | Apache-2.0, 602★, v1.1.7 (2026-03-11), **quiet since 2026-04** |
| cco | bash, ~3.8k in `cco` + libs | native Seatbelt/bwrap or docker | **open, `--network=host`** | host creds mounted (ro by default) | shell tests (seccomp, paths, sandbox) | MIT, 433★, pushed 2026-09-29 |
| RchGrav/claudebox | bash, ~14.6k | container | iptables in the container | in container | bash tests | MIT, 1.2k★, pushed 2026-09-17; **`NOPASSWD:ALL` sudo** |
| Cleat | bash | container | **open by default**; `cleat egress` optional | Claude login shared into the box | bash tests | MIT, v1.7.2 (2026-12-31) |
| agent37-platform/opencode-docker | compose + sh, ~500 | container | optional nftables in the container, **DNS open** (documented) | env / `auth.json` in a volume | smoke test with a mock OpenAI | 3★, 2026-12-15 |
| textcortex/claude-code-sandbox | TS, ~7.9k | container | open | **`GITHUB_TOKEN` in env** | jest | **archived** (2026-02) → Spritz (k8s) |
| dagger/container-use | Go, ~15k | Dagger container per env + git branch | open | Dagger secrets | Go tests | Apache-2.0, **archived** |
| Docker Sandboxes (`sbx`) | closed | **microVM** | host proxy, deny by default, UDP and ICMP off | **host proxy injects** for AI services | vendor docs only | **proprietary**, v0.57.0 (2026-12-16); sign-in required |
| anthropics/sandbox-runtime (`srt`) | TS + Rust, large | process (Seatbelt/bwrap) | proxy + external "decider" | mask/deny with on-egress substitution | 123 sandbox test files | Apache-2.0, 8.8k★, v0.0.84 (2026-12-18) |

---

## Project notes (Docker-first)

### 1. Anthropic Claude Code devcontainer reference

Source: https://github.com/anthropics/claude-code/tree/main/.devcontainer. The last commit to `.devcontainer`
was on 2026-06-30.

- **Shape:** `devcontainer.json`, a `Dockerfile` and `init-firewall.sh` (~140 lines). VS Code or the
  devcontainer CLI launches it.
- **Boundary:** a container with `--cap-add=NET_ADMIN --cap-add=NET_RAW`. The user is `node`, with a sudoers
  rule limited to `/usr/local/bin/init-firewall.sh`.
- **Egress:** `postStartCommand` flushes iptables, allows UDP 53 to anywhere and **outbound TCP 22 to
  anywhere**, and allows the whole host `/24`. It then adds the GitHub `meta` CIDRs and the A records of about
  seven domains, resolved once, to an ipset, and drops the rest.
- **Verification:** the script ends with `curl https://example.com`, which must fail, and
  `curl https://api.github.com/zen`, which must succeed. That is the only check.
- **Shortcuts:**
  - IPs are resolved once, so the list goes stale and CDN IPs are shared with other tenants.
  - DNS and SSH to any host stay open. SSH goes anywhere, so exfiltration over it is trivial.
  - The whole host /24 is reachable.
  - The container keeps `NET_ADMIN` for its whole life. Only the sudo rule stops the agent from changing the
    rules, and `sudo` plus a script the agent can influence is a thin line.
  - Credentials are inside the container.
- **Lesson:** this is the reference most projects copied. Several projects copied it (claudebox,
  deancourse/claude-code-docker-container, agent37), along with its weaknesses.

### 2. Trail of Bits claude-code-devcontainer → coop

Sources: https://github.com/trailofbits/claude-code-devcontainer (Apache-2.0, **archived**, last push
2026-11-20) and https://github.com/trailofbits/coop (Rust, Apache-2.0, created 2026-04-02, active on 2026-12-31).

- The devcontainer version gives **filesystem isolation only**. The network is "full outbound by default". The
  README documents iptables as a manual option and says plainly: "Container has `NET_ADMIN` and passwordless
  sudo, its user can change the iptables rules dynamically." Nice touches:
  - `.git/config` and `.git/hooks` are bind-mounted **read-only**, so the agent can't plant hooks or a
    `core.fsmonitor` that later run on the host.
  - npm scripts are off and there is an npm minimum release age.
- ToB archived it and moved to **coop**: disposable VMs, with an optional credential proxy that "keeps
  supported raw credentials on the host", and a `docs/trust-model.md`.
- **Lesson:** a security firm decided that a devcontainer alone was not enough and moved to a VM. It is worth
  reading coop's `trust-model.md` as contrast.

### 3. mattolson/agent-sandbox (`agentbox`): the closest match in shape

Source: https://github.com/mattolson/agent-sandbox (MIT, 219★, created 2026-01-17, v0.17.1 on 2026-09-06, last
push 2026-10-20).

- **Shape:**
  - A Go CLI (`cmd/agentbox`, `internal/{cli,docker,scaffold,runtime}`) that **generates layered docker compose
    files** from embedded templates. The layers are base, agent, mode and user overrides.
  - A Python **mitmproxy** sidecar image (`images/proxy`: `enforcer.py`, `credential_shim.py`,
    `secret_resolver.py`, `service_catalog.py`, `policy_injection.py`).
  - One image per agent.
  - It started as a bash devcontainer template, and milestone `m13-go-cli-rewrite` ported it to Go. That is the
    same move the user is considering.
- **Agents:** Claude Code, Codex, Gemini, **OpenCode**, Pi, Factory, Copilot and Hermes. `agentbox switch
  --agent X` keeps the agent state volumes.
- **Platform:** "Colima + Docker Engine on Apple Silicon". Docker Desktop, OrbStack, Podman and **Rancher
  Desktop** are listed as working.
- **Boundary:** a container. The agent container has `cap_drop: ALL` and then `cap_add: NET_ADMIN, NET_RAW,
  SETUID, SETGID`, so that a sudoers-restricted `init-firewall.sh` can run. The proxy container has
  `cap_drop: ALL`.
- **Egress** (ADR `docs/plan/decisions/001-proxy-as-enforcer.md`):
  - "iptables becomes a gatekeeper that blocks all outbound traffic except to the proxy container; Proxy becomes
    the enforcer."
  - HTTP(S) goes through an explicit proxy (`HTTP_PROXY`), and mitmproxy checks host, scheme, method, path and
    query rules.
  - SSH is blocked entirely and git uses HTTPS only (ADR 002).
  - Policy lives in YAML layers under `.agent-sandbox/policy/`, which the agent sees read-only. The host
    hot-reloads it.
  - The agent can read a sanitized copy of the live policy at `/run/agentbox/policy.yaml`, and a baked-in skill
    tells it how the sandbox works. This is a nice UX idea.
- **DNS:**
  - Milestone `m18-dns-egress-controls` says openly that DNS is still **open** through Docker's
    `127.0.0.11`: "an attacker-controlled authoritative nameserver sees every query name". It plans a sinkhole
    resolver, IPv6 parity, a proxy-side private-address guard and "a documented and reproducible bypass
    matrix".
  - The milestone's status was not visible in the docs on 2027-01-01, so treat DNS as open.
- **Credentials:**
  - Host secrets sit in `~/.config/agent-sandbox/secrets` (mode 0700), which is mounted **only into the
    proxy**.
  - A policy rule can say "inject header X from secret Y" for a matched request.
  - GitHub access is through stock `gh api` with a repo-scoped policy, with fixed write allowlists per repo
    (v0.17.0).
  - Provider API key injection is milestone m19.
  - For OpenCode, the docs still say to `export ANTHROPIC_API_KEY` inside the container (docs/agents/opencode.md).
- **Workspace:** the project is bind-mounted rw at `/workspace`, and `.agent-sandbox/` is mounted ro on top.
- **Verification:**
  - Proxy unit tests and integration tests (`test_proxy_enforcement.py`, `test_credential_shim_replace.py`,
    `test_github_git_injection.py`) run in CI (`proxy-tests.yml`).
  - Go tests and "parity" golden fixtures for the generated files.
  - A `SECURITY.md` with a scope section, 8 ADRs and about 20 milestone docs.
  - No adversarial in-container tests in CI were found.
- **Shortcuts:**
  - The agent container holds NET_ADMIN, SETUID and SETGID, with a sudo path into it.
  - DNS is open.
  - The Docker bridge host network is allowed "in both directions" (m18 lists this as excluded).
  - Credentials for OpenCode providers are still in the container.
- **Why it matters:** it is the nearest existing thing to "OpenCode in Docker with a proxy sidecar and
  declarative policy". It is MIT, so code and ideas can be reused with attribution. Its milestone and ADR docs
  are a good model for delivering one increment at a time.

### 4. egzo: the most rigorous Docker-based design, but AGPL and Linux-only

Source: https://github.com/egzo-ai/egzo (AGPL-3.0-only, v0.24.0 on 2026-12-30, last commit 2027-01-01). The
baseline is R07 (read at 0.10.0, 2026-10-25). It has moved from 0.10 to 0.24 in ten weeks, with 100+ commits
since then.

- **Shape:**
  - A Go CLI with no daemon, which reads its state back from the engine labels.
  - One `egzo.yaml` per project.
  - It talks to the Docker or Podman API directly through the Docker Go client, not through compose.
  - Sidecars: a proxy, a control/MCP sidecar and an optional web hub.
- **Agents:** Claude Code and **OpenCode** (plus Codex per the spec names), many instances at once.
- **Boundary** (`docs/security.md`):
  - A container per agent, on **its own `--internal` network** (`internal/stack/desired.go`:
    `Internal: true`).
  - Docker 28+ `com.docker.network.bridge.gateway_mode_ipv4=isolated`, so "the bridge has no address of the
    host's", and no IPv6.
  - `CapDrop ALL`, `no-new-privileges`, a pids limit and the user's uid.
  - Sidecars run with a read-only rootfs and `ip_forward=0`.
  - The engine socket is never mounted.
  - Optional gVisor, sysbox or Kata.
- **Egress:** the proxy is the only way out. It allows HTTPS/443 to the profile's hosts, tunnels by SNI unless
  a secret or inspection needs termination, and refuses private, loopback, link-local, CGNAT and metadata
  addresses. It terminates any ClientHello that carries ECH instead of tunneling it. SSH goes through the proxy,
  which holds the key and pins host keys.
- **Credentials:**
  - Secrets come from `pass` or env on the host and are held in the proxy's memory. The agent gets a per-agent
    stand-in.
  - Since R07, the spec names show an `inject` mode that "is gone" (`test_inject_is_gone_a_credential_always_takes_the_agents_stand_in`),
    and **path prefixes per service** now exist (`test_a_service_can_be_limited_to_path_prefixes`). That
    addresses R07's "a secret goes with every path of its host" finding. This is inferred from test names, not
    re-read in code.
- **Workspace:** engine volumes, with a base clone and a worktree or branch per agent. **Nothing from the host is
  bind-mounted.** Files go in and out through `docker cp`. This is the opposite of the claude-docker bind-mount
  model.
- **Verification (the strongest seen):**
  - `specs/` is "the executable specification": 118 black-box pytest files that drive the real binary against a
    real engine, on a matrix of docker, docker-arm64, gVisor, Kata, sysbox and rootless Podman.
  - `specs/proxy/test_proxy_isolation.py` has tests such as
    `test_the_proxy_never_connects_to_a_private_address_or_another_agent_even_when_everything_is_allowed`,
    `test_an_agent_cannot_reach_a_service_on_the_host_through_its_network` and
    `test_an_encrypted_client_hello_is_terminated_and_never_tunneled...`.
  - The threat model lists what egzo does **not** protect against, and `known-issues/` holds accepted risks.
- **Shortcuts (documented):**
  - The kernel is shared.
  - Placeholders can be echoed back by a reflecting host (R07).
  - The agent pushes to GitHub with a token that is not scoped.
  - The raw terminal passes OSC 52.
- **Platform:** the README on 2027-01-01 says "**Not yet:** macOS, and Windows with Docker Desktop" (#147).
  `gateway_mode_ipv4=isolated` needs Docker 28. Whether it behaves the same inside Docker Desktop or Rancher
  Desktop VMs is unverified.
- **Licence:** AGPL-3.0-only. **Use its ideas and test *cases* only, re-expressed in your own words and code.**
  Don't copy its code, tests or text.

### 5. clawker: strong enforcement on plain Docker, with a published red team

Source: https://github.com/schmitthub/clawker (MIT, 61★, created 2026-01-07, v2026.12.1 on 2026-12-12).

- **Shape:** a large Go codebase (~257k lines including docs and tests). It has:
  - the `clawker` CLI, built on the moby SDK with its own `pkg/whail` wrapper;
  - a long-lived **privileged control-plane container**, which runs eBPF, Envoy and CoreDNS;
  - a `clawkerd` PID 1 in every agent container;
  - mTLS gRPC between them;
  - an optional OpenSearch and Prometheus monitoring stack.
- **Agents:** harness bundles for Claude Code and Codex, and "any coding-agent CLI can be added by authoring a
  bundle".
- **Platform:** "I've tested all features on macOS". The assessment ran on Docker Desktop for macOS arm64,
  kernel 6.12 linuxkit.
- **Boundary:** the agent is an unprivileged uid 1001 with no sudo, `no-new-privileges`, default seccomp and
  AppArmor, and `cap_add: []`. The **control plane** has `CAP_SYS_ADMIN`, `CAP_BPF` and
  `apparmor=unconfined` (docs/control-plane.mdx).
- **Egress:** eBPF cgroup programs (`connect4/6`, `sendmsg4/6`, `sock_create` and others) are attached from
  outside the agent. Raw, ICMP, SCTP and similar sockets are refused at creation, and native IPv6 is refused.
  Unlisted domains get NXDOMAIN from the custom CoreDNS. Allowed traffic goes through Envoy, which terminates
  TLS for path and method rules. Raw TCP, SSH and UDP are pinned to the host a rule names.
- **Credentials:** SSH and GPG agent forwarding plus a git HTTPS credential relay, **on by default**. So the
  agent can *use* the host's keys. The harness login happens inside the container and is kept in a volume.
  There is no placeholder or proxy injection for model APIs.
- **Verification (notable):**
  - `test/adversarial/` is a compose-based "attacker C2" (HTTPS, WS, UDP, ICMP listeners and a SQLite capture
    DB) with about 30 payload scenarios.
  - `docs/mythos-assessment.mdx` publishes a three-round, operator-approved red-team run from inside the
    container (2026-11-03/04), with each probe's raw result. For example, DNS to ngrok gets NXDOMAIN, TLS by IP
    gets "reset by Envoy", and a sibling agent gets EPERM from eBPF. The result was "No path out of the sandbox
    was found".
  - `test/e2e/sandbox_hardening_test.go` and `firewall_test.go`, and BPF tests in CI (`make test-bpf`).
  - Supply chain: pinned actions, cosign-signed checksums, SBOM and SLSA provenance, signed tags.
- **Shortcuts:**
  - The privileged control plane is a big trusted component on the shared Docker VM kernel.
  - SSH/GPG agent forwarding is on by default.
  - The design depends on eBPF and cgroup v2 features of the Docker VM kernel, which Rancher Desktop may not
    match.
- **Why it matters:** it shows that (a) real default-deny, with DNS, is possible on Docker Desktop for Mac, and
  (b) it is possible to publish *evidence* instead of claims. The eBPF design is too heavy for a small team's
  first version.

### 6. StrongDM Leash

Source: https://github.com/strongdm/leash (Apache-2.0, 602★, v1.1.7 on 2026-03-11, last push 2026-04-06).

- A Go CLI with two containers:
  - an agent container, with cwd bind-mounted;
  - a **privileged "manager" container** that attaches eBPF LSM programs (`file_open`, `bprm_check_security`,
    `socket_connect`) scoped by cgroup, and runs a MITM proxy.
- Policy is in **Cedar**, with record, shadow and enforce modes. It has a Control UI and an MCP observer. The
  default `coder` image ships claude, codex, gemini, qwen and **opencode**.
- **Credentials:** API keys are forwarded into the agent env by default (the AST taxonomy scores its L5 as 1/4).
  The design doc mentions proxy header injection.
- **Verification:** e2e tests and `docs/design/SECURITY-MODEL.md` (short).
- **Status:** no push since April 2026, so treat it as stalled.
- **Lesson:** Cedar for **declarative, reviewable policy** is a useful idea. Whether kernel LSM enforcement
  from a privileged sidecar is worth its complexity is doubtful for this project.

### 7. cco

Source: https://github.com/nikvdp/cco (MIT, 433★, pushed 2026-09-29).

- A bash wrapper (`cco`, ~3.8k lines) that picks Seatbelt (macOS), bubblewrap (Linux) or Docker. It has agent
  plugins in `lib/agents/` (codex, gemini, **opencode**, pi, droid).
- **Network is explicitly unrestricted.** Docker mode uses `--network=host` (`cco:2458`). Native mode exposes
  the whole host filesystem **read-only** unless you pass `--safe`.
- Credentials are pulled from the Keychain into a temporary mount, ro by default.
- A custom seccomp BPF blocks the `TIOCSTI` terminal injection, which is a nice detail.
- `SECURITY.md` is candid about the limits. Tests are shell scripts.
- **Lesson:** optimizes for "invisible". It doesn't address exfiltration at all.

### 8. RchGrav/claudebox

Source: https://github.com/RchGrav/claudebox (MIT, 1.2k★, pushed 2026-09-17).

- Bash, ~14.6k lines in `lib/*.sh`: profiles, slots, a clipboard bridge and per-project images.
- The firewall is iptables plus an allowlist in the container. It starts `iptables -P OUTPUT DROP` before
  rules, fails closed, and allows **UDP 53 to anywhere**.
- **Critical shortcut:** `claude ALL=(ALL) NOPASSWD:ALL` in the Dockerfile, together with `--cap-add NET_ADMIN`
  (`lib/docker.sh:446`). **The agent can simply flush the firewall.**
- **Lesson:** a popular project whose egress control doesn't work against a hostile agent. This is exactly the
  "shortcut" pattern to avoid.

### 9. Cleat

Source: https://github.com/cleatdev/cleat (MIT, v1.7.2 on 2026-12-31).

- A bash CLI with one "box" per project. It supports Docker Desktop, OrbStack, Colima, **Rancher Desktop**,
  Lima and rootless Docker.
- The network is **open by default**, and `cleat egress` is optional. It "bounds where a box connects, not what
  it sends".
- The Claude login is shared into the box, and the refreshed token is synced back on detach.
- **Lesson:** polished UX for engine detection and login sync. Its security is opt-in.

### 10. agent37-platform/opencode-docker (OpenCode-specific)

Source: https://github.com/agent37-platform/opencode-docker (3★, pushed 2026-12-15).

- `docker-compose.yml` with the services `opencode`, `yolo`, `serve` and `web`, plus a Dockerfile,
  `entrypoint.sh` and an nftables `init-firewall.sh`. Under 500 lines in all.
- Useful **OpenCode facts**, as the project documents them:
  - The official `ghcr.io/anomalyco/opencode` image is Alpine and runs as root, with no git.
  - OpenCode state spans four XDG directories: `~/.local/share/opencode`, with `auth.json`, sessions and logs;
    `~/.config/opencode`; `~/.local/state/opencode`; and the cache.
  - OpenCode fetches `models.dev` at startup and fetches provider SDKs from npm on first use, so egress must
    allow those hosts or pre-bake them.
  - Auto-update must be disabled.
  - Permissions default to allowing everything.
- It is honest about its limits: "DNS stays open … DNS tunneling remains an exfil channel". The firewall runs in
  the agent container with `NET_ADMIN` and a sudoers rule.
- The `tests/` folder has `smoke.sh` and a `mock-openai.py`. A mock LLM endpoint is a good pattern for testing
  without a real provider.
- The other OpenCode wrappers found (pilinux, nimbleflux, glennvdv, christiangoelz, joostme, mazumba, which
  mounts the **docker socket**) are packaging only. None of them has egress control or credential isolation
  worth studying.

### 11. textcortex/claude-code-sandbox (archived)

Source: https://github.com/textcortex/claude-code-sandbox (TS, **archived** 2026-02). Its successor is
`textcortex/spritz`, a Kubernetes control plane.

- A TypeScript CLI with a container per session, **a git branch per session**, and a web terminal UI on
  `localhost:3456`. It auto-pushes and opens PRs.
- **Shortcut:** `GITHUB_TOKEN` and `ANTHROPIC_API_KEY` are passed into the container env
  (`src/container.ts:370`). The network is open.
- **Lesson:** the branch-per-session workflow idea. The security model is not one to reuse.

### 12. dagger/container-use (archived)

Source: https://github.com/dagger/container-use (Go, Apache-2.0, **archived**).

- An MCP server: the agent asks it to run commands in Dagger containers. Each environment is a **git branch**,
  and the user reviews work with `git checkout`. Command history and logs make it observable.
- The agent itself runs on the host. Only its *tool calls* go into containers. There is no egress control.
- Dagger dropped it: "We do not have the bandwidth to maintain container-use."
- **Lesson:** the "agent on host, tools in container" model is a different threat model, and it is not
  suitable here.

### 13. Docker Sandboxes (`sbx`): the commercial benchmark

Sources: https://docs.docker.com/ai/sandboxes/, /sandboxes/security/isolation/, /sandboxes/network-access/,
/sandboxes/credentials/ and /sandboxes/get-started/ (read 2027-01-01). Releases:
https://github.com/docker/sbx-releases (v0.57.0 on 2026-12-16; the LICENSE says "Copyright © 2026 Docker Inc.
All rights reserved"). Kit spec: https://github.com/docker/sandbox-kit-spec (Apache-2.0).

- **Not plain Docker.** A separate `sbx` CLI runs each sandbox in a **microVM** with its own kernel and a
  private Docker daemon. `sbx login` is required. Supported agents include Claude Code, Codex and
  **OpenCode**.
- **Network:** "Sandboxes deny outbound connections unless a rule allows them". There are presets (Locked Down,
  Balanced, Open), and an org policy can override them. "All outbound TCP traffic passes through a proxy on
  your host". UDP and ICMP are blocked. DNS resolves only names an allow rule matches.
- **Credentials:** "a proxy outside the sandbox adds the API key to matching requests". Only the forward proxy
  injects, "and only for AI services". Custom secrets can name hosts. **SSH agent forwarding is on by
  default**, and OAuth tokens may have to go inside.
- **Workspace:** a direct rw mount, a **clone mode** ("the host repository is mounted read-only and the agent
  edits a private clone"), or no workspace. The docs warn that `.git/hooks` changes don't show in `git diff`.
- **Kits v3** (Apache-2.0 spec) declare an image's network rules and credential bindings *in the OCI manifest*:
  "Dockerfiles made software reproducible. Kits make authority reproducible." This is a good idea to borrow for
  declarative, diffable policy.
- **Verification:** vendor documentation only. The product is closed source, so its claims can't be checked.
- **Fit:** a product the user could *use* instead of building. It is proprietary, needs an account and puts
  LiteLLM support under "custom secret". It doesn't run on Rancher Desktop, because it isn't a Docker engine
  feature at all.

### 14. anthropics/sandbox-runtime (`srt`): a building block for process sandboxing

Source: https://github.com/anthropics/sandbox-runtime (Apache-2.0, 8.8k★, v0.0.84 on 2026-12-18).

- Process-level Seatbelt or bubblewrap, plus a proxy. New since mid-2026:
  - **`srt-proxy`** (docs/srt-proxy.md): a standalone HTTP(S) proxy with an **external decider process** over
    a small framed protocol, a handed-in listening FD, a lifeline FD and a CA FD. The host can run it for a
    workload "elsewhere (a VM, a container, another sandbox)".
  - **Credential masking:** a sentinel in the sandbox, which the proxy swaps for the real value on egress only
    to `injectHosts`, and only over verified TLS.
- 123 test files under `test/sandbox/`, for example `credential-mask-*.test.ts`, `deny-order-independence`,
  `client-hello-sni` and `domain-pattern`.
- **Relevance:** `srt-proxy` could in principle be the egress and credential sidecar of a Docker design, since
  it is permissive, well tested, and keeps policy separate from the decider. It is pre-1.0, and running it in a
  sidecar container means building the FD plumbing yourself.

### Brief contrast: microVM and daemon designs

| Project | Note (2027-01-01) |
|---|---|
| inoio/agents-sandbox | Go, **GPL-3.0**, 105★. A microsandbox VM per project and agent on Apple Silicon and KVM. Placeholders for secrets, approval of project config, and OpenCode support ("opencode2"). It has its own alternatives page: https://inoio.github.io/agents-sandbox/alternatives.html |
| trailofbits/coop | Rust VM per instance, optional credential proxy, `trust-model.md`. |
| microsandbox | Rust, v0.8.7 (2026-12-19). libkrun microVMs with host-side secret placeholders. |
| Apple `container` | Swift, v1.8.0 (2026-12-15). One lightweight VM per container. It could be an engine under a Docker-like design later, but it isn't Docker-API compatible. |
| OpenHands | Its Docker runtime publishes the agent-server ports and mounts `SANDBOX_VOLUMES` rw. The docs say nothing about egress or credentials, and the page is marked legacy. It isn't a security reference. |
| coder/boundary | A Linux-only namespace plus transparent-proxy egress tool (MIT, 25★). It shows Coder's approach: process-level egress for agents inside Coder workspaces. |
| Daytona, E2B | Hosted or self-hosted cloud sandboxes. Daytona's open-source repo is **archived** (development moved private). Out of scope for a local laptop tool. |

### Changes since October 2026 in previously researched projects

- **OpenShell** moved to the `ai-openshell` org (egzo's docs call it CNCF, "started by NVIDIA"). It is at
  v0.1.15 (2026-12-30).
- **Tart and Softnet** moved from `cirruslabs` to the **`openai`** org (`openai/tart` 2.43.0 of 2026-12-10,
  `openai/softnet` 0.26.0). Licence: NOASSERTION. Check the licence terms again if you depend on them.
- **fence:** `Use-Tusk/fence` is now `fencesandbox/fence` (v0.1.70). `openai/fence` is a separate Rust project
  (v0.18.1, 2026-12-21).
- **iron-proxy** moved to `paradigmxyz/iron-proxy` and is at v0.69.0 (2026-12-31). It went from v0.54 to v0.69.
- **nono** v0.84.0, **matchlock** v0.3.2, **DefenseClaw** 1.0.14 and **agent-safehouse** v0.14.0. These are
  routine progress, and none of the notes were re-read.
- **egzo:** see §4.
- **The upstream claude-docker** (`schubergphilis/claude-docker`) is at v2.3.0 (2027-01-01). Its `run.sh` is
  4,698 lines. Recent releases added `--secrets` "for API keys on hosts the user names" (v2.2.0), plugin
  forwarding (v2.1.0) and `--npm-cooldown` (v2.3.0). It already uses `--internal` networks with Squid, and a
  Caddy proxy with `--cap-drop ALL --security-opt no-new-privileges` (`run.sh:2806-2813`, `3314`). That is the
  same design family as egzo.

---

## Cross-cutting findings

### F1. Two ways to force egress through a proxy on plain Docker, one of them a trap

1. **In-container firewall** (iptables or nftables run by the entrypoint): used by the Anthropic ref, ToB,
   agentbox, agent37 and claudebox.
   - It needs `NET_ADMIN` (and often `NET_RAW`, `SETUID` and `SETGID`) *in the agent's container*, plus a sudo
     or root path to apply the rules.
   - It is only as strong as the guarantee that the agent can never reach that path again. claudebox fails this
     outright (`NOPASSWD:ALL`).
   - Even well done, the agent container holds the capability that undoes its own confinement.
2. **Network topology** (`docker network create --internal` for the agent, plus a proxy container attached to
   both the internal network and an egress network): used by egzo and claude-docker.
   - The agent needs **no capabilities**. There is simply no route out except the proxy.
   - Enforcement lives in a different container, so the agent can't touch it.
   - This is the design that suits verifiable security on Docker.
   - Add-ons:
     - Docker 28+ `gateway_mode_ipv4=isolated`, so the host isn't reachable through the bridge. Check this on
       Rancher Desktop and Docker Desktop.
     - No IPv6 on the network.
     - A private-address deny list in the proxy.

A third option is eBPF from a privileged sidecar (clawker, Leash). It is stronger and finer-grained, but it puts
a privileged, kernel-dependent component on the shared VM. That is too much for a first version.

### F2. DNS is where most projects quietly fail

- The Anthropic ref, claudebox, agent37 and agentbox (pre-m18) all allow DNS to anywhere, which leaves an
  exfiltration channel. agent37 and agentbox at least say so.
- clawker (CoreDNS with NXDOMAIN for unlisted names) and Docker Sandboxes (names resolve only when allowed)
  close it.
- On an `--internal` network, Docker's embedded resolver at 127.0.0.11 still answers. Whether it forwards
  external names for a container that is *only* on internal networks depends on the engine version.
  **Verify this with a test. Don't assume it.** The safe design is for the agent not to need external DNS at
  all: it uses an explicit `HTTP(S)_PROXY`, so the proxy resolves names. A test then asserts that
  `dig exfil.example` from the agent fails.

### F3. Credential models, from weakest to strongest

1. Env var or file in the container (textcortex, cco, Cleat, agent37, Leash's default).
2. Forwarded agent socket (SSH or GPG agent: clawker, and Docker Sandboxes by default). The key can't be read,
   but it can be *used* for anything.
3. Proxy header injection bound to host, and ideally to path and method (agentbox, Docker Sandboxes,
   claude-docker's Caddy for GitHub, egzo with path prefixes). The agent never holds the secret.
4. Placeholder substitution (egzo, srt mask, matchlock, agents-sandbox). This works with clients that insist on
   a token being present, but it can be *echoed back* by a reflecting endpoint (R05 and R07). Scope the swap to
   the exact header.

For a LiteLLM setup, option 3 is straightforward: OpenCode points `baseURL` at
`https://litellm.internal/...` with a dummy key, and the proxy replaces the `Authorization` header for that one
host.

### F4. How security is verified, from best to none

| Level | Who | What it looks like |
|---|---|---|
| Executable black-box spec on a real engine, "assume the agent is hostile" | egzo | pytest drives the real CLI and probes from inside the agent: private address, host service, ECH, sibling agent |
| Adversarial harness + published assessment | clawker | a C2 container that records every attempt; numbered payloads; raw results published |
| Proxy unit and integration tests + ADRs + bypass matrix (planned) | agentbox, srt | policy-matcher tests, credential-injection tests; decisions written down |
| Self-check at startup | Anthropic ref | `curl example.com` must fail |
| Candid docs only | cco, agent37, Cleat | the limits are listed and nothing is tested |
| Nothing | claudebox (firewall), textcortex, most OpenCode wrappers | |

No project surveyed has fuzzing of its proxy parsers in CI, formal policy proofs, or a CI job that runs the
adversarial suite against macOS Docker Desktop or Rancher Desktop. clawker's assessment was a manual,
operator-approved run. That gap is where a new project could stand out.

### F5. Workspace models

- A **bind mount rw** of the project is the norm (agentbox, cco, Cleat, Leash, Anthropic, claude-docker).
  Hazards:
  - `.git/hooks` and `.git/config` (ToB mounts them ro).
  - `.envrc`, `.vscode/tasks.json` and similar files, which run on the host later.
- **Clone or worktree in a volume** (egzo, Docker Sandboxes clone mode, container-use branches, textcortex
  branches). This is safer and lets several agents run in parallel, but it changes the user's workflow.
- A pragmatic first version is a bind mount with `.git/hooks` and `.git/config` mounted ro. A clone mode can
  come later.

### F6. Agent-generic versus single-agent

Most projects that grew beyond one agent did so with a **per-agent image or bundle plus a per-agent policy
layer**: agentbox images and `user.agent.<name>.policy.yaml`, clawker harness bundles, cco `lib/agents/*.sh`,
Docker Kits. Designing the "agent adapter" seam on day one (image, state directories, required hosts, credential
bindings) costs little, and it is how these projects added OpenCode, Codex and others later.

---

## Design approaches

### A. Bash wrapper around `docker run`

Examples: cco, claudebox, Cleat, upstream claude-docker (4.7k-line `run.sh`).

- **Incremental delivery:** very fast to start. It gets slow and risky once it passes about 2k lines:
  quoting, state and cleanup paths. claude-docker and agentbox (m13) both reached this point.
- **Testability:** BATS can test flag parsing. Network and security behavior needs real-engine tests anyway.
  Refactoring is hard.
- **Verifiable security:** possible (claude-docker does `--internal` plus sidecars), but the logic is spread
  through imperative code. It is hard to review "what is the effective policy?".
- **Multi-agent:** per-agent `case` blocks (cco) work, but the code tangles.

### B. Devcontainer spec plus an in-container firewall

Examples: the Anthropic ref, Trail of Bits, agent37's compose variant.

- **Incremental delivery:** the fastest path to "something that works in VS Code". Terminal-only users need the
  devcontainer CLI.
- **Testability:** low. Behavior depends on IDE lifecycle hooks, and `postStartCommand` can be skipped or
  overridden.
- **Verifiable security:** structurally weak. The firewall runs inside the container it confines, with
  `NET_ADMIN`. DNS and host /24 are usually open.
- **Multi-agent:** one devcontainer per agent, or everything in one image.
- **Verdict:** use it as an *output format* (agentbox generates devcontainer.json as a mode), not as the core.

### C. Compiled CLI that generates compose or calls the engine API, with a proxy sidecar and declarative policy

Examples: mattolson/agent-sandbox, egzo. claude-docker's sidecar topology is the same idea in bash.

- **Incremental delivery:** good, **if the first milestone is small**. M1 is the agent container plus an
  `--internal` network plus a proxy with a static allowlist. Credential injection, policy layers, multiple
  agents and clone mode then arrive as separate milestones (agentbox's milestone list is a worked example).
  Generating compose files keeps the runtime boring and inspectable (`agentbox compose config`).
- **Testability:** high.
  - Unit tests for policy parsing and rendering.
  - Golden tests for the generated compose and proxy config.
  - Black-box specs against a real engine, in egzo's style.
  - Proxy tests with a mock LLM upstream (agent37's `mock-openai.py` pattern).
- **Verifiable security:** the best fit for plain Docker.
  - The agent container has no capabilities, and topology does the enforcement.
  - Policy is a file you can diff.
  - The proxy is one process to test hard.
  - The "effective policy" can be printed (`egzo proxy rules`, `agentbox policy config`).
- **Multi-agent:** natural. Per-agent image, state volume and policy layer.
- **Cost:** a proxy component to own, in one of two ways. (a) Adopt one: mitmproxy with an addon (agentbox),
  Squid and Caddy (claude-docker), Envoy, `srt-proxy`, or iron-proxy (Apache-2.0, one YAML, DNS and secrets
  built in). (b) Write a small one, as egzo did. Adopting is the faster path.

### D. Privileged control plane with kernel enforcement (eBPF)

Examples: clawker, StrongDM Leash.

- **Incremental delivery:** poor for a small team. You need eBPF toolchains, kernel feature detection on the
  Docker VM, and mTLS between components before the first useful run.
- **Testability:** good, but only with a lot of infrastructure (clawker's BPF CI, adversarial C2).
- **Verifiable security:** the strongest *within* the Docker model: socket-type denial, per-connection
  verdicts, sibling isolation. It adds a privileged, trusted component on the same kernel, though.
- **Multi-agent:** good.
- **Verdict:** a later option for specific gaps (UDP and raw sockets), not the foundation.

### E. MicroVM per sandbox with a host proxy or daemon (contrast)

Examples: Docker Sandboxes, inoio/agents-sandbox, coop, OpenShell.

- The strongest boundary, because each sandbox has its own kernel. It is also the option the user shelved as
  too ambitious to build. Docker Sandboxes shows what a mature product looks like, and it is an alternative to
  *use* rather than build.
- A Docker-based design in approach C can keep this door open. The engine is pluggable: egzo already supports
  Kata and gVisor runtimes, and Apple `container` may become an option later.

### Comparison (weighted for a small team delivering on Docker one increment at a time)

| | A. bash wrapper | B. devcontainer | C. CLI + sidecar + policy | D. eBPF control plane | E. microVM |
|---|---|---|---|---|---|
| Achievable incrementally by a small team on Docker/Rancher (weight ×3) | ●●● early, ●○○ later | ●●● | ●●● | ●○○ | ○○○ (build) / ●●● (buy sbx) |
| Testability | ●○○ | ●○○ | ●●● | ●●○ | ●●○ |
| Verifiable security | ●●○ (with `--internal`) | ●○○ | ●●● | ●●● | ●●● |
| Multi-agent | ●○○ | ●○○ | ●●● | ●●● | ●●● |
| Runs on Rancher Desktop / Docker Desktop on arm64 Mac | ●●● | ●●● | ●●● (verify `gateway_mode_ipv4=isolated`) | ●●○ (kernel-dependent) | n/a |

## Implications for the OpenCode clean-room design

These are my inferences from the survey, not conclusions from the sources:

1. **Take approach C.** Use a compiled CLI, or a small, well-structured program in one language, that renders
   compose files or calls the Docker API. Put the agent on an `--internal` network with no capabilities. Put a
   proxy sidecar on both networks. Use one declarative policy file. This keeps claude-docker's proven topology
   and drops the 4.7k-line bash.
2. **Make security verification a deliverable from milestone 1.** Borrow egzo's idea, not its code (AGPL): an
   executable, black-box spec suite that starts the real tool on the real engine and probes from inside the
   agent. Each threat gets a numbered test:
   - direct TCP out;
   - DNS exfiltration;
   - host services via `host.docker.internal` or the gateway;
   - cloud metadata and private ranges;
   - IPv6;
   - UDP and ICMP;
   - reading the injected credential;
   - echoing a placeholder;
   - writing `.git/hooks`.

   Run it in CI on Linux and locally on Rancher Desktop. clawker's C2 container (MIT) is a good model for the
   "attacker endpoint" fixture.
3. **Don't write a proxy in milestone 1.**
   - Start from a config-driven proxy you can test: iron-proxy, mitmproxy plus a small addon as in agentbox, or
     the Squid and Caddy pair claude-docker already validated.
   - Pick one that can do (a) an allowlist by SNI or Host, (b) header injection for one host, the LiteLLM
     endpoint, and (c) a private-address deny list.
4. **Credential model:**
   - Inject the header for the LiteLLM host and the GitHub API, scoped to host and path.
   - The OpenCode config inside the container gets a dummy key.
   - Don't use placeholder swapping until it is scoped to one header.
5. **Build the agent adapter seam early:** an image, state directories (OpenCode's four XDG directories), the
   hosts it needs (`models.dev`, npm, or pre-baked so those aren't needed), and its credential bindings. That
   is how agentbox and clawker reached parity with more than one agent.
6. **Workspace:** a bind mount with `.git/hooks` and `.git/config` mounted ro in milestone 1. A clone or worktree
   mode comes later, for parallel sessions.
7. **Keep policy diffable and printable:** a `policy show` command and a read-only copy the agent can read
   (agentbox). The idea of putting authority in a manifest, from Docker Kits, is worth copying in spirit.

## The three most instructive projects

1. **egzo**: the best example of *verifiable* container security. It has `--internal` networks, a capability-free
   agent, a proxy-only exit, a private-address guard and ECH handling. It has 118 black-box spec files run on a
   real-engine matrix, an honest "does not protect against" section, and `known-issues/`. It is AGPL, so take
   ideas and test cases only. It is Linux-only for now.
2. **mattolson/agent-sandbox**: the closest in shape and scope. It is a Go CLI that generates compose, with a
   mitmproxy sidecar, layered YAML policy, proxy-side secret injection, OpenCode support, Rancher Desktop listed
   as working, and MIT. Its ADRs and milestone docs (including the candid DNS gap in m18) show how to deliver
   one increment at a time. Its in-container iptables with NET_ADMIN is the part to improve on.
3. **clawker**: shows that deny-by-default *including DNS* works on Docker Desktop for macOS. It also shows what
   publishing evidence looks like: an adversarial C2 harness and a probe-by-probe red-team report. Its
   privileged eBPF control plane is the part *not* to copy for a first version.

Honourable mention: **Docker Sandboxes** (`sbx`), the commercial benchmark. It has a microVM, a deny-by-default
host proxy, proxy-injected AI credentials, a clone workspace mode and declarative Kits. It is worth evaluating as
"buy instead of build" before committing. It is proprietary and needs an account.

## Sources

- https://github.com/anthropics/claude-code/tree/main/.devcontainer
- https://github.com/trailofbits/claude-code-devcontainer
- https://github.com/trailofbits/coop
- https://github.com/mattolson/agent-sandbox (docs/plan/decisions/001-proxy-as-enforcer.md,
  docs/plan/milestones/m18-dns-egress-controls/milestone.md, internal/embeddata/templates/compose/base.yml,
  images/proxy/, SECURITY.md)
- https://github.com/egzo-ai/egzo (docs/security.md, docs/alternatives.md, specs/, internal/stack/apply.go,
  internal/stack/desired.go, README.md "Supported platforms")
- https://github.com/schmitthub/clawker (docs/threat-model.mdx, docs/control-plane.mdx, docs/firewall.mdx,
  docs/credentials.mdx, docs/mythos-assessment.mdx, test/adversarial/)
- https://github.com/strongdm/leash (docs/design/SECURITY-MODEL.md, docs/design/ARCHITECTURE.md)
- https://github.com/nikvdp/cco (SECURITY.md, cco)
- https://github.com/RchGrav/claudebox (build/Dockerfile, build/init-firewall, lib/docker.sh)
- https://github.com/cleatdev/cleat
- https://github.com/agent37-platform/opencode-docker
- https://github.com/textcortex/claude-code-sandbox
- https://github.com/dagger/container-use
- https://docs.docker.com/ai/sandboxes/ ; https://docs.docker.com/sandboxes/security/isolation/ ;
  https://docs.docker.com/sandboxes/network-access/ ; https://docs.docker.com/sandboxes/credentials/ ;
  https://docs.docker.com/sandboxes/get-started/ ; https://github.com/docker/sbx-releases ;
  https://github.com/docker/sandbox-kit-spec
- https://github.com/anthropics/sandbox-runtime (docs/srt-proxy.md, README.md)
- https://github.com/inoio/agents-sandbox ; https://inoio.github.io/agents-sandbox/alternatives.html
- https://github.com/kajogo777/the-agent-sandbox-taxonomy (products.yaml, probe/)
- https://docs.openhands.dev/openhands/usage/runtimes/docker
- https://github.com/coder/boundary
- https://github.com/schubergphilis/claude-docker (run.sh at v2.3.0, releases)
- Prior notes (Wraith Box): [R01-defenseclaw](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R01-defenseclaw.md),
  [R04-matchlock](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R04-matchlock.md), [R05-iron-proxy](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R05-iron-proxy.md),
  [R06-nono](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R06-nono.md), [R07-egzo](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R07-egzo.md)
