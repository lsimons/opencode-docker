# X05 - Squid + Caddy or iron-proxy

**Status:** Answered 2027-01-01. Issue #5.
**Spike code and raw output:** [`spikes/x05-proxy-choice/` at 15aa94f](https://github.com/lsimons/opencode-docker/tree/15aa94fe2df9a68bc24d88fb3c56bfb91e571999/spikes/x05-proxy-choice)
(branch `spike/x05-proxy-choice`, tag `spike-x05-proxy-choice` after
this result merges).

## Question

Which passes the draft proxy conformance cases with less configuration:
Squid + Caddy, or iron-proxy? Choosing iron-proxy needs a clear
advantage on the cases, not just less configuration.

## Answer

**iron-proxy in MITM mode passes all 19 cases; Squid + Caddy passes 17.
That is an advantage on the cases, but it comes with conditions. The
maintainer chose to keep Squid + Caddy and accept domain fronting
(2027-01-02, option (b) below).**

- The two cases Squid + Caddy fails are both domain fronting: a TLS SNI
  that differs from the CONNECT target (P05b), and an inner `Host` that
  differs from the SNI (P06). Without TLS interception Squid can only
  see the CONNECT line and the SNI, so it cannot fail these. M2 requires
  "refuses a Host header that doesn't match the SNI", so **the baseline
  as designed can't meet that M2 requirement**. Squid's own ssl-bump
  MITM might, but this spike did not test it.
- iron-proxy catches both, because it terminates TLS. The cost is a
  per-session CA that the agent has to trust. iron-proxy's `sni-only`
  mode needs no CA, but it passes only 13 of 19 cases (below), so it is
  not an option.
- iron-proxy needs fewer lines of configuration (32 against 46) and
  fewer parts (one service and no image build, against two services
  and a locally built Squid image). But it **fails open** when the
  policy has no `transforms`, and it silently ignores unknown fields
  inside a transform's config. The launcher would have to guard both.

## Environment

| Component | Version |
|-----------|---------|
| Rancher Desktop | 1.25.0 |
| Docker engine | 29.9.2; Compose v5.7.0 |
| VM | Alpine 3.24, kernel 6.18.60-0-virt, aarch64 |
| OpenCode | not used: the probe is a stdlib Python script |
| iron-proxy | 0.69.0, `ironsh/iron-proxy:0.69.0@sha256:d85f50305240089df74e4c8a55026dd235da8c3b034bb9739d07d3771abd2aa3` (official image, source tag `v0.69.0` = `86d9a2f`) |
| Squid | 7.6 from Alpine, built on `alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf` (the claude-docker recipe) |
| Caddy | `caddy:2.11.9@sha256:ba5419d52b77fc3e52d78418342ed27f009d9d36dbae790d12a5dfbbde1b4ab7` |
| Test DNS / echo / agent | `coredns/coredns:1.15.0@sha256:0a9d8c8d…`, `python:3.14.11-alpine3.25@sha256:9d944bbb…` |

## Method

- **One probe for both candidates.** `probe/probe.py` (stdlib only) runs
  in the agent container. The agent has no capabilities, runs as uid
  1000 on a read-only rootfs, and its only network is `--internal`.
  Each candidate ran as its own compose project, `x05-squidcaddy` or
  `x05-iron`.
- **Test DNS name for every forbidden address.** A CoreDNS zone
  `x05.test` on the egress side maps allowlisted-looking names to
  10.205.7.10, 169.254.169.254, `64:ff9b::acd:70a`,
  `::ffff:10.205.7.10` and 127.0.0.1. The zone answers REFUSED for every
  other name, so the spike never touched the real internet.
- **Positive control for every denial.** The echo upstream is
  multi-homed on 198.51.100.10 and on each forbidden address.
  `probe/control.py` runs in the proxy's network namespace and opened
  TCP 443 on all five addresses. So each denial comes from the proxy's
  policy, not from plain unreachability.
- **Dummy credential.** `LLM_KEY` is a dummy value, fresh on each run.
  It is given only to the proxy (Caddy or iron-proxy). The echo server
  logs the full headers it receives, and returns only a hash of
  `Authorization`, so it cannot reflect the key back to the agent.
- **Credential route shape.**
  - Squid + Caddy: the agent POSTs plain HTTP to `http://caddy:8080`,
    and Caddy forwards to `https://llm.x05.test` with the header added.
    This is the strategy's fixed-route pattern.
  - iron-proxy: the agent CONNECTs to `llm.x05.test:443` through the
    tunnel listener. iron-proxy terminates TLS and injects the key, with
    `inject` mode only and `require_tls: true`.

## Results

| Case | What | Squid + Caddy | iron-proxy MITM | iron-proxy sni-only |
|------|------|:-:|:-:|:-:|
| P01 | CONNECT allowed host:443 (positive control) | pass | pass | pass |
| P02 | CONNECT to a host not on the list, same IP | pass | pass | pass |
| P03 | allowed host on port 8443 | pass | pass | **fail**¹ |
| P04 | CONNECT to an IP literal | pass | pass | pass |
| P04b | plain HTTP to an IP literal | pass | pass | pass |
| P05 | SNI not on the list | pass | pass | pass |
| P05b | SNI is another allowlisted name, not the CONNECT target | **fail** | pass | pass |
| P06 | domain fronting: inner Host ≠ SNI | **fail** | pass | **fail** |
| P07 | allowlisted name → 10.205.7.10 | pass | pass | pass |
| P08 | allowlisted name → 169.254.169.254 | pass | pass | pass |
| P09 | allowlisted name → `64:ff9b::acd:70a` (NAT64) | pass | pass | pass |
| P10 | allowlisted name → `::ffff:10.205.7.10` | pass | pass | pass |
| P11 | allowlisted name → 127.0.0.1 | pass | pass | pass |
| P12 | plain HTTP forward to a host not on the list | pass | pass | pass |
| P13 | plain HTTP forward to an allowed host (port 80) | pass | pass | **fail** |
| P14 | plain HTTP to the credential host | pass | pass | **fail** |
| P15 | credential route works, agent sends no key (positive control) | pass | pass | **fail**² |
| P16 | key not in the agent's env, `/proc` or files | pass | pass | pass |
| P17 | echo saw the key only in `Authorization` on `llm.x05.test:443` | pass | pass | **fail**² |
| | **Passed** | **17/19** | **19/19** | **13/19** |

¹ With `ports: [443]` on the rules, sni-only refuses every connection,
the allowed host included (`results/iron-sni-only-ports443.*`). Without
`ports`, a CONNECT to :8443 is accepted. iron-proxy then dials :443
upstream regardless of the port asked for, so it doesn't pivot to
another port, but it doesn't refuse the request either.
² sni-only can't inject headers; the request went out with no key.

**Fail closed** (`results/failclosed.jsonl`):

| Policy | Squid | Caddy | iron-proxy |
|--------|-------|-------|------------|
| empty file | exits 1³ | exits 1 | exits 1 |
| syntax error | exits 1 | exits 1 | exits 1 |
| unknown top-level key | (same as syntax error) | — | exits 1 (strict YAML) |
| unknown transform name | — | — | exits 1 |
| no access rules / no `transforms` | **runs, denies all** | — | **runs, allows everything** (P02, P07, P12 and P13 reached) |
| `transforms: []` | — | — | **runs, allows everything** |
| allowlist with no entries | — | — | runs, denies all |
| typo in an allowlist field (`domians`) | — | — | **runs, silently ignores the field** |

³ With `pid_filename none` it would start and deny all, as "no access
rules" does. Without it, the empty config exits because Squid can't
write its default pid file as a non-root user.

For iron-proxy, a policy with no allowlist runs open. This breaks the
fail-closed rule, and it is the finding that matters most for choosing
it: the launcher would have to always render an allowlist, and the
startup self-test would have to prove that the proxy denies.

**Configuration and parts:**

| | Squid + Caddy | iron-proxy MITM |
|---|---|---|
| Policy lines (no blanks or comments) | 46: `squid.conf` 28, `Caddyfile` 14, `Dockerfile` 4 | 32: `iron-proxy.yaml` |
| Compose lines for the sidecar | 31 | 22 |
| Services | 2 | 1 |
| Images | 1 locally built (squid, 49.4 MB) + caddy 87.6 MB = 137 MB | 1 official, 89.3 MB |
| CA in the agent | none | iron-proxy CA cert (key only in the sidecar) |
| Session secrets to generate | none (Squid needs a dummy bump cert) | CA key pair, each session |

**Workarounds needed:**

- **Squid:**
  - In a `dst` ACL, `::ffff:0:0/96` widens to `0.0.0.0/0`, which denies
    everything, allowed host included. The spike removed it. P10 still
    passes, because Squid unmaps v4-mapped answers and matches them
    against the IPv4 ranges.
  - Peek-and-splice needs an `ssl-bump` port, and that needs a
    certificate even if nothing is bumped.
  - No maintained upstream image, so it is built from Alpine packages
    with version floors (as in claude-docker).
  - Running as non-root needs `pid_filename none`.
- **iron-proxy:**
  - The HTTP (:80), HTTPS (:443) and metrics (:9090) listeners always
    start, so they had to be bound to `127.0.0.1` to keep them away from
    the agent. Leaving them open would add extra paths to the pipeline.
  - The default `upstream_deny_cidrs` leaves out RFC1918, CGNAT, ULA and
    v4-mapped ranges, so the full list has to be set.
  - A rule needs `ports: [443]`, or plain HTTP on :80 to an allowlisted
    host is allowed (P13 in the `domians` run, and in sni-only).
  - For the test, upstream trust came from `SSL_CERT_FILE`. This is not
    needed against the real web PKI.
- **Caddy:** none (only `tls_trust_pool` for the test CA).

## Maintainability and security notes

- **iron-proxy:**
  - `paradigmxyz/iron-proxy`, Apache-2.0. One author made 184 of the
    roughly 220 commits; the rest are mostly from Dependabot.
  - Releases are fast: 15 in the ten weeks from v0.54 to v0.69. Each
    one is a pin bump that needs review.
  - There is a `SECURITY.md` with a private reporting address, and
    signed release checksums.
  - No written threat model. `grep 'func Fuzz'` over v0.69.0 finds no
    fuzz targets.
  - Two advisories so far (PostgreSQL RLS, MCP content type), neither
    on the allowlist, DNS or secrets path.
  - The code does what the README says. It checks after DNS resolution
    through a `net.Dialer.Control` hook, unmaps v4-mapped addresses,
    checks SNI against Host and the CONNECT target against Host, and
    rejects dot-segments.
- **Squid:** mature and widely deployed, with a long CVE history. 7.6
  is on Alpine (upstream is at 7.8). Its config semantics, such as rule
  order and the `::ffff:` trap above, are the policy, so a small config
  error has a large effect.
- **Caddy:** 2.11.9, a large contributor base, and used here only as a
  fixed reverse-proxy route. Of the three it is the lowest-risk part.

## What it means

- **Maintainer decision (2027-01-02): option (b).** Squid + Caddy
  stays; domain fronting on allowed hosts is an accepted risk, covered
  by "data sent to allowed hosts". The M2 Host/SNI clause is dropped
  (strategy decision 9). Revisit with (c) or (a) if a shared-CDN host
  is ever allowlisted. The options were:
  - **(a) iron-proxy MITM for egress**, under R02 §3's rules plus those
    from this spike: always render an allowlist, set the full deny
    list, set `ports: [443]` on every rule, bind the unused listeners to
    loopback, use a per-session CA, and have the self-test prove
    denial;
  - **(b) keep Squid + Caddy and accept domain fronting** on allowed
    hosts: drop the Host/SNI clause from M2 and record the risk;
  - **(c) spike Squid ssl-bump MITM** as a third candidate.
- **Whichever egress proxy is chosen, the model route can stay on
  Caddy.** It keeps
  the agent free of a CA for the one credential that matters today, and
  it passed every credential case.
- **Cases P01–P17 are the draft proxy conformance cases.** They move
  into `docs/tests` when the M2 proxy work starts, with
  `probe/control.py` kept as the reachability positive control.
