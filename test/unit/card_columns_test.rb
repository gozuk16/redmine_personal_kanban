# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# カードの項目（設計メモ 4.14）。プロジェクトごとの設定と、たどる順。
class CardColumnsTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :enabled_modules,
           :trackers, :projects_trackers, :custom_fields, :custom_fields_projects, :custom_fields_trackers

  CardColumns = RedminePersonalKanban::CardColumns

  # project 1 > 5 > 6、project 1 > 3
  def setup
    User.current = User.find(1) # admin
  end

  def teardown
    User.current = nil
    Setting.clear_cache
  end

  def set_columns(project_id, names)
    PersonalKanbanProjectSetting.create!(project_id: project_id, card_columns: names)
  end

  def with_global(mode, names = nil, &block)
    with_settings(plugin_redmine_personal_kanban: { 'card_columns_mode' => mode, 'card_columns' => names }, &block)
  end

  # --- PersonalKanbanProjectSetting ---

  def test_setting_keeps_nil_and_empty_list_apart
    assert_nil PersonalKanbanProjectSetting.create!(project_id: 1).reload.card_columns
    assert_equal [], PersonalKanbanProjectSetting.create!(project_id: 3, card_columns: []).reload.card_columns
    setting = PersonalKanbanProjectSetting.create!(project_id: 5, card_columns: %w[tracker due_date])
    assert_equal %w[tracker due_date], setting.reload.card_columns
  end

  def test_setting_is_one_per_project
    set_columns(1, [])

    assert_not PersonalKanbanProjectSetting.new(project_id: 1, card_columns: []).valid?
  end

  def test_setting_rejects_list_that_is_not_strings
    setting = PersonalKanbanProjectSetting.new(project_id: 1)
    setting[:card_columns] = '{"a":1}'

    assert_not setting.valid?
    assert_nil setting.card_columns
  end

  def test_destroying_project_removes_its_setting
    set_columns(6, %w[tracker])

    Project.find(6).destroy

    assert_not PersonalKanbanProjectSetting.exists?(project_id: 6)
  end

  # --- resolve: たどる順 ---

  # 行にする項目だけを持つ行は、カードの項目では「親の設定を使う」（設計メモ 4.23）
  def test_setting_with_only_row_field_is_skipped
    set_columns(1, %w[tracker])
    PersonalKanbanProjectSetting.create!(project_id: 5, row_field: 'assigned_to')

    resolution = CardColumns.resolve(Project.find(5))

    assert_equal %w[tracker], resolution.names
    assert_equal Project.find(1), resolution.project
  end

  def test_own_setting_is_used
    set_columns(1, %w[tracker])
    set_columns(5, %w[due_date priority])

    resolution = CardColumns.resolve(Project.find(5))

    assert_equal %w[due_date priority], resolution.names
    assert_equal [:project, Project.find(5)], [resolution.origin, resolution.project]
  end

  def test_nearest_ancestor_setting_is_used
    set_columns(1, %w[tracker])
    set_columns(5, %w[due_date])

    assert_equal %w[due_date], CardColumns.resolve(Project.find(6)).names
    assert_equal %w[tracker], CardColumns.resolve(Project.find(3)).names
  end

  def test_empty_list_means_no_columns_and_stops_there
    set_columns(1, %w[tracker])
    set_columns(5, [])

    resolution = CardColumns.resolve(Project.find(6))

    assert_equal [], resolution.names
    assert_equal Project.find(5), resolution.project
  end

  # 検証を通らずに入った壊れた値は、設定がないものとして飛ばし、さらに上をたどる
  def test_broken_setting_is_skipped_and_ancestor_is_used
    set_columns(1, %w[tracker])
    PersonalKanbanProjectSetting.new(project_id: 5).tap { |s| s[:card_columns] = '"tracker"' }.save!(validate: false)

    resolution = CardColumns.resolve(Project.find(6))

    assert_equal [%w[tracker], Project.find(1)], [resolution.names, resolution.project]
  end

  def test_sibling_and_descendant_settings_are_ignored
    set_columns(3, %w[tracker])
    set_columns(6, %w[priority])

    with_global(nil) do
      assert_equal :core, CardColumns.resolve(Project.find(5)).origin
    end
  end

  def test_global_setting_is_used_without_project_settings
    with_global('custom', %w[priority tracker]) do
      resolution = CardColumns.resolve(Project.find(6))

      assert_equal %w[priority tracker], resolution.names
      assert_equal [:global, nil], [resolution.origin, resolution.project]
    end
  end

  def test_global_custom_without_columns_means_no_columns
    with_global('custom', nil) do
      resolution = CardColumns.resolve(Project.find(1))

      assert_equal [[], :global], [resolution.names, resolution.origin]
    end
  end

  def test_core_default_is_used_without_any_setting
    with_global('default', %w[priority]) do
      resolution = CardColumns.resolve(Project.find(1))

      assert_nil resolution.names
      assert_equal :core, resolution.origin
    end
  end

  def test_broken_global_setting_falls_back_to_core
    with_settings(plugin_redmine_personal_kanban: { 'card_columns_mode' => 'custom', 'card_columns' => 'tracker' }) do
      assert_equal :core, CardColumns.resolve(Project.find(1)).origin
    end
  end

  def test_resolve_for_parent_skips_own_setting
    set_columns(1, %w[tracker])
    set_columns(5, %w[due_date])

    assert_equal %w[tracker], CardColumns.resolve_parent(Project.find(5)).names
    with_global('custom', %w[priority]) do
      assert_equal :global, CardColumns.resolve_parent(Project.find(1)).origin
    end
  end

  # --- 選べる項目 ---

  def test_selectable_columns_are_inline_and_exclude_fixed_ones
    names = CardColumns.selectable(Project.find(1)).map(&:name)

    assert_includes names, :tracker
    assert_includes names, :assigned_to
    assert_empty names & %i[id subject status description last_notes]
  end

  def test_selectable_columns_of_project_have_only_its_custom_fields
    field = IssueCustomField.create!(name: '1だけ', field_format: 'string', is_for_all: false,
                                     projects: [Project.find(1)], trackers: Tracker.all)

    assert_includes CardColumns.selectable(Project.find(1)).map(&:name), :"cf_#{field.id}"
    assert_not_includes CardColumns.selectable(Project.find(3)).map(&:name), :"cf_#{field.id}"
    assert_includes CardColumns.selectable(nil).map(&:name), :"cf_#{field.id}"
  end

  def test_sanitize_keeps_order_and_drops_unknown_fixed_and_duplicate_names
    assert_equal %w[due_date tracker],
                 CardColumns.sanitize(['due_date', 'subject', 'nope', '', 'tracker', 'due_date', nil], Project.find(1))
    assert_equal [], CardColumns.sanitize(nil, Project.find(1))
  end
end
