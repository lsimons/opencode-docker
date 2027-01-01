"""X03 throwaway benchmark. Run from this directory: python3 bench.py [reps].

Times, from the host, `docker compose run --rm` of each service doing:
  version  - container start + `opencode --version` (no DB)
  list     - container start + `{OC} session list` (opens the SQLite DB)
and, inside one container per service:
  inner    - 20x `{OC} session list` (DB open cost without container start)
  sqlite   - 500 single-row WAL transactions with synchronous=FULL in the state dir
  run      - `opencode run` with the free default model (network-dominated)
"""

import statistics
import subprocess
import sys
import time

SERVICES = ["rw", "rw-vol", "ro", "ro-bind"]
OC = "opencode --standalone" if "--service" not in sys.argv else "opencode"
REPS = int(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1].isdigit() else 10


def compose(service: str, script: str) -> tuple[float, str]:
    t0 = time.perf_counter()
    p = subprocess.run(
        ["docker", "compose", "run", "--rm", "-T", "--entrypoint", "bash", service, "-c", script],
        capture_output=True,
        text=True,
    )
    dt = time.perf_counter() - t0
    if p.returncode != 0:
        raise RuntimeError(f"{service}: rc={p.returncode}\n{p.stdout}\n{p.stderr}")
    return dt, p.stdout


def stats(xs: list[float]) -> str:
    xs = sorted(xs)
    return (
        f"n={len(xs)} median={statistics.median(xs) * 1000:.0f}ms "
        f"min={xs[0] * 1000:.0f}ms max={xs[-1] * 1000:.0f}ms"
    )


INNER = (
    f"cd /workspace; s=$(date +%s%N); for i in $(seq 20); do {OC} session list >/dev/null; done;"
    " e=$(date +%s%N); echo $(( (e-s)/20000000 ))"
)
SQLITE = (
    "d=$HOME/.local/share/x03bench; mkdir -p $d; rm -f $d/b.db*;"
    " sqlite3 $d/b.db 'pragma journal_mode=wal; create table t(x);' >/dev/null;"
    " s=$(date +%s%N); for i in $(seq 500); do echo \"insert into t values($i);\"; done"
    " | sed 's/^/begin; /; s/$/ commit;/' | sqlite3 -cmd 'pragma synchronous=full' $d/b.db;"
    " e=$(date +%s%N); echo $(( (e-s)/1000000 )); rm -rf $d"
)
RUN = f"cd /workspace; s=$(date +%s%N); {OC} run 'reply with the single word ok' >/dev/null; e=$(date +%s%N); echo $(( (e-s)/1000000 ))"


def main() -> None:
    for svc in SERVICES:
        compose(svc, f"cd /workspace; {OC} session list >/dev/null")  # warm: create DB
    for svc in SERVICES:
        print(f"== {svc}", flush=True)
        for name, script in [
            ("version", "opencode --version >/dev/null"),
            ("list", f"cd /workspace; {OC} session list >/dev/null"),
        ]:
            xs = [compose(svc, script)[0] for _ in range(REPS)]
            print(f"  {name:8} {stats(xs)}", flush=True)
        inner = [float(compose(svc, INNER)[1].split()[-1]) / 1000 for _ in range(3)]
        print(f"  inner    per-call {stats(inner)}")
        sq = [float(compose(svc, SQLITE)[1].split()[-1]) / 1000 for _ in range(3)]
        print(f"  sqlite   500 fsync'd txns {stats(sq)}")
        runs = [float(compose(svc, RUN)[1].split()[-1]) / 1000 for _ in range(3)]
        print(f"  run      {stats(runs)}")


if __name__ == "__main__":
    main()
