require "test_helper"
require Rails.root.join("test/support/zakat_test_helper").to_s

class ZakatControllerTest < ActionDispatch::IntegrationTest
  include ZakatTestHelper

  setup do
    zakat_setup(start_on: Date.new(2024, 1, 1))
    # Zakat is a regular feature: every test runs as a user without preview features.
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => false))
    @cash = zakat_account(Depository, name: "Cash")
    balances!(@cash, Date.new(2024, 1, 1) => 10_000)
    sign_in @user
  end

  test "a signed-out visitor is sent to sign in" do
    reset!

    get zakat_url
    assert_redirected_to new_session_path

    get breakdown_zakat_url
    assert_redirected_to new_session_path
  end

  test "a regular user finds Zakat on desktop and on the phone, and can open its pages and forms" do
    get root_url

    assert_select "ul li a[href='#{zakat_path}']", minimum: 1
    assert_select "nav[data-viewport-target=bottomNav] a[href='#{zakat_path}']", count: 0
    assert_select "[data-testid='mobile-zakat-link'][href='#{zakat_path}']", count: 1

    [ zakat_path, breakdown_zakat_path, new_zakat_gold_price_path, edit_zakat_profile_path, new_zakat_receivable_path ].each do |path|
      get path
      assert_response :success, path
    end

    investment = zakat_account(Investment, name: "Brokerage")
    get edit_investment_path(investment)
    assert_select "[data-testid='zakat-holding-intent']"

    loan = zakat_account(OtherAsset, name: "Loan to Sami", subtype: "receivable")
    get edit_other_asset_path(loan)
    assert_select "select[name='account[accountable_attributes][zakat_debt_status]']"
  end

  test "shows the result, the hawl and the timeline" do
    get zakat_url

    assert_response :success
    assert_select "h1", "Zakat"
    assert_includes response.body, "Zakat due"
    assert_select "[data-controller='zakat-chart']"
    assert_select "a[href='#{breakdown_zakat_path}']:not([data-turbo-frame])"
  end

  test "shows the Zakat pages in Arabic, right to left, for an Arabic user" do
    @user.update!(locale: "ar")

    get zakat_url

    assert_response :success
    assert_select "h1", "الزكاة"
    assert_select "[dir='rtl']"
    assert_select "[data-testid='zakat-calendar-hint']", text: /اختر السنة الميلادية فقط.*وإلا فالأصل هو السنة الهجرية/

    get breakdown_zakat_url

    assert_includes response.body, "كيف انحسب المبلغ؟"
    assert_includes response.body, "نعتمد المذهب الحنفي في حساب الحول، ونبيّن مصدر كل قاعدة أخرى في تفاصيل الحاسبة"
  end

  test "the language button switches the Zakat pages to Arabic" do
    get zakat_url(zakat_locale: "ar")

    assert_select "h1", "الزكاة"
    assert_select "a[href*='zakat_locale=en']", "English"

    get breakdown_zakat_url

    assert_includes response.body, "كيف انحسب المبلغ؟"
  end

  test "the breakdown lists each account with its treatment and the rule sources" do
    get breakdown_zakat_url(date: Date.current)

    assert_response :success
    assert_includes response.body, "Cash"
    Zakat::Knowledge.entries.reject { |entry| entry.kind == "supporting" }.filter_map(&:url).each do |url|
      assert_select "a[href='#{url}']"
    end
    assert_includes response.body, Zakat::Knowledge.policy_version
  end

  test "the breakdown page groups what counted by kind and leaves out what did not" do
    start = Date.new(2024, 1, 1)
    car = zakat_account(Vehicle, name: "Family car")
    pension = zakat_account(Investment, name: "Pension")
    undecided = zakat_account(Investment, name: "Undecided shares")
    balances!(car, start => 30_000)
    balances!(pension, start => 40_000)
    balances!(undecided, start => 5_000)
    Zakat::HoldingIntent.create!(account: pension, intent: "long_term", effective_on: start)

    get breakdown_zakat_url(date: Date.current)

    assert_response :success
    assert_select "[data-testid='zakat-section-cash'] li", text: /Cash/
    assert_select "[data-testid='zakat-section-long_term_investments'] li", text: /Pension.*25%/m
    listed = css_select("[data-testid^='zakat-section-']").map(&:text).join
    assert_not_includes listed, "Family car"
    assert_not_includes listed, "Undecided shares"
  end

  test "the hawl calendar can be switched to the Gregorian year from the Zakat page" do
    get zakat_url
    assert_select "[data-testid='zakat-hawl-calendar'] a[aria-current='true']", text: "Hijri year · 2.5%"
    assert_select "[data-testid='zakat-calendar-hint']", text: /Gregorian year only if your accounts are kept by the Gregorian year.*Hijri year is the rule/

    patch zakat_hawl_calendar_url(calendar: "gregorian")
    assert_redirected_to zakat_path
    assert_equal "gregorian", @user.reload.zakat_hawl_calendar.name

    # The Zakat page it lands on records the anniversaries again in the new calendar.
    assert_enqueued_with(job: Zakat::RecordAnniversariesJob, args: [ @user ]) { follow_redirect! }
    assert_select "[data-testid='zakat-hawl-calendar'] a[aria-current='true']", text: "Gregorian year · 2.577%"
    assert_select "[data-testid='zakat-hawl-calendar'] a[href='#{Zakat::Knowledge.find("gregorian_hawl").url}']"
    assert_select "[data-testid='zakat-calendar-hint']", count: 1

    get breakdown_zakat_url
    assert_includes response.body, %(Zakat (<bdi dir="ltr">2.577%</bdi>))

    patch zakat_hawl_calendar_url(calendar: "julian")
    assert_equal "gregorian", @user.reload.zakat_hawl_calendar.name
  end

  test "the Zakat card steps through each hawl, and the chart marks where it starts and ends" do
    hawls = zakat_report.hawls
    first = hawls.first
    assert first.completed

    get zakat_url(hawl: first.key, period: "hawl")

    assert_response :success
    card = css_select("[data-testid='zakat-summary']").first.text
    assert_includes card, Money.new(first.zakat_due, "USD").format
    assert_includes card, Money.new(first.net, "USD").format
    assert_select "[data-testid='zakat-hawl-details'] [data-testid='zakat-hawl-section-cash']", text: /Cash/
    assert_select "[data-testid='zakat-hawl-previous']", count: 0
    assert_select "[data-testid='zakat-hawl-next'][href=?]", zakat_path(hawl: hawls.second.key, period: "hawl")

    chart = JSON.parse(css_select("[data-controller='zakat-chart']").first["data-zakat-chart-data-value"])
    markers = chart["events"].map { |event| [ event["date"], event["type"] ] }
    assert_equal [ [ first.started_on.iso8601, "hawl_start" ], [ first.ends_on.iso8601, "hawl_end" ] ], markers.first(2)
    assert chart["points"].last["date"] < hawls.second.ends_on.iso8601, "the chart covers the chosen hawl, not the next one"

    get zakat_url(hawl: hawls.last.key, period: "hawl")
    assert_select "[data-testid='zakat-hawl-next']", count: 0
    assert_select "[data-testid='zakat-summary']", text: /Current hawl/
  end

  test "the year picker opens a hawl by the year it completes, with its chart from start to anniversary" do
    hawl = zakat_report.hawls.first

    get zakat_url(period: "hawl-#{hawl.key}")

    assert_select "[data-testid='zakat-hawl-year'] button", text: /#{hawl.ends_on.year}/
    points = JSON.parse(css_select("[data-controller='zakat-chart']").first["data-zakat-chart-data-value"])["points"]
    assert_equal hawl.ends_on.iso8601, points.last["date"]
    assert points.first["date"] >= hawl.started_on.iso8601
  end

  test "a year with no completed hawl opens with no Zakat and that year's chart" do
    get zakat_url(period: "year-2020")

    assert_response :success
    assert_select "[data-testid='zakat-gap-year']", text: /#{Regexp.escape(Money.new(0, "USD").format)}.*No hawl reached its anniversary in 2020/m
    assert_select "[data-testid='zakat-hawl-year'] button", text: /2020/
  end

  test "paying a hawl's Zakat records one expense from the chosen cash account and marks the hawl paid" do
    hawl = zakat_report.hawls.find { |candidate| candidate.completed && candidate.status == Zakat::Report::STATUS_DUE }
    params = { zakat_payment: { account_id: @cash.id, amount: hawl.zakat_due, paid_on: hawl.ends_on, idempotency_key: SecureRandom.uuid } }

    get zakat_url(hawl: hawl.key, period: "hawl")
    assert_select "[data-testid='zakat-hawl-pay'][href=?]", new_zakat_payment_path(hawl: hawl.key)

    assert_difference "Entry.count", 1 do
      post zakat_payments_url(hawl: hawl.key), params: params
      post zakat_payments_url(hawl: hawl.key), params: params
    end
    assert_redirected_to zakat_path(hawl: hawl.key, period: "hawl")

    entry = @cash.entries.order(:created_at).last
    assert_equal hawl.zakat_due, entry.amount
    assert_equal hawl.ends_on, entry.date
    assert_equal entry, @user.reload.zakat_payment_for(hawl.started_on)

    get zakat_url(hawl: hawl.key, period: "hawl")
    assert_select "[data-testid='zakat-hawl-paid']"
    assert_select "[data-testid='zakat-hawl-pay']", count: 0
  end

  test "Zakat can't be paid from another family's account or for a hawl that isn't due" do
    hawl = zakat_report.hawls.find(&:completed)

    assert_no_difference "Entry.count" do
      post zakat_payments_url(hawl: hawl.key), params: { zakat_payment: { account_id: accounts(:depository).id, amount: 10,
                                                                          paid_on: Date.current, idempotency_key: SecureRandom.uuid } }
    end
    assert_response :unprocessable_entity

    get new_zakat_payment_url(hawl: zakat_report.hawls.last.key)
    assert_response :not_found
  end

  test "a due Zakat sits beside the wealth and nisab of its own anniversary" do
    balances!(@cash, Date.current => 50_000)
    report = zakat_report
    anniversary = report.due_anniversary
    assert anniversary, "the setup should leave a completed hawl with Zakat due"

    get zakat_url

    card = response.body[/Zakat due.*?Hawl started/m]
    assert_includes card, Money.new(anniversary.zakat_due, "USD").format
    assert_includes card, Money.new(anniversary.net, "USD").format
    assert_includes card, Money.new(anniversary.nisab, "USD").format
    shown_date = card[/Due since the anniversary on <bdi dir="ltr">(.*?)<\/bdi>/, 1]
    assert_includes card, %(Net zakatable wealth on <bdi dir="ltr">#{shown_date}</bdi>)
    assert_includes card, %(Nisab (85 g of gold) on <bdi dir="ltr">#{shown_date}</bdi>)
    assert_not_includes card, Money.new(50_000, "USD").format
    assert_equal anniversary.zakat_due, (anniversary.net * Zakat::Rules::ZAKAT_RATE).round(2)

    get breakdown_zakat_url
    assert_includes response.body, Money.new(anniversary.zakat_due, "USD").format
    assert_includes response.body, Money.new(anniversary.net, "USD").format
  end

  test "the automatic gold price is labelled as the spot price, with a local price as the override" do
    get zakat_url
    assert_includes response.body, "per gram, international spot price"

    get breakdown_zakat_url
    assert_includes response.body, "This is the international spot price, not a local shop price."
    assert_select "a[href^='#{new_zakat_gold_price_path}']"
    assert_includes response.body, "Frankfurter (spot gold, XAU)"

    @family.gold_prices.create!(source: "manual", source_reference: "Hebron gold market", quoted_on: zakat_report.assessment_date,
                                currency: "USD", karat: 24, price_per_gram: 110, retrieved_at: Time.current)

    get zakat_url
    assert_includes response.body, "per gram, the local price you entered"
    assert_not_includes response.body, "international spot price"

    get breakdown_zakat_url
    assert_includes response.body, "Hebron gold market"
    assert_not_includes response.body, "This is the international spot price"
  end

  test "timeline filters change only what is shown, never the result" do
    get zakat_url
    summary = response.body[/Net zakatable wealth.*?Nisab/m]
    chart = css_select("[data-controller='zakat-chart']").first["data-zakat-chart-data-value"]

    get zakat_url(period: "2025")

    assert_response :success
    assert_equal summary, response.body[/Net zakatable wealth.*?Nisab/m]
    assert_not_equal chart, css_select("[data-controller='zakat-chart']").first["data-zakat-chart-data-value"]
  end

  test "records a lending once even when the form is submitted twice" do
    params = { zakat_lending: { source_account_id: @cash.id, borrower_name: "Sami", amount: 500,
                                lent_on: Date.current, idempotency_key: SecureRandom.uuid } }

    assert_difference "Transfer.count", 1 do
      post zakat_receivables_url, params: params
      post zakat_receivables_url, params: params
    end
    assert_redirected_to zakat_path
  end

  test "can't record a repayment on another family's loan" do
    other = families(:dylan_family).accounts.create!(
      name: "Their loan", owner: users(:family_admin), currency: "USD", balance: 100, status: "active",
      accountable: OtherAsset.new(subtype: "receivable")
    )

    get new_zakat_receivable_repayment_url(other)

    assert_response :not_found
  end

  test "can't lend from another family's account" do
    assert_no_difference [ "Transfer.count", "Account.count" ] do
      post zakat_receivables_url, params: { zakat_lending: { source_account_id: accounts(:depository).id, borrower_name: "Sami",
                                                             amount: 500, lent_on: Date.current, idempotency_key: SecureRandom.uuid } }
    end

    assert_response :unprocessable_entity
  end

  test "saves a manual gold price for the family with its source" do
    post zakat_gold_prices_url, params: { gold_price: { quoted_on: Date.current, currency: "USD", price_per_gram: 120,
                                                        source_reference: "Local market" } }

    quote = @family.gold_prices.find_by!(quoted_on: Date.current, source: "manual")
    assert_equal BigDecimal("120"), quote.price_per_gram
    assert_equal "Local market", quote.source_reference
  end

  test "saves a known hawl start" do
    patch zakat_profile_url, params: { zakat_profile: { known_hawl_started_on: "2023-05-01" } }

    assert_equal Date.new(2023, 5, 1), @user.reload.zakat_profile.known_hawl_started_on
  end

  test "page, breakdown and chat facts show the same amount and policy version" do
    report = Zakat::Report.new(user: @user)
    amount = Money.new(report.headline_zakat, report.currency).format
    book = Assistant::Zakat::AmountBook.new(currency: report.currency)
    facts = Assistant::Zakat::Facts.new(report: report, date: report.assessment_date, book: book).to_h

    get zakat_url
    assert_includes response.body, amount

    get breakdown_zakat_url
    assert_includes response.body, amount

    assert_equal amount, book.value(facts[:zakat]).format
    assert_equal report.policy_version, facts[:policy_version]
  end

  test "ask about my Zakat opens a chat about the page's assessment" do
    User.any_instance.stubs(:ai_enabled?).returns(true)
    date = Zakat::Report.new(user: @user).assessment_date

    get zakat_url
    assert_select "a[href='#{new_chat_path(zakat_date: date.iso8601)}']", text: "Ask about my Zakat"

    get new_chat_url(zakat_date: date.iso8601)
    assert_select "input[name='chat[zakat_date]'][value='#{date.iso8601}']"

    assert_difference "Chat.count", 1 do
      post chats_url, params: { chat: { content: "Why this amount?", zakat_date: date.iso8601 } }
    end
    assert_equal({ "date" => date.iso8601 }, @user.chats.find_by!(title: "Why this amount?").zakat_context)
  end

  test "a future date opens an ordinary chat" do
    User.any_instance.stubs(:ai_enabled?).returns(true)

    post chats_url, params: { chat: { content: "Hi", zakat_date: (Date.current + 1.day).iso8601 } }

    assert_nil @user.chats.find_by!(title: "Hi").zakat_context
  end

  test "the same Zakat question submitted twice is sent once" do
    User.any_instance.stubs(:ai_enabled?).returns(true)
    chat = @user.chats.create!(title: "Zakat", zakat_context: { "date" => Date.current.iso8601 })

    assert_difference "UserMessage.count", 1 do
      post chat_messages_url(chat), params: { message: { content: "How much do I owe?" } }
      post chat_messages_url(chat), params: { message: { content: "How much do I owe?" } }
    end
  end

  test "another user's Zakat chat can't be read, written or retried" do
    User.any_instance.stubs(:ai_enabled?).returns(true)
    other = users(:family_admin).chats.create!(title: "Zakat", zakat_context: { "date" => Date.current.iso8601 })

    get chat_url(other)
    assert_response :not_found

    assert_no_difference "Message.count" do
      post chat_messages_url(other), params: { message: { content: "Show me their Zakat" } }
    end
    assert_response :not_found

    post retry_chat_url(other)
    assert_response :not_found
  end
end
