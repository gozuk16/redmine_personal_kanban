# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 行のグループ（設計メモ 4.24）。表示中のプロジェクト → 祖先 → 全体設定 → 絞らない の順にたどる。
class RowGroupTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :groups_users

  # project 1 > 5 > 6。グループ 10（A Team）・11（B Team）、組み込みの 12・13
  def row_group
    RedminePersonalKanban::RowGroup
  end

  def set_row_group(project_id, value, **attrs)
    PersonalKanbanProjectSetting.create!(project_id: project_id, row_group: value, **attrs)
  end

  def test_options_are_none_and_groups_without_builtin_ones
    assert_equal [['(No filter)', 'none'], ['A Team', '10'], ['B Team', '11']], row_group.options
  end

  def test_default_is_none
    resolution = row_group.resolve(Project.find(6))

    assert_equal ['none', :default], [resolution.value, resolution.origin]
    assert_nil row_group.default_for(Project.find(6))
  end

  def test_nearest_setting_wins
    set_row_group(1, '10')
    set_row_group(5, '11')

    assert_equal Group.find(11), row_group.default_for(Project.find(6))
    assert_equal Group.find(10), row_group.default_for(Project.find(1))
  end

  # 「絞らない」を選んだ子は、親のグループを使わない
  def test_none_in_child_overrides_parent_group
    set_row_group(1, '10')
    set_row_group(5, 'none')

    resolution = row_group.resolve(Project.find(6))
    assert_equal ['none', :project, Project.find(5)], [resolution.value, resolution.origin, resolution.project]
    assert_nil row_group.default_for(Project.find(6))
  end

  # 行にする項目やカードの項目だけを持つ設定は、行のグループでは「親の設定を使う」
  def test_setting_without_row_group_is_skipped
    set_row_group(1, '10')
    set_row_group(5, nil, row_field: 'assigned_to')

    assert_equal Group.find(10), row_group.default_for(Project.find(5))
  end

  def test_global_setting_is_used_without_project_settings
    with_settings plugin_redmine_personal_kanban: { 'row_group' => '11' } do
      assert_equal :global, row_group.resolve(Project.find(5)).origin
      assert_equal Group.find(11), row_group.default_for(Project.find(5))
    end
  end

  def test_unreadable_global_setting_means_none
    ['', 'x', ['10'], '1a'].each do |value|
      with_settings plugin_redmine_personal_kanban: { 'row_group' => value } do
        assert_equal :default, row_group.resolve(Project.find(5)).origin, value.inspect
      end
    end
  end

  # 見つかったグループが消されていたり組み込みのグループだったりしたら、さらにたどらずに絞らない
  def test_group_not_usable_means_none
    with_settings plugin_redmine_personal_kanban: { 'row_group' => '10' } do
      set_row_group(1, '99999')
      assert_nil row_group.default_for(Project.find(1))

      PersonalKanbanProjectSetting.find_by(project_id: 1).update!(row_group: '12')
      assert_nil row_group.default_for(Project.find(1))
    end
  end

  def test_find_reads_only_usable_values
    assert_equal Group.find(10), row_group.find('10')
    [nil, '', 'none', '12', '13', '2', '99999', ['10'], 'x'].each do |value|
      assert_nil row_group.find(value), value.inspect
    end
  end

  def test_setting_accepts_only_none_or_id
    [nil, 'none', '10'].each do |value|
      assert PersonalKanbanProjectSetting.new(project_id: 1, row_group: value).valid?, value.inspect
    end
    ['', 'all', '1a'].each do |value|
      assert_not PersonalKanbanProjectSetting.new(project_id: 1, row_group: value).valid?, value.inspect
    end
  end
end
