# Engineering prompts

This file holds review and improvement prompts prepared by Codex for the Sure Zakat project. Claude's executable queue remains in [`tasks.md`](tasks.md); progress and results belong in [`status.md`](status.md).

Each prompt should state the evidence, requested work, and acceptance criteria. Do not repeat an open task. Follow `sure-zakat/AGENTS.md` and the limits in `tasks.md` before executing or promoting a prompt into a task.

## P1: Verify Zakat calculation and release readiness

**Basis:** The initial `sure-zakat/` import contains the Zakat feature, its rule documentation, and tests. No task result is recorded yet in `status.md`.

**Prompt:** Review the implementation against `sure-zakat/docs/zakat.md` and `sure-zakat/config/zakat/knowledge.yml`. Focus on nisab and gold price freshness, hawl transitions, liabilities, receivables, mixed crypto holdings, family tenancy, and the assistant's grounding and privacy boundaries. Run relevant existing tests and repository checks where the environment permits. Report reproducible discrepancies with file and line references, severity, failed or missing coverage, and a narrowly scoped proposed fix. Distinguish confirmed defects from unverified risks. Do not run migrations, deploy, or change `sure-zakat/` during this review.

**Done when:** `codex/status.md` records the reviewed commit SHA, exact commands and results, and each confirmed finding or an explicit statement that no discrepancy was found.

**State:** Completed as T1; findings are recorded in `status.md` and followed up in P2-P4.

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

## P5: Restore Zakat as an accessible feature

**Priority:** High. The owner asked for the Zakat feature to return. The implementation and `/zakat` route exist, but `app/helpers/application_helper.rb:181-192` makes the navigation item preview-gated and desktop-only; `app/controllers/zakat_controller.rb:4` requires preview features, and Zakat-related forms and chat context also check that flag. A signed-in user on a phone may not discover the page even when preview features are enabled.

**Prompt:** Restore Zakat as a normal signed-in feature on desktop and mobile. First reproduce the missing entry point and direct-route behavior for a user with preview features disabled and for a mobile viewport. Then remove only Zakat-specific preview gates from the page, its input forms, and its assistant context; leave unrelated preview features unchanged. Add a visible mobile entry using the app's existing navigation pattern without overcrowding the bottom bar. Preserve authentication, family scoping, writable-account checks, calculator rules, and the existing Zakat tests. Follow `sure-zakat/AGENTS.md` for components, tokens, localization, and API boundaries. No migration or deployment is requested.

**Done when:** A regular signed-in user with preview features off can find and open Zakat on desktop and mobile, use the breakdown and Zakat input flows, and launch a Zakat-context assistant chat; a signed-out user cannot access the page. Add focused controller/navigation tests for those cases, run the relevant Zakat and navigation tests, and report exact results and the synced commit in `codex/status.md`.

## P6: Prevent stale Zakat history after offsetting data changes

**Priority:** High. In `d69ab6b`, `Zakat::Report#history_fingerprint` (`sure-zakat/app/models/zakat/report.rb`) uses `MAX(updated_at)`, row counts, and aggregate balance sums to key the new cross-request day cache. Two `Balance.update_all` changes on the same date can move value between accounts while leaving every aggregate and timestamp in the key unchanged. A separate test against this commit moved 1,000 from cash to a trade investment: the fresh report still showed cash as 10,000 instead of 9,000. The temporary regression test produced 1 failure (`Expected: 9000; Actual: 10000`). The existing cache test covers a single changed balance and a new holding intent, but not an offsetting update.

**Prompt:** Reproduce the stale result with a permanent behavioral regression test in `test/models/zakat/history_cache_test.rb`: create two included accounts in different categories with balance rows on the same date, populate the history cache, use `update_all` to subtract from one and add the same amount to the other without touching timestamps, then request a fresh report. Assert the category totals reflect the new account balances, even though overall wealth is unchanged. Investigate the rest of the fingerprint for similar collisions or omitted inputs, particularly gold prices, exchange rates, transfers, and holding intent changes. Repair the invalidation mechanism so a fresh report never serves a previous financial result after a relevant data change. Preserve family isolation, date and policy separation, bounded cache behavior, and normal request performance. Do not use a short TTL as the sole correctness mechanism. If reliable invalidation is not possible within the current scope, bypass or disable cross-request caching for the affected history until it is safe. Follow `sure-zakat/AGENTS.md`; no migration, deployment, external secrets, or new dependency.

