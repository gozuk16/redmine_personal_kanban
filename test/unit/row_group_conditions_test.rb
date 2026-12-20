# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 行のグループの、チケットを取ってくる段階（SQL）の条件（設計メモ 4.24。PR 10）。
# 担当者の行は本体の「担当者のグループ」と同じ判定、カスタムフィールドの行は本体のカスタムフィールドのフィルターと同じ組み立て。
class RowGroupConditionsTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :groups_users, :members, :member_roles, :roles,
           :trackers, :projects_trackers, :issue_statuses, :enumerations, :enabled_modules,
           :custom_fields, :custom_fields_projects, :custom_fields_trackers, :custom_values

  def setup
    @admin = User.find(1)
    @jsmith = User.find(2) # project 1 の Manager（role 1）
    @dlopper = User.find(3)
    # dlopper（3）と rhill（4）がメンバー
    @group = Group.create!(lastname: '選択用').tap { |group| group.users << [@dlopper, User.find(4)] }
  end

  def new_issue(assigned_to: nil, project_id: 1, tracker_id: 1)
    Issue.generate!(project_id: project_id, tracker_id: tracker_id).tap do |issue|
      issue.update_column(:assigned_to_id, assigned_to&.id)
    end
  end

  def user_field(**attrs)
    IssueCustomField.create!({ name: 'レビュアー', field_format: 'user', multiple: true, is_for_all: true,
                               trackers: Tracker.all, visible: true }.merge(attrs))
  end

  def set_values(issue, field, values)
    values.each { |value| CustomValue.create!(customized: issue, custom_field: field, value: value) }
  end

  # issues のうち、条件に合うものの ID。本体の IssueQuery と同じく projects を結合する（見える範囲の条件が使う）
  def matched(issues, row_field, user: @admin, group: @group)
    conditions = RedminePersonalKanban::RowGroup.issue_conditions(group, row_field, user)
    Issue.joins(:project).where(id: issues.map(&:id)).where(conditions).order(:id).pluck(:id)
  end

  def test_assignee_rows_keep_members_and_group_itself
    member = new_issue(assigned_to: @dlopper)
    group_issue = new_issue(assigned_to: @group)
    other = new_issue(assigned_to: @jsmith)
    other_group = new_issue(assigned_to: Group.find(10))
    unassigned = new_issue

    assert_equal [member.id, group_issue.id],
                 matched([member, group_issue, other, other_group, unassigned], 'assigned_to')
  end

  def test_custom_field_rows_keep_issues_with_a_member_value
    field = user_field
    member = new_issue.tap { |issue| set_values(issue, field, ['3']) }
    both = new_issue.tap { |issue| set_values(issue, field, %w[2 4]) }
    other = new_issue.tap { |issue| set_values(issue, field, ['2']) }
    empty = new_issue.tap { |issue| set_values(issue, field, ['']) }
    none = new_issue(assigned_to: @dlopper)

    assert_equal [member.id, both.id], matched([member, both, other, empty, none], "cf_#{field.id}")
  end

  # 値は文字列なので、ID を文字列で比べる（"3" と "30" を取り違えない）。本体はユーザー型の値に正規の ID だけを
  # 入れるので、"03" のような値は入らない前提（行の組み立ては to_i で読むので、入っていれば 3 とみなす）
  def test_custom_field_values_are_compared_as_whole_strings
    field = user_field
    issue = new_issue.tap { |i| set_values(i, field, %w[30 03]) }

    assert_empty matched([issue], "cf_#{field.id}")
  end

  def test_custom_field_value_of_tracker_without_the_field_is_ignored
    field = user_field(trackers: [Tracker.find(1)])
    enabled = new_issue(tracker_id: 1).tap { |issue| set_values(issue, field, ['3']) }
    disabled = new_issue(tracker_id: 2).tap { |issue| set_values(issue, field, ['3']) }

    assert_equal [enabled.id], matched([enabled, disabled], "cf_#{field.id}")
  end

  def test_custom_field_value_of_project_without_the_field_is_ignored
    field = user_field(is_for_all: false, projects: [Project.find(1)])
    enabled = new_issue(project_id: 1).tap { |issue| set_values(issue, field, ['3']) }
    disabled = new_issue(project_id: 2).tap { |issue| set_values(issue, field, ['3']) }

    assert_equal [enabled.id], matched([enabled, disabled], "cf_#{field.id}")
  end

  # 見る人がそのチケットのプロジェクトでフィールドを見られなければ、値がないものとする（行は未割り当てで、隠れる）
  def test_custom_field_invisible_to_viewer_is_ignored
    field = user_field(visible: false, role_ids: [2]) # Developer だけ
    issue = new_issue(project_id: 1).tap { |i| set_values(i, field, ['3']) }

    assert_empty matched([issue], "cf_#{field.id}", user: @jsmith) # project 1 の Manager
    assert_equal [issue.id], matched([issue], "cf_#{field.id}", user: @dlopper) # project 1 の Developer
  end

  def test_group_without_members_matches_nothing
    empty = Group.create!(lastname: '空')
    field = user_field
    assigned = new_issue(assigned_to: empty)
    valued = new_issue.tap { |issue| set_values(issue, field, ['3']) }

    assert_equal [assigned.id], matched([assigned, valued], 'assigned_to', group: empty)
    assert_empty matched([assigned, valued], "cf_#{field.id}", group: empty)
  end

  def test_no_group_means_no_conditions
    assert_nil RedminePersonalKanban::RowGroup.issue_conditions(nil, 'assigned_to', @admin)
  end
end
