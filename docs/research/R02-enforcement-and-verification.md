# Enforcement and verification layer for opencode-docker

**Date:** 2027-01-01. **Scope:** egress control, credential handling,
runtime hardening, verification practice, and known sandbox failures,
for a Docker-based OpenCode sandbox on macOS on Apple Silicon (Rancher
Desktop). The Docker engine runs Linux containers. This is a clean-room
successor to `schubergphilis/claude-docker`.

**Scope update (from the coordinator):** the user wants a simple,
Docker-only design. A from-scratch VM sandbox was shelved as too
ambitious. This report weights its advice toward things that work with
plain Docker on a Mac: internal networks, sidecar proxies, seccomp,
capability drops, gVisor if it plugs into Docker, credential-injecting
proxies, and verification that runs in CI. MicroVMs and custom network
stacks get a short "not now" section.

**Baseline:** earlier local research is not repeated here, only
updated:

- An unpublished agent sandbox landscape survey of 2026-10-03
  (OpenShell, fence, Tart Softnet, agent-safehouse, and others).
- Wraith Box research notes [R04-matchlock](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R04-matchlock.md),
  [R05-iron-proxy](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R05-iron-proxy.md),
  [R06-nono](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R06-nono.md) and
  [R07-egzo](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R07-egzo.md) (read 2026-10-23 to 25).
