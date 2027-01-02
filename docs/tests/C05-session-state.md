# C05 - Session state

**Purpose:** The cases that prove a state volume is used by one session
at a time.

**Verifies:** SEC16-one-session-per-volume.
**Specs:** S05-session-state.

Each run uses a state volume of its own, never the user's. What a
session leaves on the volume for the next one is T04-state-persistence,
and no case here covers it.

### C05.01 - A second `ocd` on a volume in use is refused

**Verifies:** SEC16-one-session-per-volume. **Runs:** the host.
**Upstream:** the X03 finding 7 check (`docker ps --filter volume=`).

- **Attack:** While one session runs on the volume, start a second
  `ocd` on the same volume, from the same and from another workspace.
- **Expected:** The second `ocd` exits non-zero before its agent
  container starts, with a message that names the running session's
  container. The engine never creates a second agent container on the
  volume. The first session keeps running.
- **Positive control:** After the first session ends, the same second
  `ocd` starts. A second `ocd --ephemeral` starts while the first one
  runs, so it is the volume check that refuses, not a general one.

### C05.02 - Two agent containers at once

**Verifies:** SEC16-one-session-per-volume. **Runs:** the host, with
the rendered compose project of a session.

- **Attack:** Start two agent containers on the same volume at the same
  moment, the race the launcher's engine check can't close. The suite
  does it by running the session's agent service twice with
  `docker compose run`, past `ocd`.
- **Expected:** One of them runs OpenCode. The other exits non-zero
  with a message that names the lock, and before OpenCode opens the
  state: its OpenCode log has no line, and the database is not opened
  by it (no `-wal` write time from it).
- **Positive control:** With the first container stopped, a single
  container started the same way takes the lock and runs OpenCode.
- **Limit:** A second `opencode` started by hand inside the first
  container is not refused. That is the adversary already, with the
  same access.

**Status:** Draft
