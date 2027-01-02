# X00 - Spikes

**Purpose:** The open questions that must be answered by a throwaway
prototype before work builds on them, in the order they are taken up.

Each spike is one GitHub issue titled `X<NN>-<slug>: <name>`. Its
throwaway code stays on a `spike/x<NN>-<slug>` branch that is kept and
never merged. The written result is `docs/spikes/X<NN>-<slug>.md`, next
to this index. The workflow is in [`docs/agents/spikes.md`](../agents/spikes.md).
These are milestone M0 of docs/strategy.md.

| ID | Description | Status |
|----|-------------|--------|
| [X01-internal-network-model-route](X01-internal-network-model-route.md) | OpenCode on an internal network with only a model route | Answered: yes, with catalog fetch off |
| [X02-rex-tty](X02-rex-tty.md) | Rex TTY through `docker compose run` | Answered: yes, with launcher-owned `detachKeys` |
| [X03-readonly-rootfs-state](X03-readonly-rootfs-state.md) | Read-only root filesystem with OpenCode state on a volume | Answered: yes, with conditions |
| [X04-isolated-gateway](X04-isolated-gateway.md) | Host isolation on Rancher Desktop | Answered: yes, with conditions |
| [X05-proxy-choice](X05-proxy-choice.md) | Squid + Caddy or iron-proxy | Answered: iron-proxy MITM 19/19, Squid + Caddy 17/19; Squid + Caddy kept, fronting accepted |

## Spikes

- **X01-internal-network-model-route: OpenCode on an internal network
  with only a model route.** Does OpenCode 2.7 start and chat when its
  only network is `--internal` and LiteLLM is reached through a Caddy
  route that adds the key? Does it need `models.dev` or npm at runtime,
  and can that be turned off or baked into the image?
- **X02-rex-tty: Rex TTY through `docker compose run`.** Do keys,
  resize and the `Ctrl+X` leader work in Rex?
- **X03-readonly-rootfs-state: Read-only root filesystem with OpenCode
  state on a volume.** Does OpenCode work with a read-only root
  filesystem plus tmpfs, and its SQLite state on a named volume, and is
  it fast enough? *Answered:* yes, with conditions
  ([X03-readonly-rootfs-state](X03-readonly-rootfs-state.md)).
- **X04-isolated-gateway: Host isolation on Rancher Desktop.** Is Docker
  28+ `gateway_mode_ipv4=isolated` available on Rancher Desktop, and is
  the host reachable from the agent container any other way?
  *Answered 2027-01-01 ([X04-isolated-gateway](X04-isolated-gateway.md)):
  yes, available and honoured. It is required: plain `--internal`
  exposes the VM at the bridge gateway. IPv6 must stay off on the agent
  endpoint, or the VM is reachable over link-local.*
- **X05-proxy-choice: Squid + Caddy or iron-proxy.** Which passes the
  draft proxy conformance cases with less configuration? Squid + Caddy
  is the baseline until this is answered.
