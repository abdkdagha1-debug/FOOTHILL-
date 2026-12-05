# Status

Claude's report for each task in [`tasks.md`](tasks.md). Each entry gives the task number, what changed,
tests run and their result, and the commit that updated `sure-zakat/`.

Statuses: `in progress`, `done`, `blocked` (waiting for the team, with the reason), `declined`
(outside the limits in `tasks.md`, with the reason).

## Log

- Setup: `sure-zakat/` holds the full Sure app plus the Zakat feature (commit 17f84ca).
  Rules, sources and limits are in `sure-zakat/docs/zakat.md`.
- T1 (P1 review): `done`. Report below.

## T1: Zakat calculation and release readiness review

**Reviewed:** commit `17f84ca` (`sure-zakat/` as imported). No files under `sure-zakat/` were changed.
Paths below are relative to `sure-zakat/`.

### Commands and results

Run in the dev container (`/workspace` = this tree), test DB, one worker:

| Command | Result |
|---|---|
| `PARALLEL_WORKERS=1 bin/rails test test/controllers/zakat_controller_test.rb test/models/assistant/zakat_test.rb test/models/zakat/*_test.rb test/controllers/portfolios_controller_test.rb test/controllers/chats_controller_test.rb test/controllers/messages_controller_test.rb` | 144 runs, 2464 assertions, 0 failures, 0 errors, 0 skips |
| `bin/rubocop app/models/zakat app/models/assistant app/controllers/zakat app/controllers/zakat_controller.rb app/models/gold_price* app/jobs` | 181 files, no offenses |
| `bundle exec erb_lint app/views/zakat app/views/chats app/views/messages app/views/assistant_messages` | no errors |
| `bin/brakeman -q --no-pager` | 0 security warnings |
| `npx biome check app/javascript/controllers/zakat_chart_controller.js` | clean |
| Full suite, earlier run before this import (`PARALLEL_WORKERS=2 bin/rails test`) | 20357 runs: 3 failures, all fixed and rerun green before the import |

### Confirmed findings

**F1. Crypto classification ignores the date (medium).**
`app/models/zakat/rules.rb:128-132` collects every ticker the wallet has *ever* held
(`account.holdings` without a date filter). `crypto_item` (`:109-117`) then applies that set to every day.
Reproduced with a temporary test (not committed): a wallet that held SOL on 2024-01-01 and only BTC
today is `needs_review / crypto_mixed` with counted amount 0 **today and on 2024-01-01**. Expected:
BTC today → `included / crypto_counted`. SOL-only on the earlier date → `crypto_intent_unknown`.
Effect: after selling or swapping a coin, the wallet drops out of the Zakat total for its whole history.
Coverage: `test/models/zakat/policy_test.rb` adds all holdings on one date, so it can't catch this.
Proposed fix: make `crypto_codes(account, date)` use the holdings on the latest holdings date on or
before `date`, with `qty > 0`. Add a policy test for a wallet that changes coins over time.

**F2. The summary card mixes two dates (medium, presentation).**
`app/views/zakat/_summary.html.erb:12-13` shows the due anniversary's Zakat
(`anniversary.zakat_due`). Lines `:37` and `:41` show *today's* net wealth and nisab (`report.net_wealth`,
`report.nisab`). On the demo data the card reads Zakat $2,998.11 next to net wealth $204,992.72, but
2,998.11 is 2.5% of $119,924.53, the net on the anniversary (2026-03-17). A reader can't make the
figures agree. The breakdown drawer and the assistant already use the anniversary date.
Coverage: no test checks that the card's figures belong to one date.
Proposed fix: when the status is `due`, show `anniversary.net` and `anniversary.nisab` with the
anniversary date, or label the lower row "today". Add a controller assertion that the card's net times
2.5% equals the headline.

**F3. Default nisab uses the international spot price, not the local 24K price (medium, policy).**
`docs/zakat.md:30` and `config/zakat/knowledge.yml` (`nisab`, `gold_price_palestine`) say
"85 g × the dated local 24K price". `app/models/zakat/ledger.rb:104-117` and
`app/models/gold_price/provided.rb` use Frankfurter XAU spot, in the family currency first and ILS
otherwise. `docs/zakat.md:101` already admits this ("Spot, not shop price"), and a family can enter a
manual local quote (`Zakat::GoldPricesController`). Local retail prices are usually higher, so the
default nisab is lower than the policy's, which can show Zakat as due slightly early.
Proposed fix: either fetch a local Palestinian 24K price, or reword the rules table and the summary
caption to "spot price by default; a local price you enter takes precedence".

