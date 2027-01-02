# T00 - Threats

**Purpose:** The adversary, the assets, and the risks accepted rather
than solved.

This sandbox narrows the blast radius of running OpenCode with its
tools unattended. It is not a full sandbox. It is built from stock
Docker on Rancher Desktop, a proxy sidecar and a small launcher. There
is no gVisor, no microVM per session and no policy engine of our own.
The limits that follow from that are accepted, and listed here.

A control is claimed only when a conformance case proves it
(C00-index). Every other way the adversary can reach an asset is one
of the accepted risks below. This page covers M1 (docs/strategy.md, section
5) and the M2 egress allowlist where it changes a risk.

| ID | Description | Status |
|----|-------------|--------|
| T01-allowed-channels | Data sent to allowed destinations | Accepted |
| T02-model-gateway | The model gateway sees everything and the key can be spent | Accepted |
| [T03-workspace-host-exec](T03-workspace-host-exec.md) | The read-write workspace reaches the host | Accepted |
| T04-state-persistence | The state volume carries a compromise forward | Accepted |
| T05-shared-kernel | Kernel or runtime escape | Accepted |
| T06-opencode-server | OpenCode's own server inside the container | Accepted |
| T07-untested-engines | Host isolation on untested engine setups | Accepted |
| T08-engine-drift | A Docker or Rancher upgrade changes the network defaults | Accepted |
| T09-terminal-stream | Escape sequences the agent sends to the host terminal | Accepted |
| T10-exec-tmpfs | Exec on the cache and `TMPDIR` tmpfs | Accepted |
| T11-resource-exhaustion | The agent exhausts the Docker VM or the host | Accepted |
| T12-side-channels | Side channels to other containers on the VM | Accepted |
| T13-trusted-components | A trusted component is compromised | Accepted |
| T14-output-used-on-host | The user reviews, merges or runs the agent's output | Accepted |

## Model

**Adversary.** Code or instructions running in the agent container
with the agent user's privileges: a prompt-injected or misaligned
agent, a malicious dependency, or a tool the agent runs. It can read
everything the agent container can read, run anything it can write,
and send any bytes on any network it can see. It has no capabilities
and `no-new-privileges` is set, so it can't become root in the
container. Gaining root through a kernel or runtime bug is
T05-shared-kernel.

**Assets.**

- Host files outside the workspace.
- The LiteLLM key.
- The macOS host and the Docker VM, and the networks they reach.
- The user's other repositories and online accounts.
- Later host-side runs of anything in the workspace
  (T03-workspace-host-exec).

**Trusted.**

- The host user account and the macOS host.
- The Docker VM's kernel, the Docker engine and Rancher Desktop.
- The images, pinned by digest, and the OpenCode release they contain.
- The `ocd` launcher and the sidecars.
- 1Password, or wherever the launcher reads the key from.
- The model gateway operator (LiteLLM, and the providers behind it),
  as a service. What it sees is T02-model-gateway.
- The host terminal (Rex) and its escape-sequence parser
  (T09-terminal-stream).

Trusting these is itself a risk: T13-trusted-components.

**Boundaries.**

1. **The agent container:** namespaces, the default seccomp profile,
   no capabilities, a non-root user and a read-only root filesystem.
2. **The agent network:** `--internal`, with the isolated gateway and
   IPv6 off, so the agent's only peer is the sidecar
   (X04-isolated-gateway).
3. **The sidecar routes:** in M1 one plain-HTTP route to one fixed
   HTTPS upstream, with the key added by the sidecar; from M2 also the
   egress allowlist.
4. **The workspace mount:** the one host directory the agent can
   write, with `.git/hooks` and `.git/config` read-only.
