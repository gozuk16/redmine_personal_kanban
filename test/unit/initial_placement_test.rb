# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# ボードを作ったときの配置（設計メモ 4.21）。
class InitialPlacementTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :enabled_modules,
           :trackers, :projects_trackers, :issue_statuses, :enumerations, :issues, :custom_fields,
           :custom_fields_projects, :custom_fields_trackers, :custom_values, :time_entries, :groups_users

  # project 1 > 3、1 > 5 > 6。status 5・6 は終了。
  def setup
    Issue.where(project_id: Project.find(1).self_and_descendants.select(:id)).update_all(assigned_to_id: nil)
  end

  def placement
    RedminePersonalKanban::InitialPlacement
  end

  def board(project_id = 1, **attrs)
    PersonalKanbanBoard.create!({
      project_id: project_id, columns_count: 2, week_start: 1,
      lanes: %w[next wip done back].map { |key| { 'key' => key, 'name' => key } },
      default_lane_key: 'next', in_progress_lane_key: 'wip', closed_lane_key: 'done', in_progress_status_ids: [2]
    }.merge(attrs))
  end

  def issue(**attrs)
    Issue.generate!({ project_id: 1, tracker_id: 1, status_id: 1, done_ratio: 0 }.merge(attrs))
  end

  # {[user_id, lane_key] => [issue_id, ...]}（position の順）
  def placed(board)
    PersonalKanbanPosition.where(board_project_id: board.project_id).order(:user_id, :lane_key, :position)
                          .group_by { |p| [p.user_id, p.lane_key] }.transform_values { |ps| ps.map(&:issue_id) }
  end

  def test_new_issues_go_to_new_issue_lane_in_id_order
    b = board
    earlier = issue(assigned_to_id: 2)
    later = issue(assigned_to_id: 2)
    earlier.update_columns(updated_on: 1.day.from_now) # 新規チケットの枠は更新日に関係なく # の昇順

    count = placement.write!(b)

    assert_equal({ [2, 'next'] => [earlier.id, later.id] }, placed(b))
    assert_equal 2, count
  end

  def test_in_progress_issues_go_to_in_progress_lane_newest_first
    b = board
    old = issue(assigned_to_id: 2, status_id: 2)
    new = issue(assigned_to_id: 2, done_ratio: 30)
    logged = issue(assigned_to_id: 2)
    TimeEntry.generate!(issue: logged, hours: 1)
    old.update_columns(updated_on: 3.days.ago)
    new.update_columns(updated_on: 1.day.ago)
    logged.update_columns(updated_on: 2.days.ago)

    placement.write!(b)

    assert_equal({ [2, 'wip'] => [new.id, logged.id, old.id] }, placed(b))
  end

  # 1 つの枠が 2 つの役割を持つときは、役割の順（新規 → 進行中）に並べ、その中をそれぞれの並び順にする（Q3 の A）
  def test_in_progress_issues_follow_new_issues_when_in_progress_lane_is_blank
    b = board(in_progress_lane_key: nil)
    started_old = issue(assigned_to_id: 2, done_ratio: 30)
    started_new = issue(assigned_to_id: 2, done_ratio: 30)
    fresh = issue(assigned_to_id: 2)
    started_old.update_columns(updated_on: 2.days.ago)
    started_new.update_columns(updated_on: 1.day.ago)

    placement.write!(b)

    assert_equal({ [2, 'next'] => [fresh.id, started_new.id, started_old.id] }, placed(b))
  end

  def test_sort_orders_of_board_are_used
    b = board(default_sort_order: 'updated_on_asc', in_progress_sort_order: 'id_desc')
    newer = issue(assigned_to_id: 2)
    older = issue(assigned_to_id: 2)
    first_started = issue(assigned_to_id: 2, status_id: 2)
    second_started = issue(assigned_to_id: 2, status_id: 2)
    newer.update_columns(updated_on: 1.day.ago)
    older.update_columns(updated_on: 3.days.ago)

    placement.write!(b)

    assert_equal({ [2, 'next'] => [older.id, newer.id], [2, 'wip'] => [second_started.id, first_started.id] },
                 placed(b))
  end

  def test_id_desc_puts_larger_numbers_first
    b = board(default_sort_order: 'id_desc')
    issues = Array.new(2) { issue(assigned_to_id: 2) }

    placement.write!(b)

    assert_equal({ [2, 'next'] => issues.map(&:id).reverse }, placed(b))
  end

  # 更新日が同じなら、昇順でも降順でも # の昇順
  def test_issues_updated_at_the_same_time_are_in_id_order_for_both_directions
    %w[updated_on_asc updated_on_desc].each do |order|
      PersonalKanbanPosition.delete_all
      b = PersonalKanbanBoard.find_by(project_id: 1) || board
      b.update!(default_sort_order: order)
      issues = Array.new(2) { issue(assigned_to_id: 2) }
      Issue.where(id: issues.map(&:id)).update_all(updated_on: 1.day.ago.change(usec: 0))
      Issue.where.not(id: issues.map(&:id)).where(project_id: 1).update_all(assigned_to_id: nil)

      placement.write!(b)

      assert_equal({ [2, 'next'] => issues.map(&:id) }, placed(b), order)
    end
  end

  def test_closed_and_unassigned_issues_are_not_written
    b = board
    issue(assigned_to_id: 2, status_id: 5, done_ratio: 50)
    issue

    assert_equal 0, placement.write!(b)
    assert_empty placed(b)
  end

  def test_issues_of_descendant_projects_are_written_but_not_of_other_projects
    b = board
    child = issue(project_id: 5, assigned_to_id: 2)
    grandchild = issue(project_id: 6, assigned_to_id: 2)
    issue(project_id: 2, assigned_to_id: 2)

    placement.write!(b)

    assert_equal({ [2, 'next'] => [child.id, grandchild.id] }, placed(b))
  end

  def test_child_board_writes_only_its_subtree
    b = board(5)
    child = issue(project_id: 5, assigned_to_id: 2)
    grandchild = issue(project_id: 6, assigned_to_id: 2)
    issue(project_id: 1, assigned_to_id: 2)

    placement.write!(b)

    assert_equal({ [2, 'next'] => [child.id, grandchild.id] }, placed(b))
  end

  def test_group_assignee_is_written
    b = board
    assigned = issue.tap { |i| i.update_columns(assigned_to_id: 10) } # グループ A Team（このプロジェクトでは担当者に選べない）

    placement.write!(b)

    assert_equal({ [10, 'next'] => [assigned.id] }, placed(b))
  end

  # 行にできるユーザー型のカスタムフィールドの値（複数値も）にも書く。担当者と同じ組は 1 件
  def user_field(**attrs)
    IssueCustomField.create!({ name: 'レビュアー', field_format: 'user', is_for_all: true, multiple: true,
                               tracker_ids: [1, 2, 3] }.merge(attrs))
  end

  def test_user_custom_field_values_are_written_without_duplicates
    b = board
    field = user_field
    target = issue(assigned_to_id: 2)
    target.custom_field_values = { field.id => %w[2 3] }
    target.save!

    count = placement.write!(b)

    assert_equal({ [2, 'next'] => [target.id], [3, 'next'] => [target.id] }, placed(b))
    assert_equal 2, count
  end

  def test_values_of_other_formats_and_missing_users_are_not_written
    b = board
    text = IssueCustomField.create!(name: 'メモ', field_format: 'string', is_for_all: true, tracker_ids: [1])
    field = user_field
    target = issue
    CustomValue.create!(customized: target, custom_field: text, value: '2')
    CustomValue.create!(customized: target, custom_field: field, value: '999')
    CustomValue.create!(customized: target, custom_field: field, value: '')

    assert_equal 0, placement.write!(b)
  end

  # 表示の行と同じく、チケットのトラッカーやプロジェクトで使えないフィールドの値は書かない
  def test_values_of_disabled_fields_are_not_written
    b = board
    by_tracker = user_field(name: 'トラッカー2だけ', tracker_ids: [2])
    by_project = user_field(name: 'プロジェクト2だけ', is_for_all: false, project_ids: [2])
    in_project = user_field(name: 'プロジェクト1', is_for_all: false, project_ids: [1])
    target = issue
    CustomValue.create!(customized: target, custom_field: by_tracker, value: '2')
    CustomValue.create!(customized: target, custom_field: by_project, value: '3')
    CustomValue.create!(customized: target, custom_field: in_project, value: '8')

    placement.write!(b)

    assert_equal({ [8, 'next'] => [target.id] }, placed(b))
  end

  def test_assignee_also_in_custom_field_is_written_once
    b = board
    field = user_field
    target = issue(assigned_to_id: 2)
    CustomValue.create!(customized: target, custom_field: field, value: '2')

    assert_equal 1, placement.write!(b)
    assert_equal({ [2, 'next'] => [target.id] }, placed(b))
  end

  def test_in_progress_issues_updated_at_the_same_time_are_in_id_order
    b = board
    issues = Array.new(2) { issue(assigned_to_id: 2, status_id: 2) }
    Issue.where(id: issues.map(&:id)).update_all(updated_on: 1.day.ago.change(usec: 0))

    placement.write!(b)

    assert_equal({ [2, 'wip'] => issues.map(&:id) }, placed(b))
  end

  def test_issues_of_archived_descendant_projects_are_not_written
    b = board
    issue(project_id: 5, assigned_to_id: 2)
    Project.where(id: [5, 6]).update_all(status: Project::STATUS_ARCHIVED)

    assert_equal 0, placement.write!(b)
  end

  # 削除のコールバックを通らずに残った位置があっても、規則の配置に揃える
  def test_write_replaces_left_positions_of_the_board
    b = board
    target = issue(assigned_to_id: 2)
    PersonalKanbanPosition.create!(board_project_id: 1, user_id: 2, issue_id: target.id, lane_key: 'back', position: 1)

    placement.write!(b)

    assert_equal({ [2, 'next'] => [target.id] }, placed(b))
  end

  # 置き直しは、ロックしたあとの（ほかの人が保存した）ボードの設定で書く
  def test_replace_uses_board_read_after_lock
    b = board
    target = issue(assigned_to_id: 2, status_id: 2)
    PersonalKanbanBoard.find(b.id).update!(in_progress_lane_key: 'back')

    placement.replace!(b)

    assert_equal({ [2, 'back'] => [target.id] }, placed(b))
  end

  # 件数の上限はなく、分けて書く
  def test_writes_in_batches
    b = board
    issues = Array.new(5) { issue(assigned_to_id: 2) }
    inserts = 0
    counter = ->(*, payload) { inserts += 1 if payload[:sql].match?(/\AINSERT INTO\W+personal_kanban_positions/i) }

    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { placement.write!(b, batch_size: 2) }

    assert_equal 3, inserts
    assert_equal({ [2, 'next'] => issues.map(&:id) }, placed(b))
  end

  def test_positions_have_timestamps
    b = board
    issue(assigned_to_id: 2)

    placement.write!(b)

    position = PersonalKanbanPosition.find_by!(board_project_id: 1)
    assert_not_nil position.created_at
    assert_not_nil position.updated_at
  end

  # 置き直し: そのボードの位置をすべて消し、作ったときと同じ配置を書く。ほかのボードの位置は消さない
  def test_replace_removes_positions_of_the_board_and_writes_again
    b = board
    other = board(2)
    target = issue(assigned_to_id: 2, done_ratio: 50)
    PersonalKanbanPosition.create!(board_project_id: 1, user_id: 2, issue_id: target.id, lane_key: 'back', position: 1)
    PersonalKanbanPosition.create!(board_project_id: 1, user_id: 3, issue_id: 1, lane_key: 'back', position: 1)
    PersonalKanbanPosition.create!(board_project_id: 2, user_id: 2, issue_id: 4, lane_key: 'next', position: 1)

    placement.replace!(b)

    assert_equal({ [2, 'wip'] => [target.id] }, placed(b))
    assert_equal({ [2, 'next'] => [4] }, placed(other))
  end
end
