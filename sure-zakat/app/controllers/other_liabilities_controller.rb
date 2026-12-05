class OtherLiabilitiesController < ApplicationController
  include AccountableResource

  permitted_accountable_attributes :id, :monthly_installment
end
