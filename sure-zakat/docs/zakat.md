# Zakat

The Zakat page (`/zakat`) is a regular feature, linked from the desktop sidebar
and, on the phone, from the user menu. It answers four questions for the
signed-in user:

1. Has their net zakatable wealth reached the nisab?
2. When did the current hawl start, and when is its next anniversary?
3. How much Zakat is due, or estimated?
4. Which accounts produced that figure, and under which rule?

Every number on the page comes from one engine (`Zakat::Calculator`), so the
summary cards, the chart, the "How was this calculated?" page
(`/zakat/breakdown`) and the assistant always agree.

> نعتمد المذهب الحنفي في حساب الحول، ونبيّن مصدر كل قاعدة أخرى في تفاصيل الحاسبة

## Rules and sources

The product owner chose Mufti Faraz Adam for every ruling the calculator
applies, with one exception: the nisab comes from the Palestinian Supreme
Fatwa Council. The approved knowledge pack is
[`config/zakat/knowledge.yml`](../config/zakat/knowledge.yml): one entry per
source, with its authority, canonical URL, exact PDF page or section, Arabic
and English paraphrases, the calculator rules it supports, and search aliases.
`Zakat::Knowledge` reads it; the breakdown page, the per-account reasons and the Zakat
assistant all cite from it, never from generated text.

