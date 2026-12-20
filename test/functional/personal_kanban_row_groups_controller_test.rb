# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# プロジェクト設定の「パーソナルカンバン」タブから、行のグループを保存する（設計メモ 4.24）。
class PersonalKanbanRowGroupsControllerTest < Redmine::ControllerTest
  tests PersonalKanbanRowGroupsController

  fixtures :projects, :users, :email_addresses, :groups_users, :roles, :members, :member_roles,
           :enabled_modules

  def setup
    @project = Project.find(1)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:configure_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
  end

  def save(mode, value = nil, project: @project)
    params = { project_id: project.identifier, row_group_mode: mode }
    params[:row_group] = value if value
    patch :update, params: params
  end

  def setting(project_id = 1)
    PersonalKanbanProjectSetting.find_by(project_id: project_id)
  end

  def test_custom_saves_group
    save('custom', '10')

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    assert_equal '10', setting.row_group
  end

  def test_custom_saves_none
    save('custom', 'none')

    assert_equal 'none', setting.row_group
  end

  def test_custom_rejects_unknown_or_builtin_group
    ['99999', '12', '13', '2', 'x', nil, ['10']].each do |value|
      save('custom', value)

      assert_response :unprocessable_entity, value.inspect
    end
    assert_nil setting
  end

  def test_inherit_clears_row_group_and_keeps_other_settings
    PersonalKanbanProjectSetting.create!(project_id: 1, row_field: 'assigned_to', row_group: '10')

    save('inherit')

    assert_nil setting.row_group
    assert_equal 'assigned_to', setting.row_field
  end

  def test_inherit_removes_setting_without_other_values
    PersonalKanbanProjectSetting.create!(project_id: 1, row_group: '10')

    save('inherit')

    assert_nil setting
  end

  def test_unknown_mode_is_rejected
    save('other', '10')

    assert_response :unprocessable_entity
  end

  def test_save_is_forbidden_without_permission
    Role.find(1).remove_permission!(:configure_personal_kanban)

    save('custom', '10')

    assert_response :forbidden
  end
end
