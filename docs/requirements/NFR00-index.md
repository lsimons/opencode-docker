# NFR00 - Non-functional requirements

**Purpose:** How well the sandbox does its job, and on which platforms.

Each requirement is a definition in this index
(S01-spec-based-development, "Documents and IDs").

| ID | Description | Status |
|----|-------------|--------|
| NFR01-apple-silicon-docker | Apple Silicon macOS with a Docker engine | Draft |
| NFR02-resource-limits | Pids and memory limits on the agent container | Draft |
| NFR03-streaming-route | Streamed model responses are not buffered | Draft |
| NFR04-startup-time | OpenCode is ready within 5 s, and the start is bounded | Draft |

- **NFR01-apple-silicon-docker: Apple Silicon macOS with a Docker
  engine.** The launcher runs on macOS on arm64 against a local Docker
  engine (Rancher Desktop is the reference). Other platforms are not
  claimed until a conformance run on them passes (docs/strategy.md,
  "Later").
- **NFR02-resource-limits: Pids and memory limits on the agent
  container.** At most 1024 processes and 4 GiB of memory, swap
  included, with the tmpfs mounts counted in it. This is hygiene, not
  a security claim (T11-resource-exhaustion; S02-hardening-baseline).
- **NFR03-streaming-route: Streamed model responses are not
  buffered.** A `text/event-stream` response passes through the sidecar
  as it arrives (S03-model-route).
- **NFR04-startup-time: OpenCode is ready within 5 s, and the start is
  bounded.** On the reference Mac, with the images present, OpenCode's
  TUI is ready within 5 s of `ocd` starting. The wait for the sidecar
  and the startup self-test each have a time limit, and the start is
  refused when one passes (S05-session-state).
