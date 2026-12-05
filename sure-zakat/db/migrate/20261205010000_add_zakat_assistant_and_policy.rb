class AddZakatAssistantAndPolicy < ActiveRecord::Migration[8.1]
  def up
    # The Zakat assessment a chat is about (as-of date, topic, referent).
    add_column :chats, :zakat_context, :jsonb
    # Policy version, as-of date and source ids an assistant answer rests on.
    add_column :messages, :zakat_grounding, :jsonb

    # Money owed to the user: pay its Zakat each year or defer until collected,
    # and whether the debt is acknowledged, unrecoverable or denied.
    add_column :other_assets, :zakat_payment_choice, :string
    add_column :other_assets, :zakat_debt_status, :string
    add_check_constraint :other_assets, "zakat_payment_choice IS NULL OR zakat_payment_choice IN ('annual', 'deferred')",
                         name: "other_assets_zakat_payment_choice"
    add_check_constraint :other_assets, "zakat_debt_status IS NULL OR zakat_debt_status IN ('acknowledged', 'unrecoverable', 'denied')",
                         name: "other_assets_zakat_debt_status"

    add_column :zakat_anniversaries, :policy_version, :string
    execute "UPDATE zakat_anniversaries SET policy_version = 'hanafi-2026-12-04' WHERE policy_version IS NULL"

    # Investments held long term replace the "rental" intent, which the approved
    # policy does not use for shares; crypto gets resale and network-use intents.
    remove_check_constraint :zakat_holding_intents, name: "zakat_holding_intents_intent"
    execute <<~SQL
      UPDATE zakat_holding_intents SET intent = 'long_term'
      FROM accounts
      WHERE accounts.id = zakat_holding_intents.account_id
        AND accounts.accountable_type = 'Investment'
        AND zakat_holding_intents.intent = 'rental'
    SQL
    add_check_constraint :zakat_holding_intents, "intent IN ('trade', 'rental', 'long_term', 'resale', 'network_use')",
                         name: "zakat_holding_intents_intent"
  end

  def down
    remove_check_constraint :zakat_holding_intents, name: "zakat_holding_intents_intent"
    execute "UPDATE zakat_holding_intents SET intent = 'rental' WHERE intent = 'long_term'"
    execute "DELETE FROM zakat_holding_intents WHERE intent IN ('resale', 'network_use')"
    add_check_constraint :zakat_holding_intents, "intent IN ('trade', 'rental')", name: "zakat_holding_intents_intent"

    remove_column :zakat_anniversaries, :policy_version
    remove_check_constraint :other_assets, name: "other_assets_zakat_debt_status"
    remove_check_constraint :other_assets, name: "other_assets_zakat_payment_choice"
    remove_column :other_assets, :zakat_debt_status
    remove_column :other_assets, :zakat_payment_choice
    remove_column :messages, :zakat_grounding
    remove_column :chats, :zakat_context
  end
end
