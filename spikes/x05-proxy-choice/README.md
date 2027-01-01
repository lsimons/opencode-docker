# X05-proxy-choice spike (throwaway)

Question: which passes the draft proxy cases with less configuration,
Squid + Caddy or iron-proxy? Result write-up: `docs/spikes/X05-proxy-choice.md`
on main.

Layout:

- `compose.base.yml`: agent (on `--internal` only), echo upstream, CoreDNS.
  The echo container is multi-homed on 198.51.100.10 (public stand-in),
  10.205.7.10, 169.254.169.254 and 64:ff9b::acd:70a, so every address the
  proxy must refuse is really reachable from the proxy (`probe/control.py`).
- `dns/`: the `x05.test` zone. Allowlisted-looking names resolve to private,
  metadata, NAT64, v4-mapped and loopback addresses. Everything else REFUSED,
  so nothing reaches the real internet.
- `squidcaddy/`: Squid (CONNECT + SNI allowlist, no MITM) and Caddy (fixed
  credential route, plain HTTP in, HTTPS out). Project `x05-squidcaddy`.
- `iron/`: iron-proxy 0.69.0 in MITM mode with the tunnel listener. Project
  `x05-iron`. `iron-proxy-sni-only.yaml` is the no-CA variant.
- `probe/probe.py`: the same probe for both (cases P01-P15). `leakcheck.py`
  is P16, the echo log check in `run.sh` is P17.
- `failclosed/` + `failclosed.sh`: empty and broken policies.
- `results/`: raw output. The dummy key is replaced by `<DUMMY_KEY>`.

Run: `./run.sh squidcaddy`, `./run.sh iron`,
`VARIANT=-sni-only IRON_CONF=./iron/iron-proxy-sni-only.yaml AGENT_CA=/certs/upstream-ca.crt ./run.sh iron`,
`./failclosed.sh`. `python3 summarize.py results/<file>.jsonl`.
