require "test_helper"

class ZakatHelperTest < ActionView::TestCase
  include ApplicationHelper

  test "the year picker lists each hawl by the year it completes, newest first, and the years between with no Zakat" do
    hawls = [
      hawl(Date.new(2015, 11, 24), Date.new(2016, 11, 12)),
      hawl(Date.new(2016, 11, 12), Date.new(2017, 11, 1)),
      hawl(Date.new(2019, 3, 28), Date.new(2020, 3, 17)),
      hawl(Date.new(2020, 3, 17), Date.new(2021, 3, 6), completed: false)
    ]

    assert_equal [
      [ "hawl-2020-03-17", "2021 · current hawl" ],
      [ "hawl-2019-03-28", "2020" ],
      [ "year-2019", "2019 · no Zakat" ],
      [ "year-2018", "2018 · no Zakat" ],
      [ "hawl-2016-11-12", "2017" ],
      [ "hawl-2015-11-24", "2016" ]
    ], zakat_hawl_options(hawls)
  end

  private
    def hawl(started_on, ends_on, completed: true)
      Zakat::Report::Hawl.new(started_on: started_on, ends_on: ends_on, completed: completed, status: :due, net: 0, nisab: 0, zakat_due: 0)
    end
end