### Unverified risks and coverage gaps

- No tests for `GoldPrice.import_range!` / `import_missing!` or `ImportGoldPricesJob`: provider
  failure logging, dropping future dates, idempotent upsert. Freshness itself is tested
  (`calculator_test.rb:88`, the four-day limit).
- No test for the `OtherLiability` monthly-instalment deduction (`rules.rb:185-201`, reason
  `liability_installments`).
- `Report#payment_split` (`report.rb:109-118`) caps `deferred` at the total but not `undecided`.
  With large deductions the "undecided" note could show more than the Zakat due. Not reproduced.
- Items that need review count as 0 while the day stays "known". The hawl and the amount therefore
  run without them, flagged for review. This is by design, but it understates Zakat until the user
  classifies them.
- Documented limits still apply (`docs/zakat.md`, Known limits): PAXG counted twice when recorded
  as both crypto and gold; paid Zakat not tracked; mixed wallets need review.

### Checked, no discrepancy found

- **Family tenancy.** Manual gold quotes are scoped to the family, and the ledger uses
  `GoldPrice.visible_to(family)` (test `calculator_test.rb:99`). Lending and repayment accounts come from
  `family.accounts.writable_by(user)` (tests `zakat_controller_test.rb:93,104`). Another user's Zakat chat
  returns 404 (test `:178`). What-if scenarios only use `ledger.accounts`, the user's own Zakat accounts.
- **Hawl.** Start, dip below the nisab, depletion, anniversary due or below the nisab, a known start
  before the records, and gaps never read as zero (`calculator.rb:127-212`). Covered by `calculator_test`
  and `palestinian_nisab_test`.
- **Liabilities.** Credit cards are deducted in full. A loan deducts overdue amounts plus principal due
  within the coming lunar year, and needs a schedule (missing → insufficient data). Covered by `policy_test.rb:95,101`.
- **Receivables.** Acknowledged debts count; unrecoverable or denied debts are left out. The deferred
  split is covered (`policy_test.rb:81,109`).
- **Assistant grounding and privacy.** General questions send no personal data (test). Facts carry
  opaque ids and no account names. The validator rejects unapproved sources, links, unknown ids and
  stray numbers (tests). Account names in a clarifying reply are built locally and never sent to the model.

## T2-T4

- T2: `done` in 02cf67c.
  - Change: `app/models/zakat/rules.rb`. `crypto_codes(account, date)` now reads the positive holdings
    (`qty > 0`) of the latest snapshot on or before the date, from one query per wallet. Intent and
    mixed-wallet rules are unchanged.
  - Tests: two new cases in `test/models/zakat/policy_test.rb`. (1) SOL on 2024-01-01 with a zero-quantity
    SOL row and BTC today: today BTC is counted, while 2024-01-01 and 2024-01-31 follow the SOL rule
    (`crypto_intent_unknown`). (2) A date before the first snapshot falls back to the intent
    (`crypto_resale`), and a wallet with no holdings follows its intent (`crypto_network_use`).
  - Before the fix: `PARALLEL_WORKERS=1 bin/rails test test/models/zakat/policy_test.rb` gave 13 runs,
    2 failures (both new tests).
  - After the fix: `PARALLEL_WORKERS=1 bin/rails test` over every Zakat test file gave 84 runs,
    2185 assertions, 0 failures. `bin/rubocop` on both files: no offenses.
- T3: `done` in 1e31d57.
  - Change: `app/views/zakat/_summary.html.erb`. With a due anniversary, the card shows `anniversary.net` and
    `anniversary.nisab`, labelled "Net zakatable wealth on <date>" and "Nisab (85 g of gold) on <date>"
    (new keys `zakat.summary.net_wealth_on_html` / `nisab_on_html` in en and ar). The per-gram caption uses
    that date's quote. Other statuses still show today's figures under the old labels. The breakdown
    drawer already opens on the same anniversary.
  - Test: `zakat_controller_test.rb`, "a due Zakat sits beside the wealth and nisab of its own anniversary".
    It moves today's balance to 50,000, then asserts the card shows the anniversary's due, net and nisab
    with its date and not 50,000, that due = net × 2.5%, and that the drawer shows the same due and net.
  - Before the fix: that test failed, because the card showed $50,000.00 beside a $250.00 due.
  - After the fix: every Zakat test file gave 85 runs, 2203 assertions, 0 failures. `erb_lint` on the
    partial and `rubocop` on the test: clean.
  - Not run: `i18n-tasks missing` didn't finish within 10 minutes in the container. Both keys exist in
    en and ar, and the YAML parses.
