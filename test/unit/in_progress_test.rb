# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 進行中の判定（設計メモ 4.20）。ボードを作ったときと置き直すときに使う（表示の置き場には使わない）。
class InProgressTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :enabled_modules,
           :trackers, :projects_trackers, :issue_statuses, :enumerations, :issues, :time_entries

  # issue_statuses の fixtures: 1 New, 2 Assigned, 3 Resolved, 4 Feedback, 5 Closed（終了）, 6 Rejected（終了）

  def in_progress
    RedminePersonalKanban::InProgress
  end

  def issue(**attrs)
    Issue.generate!({ project_id: 1, tracker_id: 1, status_id: 1, done_ratio: 0 }.merge(attrs))
  end

  def ids(issues, status_ids = [])
    in_progress.issue_ids(issues, status_ids)
  end

  # --- 進行中とみなすステータスの初期値 ---

  def test_default_status_ids_match_names_with_in_progress
    IssueStatus.find(2).update!(name: '進行中')
    IssueStatus.find(4).update!(name: 'Work In Progress')
    IssueStatus.find(6).update!(name: '進行中（終了）') # 終了のステータスは選ばない

    assert_equal [2, 4], in_progress.default_status_ids
  end

  def test_default_status_ids_are_empty_without_matching_names
    assert_equal [], in_progress.default_status_ids
  end

  def test_status_options_are_open_statuses_in_order
    assert_equal [1, 2, 3, 4], in_progress.status_options.map(&:id)
  end

  # --- 保存する値への整え方 ---

  def test_normalize_status_ids_keeps_existing_open_statuses_in_status_order
    assert_equal [2, 4], in_progress.normalize_status_ids(['', '4', '2', '4', '5', '999', 'x'])
  end

  def test_normalize_status_ids_from_blank_form_is_empty
    assert_equal [], in_progress.normalize_status_ids([''])
    assert_equal [], in_progress.normalize_status_ids('2') # 配列でなければ空
  end

  def test_normalize_status_ids_uses_default_for_nil
    IssueStatus.find(2).update!(name: '進行中')

    assert_equal [2], in_progress.normalize_status_ids(nil)
  end

  # --- 判定（OR） ---

  def test_status_treated_as_in_progress
    target = issue(status_id: 2)
    other = issue(status_id: 4)

    assert_equal Set[target.id], ids([target, other], [2])
  end

  def test_done_ratio_between_one_and_ninety_nine
    zero, one, almost, hundred = [0, 1, 99, 100].map { |ratio| issue(done_ratio: ratio) }

    assert_equal Set[one.id, almost.id], ids([zero, one, almost, hundred])
  end

  def test_time_logged_on_the_issue_itself
    logged = issue
    TimeEntry.generate!(issue: logged, hours: 1.5)
    zero = issue
    TimeEntry.generate!(issue: zero).update_column(:hours, 0) # 本体の generate! は 0 を 1.0 にするので、後で書き換える

    assert_equal Set[logged.id], ids([logged, zero, issue])
  end

  def test_time_logged_on_child_does_not_count_for_parent
    parent = issue
    child = issue(parent_issue_id: parent.id)
    TimeEntry.generate!(issue: child, hours: 2)

    assert_equal Set[child.id], ids([parent.reload, child])
  end

  # 新規（トラッカーの既定のステータス）でも、ほかの条件に当たれば進行中（ユーザー決定 Q-H）
  def test_default_status_with_progress_is_in_progress
    started = issue(status_id: 1, done_ratio: 30)

    assert_equal Set[started.id], ids([started], [2])
  end

  # 本体の設定で進捗率をステータスで決めるときは、ステータスの進捗率で判定する（Issue#done_ratio）
  def test_done_ratio_from_status_setting
    IssueStatus.find(4).update!(default_done_ratio: 40)
    feedback = issue(status_id: 4)

    with_settings(issue_done_ratio: 'issue_status') { assert_equal Set[feedback.id], ids([feedback.reload]) }
  end

  def test_normalize_status_ids_reads_only_decimal_digits
    assert_equal [], in_progress.normalize_status_ids(%w[0x2 2.0 +2])
  end

  def test_closed_issue_is_never_in_progress
    closed = issue(status_id: 5, done_ratio: 50)
    TimeEntry.generate!(issue: closed, hours: 1)

    assert_empty ids([closed], [5])
  end

  def test_no_issues
    assert_empty ids([])
  end

  # 作業時間はチケットの数によらず1回で読む
  def test_time_entries_are_read_at_once
    issues = Array.new(3) { issue }
    issues.each { |i| TimeEntry.generate!(issue: i, hours: 1) }
    count = 0
    counter = ->(*, payload) { count += 1 if payload[:sql].match?(/FROM\W+time_entries\W/i) }

    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { ids(issues) }

    assert_equal 1, count
  end

  def test_time_entries_are_read_in_batches
    issues = Array.new(3) { issue }
    TimeEntry.generate!(issue: issues.last, hours: 1)
    count = 0
    counter = ->(*, payload) { count += 1 if payload[:sql].match?(/FROM\W+time_entries\W/i) }

    result = nil
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
      result = in_progress.issue_ids(issues, [], batch_size: 2)
    end

    assert_equal 2, count
    assert_equal Set[issues.last.id], result
  end
end
