# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 今日・昨日に更新されたチケットの印（設計メモ 4.30）。見る人のタイムゾーンの暦で決める。
class RecentUpdateTest < ActiveSupport::TestCase
  fixtures :users

  # 東京の 2026-12-23（水）10:00
  NOW = Time.utc(2026, 12, 23, 1, 0, 0)

  def user(time_zone)
    User.find(2).tap { |u| u.pref.time_zone = time_zone }
  end

  def state(updated_on, time_zone: 'Tokyo')
    travel_to(NOW) { RedminePersonalKanban::RecentUpdate.new(user(time_zone)).state(updated_on) }
  end

  def test_today_and_yesterday_in_time_zone_of_user
    assert_equal :today, state(Time.utc(2026, 12, 22, 15, 0)) # 東京では 12/23 0:00
    assert_equal :yesterday, state(Time.utc(2026, 12, 22, 14, 59)) # 東京では 12/22 23:59
    assert_equal :yesterday, state(Time.utc(2026, 12, 21, 15, 0)) # 東京では 12/22 0:00
    assert_nil state(Time.utc(2026, 12, 21, 14, 59)) # 東京では 12/21 23:59
  end

  # 暦の昨日。月曜でも、金曜の更新は昨日にしない
  def test_yesterday_is_calendar_day
    monday = Time.utc(2026, 12, 21, 1, 0) # 東京の月曜 10:00
    travel_to(monday) do
      recent = RedminePersonalKanban::RecentUpdate.new(user('Tokyo'))
      assert_equal :yesterday, recent.state(Time.utc(2026, 12, 20, 1, 0)) # 日曜
      assert_nil recent.state(Time.utc(2026, 12, 19, 1, 0)) # 金曜
    end
  end

  def test_other_time_zone_moves_the_day
    # 今は太平洋時間の 12/22 17:00。更新は太平洋時間では 12/21 2:00（昨日）、東京では 12/21 19:00（おととい）
    assert_equal :yesterday, state(Time.utc(2026, 12, 21, 10, 0), time_zone: 'Pacific Time (US & Canada)')
    assert_nil state(Time.utc(2026, 12, 21, 10, 0), time_zone: 'Tokyo')
  end

  # 時計のずれで未来の日時になっていても、今日として扱う
  def test_future_time_is_today
    assert_equal :today, state(Time.utc(2026, 12, 24, 1, 0))
  end

  def test_blank_updated_on_has_no_mark
    assert_nil state(nil)
  end
end
