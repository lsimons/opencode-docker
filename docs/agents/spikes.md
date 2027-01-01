# Spikes

How a spike is filed, built, and written up. Spikes are the open
questions in X00-index (`docs/spikes/X00-index.md`).

- **One issue per spike**, titled `X<NN>-<slug>: <name>` as X00-index
  defines it, labelled `spike`. The body quotes the question, states the
  yes/no answer it needs, what the spike measures, and which work
  depends on it.
- **IDs are stable.** A new open question gets the next free `X` number
  in X00-index before anyone files it. Spikes are never renumbered.
- **Dependent work is blocked on the spike** (a GitHub "blocked by"
  relationship). Do not build on an unanswered spike.
- **Branch and code.** A spike runs on branch `spike/x<NN>-<slug>`, with
  its throwaway code under `spikes/x<NN>-<slug>/` on that branch. That
  code is not held to the project gates and is never merged to `main`
  unchanged. A later issue may port it; the port meets the gates and
  gets tests and review like any other code. The branch is kept as the
  record.
- **No secrets on the branch.** A spike that needs the LiteLLM key reads
  it from 1Password at run time, as the launcher will. Logs committed
  to the branch are checked for keys first.
- **Tag.** The spike commit the result links to gets an annotated tag
  `spike-x<NN>-<slug>`, pushed after the result merges. Tags are never
  moved.
- **Result.** A short pull request adds `docs/spikes/X<NN>-<slug>.md`:
  the question, the answer (yes / no / yes-with-conditions), the
  measurements with the Docker, Rancher Desktop and OpenCode versions
  used, what it means for the strategy and specs, and a permalink to
  the spike commit. It updates the X00-index status, changes any spec or
  strategy text the answer affects, and says `Closes #<spike issue>`.
- **Fail closed.** When a result leaves a decision open, the design
  keeps the stricter behaviour until the maintainer decides.
- **A spike only when** the answer could change a requirement or the
  design. A measurement that confirms the design becomes a conformance
  case (`C*`), not a spike.
