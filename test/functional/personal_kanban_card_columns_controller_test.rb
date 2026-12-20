# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)
require 'minitest/mock'

# プロジェクト設定の「パーソナルカンバン」タブから、カードの項目を保存する（設計メモ 4.14）。
class PersonalKanbanCardColumnsControllerTest < Redmine::ControllerTest
  tests PersonalKanbanCardColumnsController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses,
           :custom_fields, :custom_fields_projects, :custom_fields_trackers

  def setup
    @project = Project.find(1)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:configure_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
  end

  def save(mode, columns = nil, project: @project)
    params = { project_id: project.identifier, card_columns_mode: mode }
    params[:card_columns] = columns if columns
    patch :update, params: params
  end

  def saved_columns(project_id = 1)
    PersonalKanbanProjectSetting.find_by(project_id: project_id)&.card_columns
  end

  def test_custom_saves_selected_columns_in_order
    save('custom', %w[due_date tracker])

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    assert_equal %w[due_date tracker], saved_columns
  end

  def test_custom_drops_fixed_unknown_and_block_columns
    save('custom', %w[subject tracker nope description])

    assert_equal %w[tracker], saved_columns
  end

  # 何も選ばずに保存したら「項目なし」（親をたどらない。設計メモ 4.14）
  def test_custom_without_columns_saves_empty_list
    save('custom')

    assert_equal [], saved_columns
  end

  def test_inherit_removes_own_setting
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: %w[tracker])

    save('inherit', %w[priority])

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    assert_not PersonalKanbanProjectSetting.exists?(project_id: 1)
  end

  # 行にする項目の設定があれば、カードの項目だけを外して行は残す（設計メモ 4.23）
  def test_inherit_keeps_row_field
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: %w[tracker], row_field: 'assigned_to')

    save('inherit')

    setting = PersonalKanbanProjectSetting.find_by!(project_id: 1)
    assert_nil setting.card_columns
    assert_equal 'assigned_to', setting.row_field
  end

  def test_custom_updates_existing_setting
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: %w[tracker])

    save('custom', %w[priority])

    assert_equal %w[priority], saved_columns
    assert_equal 1, PersonalKanbanProjectSetting.where(project_id: 1).count
  end

  # 親のボードを借りている子でも、ボード設定を作らずにカードの項目だけを持てる
  def test_child_saves_columns_without_creating_board
    child = Project.find(5)
    child.enable_module!(:personal_kanban)

    save('custom', %w[tracker], project: child)

    assert_equal %w[tracker], saved_columns(5)
    assert_not PersonalKanbanBoard.exists?(project_id: 5)
  end

  # ほかのユーザーが同時に作成していたら、読み直して上書きする
  def test_concurrently_created_setting_is_overwritten
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: %w[tracker])
    calls = 0
    original = PersonalKanbanProjectSetting.method(:lock)
    stale = lambda do |*args|
      calls += 1
      calls == 1 ? PersonalKanbanProjectSetting.none : original.call(*args) # 1回目は、まだ作られていないように見える
    end

    PersonalKanbanProjectSetting.stub(:lock, stale) { save('custom', %w[priority]) }

    assert_equal 2, calls
    assert_equal %w[priority], saved_columns
    assert_equal 1, PersonalKanbanProjectSetting.where(project_id: 1).count
  end

  def test_unknown_mode_is_rejected_without_changes
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: %w[tracker])

    save('other', %w[priority])

    assert_response :unprocessable_entity
    assert_equal %w[tracker], saved_columns
  end

  def test_update_is_forbidden_without_permission
    Role.find(1).remove_permission!(:configure_personal_kanban)

    save('custom', %w[tracker])

    assert_response :forbidden
    assert_nil saved_columns
  end
end