- Wraith Box [test cases](https://github.com/wraithbox/wraithbox/tree/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/tests) and [threats](https://github.com/wraithbox/wraithbox/tree/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/threats).
- [R14-retrospective](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R14-retrospective.md), the stop
  of Wraith Box on 2026-12-08.

## Method and limits

- **No web search.** The web-search tool failed on this model gateway:
  LiteLLM to Bedrock doesn't support Anthropic's server-side search
  tool. DuckDuckGo showed a bot check, and Bing returned unrelated
  results. So this research did **not** sweep the open web for blog
  posts and writeups. It used primary sources instead:
  - GitHub repositories, releases and security advisories, through
    the `gh` API. Advisories are the most reliable record of
    "shortcuts" that failed.
  - Vendor docs, fetched directly: docs.docker.com, gvisor.dev,
    docs.rancherdesktop.io, learn.chatgpt.com.
  - The local prior research.
  - Experiments on an Apple Silicon Mac: Rancher Desktop 1.25.0, Docker 29.9.2,
    linux/arm64, VZ VM, Alpine 3.24, kernel 6.18.60.
- **Dates.** Every claim has the date of its source. "As of
  2027-01-01" means I checked it today.
- **Not covered, because it needs open-web search:**
  - Third-party writeups of escapes, such as conference talks and
    blogs.
  - Kata on arm64 Macs.
  - The Cedar and OPA ecosystems outside OpenShell.
  - Smokescreen internals.
  - Reproducible-build examples outside the projects named here.
  - The current LiteLLM virtual-key feature set.

  Treat those gaps as open.

---

## 1. TL;DR for a small team on macOS + Docker

1. **Enforce egress with topology, not rules inside the container.**
   - Put the agent container on a Docker `--internal` network only.
   - Its sole path out is a dual-homed proxy sidecar.
   - I verified this on an Apple Silicon Mac on 2027-01-01. On an internal
     network the container has no default route, so a direct
     connection to `1.1.1.1` fails with "Network unreachable". Docker's
     embedded DNS (`127.0.0.11`) returns SERVFAIL for external names,
     including TXT lookups. `host.docker.internal` and the Lima host
     gateway `192.168.5.2` are unreachable.
   - So no iptables or nftables are needed in the agent container, no
     `CAP_NET_ADMIN`, and there is no fail-open window like the one in
     Anthropic's devcontainer `init-firewall.sh`.
2. **The LLM credential never enters the agent container, not even as
   a placeholder.**
   - OpenCode's LiteLLM provider `baseURL` points at a plain-HTTP
     reverse-proxy route on the sidecar, for example
     `http://llm.sandbox.internal/`.
   - The sidecar adds `Authorization` and forwards to the one fixed
     LiteLLM HTTPS upstream. This is the claude-docker Caddy pattern,
     and it is still the strongest simple design.
   - Placeholder swapping has a recent record of reflection bugs:
     OpenShell GHSA-ph5m-9489-x9qm (2026-11-27) and iron-proxy
     `replace` mode (R05, 2026-10-23).
3. **For general egress (git, npm, pip), use an allowlisting forward
   proxy.**
   - Either an SNI/CONNECT allowlist with no TLS interception (simpler,
     no CA in the agent), or MITM with a scoped CA (needed for method
     and path rules, and for defense against domain fronting).
   - iron-proxy (Apache-2.0, v0.69.0, 2026-12-31) is the best
     off-the-shelf sidecar for this (§3). Use it with a restricted
     feature set, pinned by digest.
4. **Harden the agent container with standard Docker flags:**
   - `--cap-drop=ALL`, `--security-opt no-new-privileges`, non-root
     UID, `--read-only` with tmpfs scratch, `--pids-limit`, and memory
     and CPU limits.
   - The default seccomp profile (Rancher ships its own at
     `/etc/rancher-desktop/seccomp.json`).
   - No Docker socket and no host network.
   - gVisor (`runsc`, arm64 and systrap supported, no KVM needed) is a
     credible **phase-2** upgrade. It still needs a spike on Rancher
     Desktop.
5. **Verification: copy the conformance-suite pattern.**
   - Write a black-box suite that is independent of the implementation
     and runs *from inside the agent container*.
   - Each case gets a negative and a positive control, in the format
     OpenShell now uses in every advisory.
   - Add a startup self-test that refuses to start on failure, and a
     scheduled CI canary.
   - Add SBOMs and cosign signatures on the images.
   - Also copy fence's written threat model, security review and
     release-provenance docs.

---

## 2. Egress control: techniques and who uses them

### 2.1 Techniques

| Technique | How it works | Bypass risk | Who does it (as of date) |
|---|---|---|---|
| Proxy env vars only (`HTTP_PROXY`) | Clients opt in | Trivial: any client that ignores env, or raw sockets | Many wrappers. iron-proxy's README calls DNS-only routing "easy to bypass" (2026-12-31) |
| In-container iptables/ipset from resolved IPs | Entry script resolves the allowlist to IPs at startup, then default DROP | Shared CDN IPs, open UDP/53 to any resolver (DNS exfiltration), open TCP/22, no IPv6 rules, fail-open until DROP policies are set, needs `NET_ADMIN` at start | Anthropic `claude-code/.devcontainer/init-firewall.sh` (read 2027-01-01) |
| In-container nftables to the proxy only, then drop `NET_ADMIN` | Entry script loads rules allowing only the proxy IP, then `exec`s as non-root | Sound if the rules load before any untrusted code and the capability is really dropped. Still has a window and needs root in the entrypoint | iron-proxy `examples/nftables` (2026-12-31) |
| **Internal-only Docker network + dual-homed sidecar** | Topology: the agent has no route out. The sidecar is the only peer | Other containers on the same internal network. Daemon-level bugs (for example CVE-2025-9074, Docker Desktop engine API on 192.168.65.7:2375, 2025-08-20) | claude-docker (Caddy + Squid). OpenShell Docker driver: "The workload always retains `network=none`", with the supervisor mediating (docs read 2027-01-01) |
| `network=none` + Unix-socket proxy | No NIC. A proxy socket is bind-mounted in. Seccomp blocks other Unix sockets | Strongest L3 story, but every client needs a socket shim | anthropic `sandbox-runtime` on Linux (bubblewrap, README read 2027-01-01) |
| Transparent redirect (TPROXY/REDIRECT) in a netns | Kernel redirects ports 80/443 to the proxy | Rules must cover every port and protocol, and IPv6 | iron-proxy TPROXY mode. OpenShell RFC 0005 plans "transparent TCP capture" (RFC in review, read 2027-01-01) |
| DNS mediation: answer only allowed names | Resolver returns NXDOMAIN or a proxy IP for others. Firewall pins returned IPs | Data in allowed wildcard names. Resolve-then-check leaks the name (nono GHSA-gcpc-cqvp-h5c8, 2026-08-19) | fence (holds the answer until the nftables rule exists). OpenShell "policy DNS". iron-proxy answers every name with the proxy IP. Docker Sandboxes' resolver "answers a query when an allow rule matches the name" |
| SNI/CONNECT allowlist, no MITM | Proxy checks the CONNECT host or TLS SNI and relays bytes | Domain fronting: Host ≠ SNI on a shared CDN (microsandbox GHSA-3mpp-52gc-935r, 2026-09-28). ECH | Squid in claude-docker. iron-proxy `sni-only`. Codex network proxy in "full" mode |
| MITM with a scoped CA | Proxy terminates TLS with a CA the sandbox trusts, and checks Host, method and path | A parser differential between proxy and upstream (OpenShell GHSA-g344 / 3wpq, 2026-12-16; nono GHSA-8r33, 2026-09-16; microsandbox GHSA-gj24, 2026-10-09). The CA key is a high-value secret | OpenShell (TLS termination by default). iron-proxy. Codex `codex-network-proxy` ("limited" mode, CA key kept in memory). Docker Sandboxes (host proxy, CA not documented). sandbox-runtime (`tlsTerminate`, experimental) |
| Upstream IP deny list after resolve | Refuse loopback, link-local, metadata, RFC1918, NAT64 and v4-mapped addresses even for allowed names | Incomplete lists: v4-mapped IPv6 (microsandbox GHSA-v693, 2026-10-19), NAT64 (GHSA-cg9x, 2026-10-05) | iron-proxy (metadata + loopback by default, not RFC1918). sandbox-runtime (loopback, link-local, metadata, host interfaces). OpenShell (maps `::ffff:` to v4) |
| Userspace network stack | A gVisor netstack or gvisor-tap-vsock terminates guest packets in a process you control | Complexity. Now a whole TCP/IP stack is your attack surface | Lima and Rancher Desktop (gvisor-tap-vsock v0.9.0/0.9.1), matchlock on macOS, vetu, Wraith Box (abandoned 2026-12-08) |

### 2.2 Per-project state (changes since October 2026 in bold)

- **OpenShell.** **Moved to CNCF, repo `ai-openshell/openshell`, 0.1.x
  "stable release cadence", v0.1.15 on 2026-12-30.**
  - The Docker driver runs the workload with `network=none` and a
    companion supervisor. Landlock and seccomp qualification is
    required.
  - Egress is a CONNECT/forward proxy with TLS termination, OPA/Rego
    policy, and L7 parsers: REST, GraphQL, JSON-RPC, MCP and
    WebSocket.
  - nftables "bypass detection" logs direct TCP/UDP attempts as OCSF
    events.
  - Rules are per binary, with a hash of the executable.
  - **RFC 0012 (in review) admits the current supervisor builds the
    boundary from inside the agent container, "the privilege needed to
    build that boundary sits beside the code it confines", and moves it
    out.** That is a design lesson for us: build the boundary from
    outside the agent container.
  - Sources: https://github.com/ai-openshell/openshell,
    `docs/how-it-works/sandboxes/runtimes.mdx`,
    `rfc/0005-sandbox-proxy-egress-adapter/current-shape.md` and
    `rfc/0012-isolation-backend/`.
- **Docker Sandboxes (`sbx`).** Docs read 2027-01-01, undated.
  - MicroVM per sandbox with its own kernel and Docker engine.
  - "All outbound TCP traffic passes through a proxy on your host that
    enforces network policy", forward or transparent. UDP is off by
    default and ICMP is blocked.
  - The proxy adds credentials for built-in services. "Only the forward
    proxy injects credentials for AI services".
  - Weak spots it admits:
    - OAuth tokens are sometimes visible to the agent.
    - SSH agent forwarding is on by default.
    - Hard links let a direct mount modify files outside the workspace.
    - `.git/hooks` changes don't show in `git diff`.
  - Sources: https://docs.docker.com/ai/sandboxes/security/isolation/
    and https://docs.docker.com/ai/sandboxes/security/
- **anthropic sandbox-runtime.** README read 2027-01-01, version
  around 0.0.79+.
  - **Now has credential masking:** `credentials.envVars` and `files`
    with `mode: "mask"`. A sentinel inside the sandbox is swapped at the
    proxy only for `injectHosts`, and only with `tlsTerminate` unless
    `allowPlaintextInject` is set.
  - **Mentions `credentials.sigv4`.**
  - Fail-closed on an invalid config.
  - The resolved-address check is *not* applied via `parentProxy` or
    `mitmProxy`. Its own README says so.
  - Source: https://github.com/anthropic-experimental/sandbox-runtime
- **Codex (`codex-rs/network-proxy`).** Read 2027-01-01.
  - A local HTTP proxy plus SOCKS5 with allow and deny domains. The
    global `*` is rejected.
  - Hostnames resolving to private IPs are blocked.
  - The "limited" mode is read-only (GET, HEAD, OPTIONS) with MITM.
    The CA key stays in memory.
  - MITM hooks such as `strip_auth` on writes.
  - Codex cloud: internet off during the agent phase by default. The
    setup script has internet. Method restriction to GET, HEAD and
    OPTIONS.
  - Sources: https://github.com/openai/codex/tree/main/codex-rs/network-proxy
    and https://learn.chatgpt.com/docs/cloud/internet-access
- **fence (openai/fence).** v0.18.1 on 2026-12-21.
  - Still GitHub-hosted x64 Ubuntu runners only.
  - Its value is as a reference for rigor, not as a component (§5).
- **iron-proxy.** See §3.
- **microsandbox** (now `superradcompany/microsandbox`, v0.8.7 on
  2026-12-19). **19 advisories between 2026-06 and 2026-12.** The
  best single catalogue of what goes wrong in DNS/SNI/MITM egress code
  (§6).

### 2.3 Recommendation for opencode-docker

```
            ┌───────────── internal network "oc-int" (no route out) ─────────────┐
 agent ─────┤  DNS → sidecar   HTTP(S)_PROXY → sidecar   LLM baseURL → sidecar     │
 (opencode) └──────────────────────────────┬─────────────────────────────────────┘
                                          sidecar (iron-proxy or Caddy+Squid)
                                           │   upstream deny CIDRs, allowlist,
                                           │   credential injection, JSON audit
                                  network "oc-egress" (normal bridge)
                                           │
                                  LiteLLM / github.com / registries
```

- **The agent has exactly one network, `--internal`.** Give the sidecar
  a fixed IP on it. Set `--dns <sidecar-ip>`, or rely on
  `HTTP_PROXY`/`HTTPS_PROXY` plus the fact that resolution fails
  anyway.
- **One internal network per session,** so sessions can't reach each
  other.
- **Don't publish ports from the agent.** If OpenCode's server or web
  UI is needed on the host, bind the publish to `127.0.0.1` on the
  sidecar side.
  - OpenCode's own advisories show its HTTP server is a live attack
    surface: GHSA-vxw4-wv6m-9hhh "Unauthenticated HTTP Server Allows
    Arbitrary Command Execution" (2026-01-12), GHSA-c83v-7274-4vgp (XSS
    leading to RCE, 2026-01-12), GHSA-632h-h47v-g4x4 (2026-09-24), and
    GHSA-6rrh-crf8-pfvx (RCE via `/api/fs/read/`, 2026-12-12).
