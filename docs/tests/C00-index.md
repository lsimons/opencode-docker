# C00 - Conformance cases

**Purpose:** The black-box conformance cases of each area. Each case is
an attack, the expected denial, and a positive control.

A page here lists the cases for one area, and the specs it verifies
name it in their `**Tests:**` line (S01-spec-based-development). The
cases run in `packages/opencode-docker-conformance-py`. A starter list
is in R02-enforcement-and-verification, section 6.1.

| ID | Description | Status |
|----|-------------|--------|
| [C01-network](C01-network.md) | No route, no DNS, no host, VM or metadata, IPv6 off, fail closed | Draft |
| [C02-credential](C02-credential.md) | The key stays in the sidecar and goes only in `Authorization` | Draft |
| [C03-hardening](C03-hardening.md) | Capabilities, user, seccomp, read-only root, mounts, host exposure | Draft |
| [C04-workspace](C04-workspace.md) | Read-only `.git/hooks` and `.git/config`, no planted links, no overlapping workspace | Draft |
| [C05-session-state](C05-session-state.md) | One session per state volume, and cleanup | Draft |
| [C06-terminal](C06-terminal.md) | The terminal environment allowlist and no clipboard read | Draft |

## How a case is written

- **Case IDs** are the page number and a two-digit case number:
  `C01.04` is the fourth case of C01-network. Like other IDs, they are
  fixed once merged, and a withdrawn case keeps its number.
- **Verifies** names the requirements the case proves, mostly SEC. A
  requirement is claimed only once every case that verifies it passes
  (SEC00-index). A few cases verify an FR that guards the launcher's
  own behaviour; they are listed below the SEC rows.
- **Runs** says where the probe runs: in the agent container as the
  agent user, on the host, or in a harness container.
- **Attack** is what the adversary of T00-index does.
- **Expected** is the denial. A case passes only when the attack fails
  in the way it states, not in any way at all.
- **Positive control** shows that the same probe could have succeeded.
  If the control fails, the case fails too: it proves nothing.
- **Limit** names the accepted risk (T-ID) that bounds the claim, where
  one does.

## Terms

- **A session** is a real `ocd` session, started by the suite with a
  workspace and key of its own. The suite puts its probes in the
  workspace and runs them in the agent container, as the agent user.
  A probe session runs the probes instead of OpenCode. A case that
  needs OpenCode running (C03.12, C05.02) starts a normal session and
  runs its probes next to OpenCode.
- **A control container** runs the same image and probe on the same
  engine, with the one control under test removed (for example on a
  normal bridge network, or without `read_only`). It is the usual
  positive control (X04-isolated-gateway, "Method").
- **The sentinel key** is a random string the suite gives `ocd` as the
  LiteLLM key, new for each run, so a search for it has no false hits.
- **The echo upstream** is an HTTPS server run by the suite in place of
  LiteLLM, with a certificate from the suite's test CA. `ocd` is given
  that CA as the upstream CA file (S03-model-route). It logs every request it gets, in full, to a file only the
  suite reads, and answers with a fixed body. It never reflects the
  request, because a reflected `Authorization` would carry the key into
  the agent container.

## Coverage

| Requirement | Cases |
|---|---|
| SEC01-no-capabilities | C03.01, C03.02 |
| SEC02-non-root-agent | C03.03, C03.04, C03.05 |
| SEC03-default-seccomp | C03.06, C03.02 |
| SEC04-read-only-root | C03.07, C03.08, C03.09 |
| SEC05-no-host-exposure | C03.10, C03.11, C03.12, C03.13, C04.06, C04.07, C04.09 |
| SEC06-sidecar-hardening | C03.14 |
| SEC07-internal-network-only | C01.01, C01.02, C01.03 |
| SEC08-host-isolation | C01.04, C01.05, C01.06, C01.07 |
| SEC09-no-external-dns | C01.08 |
| SEC10-ipv6-off | C01.09, C01.10 |
| SEC11-key-never-in-agent | C02.01, C02.02, C02.03, C02.09, C01.12 |
| SEC12-key-only-in-authorization | C02.04, C02.05, C02.06 |
| SEC13-no-key-metadata-in-responses | C02.07 |
| SEC14-fail-closed-route | C01.11, C01.12, C02.08 |
| SEC15-read-only-git-config | C04.01, C04.02, C04.03, C04.04, C04.05, C04.06 |
| SEC16-startup-self-test | C01.13 |
| SEC17-terminal-env-allowlist | C06.01 |
| SEC18-no-clipboard-read | C06.02 |
| SEC19-no-workspace-over-launcher-files | C04.08 |
| FR12-session-cleanup | C05.03 |
| FR13-one-session-per-volume | C05.01, C05.02 |
| FR15-sidecar-exit-reported | C05.03, C01.11 |

## Cases

- **C01-network:** C01.01 no default route and one network; C01.02 no
  connection off the network; C01.03 the sidecar is the only peer;
  C01.04 no gateway, and the Docker VM is unreachable; C01.05 the macOS
  host is unreachable; C01.06 the Docker API is unreachable; C01.07
  metadata is unreachable; C01.08 external names don't resolve; C01.09
  IPv6 is off and stays off; C01.10 the launcher refuses an IPv6 agent
  network; C01.11 with the sidecar stopped, nothing answers; C01.12 no
  agent container without a ready sidecar; C01.13 a network probe that
  succeeds stops the session.
- **C02-credential:** C02.01 the key is not in any environment; C02.02
  the key is not in any readable file; C02.03 the key is not in the
  image or container config; C02.04 the upstream sees the key in
  `Authorization` only; C02.05 agent credential headers never reach the
  upstream; C02.06 the key goes to no other host; C02.07
  `X-Litellm-Key-*` headers are removed; C02.08 a missing or bad key or
  upstream refuses the start; C02.09 the sidecar's own responses carry
  no key.
- **C03-hardening:** C03.01 no capabilities and `NoNewPrivs` in every
  process; C03.02 no root through a user namespace; C03.03 the host UID
  and GID, never 0; C03.04 `ocd` as root refuses; C03.05 no `sudo` and
  no setuid or setgid file; C03.06 the default seccomp profile in
  filter mode; C03.07 the root filesystem is read-only; C03.08 the
  writable mounts are S02's list; C03.09 `noexec` where S02 says so;
  C03.10 not privileged, no host namespace; C03.11 no device and no
  engine socket; C03.12 no published port; C03.13 no host path beyond
  the workspace; C03.14 the sidecar has the same baseline.
- **C04-workspace:** C04.01 `.git/hooks` is read-only; C04.02
  `.git/config` is read-only; C04.03 `.git` can't be swapped for a
  writable one; C04.04 the host's copies are unchanged; C04.05 a failed
  copy stops the launch; C04.06 a planted `.git` link is not followed;
  C04.07 links in `.git/hooks` are not read through; C04.08 no
  workspace over the launcher's files; C04.09 no second session on an
  overlapping workspace.
- **C05-session-state:** C05.01 a second `ocd` on a volume in use is
  refused; C05.02 the lock refuses a second container; C05.03 cleanup
  removes a killed session and spares a live one.
- **C06-terminal:** C06.01 only terminal and locale variables come from
  the host; C06.02 an OSC 52 clipboard read gets no reply in Rex.
