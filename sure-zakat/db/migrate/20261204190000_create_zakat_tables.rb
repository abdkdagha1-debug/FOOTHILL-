class CreateZakatTables < ActiveRecord::Migration[8.1]
  def change
    # Dated price of one gram of 24K gold. Provider quotes have no family;
    # a user-supplied observation belongs to the family that entered it.
    create_table :gold_prices, id: :uuid do |t|
      t.references :family, type: :uuid, foreign_key: true, null: true
      t.date :quoted_on, null: false
      t.decimal :price_per_gram, precision: 19, scale: 4, null: false
      t.string :currency, null: false
      t.integer :karat, null: false, default: 24
      t.string :source, null: false
      t.string :source_reference
      t.datetime :retrieved_at, null: false
      t.timestamps

      t.index %i[family_id source currency karat quoted_on],
              unique: true, nulls_not_distinct: true, name: "index_gold_prices_uniqueness"
      t.index %i[currency quoted_on]
      t.check_constraint "price_per_gram > 0", name: "gold_prices_positive_price"
      t.check_constraint "karat = 24", name: "gold_prices_24_karat_only"
    end

    # Why an investment or property is held, from a date onward. Rows are never
    # rewritten when intent changes, so past assessments keep their treatment.
    create_table :zakat_holding_intents, id: :uuid do |t|
      t.references :account, type: :uuid, foreign_key: true, null: false
      t.string :intent, null: false
      t.date :effective_on, null: false
      t.timestamps

      t.index %i[account_id effective_on], unique: true
      t.check_constraint "intent IN ('trade', 'rental')", name: "zakat_holding_intents_intent"
    end

    # Zakat is assessed per person, over the accounts that person counts in
    # their finances, so settings and results belong to a user.
    create_table :zakat_profiles, id: :uuid do |t|
      t.references :user, type: :uuid, foreign_key: true, null: false, index: { unique: true }
      # A hawl start the user knows from before their first record in Sure.
      t.date :known_hawl_started_on
      t.timestamps
    end

    # The result recorded at each hawl anniversary. A recalculation that changes
    # a past result supersedes the row instead of overwriting it.
    create_table :zakat_anniversaries, id: :uuid do |t|
      t.references :user, type: :uuid, foreign_key: true, null: false
      t.date :hawl_started_on, null: false
      t.date :anniversary_on, null: false
      t.string :status, null: false
      t.string :currency, null: false
      t.decimal :net_wealth, precision: 19, scale: 4
      t.decimal :nisab, precision: 19, scale: 4
      t.decimal :zakat_due, precision: 19, scale: 4
      t.jsonb :breakdown, null: false, default: {}
      t.datetime :computed_at, null: false
      t.datetime :superseded_at
      t.timestamps

      t.index %i[user_id anniversary_on], unique: true, where: "superseded_at IS NULL",
              name: "index_zakat_anniversaries_current"
      t.check_constraint "status IN ('due', 'below_nisab', 'insufficient_data')", name: "zakat_anniversaries_status"
    end

    # Money owed to the user is an OtherAsset with subtype "receivable".
    add_column :other_assets, :borrower_name, :string
    add_column :other_assets, :expected_repayment_on, :date

    # Installment for a liability Sure has no payment schedule for.
    add_column :other_liabilities, :monthly_installment, :decimal, precision: 19, scale: 4
  end
end