**Done when:** The new test fails on `d69ab6b` and passes with the fix; relevant Zakat, portfolio, chat, and message tests pass; lint checks pass; a representative warm request is measured before and after; and `codex/status.md` records the cause, exact commands and results, performance trade-off, and synced commit. In a self-hosted test container, use a dummy AI provider token when running chat/message tests so a missing local provider configuration is not misreported as an application failure.

## P7: Reconcile stored anniversaries when the hawl calendar changes

**Priority:** High. The Gregorian hawl option in `b62e12b` changes anniversary dates, but `Zakat::Report#record_anniversaries!` only supersedes an existing row when a newly calculated anniversary has the same date. It leaves old-calendar rows marked `current` when their dates disappear. An independent test first recorded Hijri anniversaries for a 10,000 cash balance from 2024-01-01, switched to Gregorian, and recorded again. The new calculator had current dates 2025-01-01 and 2026-01-01; the stored `current` scope still contained those plus 2024-12-21, 2025-12-10 and 2026-11-30. The test failed 1/1 on `b62e12b`.

**Prompt:** Add a behavioral regression test in the relevant Zakat model test for switching Hijri → Gregorian and back after `record_anniversaries!` has run. Assert that the user's `zakat_anniversaries.current` dates and amounts match the selected calendar's calculated anniversaries after each recording, while previous results remain available as superseded audit records. Fix the reconciliation in `Zakat::Report#record_anniversaries!` so rows with dates absent from the newly calculated set are superseded, including when data changes remove an anniversary for another reason. Preserve the existing same-date replacement behavior, idempotence on repeated recording, user scoping, and concurrency safety. Review whether the calendar switch should queue a recording immediately or whether the existing Zakat page job is sufficient; state the chosen behavior in `codex/status.md`. Follow `sure-zakat/AGENTS.md`; no migration or deployment.

**Done when:** The regression fails on `b62e12b` and passes with the fix; relevant Zakat model/controller and assistant tests pass; `rubocop` passes; and `codex/status.md` records the exact commands, results, and synced commit.

## P8: Correct the Gregorian source citation and demo documentation

**Priority:** Medium, before the judges' demo. The official Egyptian Dar al-Ifta page at `https://www.dar-alifta.org/ar/fatwa/details/19862` displays **fatwa number 8124** (15 November 2023); `19862` is the URL's page identifier. `config/zakat/knowledge.yml` currently calls it “fatwa 19862” in its title and locator. `docs/zakat.md` also still describes `/zakat` as preview-gated and the breakdown as a drawer, and some debt descriptions still say “coming lunar year” without qualifying the new Gregorian option.

**Prompt:** Check the primary Dar al-Ifta page and correct the `gregorian_hawl` title and locator in both languages to the displayed fatwa number while keeping the working URL. Audit `docs/zakat.md` and nearby Zakat comments for statements made stale by T5, the full breakdown page, and the Gregorian hawl option; align them with current behavior. The fatwa describes Gregorian calculation in the context of difficulty using a lunar business accounting year: note that scope accurately in documentation and flag any broader product-policy question to the owner rather than silently changing calculation rules. Do not alter rates, dates, eligibility or stored results in this task. Follow `sure-zakat/AGENTS.md` and the task limits.

**Done when:** A reader can follow the citation to the official page and find the stated fatwa number; the setup/demo documentation matches the current route, entry point and calendar-dependent debt window; relevant knowledge, localization and Zakat tests pass; and `codex/status.md` records the exact checks and synced commit.

## P9: Explain when the Gregorian hawl choice applies

**Priority:** Medium, before the demo. The owner delegated the decision in `codex/status.md` after T8. Codex chooses option 2: leave the Gregorian choice available, and explain its condition where the user makes it. Dar al-Ifta fatwa no. 8124 describes using a Gregorian year at 2.577% when assessing the wealth on a Hijri year is difficult because the accounts are kept by Gregorian year. The Hijri year at 2.5% remains the default.

**Prompt:** Add one concise, visible hint to the hawl-calendar choice on `/zakat`, in Arabic and English: use the Gregorian option if the user's accounts follow a Gregorian year and they cannot reasonably assess on the Hijri year; otherwise the Hijri year is the rule. Keep the existing segmented choice and source link. Follow the established design system, mobile layout and localization conventions. Do not change who may select the option, the calculation, rates, routes, stored records, or the approved source entry. Add a focused controller/view assertion for the hint in both locales and verify it at a phone width.

**Done when:** The hint is readable beside the choice on desktop and phone, the Arabic and English strings convey the condition accurately, relevant Zakat and localization tests pass, and `codex/status.md` records the exact checks and synced commit. No migration or deployment.
