class OtherLiability < ApplicationRecord
  include Accountable

  validates :monthly_installment, numericality: { greater_than: 0 }, allow_nil: true

  class << self
    def color
      "#737373"
    end

    def icon
      "minus"
    end

    def classification
      "liability"
    end
  end
end