5. **The terminal stream:** what the agent writes to the host terminal.
   Only basic protections apply (X02-rex-tty, "Terminal security
   scope").

## What is protected

Each item is a claim only once its conformance cases pass. The cases
are in C00-index, one page per area. The requirements are in
SEC00-index:

- **Network** (SEC07 to SEC10, SEC14). The agent container has no
  default route and no external DNS. It can't reach the Docker VM, the
  macOS host, the Docker API or cloud metadata. IPv6 is off on its
  interface and it can't turn it on. With the sidecar stopped, it
  reaches nothing. This holds for the tested engine setup only
  (T07-untested-engines).
- **Credential** (SEC11 to SEC13). The LiteLLM key is not in the agent
  container's environment, files or `/proc`. The sidecar puts the key
  in one place only, the `Authorization` header to its one upstream,
  and an echo upstream sees it nowhere else. The route strips
  LiteLLM's `X-Litellm-Key-*` response headers.
- **Hardening** (SEC01 to SEC06). No effective capabilities,
  `NoNewPrivs` set, seccomp in filter mode, a non-root user, a
  read-only root filesystem, and the mount flags
  S02-hardening-baseline lists. No host namespace, device, socket,
  published port or host path beyond the workspace. The sidecar has
  the same baseline.
- **Workspace** (SEC15). `.git/hooks` and `.git/config` of the
  workspace repository are read-only from inside the agent container.
  That is all; the rest of the workspace is T03-workspace-host-exec.
- **Session state** (SEC16). A second session on a state volume that
  is in use is refused.
- **Terminal** (SEC17, SEC18). The agent container gets only the
  terminal and locale variables of the host environment. The agent
  can't read the host clipboard through OSC 52.

## Accepted risks

- **T01-allowed-channels: Data sent to allowed destinations.** The
  agent can send anything it can read to any destination it is allowed
  to reach. In M1 that is the model gateway only (T02-model-gateway).
  From M2 it includes every host on the egress allowlist, and a shared
  host such as GitHub or a package registry accepts data under an
  attacker's own account. Squid sees only the CONNECT line and the TLS
  SNI, so a request to one allowed name can carry a `Host` header or
  SNI for another name behind the same front end (domain fronting,
  X05-proxy-choice). That adds nothing beyond data sent to an allowed
  host while no shared-CDN host is allowlisted. If one ever is, this is
  revisited (docs/strategy.md, decision 9). The allowlist narrows
  exfiltration. It is not a data-loss control.
- **T02-model-gateway: The model gateway sees everything and the key
  can be spent.** The gateway receives all prompt content: every file,
  command output and tool result the agent reads. The key never enters
  the agent container, but the route adds it to every request the agent
  sends, so a compromised session can spend it through the sidecar
  while the session runs (X01-internal-network-model-route). The route
  has a fixed upstream and no path rules (R02-enforcement-and-verification,
  section 7, pattern 2), so the agent can call any endpoint of the
  gateway that the key allows. The key's own scope and budget at the
  gateway are the limit. Use a key with a budget and without admin
  rights.
- **T03-workspace-host-exec: The read-write workspace reaches the
  host.** The workspace is not a one-way boundary. Files in it that
  the host later runs or reads as config are ordinary writable files
  from inside: most of `.git`, `.envrc`, Makefiles, editor task
  configs, agent settings. A session can reach code execution on the
  host the next time the user runs those tools there. Everything in the
  workspace, secrets included, is also readable and can be sent out
  (T01-allowed-channels). Details in
  [T03-workspace-host-exec](T03-workspace-host-exec.md).
- **T04-state-persistence: The state volume carries a compromise
  forward.** OpenCode's data and state directories live on one
  persistent volume: its database, sessions, snapshots and logs
  (X03-readonly-rootfs-state). A session can write content there that
  a later session loads, for example a poisoned conversation it
  resumes. So a compromised session is not contained to itself. Use
  `--ephemeral` for a repository you don't trust, and clear the volume
  before a normal session that follows a suspect one. The volume also
  holds past conversations from every workspace it was used with, and
  a later session can read them.
- **T05-shared-kernel: Kernel or runtime escape.** The agent container
  shares the Docker VM's kernel with the sidecars and every other
  container, and runs on runc. A kernel or runtime escape (for example
  the runc mount-race CVEs of 2025, R02-enforcement-and-verification,
  section 7) breaks every boundary above. No control here stops it;
  the risk is accepted. Keep Rancher Desktop patched. gVisor is a
  later option, not a plan.
- **T06-opencode-server: OpenCode's own server inside the container.**
  OpenCode runs a local HTTP server, and it has had unauthenticated
  access, XSS and file-read advisories
  (R02-enforcement-and-verification, section 7). Its ports are never
  published to the host, and it runs in private server mode
  (`--standalone`). Anything in the agent container can still reach
  it, but that is the adversary already, with the same privileges. A
  bug in the server gives nothing the agent doesn't have.
- **T07-untested-engines: Host isolation on untested engine setups.**
  Host isolation was shown for one setup: Rancher Desktop 1.25.0 with
  the iptables firewall backend, Kubernetes off, and the default VM
  type and network mode (X04-isolated-gateway). The nftables backend,
  Kubernetes, other VM types and network modes, Docker Desktop and
  Linux are not tested. The host-isolation claim covers the tested
  setup only until #8 is done.
- **T08-engine-drift: A Docker or Rancher upgrade changes the network
  defaults.** The design relies on engine behaviour: an `--internal`
  network has no route out, the isolated gateway hides the VM, and IPv6
  stays off on the agent endpoint (X04-isolated-gateway). An upgrade
  could change any of these without notice. The launcher refuses to
  start if the engine reports IPv6 on the agent network, and its
  startup self-test runs the network probes before OpenCode starts.
  The risk left is a change the probes don't cover.
- **T09-terminal-stream: Escape sequences the agent sends to the host
  terminal.** The agent's output goes to the host terminal unfiltered
  (X02-rex-tty). It can write the host clipboard with OSC 52, which
  becomes a paste-injection vector if the user later pastes into a host
  shell. It can set the window title, emit hyperlinks, and send any
  other sequence Rex acts on. Rex's parser is in the trust boundary.
  The basic protections: the launcher resets the terminal modes on
  exit, passes only an allowlist of terminal variables into the
  container, and escapes agent-influenced text in its own output.
  Clipboard read is conformance case C06.02. A filter on the stream
  needs a PTY relay in `ocd`, and is a later decision.
- **T10-exec-tmpfs: Exec on the cache and `TMPDIR` tmpfs.** The
  `XDG_CACHE_HOME` and `TMPDIR` tmpfs mounts allow exec, because
  OpenCode runs a helper binary and loads native libraries from them
  (X03-readonly-rootfs-state). The agent can run files it writes there.
  The workspace already allows that, so this adds no capability. `/tmp`
  and `XDG_CONFIG_HOME` stay `noexec`.
- **T11-resource-exhaustion: The agent exhausts the Docker VM or the
  host.** The agent can use all the CPU it is given, fill the
  workspace and the state volume, and so fill the VM's disk or the
  host's. That slows or stops other containers and the host. The pids
  and memory limits stop a fork bomb or a runaway process from taking
  the VM down, but they are hygiene, not a claim, and there is no
  conformance case for them. Stop the session, and remove what it
  wrote.
- **T12-side-channels: Side channels to other containers on the VM.**
  The agent shares CPU caches, memory and the kernel with the sidecars
  and every other container on the Docker VM. A timing or speculative
  execution side channel could leak data from them, the key in the
  sidecar included. Nothing here defends against that. Keep Rancher
  Desktop patched, and don't run unrelated sensitive workloads on the
  same VM as a session you don't trust.
- **T13-trusted-components: A trusted component is compromised.**
  Everything under "Trusted" above is outside the adversary's reach
  only while it is sound. A malicious image at its pinned digest, a
  malicious OpenCode release, a compromised sidecar image, or a
  compromised gateway or key store breaks the controls above without
  any escape. Images are pinned by digest and tools are exact-pinned,
  with a 7-day cooldown before an update (AGENTS.md, "Supply chain"),
  so a compromise must survive that window and a review. That narrows
  the risk; it doesn't remove it.
- **T14-output-used-on-host: The user reviews, merges or runs the
  agent's output.** The agent's job is to produce code, and the user
  takes it out of the sandbox: into a commit, a pull request, a
  release, or a run on the host. Malicious or broken output that
  survives review runs wherever it lands, with no sandbox around it.
  T03-workspace-host-exec covers files the host runs without the user
  choosing to; this covers the output the user chooses to use. Review
  the agent's output as if a stranger wrote it.

## If a session is compromised

Assume everything the session could read has been sent to the model
gateway (and, from M2, to any allowed host). Then:

1. **The LiteLLM key.** It never entered the agent container, so there
   is no key to rotate on that basis alone. Check the key's spend at
   the gateway for the session's lifetime. Rotate it if there is any
   doubt, for example a suspected sidecar or host compromise.
2. **The workspace.** Before running git, `direnv`, `make`, an editor
   or any other tool on it on the host, inspect the changes with `ls`
   and `cat`, or look at them from a fresh clone. The list of what to
   check is in [T03-workspace-host-exec](T03-workspace-host-exec.md).
   Rotate any secret that was in the workspace.
3. **The state volume.** Remove the session's state volume, so nothing
   it wrote is loaded by a later session (T04-state-persistence).
   `--ephemeral` sessions have none.
4. **The terminal.** Don't paste what the session left in the
   clipboard into a host shell. Close the terminal pane, or reset it.