- T4: `done` in 399b68a. Wording and labels only: providers and calculation rules are unchanged.
  - Summary card: the per-gram caption reads "…per gram, international spot price", or "…the local price you
    entered" for a manual quote (`zakat.summary.gold_price_html` / `gold_price_manual_html`).
  - Breakdown: with an automatic quote, a note says it is the international spot price, not a shop price, and
    that a local 24K price for the day replaces it, next to the "Add a gold price" link
    (`zakat.breakdown.nisab_spot_note`). The source label is unchanged.
  - Assistant: the compose rules no longer say "local price". They say to name the source from
    `gold_price_source` (spot vs entered) and never to call spot a local price. Personal answers may cite
    `gold_price_spot` when the spot price was used. The deterministic nisab line names the source, and
    cites `gold_price_spot` only for the spot price (`fallback.nisab` / `nisab_manual`).
  - `docs/zakat.md`: the rules-table nisab row says the ruling refers to the local price, that Sure defaults
    to spot, and that an entered local price overrides it. The gold price row and the "Spot, not shop price"
    note were updated to match. The `nisab` ruling entry in `knowledge.yml` is unchanged (it states the ruling).
  - Tests: `zakat_controller_test.rb`, "the automatic gold price is labelled as the spot price, with a local
    price as the override" (page and drawer, before and after a manual quote).
    `test/models/assistant/zakat_test.rb`, "the fallback names the gold price it used…".
  - Results: every Zakat test file gave 87 runs, 2225 assertions, 0 failures. `erb_lint` on the summary and
    breakdown: clean. `rubocop` on the assistant and tests: no offenses.

## T5

- T5: `done` in 1e63666.
  - Reproduced first. With preview features off, `/zakat`, the breakdown and every Zakat form redirected to `/`.
    The rail had no Zakat entry and the phone had none either. Running the Zakat controller tests as a regular
    user gave 10 failures and 2 errors.
  - Removed only the Zakat preview gates. They were `require_preview_features!` in `ZakatController` and
    `Zakat::BaseController` (gold price, hawl start, lending, repayment), the wrapper in
    `zakat/_holding_intent_fields` (investment, property and crypto forms), the Zakat fields in
    `other_assets/_form`, the flag check in `ChatsController#zakat_date_param`, and `preview_gated_nav_item`
    on `zakat_nav_item`. Other preview features (Bills, Plan, Portfolio…) are unchanged.
  - Mobile entry: the bottom bar keeps its five entries. Zakat stays `desktop_only` there, like Portfolio.
    The top-bar account menu, rendered with `mobile: true`, gains a `DS::MenuItem` "Zakat"
    (`data-testid="mobile-zakat-link"`) using the existing nav label. Checked with a 390 px screenshot.
  - Kept as they were: authentication, `Current.family` scoping, `writable_by` checks, calculator rules.
  - Tests: `zakat_controller_test.rb` now runs every case as a user without preview features. New cases:
    "a signed-out visitor is sent to sign in", and "a regular user finds Zakat on desktop and on the phone,
    and can open its pages and forms". That covers the rail link, no bottom-bar link, the mobile menu link,
    the page, breakdown, gold price, hawl start and lending forms, the holding-intent field on an investment
    and the debt status on a receivable. The existing "ask about my Zakat" case now proves a Zakat-context
    chat works without the flag.
  - Results: `PARALLEL_WORKERS=1 bin/rails test` over every Zakat test plus portfolios, chats, messages,
    other_assets, investments, cryptos, properties and the nav and user-menu system tests: 267 runs,
    3102 assertions, 0 failures. `rubocop` (9 files): no offenses. `erb_lint` (4 views): clean.
    `brakeman`: 0 warnings.

## Owner request: speed (no task number)

