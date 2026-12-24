# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 今日・昨日に更新されたチケットの印（設計メモ 4.30）。見る人のタイムゾーンの暦で決める。
# 更新日時に加えて、そのチケット自身の作業時間の日付（spent_on）が今日・昨日のものも対象にする。
class RecentUpdateTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :enabled_modules,
           :trackers, :projects_trackers, :issue_statuses, :enumerations, :issues, :time_entries

  # 東京の 2026-12-23（水）10:00
  NOW = Time.utc(2026, 12, 23, 1, 0, 0)
  TODAY = Date.new(2026, 12, 23)
  # 作業時間のないチケット（ID は使わない）
  Card = Struct.new(:id, :updated_on)

  def user(time_zone, id: 2)
    User.find(id).tap { |u| u.pref.time_zone = time_zone }
  end

  def state(updated_on, time_zone: 'Tokyo')
    travel_to(NOW) { RedminePersonalKanban::RecentUpdate.new(user(time_zone)).state(Card.new(nil, updated_on)) }
  end

  # 2 日前に更新したチケット。作業時間の日付だけで今日・昨日になるかを見る
  def old_issue
    Issue.generate!(project_id: 1).tap { |issue| issue.update_column(:updated_on, NOW - 2.days) }
  end

  def log_time(issue, spent_on, hours: 1, user: User.find(2))
    TimeEntry.generate!(issue: issue, spent_on: spent_on, hours: hours, user: user)
  end

  def recent(issues, viewer: user('Tokyo'), batch_size: RedminePersonalKanban::RecentUpdate::BATCH_SIZE)
    travel_to(NOW) { RedminePersonalKanban::RecentUpdate.new(viewer, issues.map(&:id), batch_size: batch_size) }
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
      result = RedminePersonalKanban::RecentUpdate.new(user('Tokyo'))
      assert_equal :yesterday, result.state(Card.new(nil, Time.utc(2026, 12, 20, 1, 0))) # 日曜
      assert_nil result.state(Card.new(nil, Time.utc(2026, 12, 19, 1, 0))) # 金曜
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

  # --- 作業時間の日付 ---

  def test_time_entry_spent_today_or_yesterday_marks_issue
    today, yesterday, older = Array.new(3) { old_issue }
    log_time(today, TODAY)
    log_time(yesterday, TODAY - 1)
    log_time(older, TODAY - 2)

    result = recent([today, yesterday, older])

    assert_equal [:today, TODAY], [result.state(today), result.spent_on(today)]
    assert_equal [:yesterday, TODAY - 1], [result.state(yesterday), result.spent_on(yesterday)]
    assert_equal [nil, nil], [result.state(older), result.spent_on(older)]
  end

  # 更新日時と作業時間の日付のうち、新しいほうで決める
  def test_later_of_update_and_time_entry_wins
    updated_yesterday = Issue.generate!(project_id: 1)
    updated_yesterday.update_column(:updated_on, NOW - 1.day)
    log_time(updated_yesterday, TODAY)
    updated_today = Issue.generate!(project_id: 1)
    updated_today.update_column(:updated_on, NOW)
    log_time(updated_today, TODAY - 1)

    result = recent([updated_yesterday, updated_today])

    assert_equal :today, result.state(updated_yesterday)
    assert_equal :today, result.state(updated_today)
    assert_equal TODAY - 1, result.spent_on(updated_today)
  end

  # マウスを載せたときに出す作業時間の日付は、印を決めたもの（更新日以上）だけ
  def test_marking_spent_on_is_time_entry_that_decides_mark
    by_time_entry, by_update, same_day, future_update = Array.new(4) { Issue.generate!(project_id: 1) }
    by_time_entry.update_column(:updated_on, NOW - 1.day)
    log_time(by_time_entry, TODAY)
    by_update.update_column(:updated_on, NOW)
    log_time(by_update, TODAY - 1)
    same_day.update_column(:updated_on, NOW)
    log_time(same_day, TODAY)
    future_update.update_column(:updated_on, NOW + 2.days) # 未来の更新日時は今日として扱う
    log_time(future_update, TODAY)

    result = recent([by_time_entry, by_update, same_day, future_update])

    assert_equal TODAY, result.marking_spent_on(by_time_entry)
    assert_nil result.marking_spent_on(by_update)
    assert_equal TODAY, result.marking_spent_on(same_day)
    assert_equal TODAY, result.marking_spent_on(future_update)
  end

  # 作業時間の日付は日付のまま比べる（タイムゾーンで動かさない）。未来の日付は対象にしない
  def test_future_time_entry_does_not_mark_issue
    issue = old_issue
    log_time(issue, TODAY + 1)

    result = recent([issue])

    assert_nil result.state(issue)
    assert_nil result.spent_on(issue)
  end

  def test_latest_time_entry_of_today_and_yesterday_is_used
    issue = old_issue
    log_time(issue, TODAY - 1)
    log_time(issue, TODAY)
    log_time(issue, TODAY + 1)

    assert_equal TODAY, recent([issue]).spent_on(issue)
  end

  # 進行中の判定（設計メモ 4.20）と同じく、0 時間の記録は作業時間として数えない
  def test_zero_hour_time_entry_does_not_mark_issue
    issue = old_issue
    log_time(issue, TODAY).update_column(:hours, 0) # 本体の generate! は 0 を 1.0 にするので、後で書き換える

    assert_nil recent([issue]).state(issue)
  end

  # 子チケットの作業時間は、親のチケットに数えない
  def test_time_entry_of_child_does_not_mark_parent
    parent = old_issue
    child = Issue.generate!(project_id: 1, parent_issue_id: parent.id)
    log_time(child, TODAY)
    parent.update_column(:updated_on, NOW - 2.days) # 子を作ると親の更新日時が変わるので戻す

    result = recent([parent, child])

    assert_nil result.state(parent)
    assert_equal :today, result.state(child)
  end

  # 見られない作業時間は数えない。作業時間の閲覧の権限がなければ、作業時間があることも分からない
  def test_time_entries_not_visible_to_viewer_are_ignored
    issue = old_issue
    log_time(issue, TODAY)
    Role.find(1).remove_permission!(:view_time_entries) # jsmith は project 1 の Manager（role 1）

    assert_nil recent([issue]).state(issue)
  end

  # 「自分の作業時間だけ見られる」ロールでは、自分の作業時間だけを数える
  def test_only_own_time_entries_count_with_own_visibility
    mine, others = Array.new(2) { old_issue }
    log_time(mine, TODAY)
    log_time(others, TODAY, user: User.find(3))
    Role.find(1).update!(time_entries_visibility: 'own')

    result = recent([mine, others])

    assert_equal :today, result.state(mine)
    assert_nil result.state(others)
  end

  # 作業時間はチケットごとに読まず、BATCH_SIZE 件ずつまとめて読む
  def test_time_entries_are_read_in_batches
    issues = Array.new(3) { old_issue }
    log_time(issues.last, TODAY)
    count = 0
    counter = ->(*, payload) { count += 1 if payload[:sql].match?(/FROM\W+time_entries\W/i) }

    result = nil
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
      result = recent(issues, batch_size: 2)
    end

    assert_equal 2, count
    assert_equal :today, result.state(issues.last)
  end

  def test_no_query_without_issues
    count = 0
    counter = ->(*, payload) { count += 1 if payload[:sql].match?(/FROM\W+time_entries\W/i) }

    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { recent([]) }

    assert_equal 0, count
  end
end
