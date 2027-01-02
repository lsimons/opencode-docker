# Issue tracker: GitHub

Issues for this project are GitHub issues in
[lsimons/opencode-docker](https://github.com/lsimons/opencode-docker/issues),
the same repository as the source code.

Use the `gh` CLI for all operations. `gh issue --help` lists them.

```bash
gh issue list --label needs-triage
gh issue view <number>
gh issue create --title "..." --body "..." --label bug --label needs-triage
gh issue edit <number> --add-label ready-for-agent --remove-label needs-triage
```

## Issue forms

`.github/ISSUE_TEMPLATE/` holds three forms for the web UI: bug report,
feature request, and spike. Each applies its type label and
`needs-triage`. `gh issue create` does not use the forms, so apply the
same labels by hand. Documentation and chore issues have no form; open
them blank.

A spike issue is titled `X<NN>-<slug>: <name>` and tracks one open
question from X00-index (`docs/spikes/X00-index.md`). Give a new
question its `X*` number in X00-index rather than only in the issue.

## Labels

The labels are recorded in `.github/labels.yml`, which is the source of
truth. Apply it to GitHub with `mise run gh:labels` (creates or updates,
never deletes). A retired label is removed from the file and then
deleted with `gh label delete <name>`.

| Kind     | Labels                                                                           |
| -------- | -------------------------------------------------------------------------------- |
| Type     | `bug`, `enhancement`, `spike`, `documentation`, `chore` (one per issue)          |
| Priority | `priority: critical`, `priority: high`, `priority: medium`, `priority: low`      |
| Status   | `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human` (at most one) |
| Other    | `security`, `parity`, `wontfix`                                                  |

- `needs-triage`: a maintainer needs to triage the issue. New issues
  start here.
- `needs-info`: waiting on the reporter for more information.
- `ready-for-agent`: fully specified; an autonomous agent can do it
  without asking questions.
- `ready-for-human`: needs a human, for example a decision, access, or
  a real Rex session on the maintainer's Mac.
- `security`: an open security defect, or a conformance case that fails.
  While one is open, no new milestone starts.
- `parity`: closes a gap against an upstream claude-docker requirement;
  the body names the upstream requirement and the parity matrix entry.

## Milestones

GitHub milestones mirror docs/strategy.md §5: `M0 — Spikes` (closed)
through `M6 — Switch-over` (V1), plus `Later (post-V1)` for the
strategy's "Later (not scheduled)" list.

- Put every issue in the milestone whose strategy section covers it.
  If none does, ask the maintainer rather than guessing.
- Unscheduled work that passes the bar below goes in `Later (post-V1)`.
- A milestone that is added, renamed or dropped in the strategy is
  changed on GitHub in the same change. `gh issue edit --milestone`
  only finds open milestones by name; use
  `gh api -X PATCH repos/lsimons/opencode-docker/issues/<n> -F milestone=<number>`
  for a closed one.

## A bar for follow-ups

A review finding becomes an issue only if it is a defect in code that
exists, or a missing conformance case for a claim already made
(docs/strategy.md, section 6). Ideas for later go in the strategy's
"Later" list, not in the tracker.