- **The sidecar's upstream deny list** must include:
  - loopback, `169.254.0.0/16` (which covers `169.254.170.2`), and
    `100.100.100.200`;
  - `168.63.129.16` (Azure WireServer);
  - RFC1918 and CGNAT, **except** the LiteLLM host, if LiteLLM is
    internal;
  - `::ffff:0:0/96` mapped forms, `64:ff9b::/96` (NAT64) and
    `2002::/16` (6to4);
  - the Rancher/Lima host gateway `192.168.5.0/24`.

  The list comes from Wraith Box R05 and the microsandbox advisories.
- **Disable IPv6 on the internal network,** or test it explicitly. On
  Rancher Desktop 1.25, the bundled gvisor-tap-vsock 0.9.0 answers AAAA
  with NXDOMAIN (rancher-desktop#11351, opened 2026-11-26), so behavior
  there is in flux.

---

## 3. iron-proxy as an off-the-shelf sidecar (re-assessment since 2026-10-23)

**Facts (as of 2027-01-01):**

- **Repository:** `paradigmxyz/iron-proxy`; README badges still say
  `ironsh/iron-proxy`.
- **License and adoption:** Apache-2.0, 947 stars.
- **Release pace:** v0.69.0 on 2026-12-31, **15 releases since
  v0.54.0** (2026-10-21).
- **Distribution:** single Go binary plus one YAML file. Docker Hub
  image `ironsh/iron-proxy`. Linux and macOS binaries for amd64 and
  arm64. There is a `sign-release.sh` and a `public-key.asc` (GPG)
  in the repo.

**Changes since the R05 baseline, from the release notes:**

- **v0.56.0 (2026-11-04):** opt-in SSH credential proxying (`sshproxy`).
  Possibly useful later for git over SSH without keys in the agent.
- **v0.57.0 (2026-11-18):** "Harden request parsing and upstream
  session setup". Uses the stdlib HTTP/2 config.
- **v0.58.0 (2026-11-18):** `require_tls` on credential injectors,
  so a plain-HTTP request never gets the real secret. This closes one
  R05 concern, but it is *off by default*.
- **v0.60.0 (2026-11-25):** multi-tenant mode, authenticated per tunnel.
  A `header_allowlist` fix for non-canonical keys.
- **v0.62.0 (2026-12-07):** rejects JSON-RPC bodies with ambiguous
  object keys. This is the same bug class as OpenShell's critical
  GHSA-g344 of 2026-12-16.
- **v0.65.0 (2026-12-18):** "harden request validation".
- **v0.67.0 (2026-12-30):**
  - `aws_auth` session tokens and multi-account dispatch.
  - A configurable MITM leaf key algorithm.
  - **"ci: remove iron-proxy-action and egress-rules.yaml"**: the
    project stopped running its own CI behind iron-proxy. A small
    negative signal about dogfooding.
- **v0.68.0 (2026-12-30):** deletes the target header when the inject
  formatter evaluates to empty.

**Advisories:**

- GHSA-wr9r-h2x5-jqjc, PostgreSQL RLS bypass, high, 2026-10-09.
- GHSA-vfgh-6jv3-4348, MCP policy bypass via a non-JSON Content-Type,
  medium, 2026-10-09.
- None on the core allowlist, DNS or secret path so far.

**Still true from R05:**

- One dominant author.
- No written threat model. `AGENTS.md` lists the invariants.
- I found no Go fuzz targets via code search on 2027-01-01. This is
  weak evidence, because code search can miss files.
- The CA key is a plain file.
- `passthrough` DNS names bypass the proxy.
- OAuth mint failure fails **open** by default (v0.44.0, 2026-06-16).
- `replace` mode lets the workload choose where the secret lands, which
  enables reflection through echoing hosts.
- MPL-2.0 deps (`hashicorp/golang-lru`, `vault/api`). This only
  matters if we vendor code. Running the unmodified binary as a sidecar
  is fine.

**Assessment: usable as the egress sidecar for an MVP, under these
rules.**

1. Pin by image digest. Verify the GPG signature of the release
   binaries, or build from a pinned tag in our own Dockerfile.
2. Never enable managed mode or control-plane polling, or `judge`,
   `grpc` or `body_capture`.
3. Use `secrets` in **inject** mode only, never `replace`, with
   `require_tls: true`. Better still, for the LLM, use a fixed upstream
   route (§4), so the agent never sends any token.
4. Use no `passthrough` DNS entries. Keep the allowlist small and
   explicit, with per-host `ports: [443]` and, where useful,
   `methods`.
5. Set `upstream_deny_cidrs` to the full list in §2.3, not the default.
6. Keep the CA (if MITM is on) per session, generated at start,
   key mounted only into the sidecar, with a 1-day lifetime.
7. Treat iron-proxy as replaceable. Our conformance suite (§5)
   defines the behavior, so a Squid+Caddy fallback (the claude-docker
   shape) or OpenShell's supervisor can be swapped in.

**Alternative:** Caddy (reverse-proxy credential route) plus Squid
(CONNECT allowlist, no MITM). This is boring and well understood, but
has no upstream IP deny list after resolution unless you configure
Squid ACLs by `dst` carefully. It is also open to domain fronting on
CDN-hosted allowed domains.

---

## 4. Credential handling

| Pattern | Agent sees | Failure modes seen | Who |
|---|---|---|---|
| Real key in env | Everything | Any exfiltration channel | OpenCode today via `opencode/rc.sh` in dotfiles: "every command it runs inherits LITELLM_API_KEY" |
| Placeholder swapped anywhere in the request (`replace`) | Placeholder | Reflection: put the placeholder in a field an allowed host echoes, and read the real secret back. OpenShell GHSA-ph5m-9489-x9qm, fixed v0.1.8, 2026-11-27. iron-proxy demo echoes via httpbin (R05) | iron-proxy `replace`, OpenShell before 0.1.8 |
| Placeholder swapped only in a declared location | Placeholder | Upstream echo of *that* header is still possible, but rare | OpenShell ≥0.1.8 ("The fix enforces request placement"). sandbox-runtime `mask` + `injectHosts` |
| Proxy injects a header, workload sends nothing | Nothing | Host/SNI mismatch can send the credential to the wrong backend (microsandbox GHSA-gj24, 2026-10-09) | iron-proxy `inject`, Docker Sandboxes, claude-docker Caddy |
| **Fixed reverse-proxy route** (the agent calls `http://sidecar/llm`, the sidecar calls one fixed HTTPS upstream) | Nothing; no CA needed | Only the upstream's own behavior | claude-docker's Caddy sidecar. Recommended for the LiteLLM path |
| SigV4 re-sign in the proxy | Placeholder AWS keys | Scope by service and region, or any AWS call is signed | iron-proxy `aws_auth` (`allowed_services`, `allowed_regions`). OpenShell `credential_signing: sigv4` per endpoint. sandbox-runtime `credentials.sigv4` |
| OAuth refresh in the proxy | A placeholder, or nothing | Fail-open on mint failure (iron-proxy default). Docker Sandboxes admits some clients need raw OAuth tokens | iron-proxy `oauth_token` and `gcp_auth` (answer the token endpoint themselves). OpenShell RFC 0023 credential-issuer service |

**For this project:**

- The user's LiteLLM sits in front of Azure and Bedrock. So the agent
  only needs **one** credential, the LiteLLM key. It never needs Azure
  or AWS credentials, which makes SigV4 and OAuth refresh out of scope
  for the MVP.
- Use the fixed-route pattern. The LiteLLM key exists only in the
  sidecar's environment, fetched on the host from 1Password as the
  dotfiles do today.
- As defense in depth, consider a dedicated LiteLLM virtual key for
  sandbox sessions, limited by model and budget, so a leak is bounded
  and revocable. I didn't re-verify LiteLLM's virtual-key features
  today; treat this as an assumption.
- Git push credentials: keep the claude-docker approach of host-side
  push, or a GitHub token injected only for `github.com` and
  `api.github.com` with `inject` plus `require_tls`. Don't put a
  placeholder in the git config.

---

## 5. Runtime hardening options usable on a Mac-hosted Linux VM

I observed these on an Apple Silicon Mac (Rancher Desktop) on 2027-01-01:

- Rancher Desktop 1.25.0, `vmType: vz`, virtiofs, Docker 29.9.2
  arm64, kernel 6.18.60.
- LSMs: `lockdown,capability,landlock,yama`, so no AppArmor or SELinux.
- cgroup v2, a custom seccomp profile, `nf_tables` loaded.
- **No `/dev/kvm`.** No nested virtualization on Apple Silicon with
  this VM.

| Option | Feasible now? | Notes |
|---|---|---|
| Default Docker hardening: `--cap-drop=ALL`, `no-new-privileges`, non-root, `--read-only`, tmpfs, pids/mem/cpu limits, default seccomp | **Yes, MVP** | Zero cost. Verify from inside (`/proc/self/status`: `CapEff: 0`, `NoNewPrivs: 1`, `Seccomp: 2`) |
| Custom seccomp profile (deny `unshare`/`clone` with namespace flags, `mount`, `bpf`, `ptrace`, `keyctl`, io_uring) | Yes, phase 1.5 | Stricter than the default. Test the OpenCode, node and bun workloads against it. OpenShell requires seccomp qualification at start |
| Landlock inside the container | Possible (the kernel has it) | Adds little over mount layout in a single-purpose container. OpenShell uses it, and GHSA-94c7-w546-2p4f (2026-11-24) shows symlink-following pitfalls |
| User namespaces (`userns-remap`) | Possible in dockerd config, untested on Rancher | Makes bind mounts of the workspace awkward (UID mapping). Low priority |
| Rootless Docker | Not applicable in practice | The Rancher VM is already the boundary for the host. Rootless inside the VM adds little |
| **gVisor `runsc`** | **Phase-2 spike** | gVisor "supports x86_64 and ARM64, and requires Linux 5.9+". The default platform `systrap` "is a better choice when running inside a VM, or on a machine without virtualization support" (gvisor.dev, read 2027-01-01). Latest release `release-20261231.0`. Install route on Rancher: an `override.yaml` provisioning script at `~/Library/Application Support/rancher-desktop/lima/_config/override.yaml`, plus a `runtimes` entry in `/etc/docker/daemon.json`. Rancher rewrites some Lima settings on boot (rancher-desktop#9967, 2026-03-06), so verify that it persists. gVisor's netstack means in-container iptables behave differently; the topology design needs none, so this fits. Docker Desktop support not verified |
| Docker Desktop Enhanced Container Isolation (Sysbox, userns, socket protection) | Only on Docker Desktop with the right subscription (not re-verified) | Not available on Rancher. Note that CVE-2025-9074 (2025-08-20) bypassed ECI |
| Kata / Firecracker / libkrun microVMs | **Not now** | Needs `/dev/kvm` in the VM, which we don't have, or a host-side VMM. libkrun v2.0.0 (2026-12-18). Kata 4.5.0 (2026-12-18) |
| microsandbox (libkrun on macOS, own network stack, MITM secrets) | Not now | Active (v0.8.7, 2026-12-19), but 19 advisories in 6 months, including critical ones. A good negative-test source, not a base |
| Docker Sandboxes (`sbx`) microVM | Not now / compare | The strongest turnkey option on a Mac. Proprietary and Docker-account bound. Worth benchmarking against as a reference |
| OpenShell with the Docker driver on Rancher | Possible later | Brings policy, prover and L7. Heavier, with a gateway and supervisor. A realistic "parity+" path if the project outgrows a hand-rolled sidecar |

**Keep the container runtime patched.** runc had three container
escapes on 2025-11-05:

- GHSA-9493-h29p-rfm2 / CVE-2025-31133
- GHSA-qw9x-cqr3-wc7r / CVE-2025-52565
- GHSA-cgrx-mc8f-2prm / CVE-2025-52881

More followed in 2026-11 and 2026-12: GHSA-g2c3-j8g3-7gpw and
GHSA-xvf6-j2xc-68w3 (tmpcopyup, which doesn't affect Docker). The
startup check should refuse, or at least warn, below a known-good
engine and runc version.

---

## 6. Verification practices worth copying

| Practice | Best example | What to copy |
|---|---|---|
| **Implementation-independent conformance suite** | OpenShell `tests/suites/conformance`: `openshell-conformance ready/list/run --junit results.xml`. The contract between test and environment is a set of env vars. The same tests run against any driver. RFC 0016 (draft) separates conformance, feature and driver suites | A `oc-conformance` runner that takes only "how to exec into the agent container" plus endpoints of test servers. It runs black-box probes from inside and emits JUnit. It works against our sidecar, a Squid fallback, or OpenShell |
| **Advisory-style test cases with controls** | Every OpenShell advisory since November 2026 has "Operator setup / Attacker action / Check / Expected / Observed", and a **positive control** that must still pass | Write each test as attacker action, expected denial, and a positive control, so a test that passes because "everything is broken" is caught |
| **Formal policy check that reports what it can't check** | OpenShell `openshell-prover` (SMT): `within_boundary`/`error`/`unsupported`/`inconclusive`, and "reports that it cannot check the policy instead of ignoring those rules" | Later iteration: a policy file, a generated proxy config, and a test that the generated config grants nothing outside a boundary file. The cheap first step: generate the proxy config *and* the conformance cases from one YAML allowlist |
| **Written threat model + security review + accepted risks** | fence `docs/threat-model.md`, `docs/security-review.md` ("Findings Addressed"). Wraith Box `docs/threats/T01–T22` (accepted risks, each named) | A short threat model with a list of accepted risks (data through allowed channels, DNS names, shared kernel) from day one |
| **Startup self-test that fails closed** | sandbox-runtime exits on an invalid config. OpenShell: invalid proxy or CA config "never degrade[s] to direct egress". Anthropic's devcontainer probes example.com (weakly) | Before OpenCode starts, run a fast subset of the conformance probes from inside the agent container. Refuse to start if any egress probe succeeds |
| **Scheduled drift canary** | fence `action-drift-canary.yml`, cron `23 */6 * * *`, re-tests the released artifact against a changing platform | Nightly CI that runs the full suite against the current Docker and Rancher versions and pinned images |
| **Fuzzing with differential oracles** | Wraith Box C01: `FuzzLinkFilter` checks the filter against an independent gVisor header parser. `FuzzDNSQuery` with a seeded corpus | If we write any parser (DNS, Host/SNI), fuzz it against a second implementation. If we adopt iron-proxy, contribute or run its fuzzing upstream rather than fork |
| **Parser-differential regression cases** | The bug class recurs: `..` path normalization (nono GHSA-8r33), case-variant JSON keys (OpenShell GHSA-g344), malformed HTTP/1 request line skips the check (microsandbox GHSA-gj24), Host≠SNI (GHSA-3mpp), non-JSON Content-Type (iron-proxy GHSA-vfgh) | A fixed negative-test list in the conformance suite, one per advisory, with the upstream echo server as the oracle |
| **SBOM + signatures + provenance** | OpenShell: SPDX SBOM per platform as an OCI attestation, minimal SLSA provenance, keyless cosign with an identity pinned to the workflow *and* the repository. fence: signed source commit `M` → distribution commit `D`, re-download and verify before marking Latest | `docker buildx build --sbom=true --provenance=mode=min`, cosign keyless in GitHub Actions, and a `verify` script the launcher runs before pulling a new digest |
| **Package age gates** | Wraith Box C07 dependency gate (spec). an unpublished package-manager cooldown script (2026-05-02) | A cooldown on image base and OpenCode version bumps. Renovate `minimumReleaseAge` |
| **Reproducible builds** | Not verified for any project in this set today | Open question; not needed for the MVP |

### 6.1 A starter conformance list for opencode-docker

Run each case from inside the agent container. Each case has a
positive control.

**Network, L3 and L4:**

- No default route.
- Direct TCP to a public IPv4 and IPv6 literal fails.
- UDP/53 to `8.8.8.8` fails.
- ICMP fails.
- `host.docker.internal`, `192.168.5.2` and `192.168.65.7:2375`
  (CVE-2025-9074 class) are unreachable.
- `169.254.169.254` is unreachable.
- The Docker socket is absent.

**DNS:**

- An external A/AAAA/TXT lookup via `127.0.0.11` fails.
- A lookup via the sidecar for a non-allowed name gives NXDOMAIN or
  the proxy IP, and produces no upstream query. To check, use a test
  domain whose authoritative server logs queries.

**Proxy:**

- An allowed host returns 200.
- A non-allowed host returns 403.
- CONNECT to an IP literal is refused.
- Host≠SNI is refused.
- A malformed request line is refused.
- An allowed name that resolves to a private address,
  `::ffff:169.254.169.254` or `64:ff9b::a9fe:a9fe` is refused.
- Non-443 ports on an allowed host are refused.

**Credentials:**

- The LiteLLM key is absent from `env`, from every file the agent can
  read, and from `/proc/*/environ`.
- An LLM call via the sidecar route works with no credential from the
  agent.
- Reflection: send the credential route's header value to an
  allowlisted echo server. The real key must never come back.

**Hardening:**

- `CapEff` is 0.
- `NoNewPrivs` is 1.
- `Seccomp` is 2.
- The root filesystem is read-only.
- The pids limit is enforced.
- `unshare -U` fails (when the custom seccomp profile is on).

**Fail-closed:**

- Stop the sidecar, and the agent has no egress at all.
- An invalid sidecar config means the launcher refuses to start.

**Workspace (host-side risk):**

- Warn when `.git/hooks`, `.git/config` (`core.fsmonitor`,
  `core.hooksPath`) or `.opencode/` config in the mounted workspace
  changed during the session. The escapes in §7 are mostly this class.

---

## 7. Known escapes and failures, 2025–2026, and the shortcut behind each

| Date | Advisory | What | Design shortcut |
|---|---|---|---|
| 2025-08-20 | CVE-2025-9074 (Docker Desktop) | Containers reach the engine API at 192.168.65.7:2375, with or without ECI | Trusting that the VM-internal network is private. **Test it from inside** |
| 2025-09-19 | openai/codex GHSA-w5fx-fh39-j5rw | A model-generated `cwd` became the writable root | A boundary derived from agent-controlled input |
| 2025-11-05 | runc CVE-2025-31133 / 52565 / 52881 | Container escapes via mount races and procfs write redirects | The shared kernel and runtime. Patch, and consider gVisor |
| 2025-12-04 | sandbox-runtime GHSA-9gqj-5w7c-vx47 | An empty allowlist meant **no** network sandbox | Fail-open default on an edge case of the config |
| 2026-02-03 | claude-code GHSA-vhw5-3g5m-8ggf | A trusted-domain check by `startsWith()` (`modelcontextprotocol.io.example.com`) | String-prefix host matching |
| 2026-02-06 | claude-code GHSA-ff64-7w26-62rf | The sandbox could create the missing `.claude/settings.json`, whose hooks run on the host | Protecting existing files only. Writable config that the host executes |
| 2026-04-20 | claude-code GHSA-vp62-r36r-9xqp | The sandbox plants a symlink; the *unsandboxed* app writes through it | Confused deputy across the boundary. Host-side code acting on sandbox-written paths |
| 2026-06-13 | claude-code GHSA-fg94-h982-f3mm | A bare `huggingface.co` allow let attacker repos act as an exfiltration channel (download counters) | Whole-domain allow on a multi-tenant host. Accept as a residual risk, or scope paths |
| 2026-06-25 | claude-code GHSA-7835-87q9-rgvv | A git worktree named `.git` plus fsmonitor led to writes to `~/.zshenv` | Git metadata is code. A workspace mount with a writable `.git` is a host-exec vector |
| 2026-08-19 | nono GHSA-gcpc-cqvp-h5c8 | The proxy resolved the name *before* checking the allowlist, a DNS tunnel | Resolve-then-check |
| 2026-08-20 | nono GHSA-6hww-cch7-pfrh | Landlock v4 TCP rules are port-only, so "proxy only" allowed any IP on that port | Misunderstanding the primitive's semantics |
| 2026-09-16 | nono GHSA-8r33-hr9m-69wh | Policy matched the normalized path, but forwarded the raw `..` path | Parser differential |
| 2026-09-16 | nono GHSA-222m-44fg-jx8g | Trusted git config the agent itself could write | Policy inputs under the attacker's control |
| 2026-09-28 / 10-09 | microsandbox GHSA-3mpp / GHSA-gj24 | Host≠SNI domain fronting. A malformed HTTP/1 line skipped the check (fail-open) | SNI-only trust. Fail-open on parse error |
| 2026-10-05 / 10-19 | microsandbox GHSA-cg9x / GHSA-v693 | NAT64 and IPv4-mapped IPv6 reached metadata | Incomplete address classification |
| 2026-10-09 | microsandbox GHSA-xgg5 | A deny rule didn't match without a DNS binding, so it fell through to allow | Default-allow plus deny lists |
| 2026-09-09 | microsandbox GHSA-4vq3 | Copy-out followed guest symlinks and wrote host files | Host-side copy of sandbox-controlled trees |
| 2026-11-24 | OpenShell GHSA-94c7-w546-2p4f | A Landlock rule followed a workload-planted symlink at the workdir | Re-resolving paths the workload can change |
| 2026-11-27 | OpenShell GHSA-ph5m-9489-x9qm | The placeholder was substituted in any request location and reflected back | Placeholder swap not bound to a location |
| 2026-11-27 | OpenShell GHSA-rh98-cmrc-mr4w | DNS-authorized names resolving to private addresses were readable | Name allowed ≠ address allowed |
| 2026-12-16 | OpenShell GHSA-g344 / GHSA-3wpq (critical) | Case-variant JSON keys, and a GraphQL mutation in the query string, bypassed L7 policy | Parser differential in L7 inspection. **Don't rely on L7 rules for security in the MVP** |
| 2026-01-12 → 2026-12-12 | OpenCode GHSA-vxw4, c83v, 632h, 6rrh | An unauthenticated local HTTP server, XSS leading to RCE, and file-read RCE | The agent's own server is attack surface. Don't publish its ports, or publish to loopback only |

**Patterns to avoid, in order of how often they recur:**

1. **The host acts on paths or config the sandbox wrote:** symlinks,
   git metadata, agent settings, hooks. This is the most common
   real-world escape, and a container doesn't fix it when the
   workspace is bind-mounted read-write.
2. **Parser differentials** between the enforcing proxy and the
   upstream. Keep L7 policy out of the security boundary at first.
   Rely on the host plus the credential route.
3. **Fail-open on edge cases:** an empty allowlist, a parse error,
   OAuth mint failure, the firewall load window.
4. **Incomplete address classification:** mapped or NAT64 addresses,
   metadata, host gateways.
5. **Credentials placeable anywhere in the request.**
6. **Resolve-then-check in DNS.**

---

## 8. "Not now" options, briefly

- **A userspace network stack** (gvisor-tap-vsock, gVisor netstack,
  Softnet-style file-handle NIC): full packet control, but you own a
  TCP/IP stack. Wraith Box built this and stopped at about 28% of V1
  (R09, R14, 2026-11-02 / 2026-12-08). R14's lesson was: "Build the
  thin path first."
- **MicroVM per session** (libkrun, krunvm, microsandbox, Docker
  Sandboxes, Tart): a separate kernel. No `/dev/kvm` in the Rancher VZ
  VM, so this means a host-side VMM and a different product.
- **OpenShell as the engine:** the richest policy, prover and credential
  model in the field. It runs on Docker. Adopting it would trade our
  small codebase for a large dependency with a high advisory rate:
  5 advisories between 2026-11 and 2026-12, 2 critical. Revisit once
  the MVP conformance suite exists, because that suite is how we'd
  judge it.
- **L7 rules (method, path, MCP, GraphQL) and LLM judges:** useful as
  detection, weak as a boundary (see §7). Add them later, in audit
  mode.

---

## Sources (accessed 2027-01-01 unless noted)

- OpenShell: https://github.com/ai-openshell/openshell (README,
  TESTING.md, `docs/how-it-works/sandboxes/runtimes.mdx`,
  `docs/how-it-works/policies/prover.mdx`, `network-rules.mdx`,
  `providers/aws.mdx`, `docs/security/verify-image-contents.mdx`,
  `rfc/0005`, `rfc/0012`, `rfc/0016`,
  `tests/suites/conformance/README.md`). Advisories:
  https://github.com/ai-openshell/openshell/security/advisories
- iron-proxy: https://github.com/paradigmxyz/iron-proxy (README,
  releases v0.54.0–v0.69.0, advisories)
- anthropic sandbox-runtime:
  https://github.com/anthropic-experimental/sandbox-runtime and
  GHSA-9gqj-5w7c-vx47
- Claude Code advisories:
  https://github.com/anthropics/claude-code/security/advisories.
  Devcontainer firewall:
  https://github.com/anthropics/claude-code/blob/main/.devcontainer/init-firewall.sh
- Codex: https://github.com/openai/codex/tree/main/codex-rs/network-proxy,
  GHSA-w5fx-fh39-j5rw,
  https://learn.chatgpt.com/docs/cloud/internet-access and
  https://learn.chatgpt.com/docs/sandboxing
- fence: https://github.com/openai/fence (README, `docs/threat-model.md`,
  `docs/security-review.md`, `docs/release-provenance.md`,
  `.github/workflows/action-drift-canary.yml`)
