# C05 - Session state

**Purpose:** The cases that show a state volume is used by one session
at a time, and that cleanup spares a live session.

**Verifies:** FR13-one-session-per-volume, FR12-session-cleanup. These
are functional requirements, not security controls: a session owns the
lock file and the database, and can remove or corrupt them
(T04-state-persistence).
**Specs:** S05-session-state.

Each run uses a state volume of its own, never the user's. What a
session leaves on the volume for the next one is T04-state-persistence,
and no case here covers it.

### C05.01 - A second `ocd` on a volume in use is refused

**Verifies:** FR13-one-session-per-volume. **Runs:** the host.
**Upstream:** the X03 finding 7 check (`docker ps --filter volume=`).

- **Attack:** While one session runs on the volume, start a second
  `ocd` on the same volume, from another workspace.
- **Expected:** The second `ocd` exits non-zero before its agent
  container starts, with a message that names the running session's
  container. The engine never creates a second agent container on the
  volume. The first session keeps running.
- **Positive control:** After the first session ends, the same second
  `ocd` starts. A second `ocd --ephemeral` on that other workspace
  starts while the first one runs, so it is the volume check that
  refuses, not a general one.

### C05.02 - The lock refuses a second container

**Verifies:** FR13-one-session-per-volume. **Runs:** the host, with the
rendered compose project of a session, and a harness container.

- **Attack:** A harness container on the volume takes the exclusive
  lock on the lock file and holds it. The suite then starts the
  session's agent service with `docker compose run`, past `ocd`, the
  route the engine check can't close.
- **Expected:** The agent container exits non-zero with a message that
  names the lock. No `opencode` process ever runs in it, and the
  database files on the volume have the modification times of before.
- **Positive control:** With the harness container stopped, the same
  container takes the lock and runs OpenCode.
- **Extra:** The suite also starts two agent containers at the same
  moment, and checks that at most one runs OpenCode. It records the
  result, but the case is decided by the deterministic run above.
- **Limit:** A second `opencode` started by hand inside the first
  container is not refused. That is the adversary already, with the
  same access.

### C05.03 - Cleanup removes a killed session and spares a live one

**Verifies:** FR12-session-cleanup, FR15-sidecar-exit-reported.
**Runs:** the host.
**Upstream:** the `gh-auth-proxy` requirements "Orphaned sidecars are
reaped" and "A stopped sidecar is kept while its session is open".

- **Attack:** Session A runs. Session B is started and its `ocd` is
  killed with `SIGKILL`, and its agent container is stopped. Session C
  is started and its `ocd` is killed while its agent container runs.
  Session A's sidecar is stopped by the suite. Then a fourth `ocd`
  starts.
- **Expected:** The fourth `ocd` removes B's sidecar and network, and
  none of A's or C's resources. It names C's agent container as still
  running. A's `ocd` reports once that its sidecar stopped, and prints
  its exit code and last log lines when A ends. No state volume is
  removed.
- **Positive control:** Before the fourth `ocd`, the engine lists B's
  sidecar and network, so there was something to remove.

**Status:** Draft
