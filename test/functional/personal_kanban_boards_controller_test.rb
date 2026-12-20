# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class PersonalKanbanBoardsControllerTest < Redmine::ControllerTest
  tests PersonalKanbanBoardsController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issues

  def setup
    @project = Project.find(1)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:configure_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
  end

  def lanes_param(pairs)
    pairs.map { |key, name| { key: key, name: name } }
  end

  def board_params(**overrides)
    {
      columns_count: '1',
      lanes: lanes_param([%w[aaaaaaa1 やる], %w[aaaaaaa2 済み]]),
      default_lane_key: 'aaaaaaa1', closed_lane_key: 'aaaaaaa2',
      closed_range_mode: 'this_week', closed_range_days: '7', week_start: '3'
    }.merge(overrides)
  end

  def create_board(project_id = 1)
    PersonalKanbanBoard.create!(
      project_id: project_id, columns_count: 2, week_start: 1, default_lane_key: 'aaaaaaa1',
      lanes: [%w[aaaaaaa1 a], %w[aaaaaaa2 b], %w[aaaaaaa3 c], %w[aaaaaaa4 d]].map { |k, n| { 'key' => k, 'name' => n } }
    )
  end

  def test_update_creates_board
    patch :update, params: { project_id: @project.identifier, board: board_params }

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    board = PersonalKanbanBoard.find_by!(project_id: 1)
    assert_equal %w[やる 済み], board.lanes.pluck('name')
    assert_equal %w[aaaaaaa1 aaaaaaa2], board.lane_keys
    assert_equal ['aaaaaaa2', 'this_week', 3], [board.closed_lane_key, board.closed_range_mode, board.week_start]
  end

  def test_update_changes_names_and_keeps_keys
    create_board
    lanes = lanes_param([%w[aaaaaaa1 A], %w[aaaaaaa2 B], %w[aaaaaaa3 C], %w[aaaaaaa4 D]])

    patch :update, params: { project_id: @project.identifier,
                             board: board_params(columns_count: '2', lanes: lanes, closed_lane_key: '') }

    board = PersonalKanbanBoard.find_by!(project_id: 1)
    assert_equal %w[A B C D], board.lanes.pluck('name')
    assert_equal %w[aaaaaaa1 aaaaaaa2 aaaaaaa3 aaaaaaa4], board.lane_keys
    assert_nil board.closed_lane_key
  end

  def test_update_with_fewer_columns_removes_right_column
    create_board
    lanes = lanes_param([%w[aaaaaaa1 a], %w[aaaaaaa2 b], %w[aaaaaaa3 c], %w[aaaaaaa4 d]])

    patch :update, params: { project_id: @project.identifier,
                             board: board_params(columns_count: '1', lanes: lanes, closed_lane_key: '') }

    assert_equal %w[aaaaaaa1 aaaaaaa3], PersonalKanbanBoard.find_by!(project_id: 1).lane_keys
  end

  def test_update_with_errors_shows_form_with_messages
    lanes = lanes_param([%w[aaaaaaa1 やる], ['aaaaaaa2', ' ']])

    patch :update, params: { project_id: @project.identifier, board: board_params(lanes: lanes) }

    assert_response :unprocessable_entity
    assert_select '#errorExplanation', text: /枠 の名前をすべて入力してください|Lanes must all have a name/
    assert_select 'input[name=?][value=?]', 'board[lanes][0][name]', 'やる'
    assert_not PersonalKanbanBoard.exists?(project_id: 1)
  end

  def test_update_reports_board_created_concurrently
    PersonalKanbanBoard.any_instance.stubs(:save).raises(ActiveRecord::RecordNotUnique)

    patch :update, params: { project_id: @project.identifier, board: board_params }

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    assert_predicate flash[:error], :present?
  end

  def test_destroy_removes_board_and_positions
    board = create_board
    PersonalKanbanPosition.create!(board_project_id: 1, user_id: 2, issue_id: 1, lane_key: 'aaaaaaa1', position: 1)

    delete :destroy, params: { project_id: @project.identifier }

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    assert_not PersonalKanbanBoard.exists?(board.id)
    assert_equal 0, PersonalKanbanPosition.count
  end

  def test_update_ignores_other_project_id_in_params
    patch :update, params: { project_id: @project.identifier, board: board_params.merge(project_id: '2') }

    assert PersonalKanbanBoard.exists?(project_id: 1)
    assert_not PersonalKanbanBoard.exists?(project_id: 2)
  end

  def test_update_with_non_hash_board_shows_errors
    patch :update, params: { project_id: @project.identifier, board: 'x' }

    assert_response :unprocessable_entity
    assert_not PersonalKanbanBoard.exists?(project_id: 1)
  end

  def test_update_is_forbidden_for_project_without_membership
    Project.find(3).enable_module!(:personal_kanban) # subproject1: jsmith はメンバーでない

    patch :update, params: { project_id: 'subproject1', board: board_params }

    assert_response :forbidden
    assert_not PersonalKanbanBoard.exists?(project_id: 3)
  end

  def test_update_is_forbidden_when_module_is_disabled
    @project.disable_module!(:personal_kanban)

    patch :update, params: { project_id: @project.identifier, board: board_params }

    assert_response :forbidden
  end

  def test_update_redirects_anonymous_user_to_login
    @request.session[:user_id] = nil

    patch :update, params: { project_id: @project.identifier, board: board_params }

    assert_response :redirect
    assert_match %r{/login}, response.location
  end

  def test_update_and_destroy_are_forbidden_without_permission
    Role.find(1).remove_permission!(:configure_personal_kanban)
    create_board

    patch :update, params: { project_id: @project.identifier, board: board_params }
    assert_response :forbidden

    delete :destroy, params: { project_id: @project.identifier }
    assert_response :forbidden
    assert PersonalKanbanBoard.exists?(project_id: 1)
  end

  # --- 既定のクエリ（設計メモ 4.11） ---

  def test_update_saves_default_query
    query = IssueQuery.create!(name: '全体', project_id: nil, visibility: IssueQuery::VISIBILITY_PUBLIC, user_id: 2)

    patch :update, params: { project_id: @project.identifier, board: board_params(default_query_id: query.id.to_s) }

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    assert_equal query.id, PersonalKanbanBoard.find_by!(project_id: 1).default_query_id
  end

  def test_update_rejects_query_that_cannot_be_selected
    query = IssueQuery.create!(name: 'ほか', project_id: 2, visibility: IssueQuery::VISIBILITY_PUBLIC, user_id: 2)

    patch :update, params: { project_id: @project.identifier, board: board_params(default_query_id: query.id.to_s) }

    assert_response :unprocessable_entity
    assert_select '#errorExplanation'
    assert_not PersonalKanbanBoard.exists?(project_id: 1)
  end

  # --- ROOT のチケット（設計メモ 4.13） ---

  def test_update_saves_show_root_issue
    patch :update, params: { project_id: @project.identifier, board: board_params(show_root_issue: '0') }

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    assert_not PersonalKanbanBoard.find_by!(project_id: 1).show_root_issue

    patch :update, params: { project_id: @project.identifier, board: board_params(show_root_issue: '1') }

    assert PersonalKanbanBoard.find_by!(project_id: 1).show_root_issue
  end

  # --- 進行中チケットの枠と、進行中とみなすステータス（設計メモ 4.20） ---

  def test_update_saves_in_progress_lane_and_statuses
    params = board_params(in_progress_lane_key: 'aaaaaaa2', in_progress_status_ids: ['', '2', '4'])
    patch :update, params: { project_id: @project.identifier, board: params }

    assert_redirected_to '/projects/ecookbook/settings/personal_kanban'
    board = PersonalKanbanBoard.find_by!(project_id: 1)
    assert_equal 'aaaaaaa2', board.in_progress_lane_key
    assert_equal [2, 4], board.in_progress_status_ids
  end

  # チェックを全部外すと、空の値だけが届く
  def test_update_with_no_in_progress_statuses_checked_saves_empty
    create_board.update!(in_progress_status_ids: [2])

    patch :update, params: { project_id: @project.identifier,
                             board: board_params(lanes: lanes_param([%w[aaaaaaa1 a], %w[aaaaaaa2 b]]),
                                                 in_progress_lane_key: '', in_progress_status_ids: ['']) }

    board = PersonalKanbanBoard.find_by!(project_id: 1)
    assert_nil board.in_progress_lane_key
    assert_equal [], board.in_progress_status_ids
  end

  # 配列でない値は受け取らず、今の値を残す
  def test_update_ignores_non_array_in_progress_statuses
    create_board.update!(in_progress_status_ids: [2])

    patch :update, params: { project_id: @project.identifier,
                             board: board_params(lanes: lanes_param([%w[aaaaaaa1 a], %w[aaaaaaa2 b]]),
                                                 in_progress_status_ids: '3') }

    assert_equal [2], PersonalKanbanBoard.find_by!(project_id: 1).in_progress_status_ids
  end
end
