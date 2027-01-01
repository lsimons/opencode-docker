# S01 - Spec-Based Development

**Purpose:** The kinds of design documents, their IDs, how they relate,
and the spec template.

This project keeps the ID kinds it needs now and adds others when there
is something to put in them (docs/strategy.md, decision 8).

Specs are written before the code, and they are authoritative: when
code and spec disagree, one of them is fixed in the same change. A spec
explains why each decision was made, and leaves out how to build it.

## Documents and IDs

| ID | Kind | Where | Index |
|---|---|---|---|
| `S<NN>-<slug>` | Spec | `docs/spec/` | S00-index |
| `FR<NN>-<slug>` | Functional requirement | `docs/requirements/` | FR00-index |
| `NFR<NN>-<slug>` | Non-functional requirement | `docs/requirements/` | NFR00-index |
| `SEC<NN>-<slug>` | Security requirement | `docs/requirements/` | SEC00-index |
| `T<NN>-<slug>` | Threat | `docs/threats/` | T00-index |
| `C<NN>-<slug>` | Conformance cases of one area | `docs/tests/` | C00-index |
| `X<NN>-<slug>` | Spike | `docs/spikes/` | X00-index |
| `R<NN>-<slug>` | Research note | `docs/research/` | R00-index |

- **Numbers** have two digits, `01` to `99`, and grow a third past that.
- **`00` is the index** of its kind. Its table (`| ID | Description |
  Status |`) lists every item of the kind.
- **Small items are definitions** in their index, one list item each:
  `- **SEC01-no-agent-egress: The agent has no route out.** …`. An item
  that outgrows a paragraph gets its own file next to the index, and its
  definition stays in the index as the summary.
- **Numbers and slugs are fixed** once merged. A withdrawn item keeps its
  number, and its entry says "withdrawn".
- **In text**, write the ID with its slug: SEC01-no-agent-egress. On
  GitHub (issues, pull requests, commits) write `#36` for issues.

## How the documents relate

- **Requirements** say what the sandbox must do (FR), how well and on
  which platforms (NFR), and which controls it keeps (SEC). Every spec
  traces back to them. Where a requirement comes from an upstream
  claude-docker requirement, the parity matrix records that mapping
  (docs/strategy.md, section 6); the requirement text itself is written
  fresh for OpenCode.
- **A spec** decides how one part works and why. Its `**Requirements:**`
  line names the requirements it covers, and its `**Tests:**` line names
  the C pages that verify it.
- **Conformance cases** (C) are black-box: each case is an attack, the
  expected denial, and a positive control that shows the probe could
  have succeeded. They run in the pytest suite
  (`packages/opencode-docker-conformance-py`).
- **Threats** (T) name the adversary, the assets, and the risks accepted
  rather than solved. Every SEC requirement holds against the adversary
  of T00-index.
- **A spike** (X) answers a yes or no question with throwaway code
  before work builds on it (`docs/agents/spikes.md`).
- **A research note** (R) reports what is out there and what it tells
  us, without deciding.

## Spec template

```markdown
# S<NN> - <Title>

**Purpose:** <one sentence>

**Requirements:** <FR/NFR/SEC IDs>
**Tests:** <C IDs>

## Design

<the decisions and why>

## Alternatives considered

<what was rejected and why>

**Status:** Draft | Active | Implemented
```

- A spec is **Implemented** only when the conformance cases its
  `**Tests:**` line names pass in CI.
- Keep a spec under about 150 lines. Split a larger one into pages
  under `docs/spec/S<NN>-<slug>/`.
- Describe behaviour, not mechanism, unless the mechanism is the
  security property (for example: the model key never enters the agent
  container).
