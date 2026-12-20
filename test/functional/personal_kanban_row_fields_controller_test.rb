# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)
require 'minitest/mock'

# プロジェクト設定の「パーソナルカンバン」タブから、行にする項目を保存する（設計メモ 4.23）。
class PersonalKanbanRowFieldsControllerTest < Redmine::ControllerTest
  tests PersonalKanbanRowFieldsController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses,
           :custom_fields, :custom_fields_projects, :custom_fields_trackers

  def setup
    @project = Project.find(1)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:configure_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
  end

  def save(mode, value = nil, project: @project)
    params = { project_id: project.identifier, row_field_mode: mode }
    params[:row_field] = value if value
    patch :update, params: params
  end

  def setting(project_id = 1)
    PersonalKanbanProjectSetting.find_by(project_id: project_id)
  end

  def user_field(**attrs)
    IssueCustomField.create!({ name: 'レビュアー', field_format: 'user', is_for_all: true, trackers: Tracker.all }
                               .merge(attrs))
  end

  def test_custom_saves_row_field
    field = user_field

    save('custom', "cf_#{field.id}")

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    assert_equal "cf_#{field.id}", setting.row_field
    assert_nil setting.card_columns
  end

  def test_custom_keeps_card_columns
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: %w[tracker])

    save('custom', 'assigned_to')

    assert_equal 'assigned_to', setting.row_field
    assert_equal %w[tracker], setting.card_columns
  end

  # 選べるのは、ボード画面の選択肢と同じ（このプロジェクトで使えて、設定する人が見られるもの。Q2 の A）
  def test_custom_rejects_field_not_selectable
    unusable = user_field(is_for_all: false, projects: [Project.find(2)])
    hidden = user_field(name: '見えない', visible: false, role_ids: [2])

    invalid = ['cf_99999', "cf_#{unusable.id}", "cf_#{hidden.id}", 'nope', nil,
               ['assigned_to'], { 'a' => 'assigned_to' }]
    invalid.each do |value|
      save('custom', value)

      assert_response :unprocessable_entity, value.inspect
    end
    assert_nil setting
  end

  def test_inherit_clears_row_field_and_keeps_card_columns
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: %w[tracker], row_field: 'assigned_to')

    save('inherit')

    assert_nil setting.row_field
    assert_equal %w[tracker], setting.card_columns
  end

  def test_inherit_removes_setting_without_card_columns
    PersonalKanbanProjectSetting.create!(project_id: 1, row_field: 'assigned_to')

    save('inherit')

    assert_nil setting
  end

  def test_unknown_mode_is_rejected
    save('other', 'assigned_to')

    assert_response :unprocessable_entity
  end

  def test_child_saves_row_field_without_creating_board
    Project.find(5).enable_module!(:personal_kanban)

    save('custom', 'assigned_to', project: Project.find(5))

    assert_equal 'assigned_to', setting(5).row_field
    assert_not PersonalKanbanBoard.exists?(project_id: 5)
  end

  def test_save_is_forbidden_without_permission
    Role.find(1).remove_permission!(:configure_personal_kanban)

    save('custom', 'assigned_to')

    assert_response :forbidden
  end

  # 一意の検証に当たったら（ほかのユーザーが同時に作った）、1回だけ読み直して上書きする
  def test_save_retries_once_when_setting_was_created_concurrently
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: %w[tracker])
    calls = 0
    original = PersonalKanbanProjectSetting.method(:lock)
    stale = lambda do |*args|
      calls += 1
      calls == 1 ? PersonalKanbanProjectSetting.none : original.call(*args) # 1回目は、まだ作られていないように見える
    end
    PersonalKanbanProjectSetting.stub(:lock, stale) { save('custom', 'assigned_to') }

    assert_equal 2, calls
    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    assert_equal 'assigned_to', setting.row_field
    assert_equal %w[tracker], setting.card_columns
  end

  # 形の壊れたカードの項目は、ないものとみなして行にする項目を保存する
  def test_save_with_broken_card_columns
    PersonalKanbanProjectSetting.new(project_id: 1).tap { |s| s[:card_columns] = '{broken' }.save!(validate: false)

    save('custom', 'assigned_to')

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    assert_equal 'assigned_to', setting.row_field
    assert_nil setting[:card_columns]
  end
end
