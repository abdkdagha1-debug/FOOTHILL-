# A family's Zakat settings that the records in Sure cannot supply.
class Zakat::Profile < ApplicationRecord
  self.table_name = "zakat_profiles"

  belongs_to :user

  validate :known_hawl_start_not_in_future

  private
    def known_hawl_start_not_in_future
      return if known_hawl_started_on.blank? || known_hawl_started_on <= Date.current

      errors.add(:known_hawl_started_on, :in_future)
    end
end
