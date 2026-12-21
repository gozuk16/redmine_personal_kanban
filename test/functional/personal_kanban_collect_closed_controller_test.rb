# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 完了したチケットを完了の枠へまとめて移す（設計メモ 4.25）。
class PersonalKanbanCollectClosedControllerTest < Redmine::ControllerTest
  tests PersonalKanbanCollectClosedController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :groups_users,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :enumerations, :issues, :versions, :workflows, :custom_fields, :custom_fields_projects,
           :custom_fields_trackers, :custom_values

  # project 1 の終了済み: 8・11・12。未完了: 1・2・3・7
  def setup
    @project = Project.find(1) # ecookbook > subproject1(3)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:view_personal_kanban, :manage_own_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
    @board = create_board
  end

  def create_board(project = @project, closed_lane_key: 'done')
    PersonalKanbanBoard.create!(
      project: project, columns_count: 2,
      lanes: %w[next wip done back].map { |key| { 'key' => key, 'name' => "枠#{key}" } },
      default_lane_key: 'next', closed_lane_key: closed_lane_key, week_start: 1
    )
  end

  def place(user_id, issue_id, lane_key, position, board: @board)
    PersonalKanbanPosition.create!(board_project_id: board.project_id, user_id: user_id, issue_id: issue_id,
                                   lane_key: lane_key, position: position)
  end

  # 並べ替え API と同じく、URL に .json を付けずに JSON の本文を送る。
  def collect(cards, project: @project)
    @request.content_type = 'application/json'
    @request.accept = 'application/json'
    post :create, params: { project_id: project.identifier }, body: { cards: cards }.to_json
  end

  def card(row_user_id, issue_id)
    { row_user_id: row_user_id, issue_id: issue_id }
  end

  # 位置レコード [[user_id, issue_id, lane_key], ...]
  def positions(board: @board)
    PersonalKanbanPosition.where(board_project_id: board.project_id)
                          .order(:user_id, :issue_id).pluck(:user_id, :issue_id, :lane_key)
  end

  def assert_unchanged
    snapshot = -> { PersonalKanbanPosition.order(:id).map(&:attributes) }
    before = snapshot.call
    yield
    assert_equal before, snapshot.call
  end

  def assert_invalid
    assert_response 422
    assert_nil flash[:notice]
    assert_equal [I18n.t(:error_personal_kanban_invalid_collect_closed)], response.parsed_body['errors']
  end

  # --- 移す ---

  def test_removes_positions_of_closed_cards_outside_closed_lane
    place(2, 8, 'wip', 1)
    place(2, 11, 'next', 1)
    place(2, 1, 'wip', 2)

    collect([card(2, 8), card(2, 11)])

    assert_response :no_content
    assert_equal [[2, 1, 'wip']], positions
  end

  def test_keeps_positions_in_closed_lane
    place(2, 8, 'wip', 1)
    place(2, 12, 'done', 1)

    collect([card(2, 8), card(2, 12)])

    assert_response :no_content
    assert_equal [[2, 12, 'done']], positions
  end

  def test_notice_tells_count_and_closed_lane_name
    place(2, 8, 'wip', 1)
    place(2, 11, 'back', 1)

    collect([card(2, 8), card(2, 11)])

    assert_equal I18n.t(:notice_personal_kanban_closed_collected, count: 2, lane: '枠done'), flash[:notice]
  end

  # 位置のないカードは、すでに完了の枠に出ている。消すものがなくても成功にする（画面が古いだけ）。
  def test_card_without_position_is_accepted
    collect([card(2, 8)])

    assert_response :no_content
    assert_equal I18n.t(:notice_personal_kanban_closed_collected, count: 0, lane: '枠done'), flash[:notice]
  end

  def test_keeps_positions_of_other_rows_and_boards
    other_board = create_board(Project.find(2))
    place(2, 8, 'wip', 1)
    place(3, 8, 'wip', 1)
    place(2, 8, 'wip', 1, board: other_board)

    collect([card(2, 8)])

    assert_equal [[3, 8, 'wip']], positions
    assert_equal [[2, 8, 'wip']], positions(board: other_board)
  end

  # 複数の値を持つカスタムフィールドで、同じチケットが複数の行に出るとき。
  def test_same_issue_in_several_rows
    Role.find(1).add_permission!(:manage_others_personal_kanban)
    place(2, 8, 'wip', 1)
    place(3, 8, 'next', 1)

    collect([card(2, 8), card(3, 8)])

    assert_response :no_content
    assert_empty positions
    assert_equal I18n.t(:notice_personal_kanban_closed_collected, count: 2, lane: '枠done'), flash[:notice]
  end

  def test_accepts_as_many_cards_as_limit
    cards = Array.new(PersonalKanbanCollectClosedController.max_cards) { card(2, [8, 11, 12][_1 % 3]) }

    collect(cards)

    assert_response :no_content
  end

  def test_accepts_ids_as_strings
    place(2, 8, 'wip', 1)

    collect([card('2', '8')])

    assert_response :no_content
    assert_empty positions
  end

  # 祖先のボードを使う子プロジェクト。位置は親のボードのもの。
  def test_child_project_uses_ancestor_board
    child = Project.find(3)
    child.enable_module!(:personal_kanban)
    Member.create!(principal: User.find(2), project: child, role_ids: [1])
    Issue.find(5).update_columns(status_id: 5)
    place(2, 5, 'wip', 1)

    collect([card(2, 5)], project: child)

    assert_response :no_content
    assert_empty positions
  end

  # --- 権限 ---

  def test_other_row_is_forbidden_with_own_permission
    place(3, 8, 'wip', 1)

    assert_unchanged { collect([card(2, 11), card(3, 8)]) }

    assert_response :forbidden
  end

  def test_other_row_is_allowed_with_others_permission
    Role.find(1).add_permission!(:manage_others_personal_kanban)
    place(3, 8, 'wip', 1)

    collect([card(3, 8)])

    assert_response :no_content
    assert_empty positions
  end

  def test_own_group_row_is_allowed_with_own_permission
    group = Group.find(10)
    group.users << User.find(2) unless group.users.include?(User.find(2))
    place(group.id, 8, 'wip', 1)

    collect([card(group.id, 8)])

    assert_response :no_content
    assert_empty positions
  end

  def test_forbidden_without_manage_permission
    Role.find(1).remove_permission!(:manage_own_personal_kanban)
    place(2, 8, 'wip', 1)

    assert_unchanged { collect([card(2, 8)]) }

    assert_response :forbidden
  end

  def test_not_found_without_board
    @board.destroy
    collect([card(2, 8)])

    assert_response :not_found
  end

  # --- 画面が古いとき・入力が正しくないとき ---

  def test_open_issue_is_rejected
    place(2, 8, 'wip', 1)
    place(2, 1, 'wip', 2)

    assert_unchanged { collect([card(2, 8), card(2, 1)]) }

    assert_invalid
  end

  def test_issue_outside_project_is_rejected
    Issue.find(4).update_columns(status_id: 5) # project 2
    place(2, 8, 'wip', 1)

    assert_unchanged { collect([card(2, 8), card(2, 4)]) }

    assert_invalid
  end

  def test_invisible_issue_is_rejected
    Issue.find(12).update_columns(is_private: true, author_id: 3, assigned_to_id: 3)
    Role.find(1).update!(issues_visibility: 'default') # 非公開は自分のものだけ
    place(2, 8, 'wip', 1)

    assert_unchanged { collect([card(2, 8), card(2, 12)]) }

    assert_invalid
  end

  def test_board_without_closed_lane_is_rejected
    @board.update!(closed_lane_key: '')
    place(2, 8, 'wip', 1)

    assert_unchanged { collect([card(2, 8)]) }

    assert_invalid
  end

  def test_malformed_cards_are_rejected
    [[], [card(2, 'x')], [card(nil, 8)], [{ issue_id: 8 }], 'cards', [1]].each do |cards|
      collect(cards)

      assert_invalid
    end
  end

  def test_too_many_cards_are_rejected
    cards = Array.new(PersonalKanbanCollectClosedController.max_cards + 1) { |i| card(2, i + 1) }

    collect(cards)

    assert_invalid
  end
end
