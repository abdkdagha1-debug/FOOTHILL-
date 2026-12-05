# Stores the anniversary results a user's records produce, superseding (not
# overwriting) any that changed since they were last stored.
class Zakat::RecordAnniversariesJob < ApplicationJob
  queue_as :default

  def perform(user)
    user.zakat_report.record_anniversaries!
  end
end
