# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class PersonalKanbanControllerTest < Redmine::ControllerTest
  tests PersonalKanbanController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses

  def setup
    @project = Project.find(1)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:view_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
  end

  def test_show_returns_board_for_member_with_permission
    get :show, params: { project_id: @project.identifier }

    assert_response :success
    assert_select 'div#personal-kanban'
    assert_select 'link[href*=?]', 'personal_kanban'
    assert_select 'script[src*=?]', 'personal_kanban'
  end

  def test_show_is_forbidden_without_permission
    Role.find(1).remove_permission!(:view_personal_kanban)

    get :show, params: { project_id: @project.identifier }

    assert_response :forbidden
  end

  def test_show_redirects_anonymous_user_to_login
    @request.session[:user_id] = nil

    get :show, params: { project_id: @project.identifier }

    assert_response :redirect
    assert_match %r{/login}, response.location
  end

  def test_project_menu_has_board_tab
    get :show, params: { project_id: @project.identifier }

    assert_select '#main-menu a.personal-kanban.selected'
  end

  def test_show_is_forbidden_when_module_is_disabled
    @project.disable_module!(:personal_kanban)

    get :show, params: { project_id: @project.identifier }

    assert_response :forbidden
  end
end
