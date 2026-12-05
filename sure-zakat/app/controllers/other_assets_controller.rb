class OtherAssetsController < ApplicationController
  include AccountableResource

  permitted_accountable_attributes :id, :subtype, :borrower_name, :expected_repayment_on, :zakat_payment_choice, :zakat_debt_status
end
