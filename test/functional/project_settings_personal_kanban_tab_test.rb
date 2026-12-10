# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# プロジェクト設定の「パーソナルカンバン」タブ。
class ProjectSettingsPersonalKanbanTabTest < Redmine::ControllerTest
  tests ProjectsController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :versions, :custom_fields, :custom_fields_projects, :custom_fields_trackers, :enumerations

  def setup
    [1, 5].each { |id| Project.find(id).enable_module!(:personal_kanban) }
    [1, 2].each { |id| Role.find(id).add_permission!(:configure_personal_kanban) }
    @request.session[:user_id] = 2 # jsmith: project 1 と子の project 5 のメンバー
  end

  def show_tab(project = 'ecookbook')
    get :settings, params: { id: project, tab: 'personal_kanban' }
  end

  def test_tab_shows_template_values_without_board
    with_settings start_of_week: '3' do
      show_tab
    end

    assert_response :success
    assert_select '#tab-personal_kanban'
    assert_select 'select[name=?] option[selected][value=?]', 'board[columns_count]', '4'
    assert_select 'input[name^=?][name$=?]', 'board[lanes]', '[name]', 8
    assert_select 'input[name=?][value=?]', 'board[lanes][2][name]', 'Closed (DONE)'
    assert_select 'select[name=?] option[selected]', 'board[closed_lane_key]', text: 'Closed (DONE)'
    assert_select 'input[type=radio][name=?][value=days][checked]', 'board[closed_range_mode]'
    assert_select 'input[name=?][value=?]', 'board[closed_range_days]', '7'
    assert_select 'select[name=?] option[selected][value=?]', 'board[week_start]', '3'
    assert_select '#tab-content-personal_kanban a[data-method=delete]', 0
  end

  def test_tab_shows_inherited_board
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => '親の枠' },
                                        { 'key' => 'aaaaaaa2', 'name' => '親の枠2' }])

    show_tab('private-child')

    assert_response :success
    assert_select '.personal-kanban-board-source', text: /eCookbook/
    assert_select 'input[name=?][value=?]', 'board[lanes][0][name]', '親の枠'
  end

  def test_tab_shows_delete_button_with_confirmation_for_own_board
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => 'a' }, { 'key' => 'aaaaaaa2', 'name' => 'b' }])

    show_tab

    assert_select '#tab-content-personal_kanban a[data-method=delete][data-confirm]' do |links|
      assert_match(/order/i, links.first['data-confirm'])
    end
  end

  def test_tab_is_hidden_without_permission
    Role.find(1).remove_permission!(:configure_personal_kanban)

    show_tab

    assert_select '#tab-personal_kanban', 0
  end

  def test_settings_page_opens_with_only_configure_permission
    Role.find(2).permissions.each { |p| Role.find(2).remove_permission!(p) }
    Role.find(2).add_permission!(:configure_personal_kanban)
    @request.session[:user_id] = 3 # dlopper: project 1 の Developer

    show_tab

    assert_response :success
    assert_select '#tab-personal_kanban'
  end
end
