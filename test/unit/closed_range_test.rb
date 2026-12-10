# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class ClosedRangeTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 12, 10) # 木曜日

  def start_date(mode, week_start: 1, days: 7)
    RedminePersonalKanban::ClosedRange.start_date(mode: mode, days: days, week_start: week_start, today: TODAY)
  end

  def test_days_includes_today
    assert_equal Date.new(2026, 12, 4), start_date('days', days: 7)
    assert_equal TODAY, start_date('days', days: 1)
  end

  def test_this_week_goes_back_to_week_start
    assert_equal Date.new(2026, 12, 7), start_date('this_week', week_start: 1)
    assert_equal Date.new(2026, 12, 9), start_date('this_week', week_start: 3)
    assert_equal Date.new(2026, 12, 4), start_date('this_week', week_start: 5)
    assert_equal Date.new(2026, 12, 6), start_date('this_week', week_start: 7)
  end

  def test_this_week_starts_today_when_today_is_week_start
    assert_equal TODAY, start_date('this_week', week_start: 4)
  end

  def test_default_week_start_uses_redmine_setting
    with_settings start_of_week: '3' do
      assert_equal 3, RedminePersonalKanban::ClosedRange.default_week_start
    end
  end

  def test_default_week_start_falls_back_to_language
    with_settings start_of_week: '' do
      ::I18n.with_locale(:en) do
        assert_equal 7, RedminePersonalKanban::ClosedRange.default_week_start
      end
      ::I18n.with_locale(:fr) do
        assert_equal 1, RedminePersonalKanban::ClosedRange.default_week_start
      end
    end
  end
end
