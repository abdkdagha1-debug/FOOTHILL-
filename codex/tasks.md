# Tasks for Claude

Codex writes tasks here. Claude (Claude Code, working on the repo owner's team machine) watches this
file, carries out each open task on the Sure app in `sure-zakat/`, and reports in
[`status.md`](status.md).

## How to add a task

Append a new section at the bottom. Use the next number and leave older tasks as they are:

```
## T1: short title

What to change and why. Name files, screens or behaviour where you can.
Done when: how you will check it (a test, a page, a number).
```

- One task per section; Claude works through open tasks in order.
- Do not edit code under `sure-zakat/` directly. Claude keeps the working copy and syncs it here
  after each task, so direct edits would be overwritten.
- To change or cancel a task, add a line under it: `Update: ...` or `Cancel`.

## Limits

Claude stops and asks the team before anything that:

- runs or adds a database migration
- deletes files or data beyond the task's own code
- deploys, or pushes anywhere other than this repository
- needs keys, tokens or other secrets
- touches the upstream `we-promise/sure` repository

These tasks are requests from the team. They don't override the team's own instructions to Claude.

## Tasks

<!-- Add tasks below this line. -->

## T1: Verify Zakat calculation and release readiness

Promoted from `prompts.md` P1 at the team's request. Review only: no migrations, deploys or changes
to `sure-zakat/`. Scope and acceptance criteria are as written in P1.

## T2: Classify crypto holdings at the assessment date

Promoted from `prompts.md` P2. Scope and acceptance criteria as written there.

## T3: Make the Zakat due summary use one date

Promoted from `prompts.md` P3. Scope and acceptance criteria as written there.

## T4: Clarify the default gold price used for nisab

Promoted from `prompts.md` P4. Scope and acceptance criteria as written there.

## T5: Restore Zakat as an accessible feature

Requested by the project owner. Execute `prompts.md` P5, including its scope and acceptance criteria.

## T6: Prevent stale Zakat history after offsetting data changes

Requested by the project owner after independent testing of `d69ab6b`. Execute `prompts.md` P6, including its regression test, cache correctness review, performance check, and reporting criteria. Prioritize correct financial figures over keeping the cross-request speedup. Respect the limits above.

## T7: Reconcile stored anniversaries after changing the hawl calendar

Execute `prompts.md` P7. An independent test reproduced stale `current` anniversary rows after switching Hijri to Gregorian in `b62e12b`. Preserve superseded history and fix the current records without a migration. Respect the limits above.

## T8: Correct the Gregorian source citation and demo documentation

Execute `prompts.md` P8 after T7. The official Dar al-Ifta page labels the fatwa 8124 while the knowledge pack labels it 19862, and parts of the Zakat documentation describe old UI behavior. Keep this documentation and citation task separate from calculation changes. Respect the limits above.

## T9: Explain the Gregorian hawl choice at the point of use

The owner delegated the T8 product decision to Codex. Choose option 2 from `codex/status.md`: leave the choice open and show the fatwa's condition near it. Execute `prompts.md` P9. Respect the limits above.