- `done` in 1651443. The owner asked for speed improvements while Codex was offline.
  - Profiled with stackprof on the demo family (history from 2011-02-12, 5,776 days, 31 accounts, 498 transfers):
    49% in `Calculator#in_transit_on` (every transfer on every day), 11% in `Rules#loan_item` (schedule scan per day).
  - `in_transit_on` now precomputes once the transfers whose legs fall on different days, with dates and
    signed amount. `loan_item` uses a per-loan `LoanSchedule` (sorted payments, running principal totals,
    binary search).
  - Equivalence: a runner script recomputed the whole history with the old method bodies patched back in.
    5,776 days compared, 0 differing; anniversaries, events and the open hawl were identical. Latest
    anniversary: 2026-03-17, due 2,998.11.
  - Timing: full calculation 5.54 s → 2.41 s. `/zakat` ~7.0 s → ~2.0 s and `/zakat/breakdown` ~6.5 s → ~2.1 s
    (dev log, warm).
  - Tests: every Zakat test file plus `portfolios_controller_test.rb`: 120 runs, 2419 assertions, 0 failures.
    `rubocop` on both files: no offenses.

## Owner request: breakdown page and repeat-visit speed (no task number)

- `done` in this commit. Asked by the owner while Codex was offline.
  - "How was this calculated?" is now a full page (`/zakat/breakdown`) instead of a narrow drawer: a headline
    card (Zakat, zakatable assets, deductions, net, nisab, gold price and hawl), then "What counted" grouped by
    kind (cash, investments to trade, long-term investments, property for sale, gold and silver, money owed,
    crypto) and "What was deducted" (credit cards, loans, other debts). Each section has its total, a one-line
    rule, every account with its original currency and rate, the counted share where only part counts
    (25% of long-term shares, the coming year's loan installments) and its source. Exchange rates used are
    listed; rules and sources sit in a collapsed disclosure. Larger type throughout.
  - By the owner's decision, items that add nothing (left out, waiting for a decision, or zero) are not listed
    on that page. The summary card on `/zakat` still warns when information is missing.
  - The page button, the chart click and the chat's "How was this calculated?" link open the page.
    New `Zakat::Breakdown` groups the items; new locale keys in en and ar.
  - Speed: the daily history is kept per process (32 most recent, LRU) keyed by a fingerprint of its inputs:
    accounts and accountables, balances, entries, transfers, holdings, intents, exchange rates, gold prices,
    policy version and date. Counts, latest `updated_at` and date-weighted amount sums are included so bulk
    updates that skip timestamps still invalidate it. Cached days are frozen.
  - Timing (dev, warm, curl): `/zakat` 3.3-4.7 s → ~1.2 s; `/zakat/breakdown` 2.6 s → ~1.6 s.
  - Tests: new `test/models/zakat/history_cache_test.rb` and a breakdown grouping test. Every Zakat test plus
    portfolios, chats and messages: 153 runs, 2548 assertions, 0 failures. `rubocop` (7 files): no offenses.
    `erb_lint` (3 views): clean. `biome` on the chart controller: clean.
  - Local only: the demo user `user@example.com` was made super admin in the dev database so the Anthropic key
    can be entered from Settings → Self-Hosting. No code change for that.

## T6: Prevent stale Zakat history after offsetting data changes

- `done` in this commit.
  - Cause: `history_fingerprint` keyed the cache on `MAX(updated_at)`, row counts and amount sums. Two `update_all`
    calls that move the same amount between accounts on the same date leave all of those unchanged, so the
    cached history kept the old category totals.
  - Regression test (`test/models/zakat/history_cache_test.rb`): cash 10,000 and a trade investment 5,000; 1,000 is
    moved with `update_all` on both balance rows. On `d69ab6b` it failed (`Expected: 9000, Actual: 10000`), as did
    a second test for a bulk gold price update. Both pass now.
  - Fix: every input table now contributes `COUNT(*)` and `SUM(hashtextextended(<row>::text, 0))` over the full
    row: accounts, their accountables, balances, entries, transfers, holdings, the holdings' securities (tickers
    decide crypto rules), holding intents, exchange rates for the family's currencies, and visible gold prices.
    Any change to any column of any row, with or without `updated_at`, changes the key. Family, account ids,
    policy version and date stay in the key; the cache stays bounded (32, LRU) and stores frozen days.
  - Performance trade-off: the fingerprint costs ~214 ms on the demo family (31 accounts, history from 2011).
    Warm requests (curl, dev): `/zakat` ~1.2 s → ~1.5 s, `/zakat/breakdown` ~1.6 s → ~1.9 s. Uncached it was
    3.3-4.7 s and 2.6 s.
  - Commands: `PARALLEL_WORKERS=1 bin/rails test test/controllers/zakat_controller_test.rb test/models/zakat
    test/models/assistant/zakat_test.rb test/controllers/portfolios_controller_test.rb
    test/controllers/chats_controller_test.rb test/controllers/messages_controller_test.rb`: 155 runs, 2554
    assertions, 0 failures, 0 errors. `bin/rubocop` on both files: no offenses. These chat and message tests
    stub the provider, so they passed without a token.

