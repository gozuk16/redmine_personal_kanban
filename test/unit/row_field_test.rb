# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 行にする項目の既定値（設計メモ 4.23）。表示中のプロジェクト → 祖先 → 全体設定 → 担当者 の順にたどる。
class RowFieldTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :trackers, :projects_trackers,
           :custom_fields, :custom_fields_projects, :custom_fields_trackers

  # project 1 > 5 > 6
  def row_field
    RedminePersonalKanban::RowField
  end

  def user_field(name = 'レビュアー', **attrs)
    IssueCustomField.create!({ name: name, field_format: 'user', is_for_all: true, trackers: Tracker.all }.merge(attrs))
  end

  def set_row_field(project_id, value, card_columns: nil)
    PersonalKanbanProjectSetting.create!(project_id: project_id, row_field: value, card_columns: card_columns)
  end

  def admin
    User.find(1)
  end

  def test_default_is_assignee
    resolution = row_field.resolve(Project.find(6))

    assert_equal 'assigned_to', resolution.value
    assert_equal :default, resolution.origin
    assert_equal 'assigned_to', row_field.default_for(Project.find(6), admin)
  end

  def test_own_setting_wins_over_ancestors_and_global
    own = user_field('自分')
    parent = user_field('親')
    set_row_field(1, "cf_#{parent.id}")
    set_row_field(5, "cf_#{own.id}")

    with_settings plugin_redmine_personal_kanban: { 'row_field' => 'assigned_to' } do
      resolution = row_field.resolve(Project.find(5))

      assert_equal "cf_#{own.id}", resolution.value
      assert_equal [:project, Project.find(5)], [resolution.origin, resolution.project]
    end
  end

  def test_nearest_ancestor_setting_is_used
    parent = user_field
    set_row_field(1, "cf_#{parent.id}")

    resolution = row_field.resolve(Project.find(6))

    assert_equal "cf_#{parent.id}", resolution.value
    assert_equal Project.find(1), resolution.project
    assert_equal "cf_#{parent.id}", row_field.default_for(Project.find(6), admin)
  end

  # カードの項目だけを持つ設定は、行にする項目では「親の設定を使う」
  def test_setting_without_row_field_is_skipped
    parent = user_field
    set_row_field(1, "cf_#{parent.id}")
    set_row_field(5, nil, card_columns: %w[tracker])

    assert_equal "cf_#{parent.id}", row_field.resolve(Project.find(5)).value
  end

  def test_global_setting_is_used_without_project_settings
    field = user_field
    with_settings plugin_redmine_personal_kanban: { 'row_field' => "cf_#{field.id}" } do
      resolution = row_field.resolve(Project.find(5))

      assert_equal "cf_#{field.id}", resolution.value
      assert_equal :global, resolution.origin
    end
  end

  def test_unreadable_global_setting_means_assignee
    ['', 'nope', ['cf_1'], 'cf_x'].each do |value|
      with_settings plugin_redmine_personal_kanban: { 'row_field' => value } do
        assert_equal :default, row_field.resolve(Project.find(5)).origin, value.inspect
      end
    end
  end

  # 見つかった項目が表示中のプロジェクトで使えなければ、さらにたどらずに担当者（Q1 の A）
  def test_field_not_usable_in_project_falls_back_to_assignee
    global = user_field('全体')
    only_in_two = user_field('プロジェクト2だけ', is_for_all: false, projects: [Project.find(2)])
    set_row_field(1, "cf_#{only_in_two.id}")

    with_settings plugin_redmine_personal_kanban: { 'row_field' => "cf_#{global.id}" } do
      assert_equal 'assigned_to', row_field.default_for(Project.find(5), admin)
    end
  end

  def test_field_hidden_from_viewer_falls_back_to_assignee
    hidden = user_field(visible: false, role_ids: [2])
    set_row_field(1, "cf_#{hidden.id}")

    assert_equal 'assigned_to', row_field.default_for(Project.find(1), User.find(2)), 'jsmith は project 1 で Manager'
    assert_equal "cf_#{hidden.id}", row_field.default_for(Project.find(1), User.find(3)), 'dlopper は Developer'
  end

  def test_deleted_field_falls_back_to_assignee
    field = user_field
    set_row_field(1, "cf_#{field.id}")
    field.destroy

    assert_equal 'assigned_to', row_field.default_for(Project.find(1), admin)
  end

  # 全体設定で選べるのは、担当者と、すべてのプロジェクトで使うユーザー型のカスタムフィールド
  def test_global_options_are_assignee_and_user_fields_for_all_projects
    for_all = user_field('全体')
    user_field('一部', is_for_all: false, projects: [Project.find(1)])
    IssueCustomField.create!(name: '文字', field_format: 'string', is_for_all: true)

    assert_equal [%w[Assignee assigned_to], ['全体', "cf_#{for_all.id}"]], row_field.global_options
  end

  def test_setting_accepts_only_assignee_or_custom_field_value
    [nil, 'assigned_to', 'cf_12'].each do |value|
      assert PersonalKanbanProjectSetting.new(project_id: 1, row_field: value).valid?, value.inspect
    end
    ['', 'author', 'cf_', 'cf_1x'].each do |value|
      assert_not PersonalKanbanProjectSetting.new(project_id: 1, row_field: value).valid?, value.inspect
    end
  end

  # 形の壊れた値（検証を通らずに入ったもの）は飛ばして、さらに上をたどる
  def test_broken_value_is_skipped
    parent = user_field
    set_row_field(1, "cf_#{parent.id}")
    PersonalKanbanProjectSetting.new(project_id: 5, row_field: 'nope').save!(validate: false)

    assert_equal "cf_#{parent.id}", row_field.resolve(Project.find(5)).value
  end
end