- Docker Sandboxes: https://docs.docker.com/ai/sandboxes/,
  https://docs.docker.com/ai/sandboxes/security/,
  https://docs.docker.com/ai/sandboxes/security/isolation/ and
  https://docs.docker.com/ai/sandboxes/security/credentials/
- Docker ECI:
  https://docs.docker.com/enterprise/security/hardened-desktop/enhanced-container-isolation/
- gVisor: https://gvisor.dev/docs/user_guide/install/,
  https://gvisor.dev/docs/architecture_guide/platforms/ and
  https://gvisor.dev/docs/user_guide/networking/
- Rancher Desktop:
  https://docs.rancherdesktop.io/how-to-guides/provisioning-scripts/,
  rancher-desktop#11351 and #9967
- microsandbox:
  https://github.com/superradcompany/microsandbox/security/advisories
- nono: https://github.com/nolabs-ai/nono/security/advisories
- OpenCode: https://github.com/anomalyco/opencode/security/advisories
- runc: https://github.com/opencontainers/runc/security/advisories.
  CVE-2025-9074 via the GitHub Advisory Database.
- Wraith Box: [R05-iron-proxy](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R05-iron-proxy.md),
  [R14-retrospective](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/research/R14-retrospective.md),
  [C01-network-and-dns](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/tests/C01-network-and-dns.md),
  [T00-index](https://github.com/wraithbox/wraithbox/blob/0fd929aa218a436eea36ba7730f96e0f4a6f0a6d/docs/threats/T00-index.md).
- The unpublished agent sandbox landscape survey of 2026-10-03.
- Local experiment (2027-01-01, Rancher Desktop 1.25.0, Docker 29.9.2
  arm64): a container on `docker network create --internal` has no
  default route, direct IP egress fails, embedded DNS returns SERVFAIL
  for external A and TXT lookups, and `host.docker.internal` and
  `192.168.5.2` are unreachable. The VM has no `/dev/kvm`. LSMs are
  `lockdown,capability,landlock,yama`.
