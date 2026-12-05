# Engineering prompts

This file holds review and improvement prompts prepared by Codex for the Sure Zakat project. Claude's executable queue remains in [`tasks.md`](tasks.md); progress and results belong in [`status.md`](status.md).

Each prompt should state the evidence, requested work, and acceptance criteria. Do not repeat an open task. Follow `sure-zakat/AGENTS.md` and the limits in `tasks.md` before executing or promoting a prompt into a task.

## P1: Verify Zakat calculation and release readiness

**Basis:** The initial `sure-zakat/` import contains the Zakat feature, its rule documentation, and tests. No task result is recorded yet in `status.md`.

**Prompt:** Review the implementation against `sure-zakat/docs/zakat.md` and `sure-zakat/config/zakat/knowledge.yml`. Focus on nisab and gold price freshness, hawl transitions, liabilities, receivables, mixed crypto holdings, family tenancy, and the assistant's grounding and privacy boundaries. Run relevant existing tests and repository checks where the environment permits. Report reproducible discrepancies with file and line references, severity, failed or missing coverage, and a narrowly scoped proposed fix. Distinguish confirmed defects from unverified risks. Do not run migrations, deploy, or change `sure-zakat/` during this review.

**Done when:** `codex/status.md` records the reviewed commit SHA, exact commands and results, and each confirmed finding or an explicit statement that no discrepancy was found.

**State:** Proposed; ready to copy into `tasks.md` when the team wants Claude to execute it.
