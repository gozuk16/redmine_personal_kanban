# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# カードの開始日・期日の色（設計メモ 4.15）。前日・当日・過ぎた。
class DateUrgencyTest < ActiveSupport::TestCase
  fixtures :trackers, :issue_statuses

  WEDNESDAY = Date.new(2026, 12, 9)
  FRIDAY = Date.new(2026, 12, 11)

  def teardown
    Setting.clear_cache
  end

  # tracker 1 の既定のステータスは 1（New）。2 は Assigned、5 は Closed。
  def issue(status_id: 1, **dates)
    Issue.new(tracker: Tracker.find(1), status: IssueStatus.find(status_id), **dates)
  end

  def state(issue, column, today: WEDNESDAY)
    RedminePersonalKanban::DateUrgency.new(today).state(issue, column)
  end

  def test_due_date_states
    assert_equal :past, state(issue(due_date: WEDNESDAY - 1), :due_date)
    assert_equal :today, state(issue(due_date: WEDNESDAY), :due_date)
    assert_equal :eve, state(issue(due_date: WEDNESDAY + 1), :due_date)
    assert_nil state(issue(due_date: WEDNESDAY + 2), :due_date)
  end

  def test_due_date_is_colored_regardless_of_status_unless_closed
    assert_equal :past, state(issue(status_id: 2, due_date: WEDNESDAY - 1), :due_date)
    assert_nil state(issue(status_id: 5, due_date: WEDNESDAY - 1), :due_date)
    assert_nil state(issue(status_id: 5, due_date: WEDNESDAY), :due_date)
  end

  def test_no_date_has_no_state
    assert_nil state(issue, :due_date)
    assert_nil state(issue, :start_date)
  end

  # 開始日は、前日と当日はステータスに関係なく、過ぎたら未着手（トラッカーの既定のステータス）のときだけ
  def test_start_date_states
    assert_equal :eve, state(issue(status_id: 2, start_date: WEDNESDAY + 1), :start_date)
    assert_equal :today, state(issue(status_id: 2, start_date: WEDNESDAY), :start_date)
    assert_equal :past, state(issue(status_id: 1, start_date: WEDNESDAY - 3), :start_date)
    assert_nil state(issue(status_id: 2, start_date: WEDNESDAY - 3), :start_date)
    assert_nil state(issue(status_id: 5, start_date: WEDNESDAY), :start_date)
  end

  # 次の稼働日までが「前日」。本体の休業日（既定は土日）をまたぐ
  def test_eve_reaches_next_working_day_over_weekend
    with_settings non_working_week_days: %w[6 7] do
      assert_equal :eve, state(issue(due_date: FRIDAY + 1), :due_date, today: FRIDAY)
      assert_equal :eve, state(issue(due_date: FRIDAY + 3), :due_date, today: FRIDAY)
      assert_nil state(issue(due_date: FRIDAY + 4), :due_date, today: FRIDAY)
      assert_nil state(issue(due_date: WEDNESDAY + 2), :due_date)
    end
  end

  def test_eve_is_only_tomorrow_without_non_working_days
    with_settings non_working_week_days: [] do
      assert_equal :eve, state(issue(due_date: FRIDAY + 1), :due_date, today: FRIDAY)
      assert_nil state(issue(due_date: FRIDAY + 3), :due_date, today: FRIDAY)
    end
  end

  # 今日が休業日（土曜）なら、日・月が「前日」で、火は付かない
  def test_eve_when_today_is_non_working_day
    saturday = FRIDAY + 1
    with_settings non_working_week_days: %w[6 7] do
      assert_equal :today, state(issue(due_date: saturday), :due_date, today: saturday)
      assert_equal :eve, state(issue(due_date: saturday + 1), :due_date, today: saturday)
      assert_equal :eve, state(issue(due_date: saturday + 2), :due_date, today: saturday)
      assert_nil state(issue(due_date: saturday + 3), :due_date, today: saturday)
    end
  end

  # 日付型のカスタムフィールド（cf_N）など、開始日・期日以外には付けない
  def test_other_columns_have_no_state
    assert_nil state(issue(due_date: WEDNESDAY), :updated_on)
    field_id = 1
    assert_nil state(issue(due_date: WEDNESDAY), :"cf_#{field_id}")
  end

  def test_passed_start_date_without_tracker_is_not_colored
    assert_nil state(Issue.new(status: IssueStatus.find(1), start_date: WEDNESDAY - 1), :start_date)
  end
end