| Rule | Behaviour | Entry |
| --- | --- | --- |
| Nisab | 85 g × the 24K price per gram on the date. The ruling refers to the local price; by default Sure uses the international spot price (see [Gold price](#gold-price)), and a dated local 24K price the family enters replaces it for that day. The only threshold; a silver nisab is never used. At or above means `net >= nisab`. | `nisab` (Dar al-Ifta, PDF p. 4) |
| Hawl and rate | Starts at the nisab, assessed on the Hijri anniversary by default (see Gregorian hawl). A dip below the nisab does not reset it while eligible wealth remains; total depletion does. Below the nisab on the anniversary, nothing is due and a new hawl starts at the next crossing. 2.5% of the whole net amount (2.577% for a Gregorian hawl). | `hawl` (p. 66), `hawl_explained` |
| Gregorian hawl | Optional, chosen on the Zakat page and kept in the user's preferences (`zakat_hawl_calendar`). The anniversary falls on the same Gregorian date a year on, the rate is 2.577% (2.5 × 365 ÷ 354), and "the coming year" for deducting debts is a Gregorian year. Hijri at 2.5% stays the default. The fatwa permits the Gregorian year when the Hijri year is difficult to apply because the wealth is only known from Gregorian-year accounts, such as a business budget; the app offers the choice to any user and does not check that condition. | `gregorian_hawl` (Egyptian Dar al-Ifta fatwa no. 8124, 15 November 2023, at `dar-alifta.org/ar/fatwa/details/19862`; AAOIFI Shari'ah Standard 35) |
| Cash, gold, silver | Counted at their value on the date, other currencies at that date's rate. | `personal_assets` (p. 174) |
| Trade goods | Counted at market value; the intention at purchase decides. | `trade_intent` (p. 78) |
| Property | For resale: market value. Rental only: principal left out, rent counted once it is cash on the anniversary. | `real_estate` (p. 109), `buy_to_let` |
| Shares | Trading: full value. Long term: 25% of market value, labelled an estimate. | `shares` (p. 89), `shares_proxy` (p. 114) |
| Money owed to me | Outstanding principal counts every year; payable each year or deferred until collected. | `receivables` (p. 71) |
| Difficult debts | Acknowledged debts count. Unrecoverable despite acknowledgment, or denied, are left out. A blank or distant date is not enough. | `bad_debts` (PDF p. 17) |
| Money I owe | Credit cards in full. Loans: overdue principal plus principal due in the coming hawl year (Hijri or Gregorian), each payment once. Private debts: the installments intended for the coming year. | `liabilities` (p. 168), `liabilities_summary` |
| Crypto | BTC, USDT, USDC, PAXG in full. ETH and SOL by intent (resale counts, network use does not). Anything else needs review. | `crypto`, `bitcoin` |
| Gold price | Market data, not a ruling. Default: international spot. Override: a local 24K price entered with its date and source. | `gold_price_spot`, `gold_price_palestine` |
| Calendar | Tabular Islamic calendar (engineering convention). | `calendar` |

`policy_version` in the knowledge file names the policy. Each stored
anniversary result keeps the version it was computed under; a result computed
under a new version supersedes the old row instead of overwriting it.

## How each account type is treated

| Account | Treatment |
| --- | --- |
| Depository | Counted in full (cash). |
| Investment | Intent "trade" → full value; "long term" → 25% (estimate); not set → needs review, counted as zero. |
| Property | Intent "trade" → market value; "rental" → not counted; not set → needs review. |
| Crypto | By the tickers in its holdings (see Crypto above). A wallet with no holdings uses its intent (resale counts, network use does not), otherwise needs review. A wallet mixing tickers with different rules needs review. |
| Other asset | Gold or silver → recorded value. "Money owed to me" → outstanding balance unless the debt is marked unrecoverable or denied. Anything else → not counted. |
| Vehicle | Not counted (personal use). |
| Credit card | Balance deducted in full. |
| Loan | Overdue plus principal due within the coming hawl year (Hijri or Gregorian), capped at the balance. Without a rate and term → missing data. |
| Other liability | Monthly installment × months left in the coming hawl year (Hijri or Gregorian), capped at the balance. Without an installment → missing data. |

Accounts are the ones the user includes in their finances
(`Account.included_in_finances_for`), across active, disabled and archived
statuses so history is preserved. Amounts in other currencies are converted to
the family currency with the app's exchange rates; a missing rate marks the
item "Missing data" instead of guessing.

## Holding intent

The investment, property and crypto forms have "Zakat — why do you hold
this?" with a "Since" date; the choices depend on the account type. Saving a different intent adds a `Zakat::HoldingIntent` row
(`account_id`, `intent`, `effective_on`); earlier rows are never changed, so an
assessment for an earlier date keeps the treatment it had.

## Money owed to me (lending)

"Record money I lent" creates an Other asset account with the "Money owed to
me" subtype and moves the amount from a cash account with a transfer. Other
assets are valued by valuations rather than by the transactions in them, so
the loan also records a valuation at the amount lent (`Zakat::ReceivableValue`).
Net worth does not change. The account form records whether the borrower
acknowledges the debt and whether its Zakat is paid every year or when
collected; the breakdown page then splits the amount into "payable now" and "can wait
until collected", or shows both options when no choice is recorded.
Repayments are transfers back to a cash account; each
lowers the valuation on its date and every later one by the same amount, and is
limited to what is still owed on that date and after it. Both forms carry an idempotency key, so a
double-submitted form creates one transfer.

Internal transfers between counted accounts are one event: when the two legs
land on different days, the amount in transit is added back so wealth does not
appear to dip or spike.

## Gold price

`ImportGoldPricesJob` runs daily (06:30) and fetches XAU rates from
Frankfurter v2 (`https://api.frankfurter.dev/v2/rates?base=XAU`), keyless and
with history back to 1999. Rates are per troy ounce; the price per gram is
`rate / 31.1034768`. Prices are stored in `gold_prices` per day and currency
(ILS and every family currency).

- **Spot, not shop price.** Frankfurter gives the international spot price, and
  the page labels it that way (summary card, breakdown, assistant). Local
  gold-market prices include making charges and are usually higher, so the
  default nisab can be lower than one priced locally. A user can enter a manual
  24K price per gram with a source; it overrides the automatic price for that
  day, for their family only, and is labelled as the local price they entered.
- **Stale quotes.** A quote is used for up to 4 days after its date (weekends
  and holidays). Beyond that the nisab for the day is unknown and the result is
  "Missing information" rather than a guess.
- **Conversion.** If no quote exists in the family currency, the ILS quote is
  converted with the exchange rate for that day.

## Anniversary results

Past anniversary results are stored in `zakat_anniversaries` with a snapshot
of the breakdown. If a later edit (a backdated transaction, a new gold price)
changes a past result, the old row is marked superseded and the new one is
stored, so the history of what the user was told is kept. Each recording also
supersedes current rows on dates the calculation no longer reaches, such as
the old dates after the user switches between the Hijri and Gregorian hawl;
the Zakat page the switch returns to queues that recording.

## "First observed above nisab"

When the earliest record is already above the nisab, the true hawl start is
unknown. The page says so and lets the user enter the date their hawl began
(`zakat_profiles.known_hawl_started_on`). A start before the records produces
"Missing information" for any anniversary that cannot be assessed.

## Timeline

The chart shows net zakatable wealth against the nisab, with a marker on each
anniversary. The period picker offers the last 12 months (default) or a
calendar year. Days without complete data are gaps, not zeros. Clicking a point
(or pressing Enter after moving with the arrow keys) opens the breakdown for
that day. The period changes only what is displayed, never the result.

## Arabic and RTL

Arabic is offered as an app language (Settings → Preferences). The Zakat
pages are fully translated; the rest of the app falls back to English where it
has no Arabic yet. In Arabic the Zakat page, breakdown page and modals use
`dir="rtl"`; amounts and dates are wrapped in `<bdi dir="ltr">` so they keep
their order.

## Zakat assistant

"Ask about my Zakat" on the Zakat page opens Sure's existing assistant panel
with a chat tied to the page's assessment date (`chats.zakat_context`). Such
a chat is answered by `Assistant::Zakat` instead of the general assistant:

1. **Plan** (`Assistant::Zakat::Answerer`): Claude classifies the question
   (general rule, own assessment, what-if, or outside the pack) from the
   question and earlier questions only. A general question never sends
   personal data.
2. **Facts**: for a personal question, `Assistant::Zakat::Facts` builds a
   minimal view of the same `Zakat::Report` the page uses: totals, status,
   and per item its account type, category, rule and amounts. No account
   names, payees, memos or transactions. Every amount and date gets an opaque
   id (`{{A1}}`, `{{D1}}`, `Assistant::Zakat::AmountBook`).
3. **What-if**: `Zakat::Scenario` overrides balances in memory and reruns the
   same rules and totals (`Zakat::Calculator#summarize`) on today's
   position. Nothing is written.
4. **Compose**: Claude writes short segments, each citing approved entry ids,
   with amounts only as ids.
5. **Validate** (`Assistant::Zakat::Validator`): every cited id must be
   approved for this answer, every placeholder issued, and no figures, links
   or markup may appear in the text. One repair request is allowed; after
   that a deterministic answer (`Assistant::Zakat::Fallback`) built from the
   same facts is shown.
6. **Render** (`Assistant::Zakat::Renderer`): the server fills in formatted
   amounts (isolated for right-to-left text) and links each claim to its
   source. The message stores `zakat_grounding`: policy version, assessment
   date, source ids, scenario and whether the text came from Claude, a
   repair, or the fallback.

Limits: 10 Zakat questions a minute per user; the same question resubmitted
before it is answered is ignored; questions are cut at 2,000 characters and at
most four earlier questions are sent. Requests time out after 45 seconds and
are retried once by the SDK; a failure shows the chat's existing retry state.
Message text is filtered from request logs (`content` in
`filter_parameter_logging.rb`).

### Configuration

The assistant uses the app's existing Anthropic provider
(`Provider::Anthropic#structured_request`) and fails with the chat's
"not configured" error rather than switching providers.

| Variable | Purpose |
| --- | --- |
| `ANTHROPIC_API_KEY` or `ANTHROPIC_ACCESS_TOKEN` | API key (or Settings → AI, `Setting.anthropic_access_token`). Required. |
| `ANTHROPIC_MODEL` | Model id (or `Setting.anthropic_model`); defaults to the provider's default. |
| `ANTHROPIC_BASE_URL` | Optional Anthropic-compatible endpoint. |

Usage is recorded in `llm_usages` with the operations `zakat_plan` and
`zakat_compose`.

## Data model

| Table | Purpose |
| --- | --- |
| `gold_prices` | Daily 24K price per gram per currency and source; `family_id` set for manual quotes. |
| `zakat_holding_intents` | Dated trade/rental intent per investment or property account. |
| `zakat_profiles` | Per user: the known hawl start date. |
| `zakat_anniversaries` | Per user: stored anniversary results with breakdown snapshots. |
| `other_assets.borrower_name`, `other_assets.expected_repayment_on` | Lending details. |
| `other_liabilities.monthly_installment` | For the installment deduction. |
| `other_assets.zakat_payment_choice`, `other_assets.zakat_debt_status` | Pay a receivable's Zakat yearly or when collected; acknowledged, unrecoverable or denied. |
| `zakat_anniversaries.policy_version` | Policy a stored result was computed under. |
| `chats.zakat_context`, `messages.zakat_grounding` | The assessment a chat is about; what an answer rests on. |

Everything is scoped to `Current.user` and their family; modals that write
(lending, repayments) only accept accounts the user can edit.

## Known limits

- Gold and silver are valued from the account balance the user records; weight
  and karat of jewellery are not tracked.
- Overdue amounts are only known for loans with a rate and term (amortizable).
- The tabular calendar can differ by a day from Umm al-Qura or local sighting.
- Silver is not used as an alternative nisab.
- On the phone, Zakat is in the user menu rather than the bottom navigation.
- PAXG recorded both as a crypto holding and as a gold asset is counted twice;
  record it once.
- Zakat already paid is not tracked, so deferred amounts are not reduced by
  payments.
- Crypto lots inside one wallet are not split by intent; a mixed wallet needs
  review.
- A response cannot be cancelled while Claude is answering; a failed one can
  be retried.