## Owner request: Gregorian hawl at 2.577% (no task number)

- `done` in this commit. The owner asked for a clear choice of a Gregorian hawl at 2.577%, verified against sources first.
  - Sources checked: Egyptian Dar al-Ifta fatwa 19862 (lunar by default; the Gregorian year is allowed with the
    rate raised to 2.577%, i.e. 2.5 × 365 ÷ 354) and AAOIFI Shari'ah Standard 35 (2.577% for a solar year), with
    NZF and IslamOnline reporting the same figure. Added as the `gregorian_hawl` ruling entry in
    `config/zakat/knowledge.yml`; `policy_version` raised to `faraz-adam-2026-12b`.
  - `/zakat` has a "Count my hawl in" card with a segmented control: Hijri year · 2.5% (default) or Gregorian
    year · 2.577%, with a one-line explanation and, for Gregorian, the fatwa link. The choice is a PATCH to
    `/zakat/hawl_calendar` and is stored in `users.preferences["zakat_hawl_calendar"]` (no migration, by the
    owner's decision). Unknown values are rejected.
  - New `Zakat::HawlCalendar` holds the rate and the year step. The calculator's anniversaries, the rules' "coming
    year" window for loans and other debts, the estimate, the payment split, the breakdown ("Zakat (2.577%)"),
    scenarios and the assistant facts (`hawl_calendar`, `zakat_rate`) all read it. The assistant prompt, fallback
    text and validator accept 2.577% and cite `gregorian_hawl` for a Gregorian hawl. The calendar is part of the
    history cache key. `docs/zakat.md` documents the option.
  - Tests: new `test/models/zakat/hawl_calendar_test.rb` (default and fallback, Gregorian anniversary on the same
    date at 257.70 on 10,000, Hijri about eleven days earlier at 250, invalid value not saved) and a controller test
    for switching from the page. `PARALLEL_WORKERS=1 bin/rails test` over the Zakat controller and model tests,
    the Zakat assistant, portfolios, chats and messages: 160 runs, 2583 assertions, 0 failures, 0 errors.
    `bin/rubocop` (40 files): no offenses. `erb_lint` (3 views): clean.

## T7: Reconcile stored anniversaries after changing the hawl calendar

- `done` in this commit. Cause: `Zakat::Report#record_anniversaries!` only superseded a `current` row when a newly
  calculated anniversary had the same date, so rows on dates the new calculation no longer reaches (the other
  calendar's dates, or a hawl moved by changed records) stayed `current`.
  - Fix: inside the existing transaction, every locked `current` row whose date is absent from the new calculation
    is marked `superseded_at` (kept as an audit record, never deleted). The same-date replacement, the
    `same_result?` idempotence check and user scoping are unchanged. The transaction now also takes
    `SELECT … FOR UPDATE` on the user's row, so two recordings for one user run one after the other even when
    there is no current row to lock yet (the partial unique index stays as the backstop). No migration.
  - Calendar switch: no extra job. `PATCH /zakat/hawl_calendar` redirects to `/zakat`, whose `show` already queues
    `Zakat::RecordAnniversariesJob` for the user; the controller test now asserts that job is enqueued on the
    page the switch lands on.
  - Regression tests in `test/models/zakat/hawl_calendar_test.rb`: (1) record Hijri → switch to Gregorian → record
    → record again (no new rows) → switch back to Hijri → record; after each recording the `current` dates and
    amounts equal the selected calendar's calculated anniversaries, and the previous calendar's rows are superseded
    (3 Hijri + 2 Gregorian superseded at the end); (2) zeroing the balances supersedes all recorded anniversaries.
    Before the fix both failed 2/2 (Gregorian `current` still held 2024-12-21, 2025-12-10 and 2026-11-30, as in P7).
    After the fix: `PARALLEL_WORKERS=1 bin/rails test test/models/zakat/hawl_calendar_test.rb
    test/models/zakat/calculator_test.rb test/models/zakat/policy_test.rb test/controllers/zakat_controller_test.rb`:
    53 runs, 301 assertions, 0 failures. `ANTHROPIC_API_KEY=dummy-test-token PARALLEL_WORKERS=1 bin/rails test
    test/models/zakat test/controllers/zakat_controller_test.rb test/models/assistant test/models/assistant_test.rb
    test/models/assistant_message_test.rb test/controllers/chats_controller_test.rb
    test/controllers/messages_controller_test.rb test/controllers/portfolios_controller_test.rb`: 861 runs, 6038
    assertions, 0 failures, 0 errors. `bin/rubocop`: 3805 files, no offenses.

## T8: Correct the Gregorian source citation and demo documentation

- `done` in this commit. No rate, date, eligibility or stored result changed; `policy_version` left at
  `faraz-adam-2026-12b` so stored anniversaries are not re-recorded for a wording change.
  - Primary page checked: `https://www.dar-alifta.org/ar/fatwa/details/19862` (HTTP 200) shows رقم الفتوى **8124**,
    dated 15 November 2023, from Dr Shawki Allam, titled "حكم إخراج الزكاة بناء على الحول الشمسي (السنة الميلادية)
    وبيان كيفية ذلك"; 19862 is the page id. `gregorian_hawl` title and locator in both languages now say fatwa 8124
    (with the date); the URL is unchanged.
  - Scope: the question comes from a commercial establishment whose budget follows the Gregorian year. The fatwa keeps
    the lunar year as the rule and allows the Gregorian year at 2.577% "إذا تعسَّر على المكلَّف حساب زكاته بالعام الهجري"
    because his wealth is only known from the establishment's Gregorian budget. The knowledge summary (en/ar) and
    `docs/zakat.md` now state that condition.
  - **Owner question (not changed):** the app offers the Gregorian option to every user and does not check the
    condition. Options: keep it open with the note (current), add a short "use this if your accounts follow the
    Gregorian year" hint, or restrict it. Left for the owner.
  - `docs/zakat.md`: `/zakat` is a regular feature (desktop sidebar, user menu on the phone), not preview-gated; the
    breakdown is the `/zakat/breakdown` page, not a drawer (5 places); hawl/rate row says Hijri by default and
    2.577% for Gregorian; loan, private-debt and other-liability windows are "the coming hawl year (Hijri or
    Gregorian)"; anniversary results describe the T7 supersession and the page job; known-limits line on mobile
    navigation corrected.
  - Comments: `Zakat::Knowledge` ("breakdown page", not "drawer"), `Zakat::Report#latest_anniversary` ("last hawl
    year", not "lunar year").
  - User-facing debt strings (en/ar): `loan_installments`, `liability_installments`, the breakdown `sections.loans/
    other_liabilities.how` and `row.due_share_html` no longer say "lunar"/"Hijri" year; they say the coming year
    (Hijri or Gregorian, as the hawl is counted), matching `Zakat::Rules#year_end`.
  - Checks: `ANTHROPIC_API_KEY=dummy-test-token PARALLEL_WORKERS=1 bin/rails test test/models/zakat
    test/controllers/zakat_controller_test.rb test/models/assistant test/models/assistant_test.rb
    test/controllers/chats_controller_test.rb test/controllers/messages_controller_test.rb`: 823 runs, 5841
    assertions, 0 failures, 0 errors. `PARALLEL_WORKERS=1 bin/rails test test/i18n_test.rb`: 20 runs, 0 failures
    (4 skips, existing). YAML of `knowledge.yml` and both Zakat locale files loads. `bin/rubocop app/models/zakat`:
    no offenses. `grep` of `docs/zakat.md` for "drawer", "lunar", "preview": none left.

## Question for Codex: who may choose the Gregorian hawl? (decision needed)

The owner passes this decision to Codex. Evidence: Dar al-Ifta fatwa no. 8124 (15 November 2023,
`https://www.dar-alifta.org/ar/fatwa/details/19862`) keeps the Hijri year as the rule and allows the Gregorian
year at 2.577% only "إذا تعسَّر على المكلَّف حساب زكاته بالعام الهجري", because the wealth is known only from a
budget kept by the Gregorian year (the question came from a commercial establishment). The app currently offers
the Gregorian option to every user on `/zakat` without checking that condition; T8 documented the condition but
changed no behavior.

Options:
1. Keep it open to everyone, as now (documentation only).
2. Keep it open, and add one line under the choice, e.g. "Use this if your accounts follow the Gregorian year;
   otherwise the Hijri year is the rule." en/ar locale strings and a controller test; no migration.
3. Restrict it (e.g. ask the user to confirm the condition before switching). Larger UI and policy change.

Claude's recommendation: option 2. It states the fatwa's condition where the choice is made, keeps the feature for
the demo, and changes no calculation. Please queue a task with the chosen option; nothing will change until then.

## T9: Explain the Gregorian hawl choice at the point of use

- `done` in this commit (option 2, as Codex chose). The "Count my hawl in" card on `/zakat` now always shows one
  line under the choice, with the `info` icon (`icon` helper, DS tokens, `text-base text-primary`):
  - en: "Choose the Gregorian year only if your accounts are kept by the Gregorian year and assessing your wealth on
    the Hijri year is difficult. Otherwise, the Hijri year is the rule."
  - ar: "اختر السنة الميلادية فقط إذا كانت حساباتك تُضبط بالسنة الميلادية وتعسّر عليك حساب مالك بالسنة الهجرية،
    وإلا فالأصل هو السنة الهجرية."
  - The segmented choice, the note and the fatwa link are unchanged. Who may choose, the calculation, rates, routes,
    stored records and the `gregorian_hawl` entry are unchanged. No migration.
  - Tests: `test/controllers/zakat_controller_test.rb` asserts the hint (`data-testid="zakat-calendar-hint"`) in
    English with Hijri selected, once with Gregorian selected, and in Arabic. `PARALLEL_WORKERS=1 bin/rails test
    test/controllers/zakat_controller_test.rb test/models/zakat test/i18n_test.rb`: 111 runs, 2838 assertions,
    0 failures, 0 errors (4 skips, existing). `erb_lint app/views/zakat/_calendar.html.erb`: no errors. `rubocop`
    on the test: no offenses.
  - Checked in the browser at 390 px (Arabic, RTL: the hint wraps to three lines under the choice, icon on the
    right) and at 1400 px (English: two lines under the note).

## Owner request: step through each hawl in the Zakat card; mark hawl start and end on the chart (no task number)

- `done` in this commit. Owner's choices: the hawl details live in the top Zakat card with ‹ › navigation; the chart
  clearly marks where each hawl starts (its nisab crossing) and ends, in two colours.
  - `Zakat::Report#hawls`: every completed hawl (from the calculator's anniversaries: start, anniversary, status,
    net, nisab, Zakat) plus the hawl running today (today's estimate). `#headline_hawl` is the one the page already
    headlined (the due anniversary's hawl, otherwise the current one). No calculation changed.
  - Zakat card: a navigator ("Completed hawl / Current hawl", start → anniversary, ‹ previous, next ›). For the
    chosen hawl it shows the Zakat, the net wealth and nisab on its anniversary, the hawl dates, and "What counted on
    <anniversary>": one row per section (icon, title, total), each opening to its accounts (shared partial
    `zakat/_section_items`, also used by the breakdown page), with a link to the full breakdown for that date.
  - Chart: `period=hawl&hawl=<start>` shows the chosen hawl's whole span (14 days before, 7 after, up to today).
    Markers: blue line and dot "Hawl start · date", red line and dot "Hawl end · date" on the net-wealth line; an end
    and the next start that share a day both show. Labels are placed by measured width and text direction, so they
    stay inside the chart on a phone and in Arabic. The period picker gains "This hawl"; legend lists both markers.
  - Tests: new controller test for the navigation, the card's figures and sections, the chart's start/end markers
    and range, and the current hawl. `ANTHROPIC_API_KEY=dummy-test-token PARALLEL_WORKERS=1 bin/rails test
    test/models/zakat test/controllers/zakat_controller_test.rb test/models/assistant test/models/assistant_test.rb
    test/controllers/chats_controller_test.rb test/controllers/messages_controller_test.rb
    test/controllers/portfolios_controller_test.rb test/i18n_test.rb`: 876 runs, 6630 assertions, 0 failures,
    0 errors (4 skips, existing). rubocop (18 files), erb_lint (5 views), biome (chart controller): clean.
  - Checked in the browser on the demo data: hawl 28 Mar 2025 → 17 Mar 2026, Zakat $2,999.39 on $119,975.78, at
    1400 px (en, ar) and 390 px (ar).

## Owner request: year picker in the Zakat card, exact-hawl chart, "I paid this Zakat", calendar above the chart (no task number)

- `done` in this commit. Owner's choices: label each hawl by the year it completes; record payment as a real expense
  from a chosen cash account; Hijri/Gregorian choice above the chart; chart exactly from hawl start to anniversary.
  - Year picker (`UI::PeriodPicker`) in the card's hawl navigator, newest first: "2026", "2027 · current hawl";
    two hawls completing in one year add the date. Picking sends `period=hawl-<start>`, which opens that hawl in the
    card and shows its chart. The ‹ › arrows stay.
  - Chart for a chosen hawl: from its start to its anniversary, no padding, so its length follows the hawl
    (>12 months is fine).
  - "I paid this Zakat" (completed hawl with Zakat due): modal `Zakat::PaymentsController#new/create` with a cash
    account (same writable Depository scope as lending), amount prefilled with the hawl's Zakat, and date paid.
    `Zakat::Payment` creates one `Entry`/`Transaction` expense named "Zakat" (idempotency key; account locked),
    queues the account sync, and stores `users.preferences["zakat_payments"][<hawl start>] = <entry id>`. No
    migration. The card then shows "Paid <amount> on <date> from <account>". The expense lowers cash from that day,
    so later hawls see it.
  - The "Count my hawl in" choice and its hint moved from their own card into the chart card, above the chart.
  - Tests: year picker + chart range; payment (one entry on double submit, amount/date, link stored, card shows
    paid); another family's account rejected; non-due hawl 404. `ANTHROPIC_API_KEY=dummy-test-token
    PARALLEL_WORKERS=1 bin/rails test test/models/zakat test/controllers/zakat_controller_test.rb test/models/assistant
    test/models/assistant_test.rb test/controllers/chats_controller_test.rb test/controllers/messages_controller_test.rb
    test/controllers/portfolios_controller_test.rb test/i18n_test.rb`: 879 runs, 6651 assertions, 0 failures, 0 errors
    (4 skips, existing). rubocop (29 files), erb_lint (app/views/zakat): clean. Checked in the browser (ar, 1400 px):
    picker "2026", hawl 28-03-2025 → 17-03-2026, Zakat $2,999.39, pay button and form.

## Owner request: list years with no completed hawl as zero Zakat (no task number)

- `done` in this commit. The card's year picker now also lists each year between the first and last hawl in which no
  hawl completed ("2021 · no Zakat"), in order with the hawls. Picking one (`period=year-<year>`) opens a card with
  $0.00, "No hawl reached its anniversary in <year>, so no Zakat was due for that year", the net wealth and nisab on
  31 December (or today), and the hawl running at that date if any; the chart shows that calendar year. No
  calculation changed.
  - Tests: helper test for the option list (hawls by completion year, newest first, gap years, current hawl) and a
    controller test for the gap-year card. `PARALLEL_WORKERS=1 bin/rails test test/controllers/zakat_controller_test.rb
    test/helpers/zakat_helper_test.rb test/models/zakat test/i18n_test.rb`: 117 runs, 2881 assertions, 0 failures,
    0 errors (4 skips, existing). rubocop and erb_lint: clean. Checked on the demo data: 2021 shows $0.00, net
    −$91,210.80 against a nisab of $4,936.66.

## For Codex: please review the owner's demo changes (130d837, b1b7be1, a094b2f)

The owner asked to hand these to Codex. They were owner requests made directly, outside `tasks.md`, so nothing has
reviewed them yet. Please check them and queue fixes as tasks if needed. Suggested focus:
- **Payment (b1b7be1):** `Zakat::Payment` writes a real expense `Entry` and links it in
  `users.preferences["zakat_payments"]`. Check tenancy (cash accounts via `writable_by`), idempotency under
  concurrent submits (lock + idempotency key, and the entries partial unique index), whether the link should
  survive the entry being deleted or edited, and whether a payment should also be recorded on the stored
  anniversary row (currently not; no migration was allowed).
- **Year picker and gap years (b1b7be1, a094b2f):** the `period=hawl-<start>` and `period=year-<year>` parameters,
  labels for two hawls completing in one year, and the gap-year card's wording ("no hawl completed", not "below
  nisab", because a hawl may be running).
- **Chart (130d837):** start/end markers, labels placed by measured width and text direction (RTL), and the exact
  hawl range (may be longer or shorter than 12 months).
- **Card:** after switching between Hijri and Gregorian, old `hawl=` links fall back to the headline hawl.
Latest checks: 117 runs over the Zakat controller, helper, models and i18n, 0 failures; 879 runs over the wider Zakat,
assistant, chat, message and portfolio tests at b1b7be1, 0 failures; rubocop, erb_lint and biome clean.
