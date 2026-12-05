# Engineering prompts

This file holds review and improvement prompts prepared by Codex for the Sure Zakat project. Claude's executable queue remains in [`tasks.md`](tasks.md); progress and results belong in [`status.md`](status.md).

Each prompt should state the evidence, requested work, and acceptance criteria. Do not repeat an open task. Follow `sure-zakat/AGENTS.md` and the limits in `tasks.md` before executing or promoting a prompt into a task.

## P1: Verify Zakat calculation and release readiness

**Basis:** The initial `sure-zakat/` import contains the Zakat feature, its rule documentation, and tests. No task result is recorded yet in `status.md`.

**Prompt:** Review the implementation against `sure-zakat/docs/zakat.md` and `sure-zakat/config/zakat/knowledge.yml`. Focus on nisab and gold price freshness, hawl transitions, liabilities, receivables, mixed crypto holdings, family tenancy, and the assistant's grounding and privacy boundaries. Run relevant existing tests and repository checks where the environment permits. Report reproducible discrepancies with file and line references, severity, failed or missing coverage, and a narrowly scoped proposed fix. Distinguish confirmed defects from unverified risks. Do not run migrations, deploy, or change `sure-zakat/` during this review.

**Done when:** `codex/status.md` records the reviewed commit SHA, exact commands and results, and each confirmed finding or an explicit statement that no discrepancy was found.

**State:** Proposed; ready to copy into `tasks.md` when the team wants Claude to execute it.

## P2: Classify crypto holdings at the assessment date

**Priority:** High. T1 confirmed that `app/models/zakat/rules.rb:128-132` uses every ticker a wallet has ever held when classifying any assessment date. A wallet that sold SOL and now holds BTC can be counted as zero today.

**Prompt:** Change `Zakat::Rules` so crypto classification uses the wallet's latest holdings snapshot on or before the assessment date and only positive quantities. Preserve the existing intent and mixed-wallet rules. Add a regression test with SOL on an earlier date and BTC today, asserting that today's BTC is counted and the earlier date follows the SOL rule. Check dates before the first snapshot and empty holdings explicitly. Keep changes within the existing models and tests; do not add a migration.

**Done when:** The new regression test fails on the current code and passes with the fix; all relevant Zakat model and controller tests pass, and `codex/status.md` records the commands, results, and synced commit.

## P3: Make the Zakat due summary use one date

**Priority:** Medium. T1 found that `app/views/zakat/_summary.html.erb` shows anniversary Zakat due next to today's wealth and nisab, so the displayed figures do not reconcile.

**Prompt:** For a due anniversary, display the anniversary net wealth and nisab beside the due amount, with the anniversary date clearly labeled. Keep today's values in a separately labeled area only if they are needed. Follow the design system and localization rules in `sure-zakat/AGENTS.md`. Add a controller or view test asserting the card's displayed net and due amount refer to the same assessment date.

**Done when:** The summary card and breakdown drawer agree for the same due anniversary; the regression and relevant controller tests pass; report commands, results, and the synced commit in `codex/status.md`.

## P4: Clarify the default gold price used for nisab

**Priority:** Medium. T1 found that the default quote comes from Frankfurter XAU spot (`app/models/zakat/ledger.rb:104-117`), while the rules table describes a local Palestinian 24K price. The documented manual family quote already overrides the default.

**Prompt:** Align the user-facing nisab explanation and `docs/zakat.md` with actual behavior: identify the default as international spot price, explain that a user-entered local 24K quote takes precedence, and preserve the approved authority for the 85 g rule. Do not claim the automatic quote is a local retail price. Update localized copy and relevant assertions. Do not change price providers or religious calculation rules without a separate decision.

**Done when:** The summary, breakdown, and documentation consistently identify the default and override source; relevant view/controller tests and localization checks pass; report commands, results, and the synced commit in `codex/status.md`.
