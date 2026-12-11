# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class ClosedFilterTest < ActiveSupport::TestCase
  fixtures :users

  Filter = RedminePersonalKanban::ClosedFilter

  def board(**attrs)
    PersonalKanbanBoard.new({ closed_range_mode: 'days', closed_range_days: 7, week_start: 3 }.merge(attrs))
  end

  def test_default_is_board_range
    assert_equal 'board', Filter.find(nil).key
    assert_equal 'board', Filter.find('everything').key
    assert_equal 'all', Filter.find('all').key
  end

  def test_keys_are_unique
    keys = Filter::OPTIONS.map(&:key)

    assert_equal keys.uniq, keys
  end

  def test_board_range_label_describes_board_settings
    ::I18n.with_locale(:ja) do
      assert_equal 'ボード設定の範囲（直近 7 日）', Filter.find('board').label(board)
      assert_equal 'ボード設定の範囲（今週（水曜日始まり））', Filter.find('board').label(board(closed_range_mode: 'this_week'))
      assert_equal 'すべて', Filter.find('all').label(board)
    end
  end

  def test_board_range_conditions_start_at_midnight_in_time_zone_of_user
    user = User.find(2)
    user.pref.time_zone = 'Tokyo'
    travel_to(Time.utc(2026, 12, 9, 12, 0)) do # 東京では水曜 21:00
      conditions = Filter.find('board').conditions(board(closed_range_days: 1), user)

      assert_match(/is_closed = \? OR .*closed_on >= \?/, conditions.first)
      assert_equal false, conditions[1]
      assert_equal Time.utc(2026, 12, 8, 15, 0), conditions[2].utc # 東京の水曜 0:00
    end
  end

  def test_all_has_no_conditions
    assert_nil Filter.find('all').conditions(board, User.find(2))
  end
end
