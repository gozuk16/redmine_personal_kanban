# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class PersonalKanbanPositionsControllerTest < Redmine::ControllerTest
  tests PersonalKanbanPositionsController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :groups_users,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :enumerations, :issues, :versions, :workflows, :custom_fields, :custom_fields_projects,
           :custom_fields_trackers, :custom_values

  def setup
    @project = Project.find(1) # ecookbook > subproject1(3)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:view_personal_kanban, :manage_own_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
    # jsmith の行に 1・3・7 を置く。2 は dlopper の行。
    Issue.where(id: [1, 3, 7]).update_all(assigned_to_id: 2)
    @board = create_board
  end

  def create_board(project = @project)
    PersonalKanbanBoard.create!(
      project: project, columns_count: 2,
      lanes: %w[next wip done back].map { |key| { 'key' => key, 'name' => "枠#{key}" } },
      default_lane_key: 'next', closed_lane_key: 'done', week_start: 1
    )
  end

  def place(user_id, issue_id, lane_key, position, board: @board)
    PersonalKanbanPosition.create!(board_project_id: board.project_id, user_id: user_id, issue_id: issue_id,
                                   lane_key: lane_key, position: position)
  end

  # Task 7 の画面と同じく、URL に .json を付けずに JSON の本文を送る。
  def move(project: @project, **body)
    @request.content_type = 'application/json'
    @request.accept = 'application/json'
    patch :update, params: { project_id: project.identifier },
                   body: { row_user_id: 2, lane_key: 'next' }.merge(body).to_json
  end

  # subproject1。権限は表示中のプロジェクトで判定するので、jsmith をそこの Manager にする。
  def child_project
    Project.find(3).tap do |child|
      child.enable_module!(:personal_kanban)
      Member.create!(principal: User.find(2), project: child, role_ids: [1])
    end
  end

  # 位置レコード [[issue_id, lane_key, position], ...]（行のユーザーごと、枠と position の順）
  def positions(user_id, board: @board)
    PersonalKanbanPosition.where(board_project_id: board.project_id, user_id: user_id)
                          .order(:lane_key, :position, :issue_id).pluck(:issue_id, :lane_key, :position)
  end

  # 位置レコードが1件も増減・変更されないこと。
  def assert_unchanged
    snapshot = -> { PersonalKanbanPosition.order(:id).map(&:attributes) }
    before = snapshot.call
    yield
    assert_equal before, snapshot.call
  end

  # --- 並べ替え ---

  def test_moves_card_in_own_row
    place(2, 1, 'next', 1)
    place(2, 7, 'next', 2)

    move(issue_ids: [3], visible_issue_ids: [1, 3, 7])

    assert_response :success
    assert_equal [[1, 'next', 1], [3, 'next', 2], [7, 'next', 3]], positions(2)
  end

  def test_moves_card_to_other_lane
    place(2, 1, 'next', 1)
    place(2, 3, 'next', 2)

    move(lane_key: 'wip', issue_ids: [3], visible_issue_ids: [3])

    assert_response :success
    assert_equal [[1, 'next', 1], [3, 'wip', 1]], positions(2)
  end

  def test_moves_card_from_other_lane_next_to_card_in_destination
    place(2, 1, 'wip', 1)
    place(2, 3, 'next', 1)

    move(lane_key: 'wip', issue_ids: [3], visible_issue_ids: [3, 1])

    assert_response :success
    assert_equal [[3, 'wip', 1], [1, 'wip', 2]], positions(2)
  end

  # 複数のカードをまとめて動かす（設計メモ 4.26）。送った並びのまま入る。
  def test_moves_several_cards_to_top_keeping_their_order
    place(2, 1, 'next', 1)
    place(2, 3, 'next', 2)
    place(2, 7, 'next', 3)

    move(issue_ids: [3, 7], visible_issue_ids: [3, 7, 1])

    assert_response :success
    assert_equal [[3, 'next', 1], [7, 'next', 2], [1, 'next', 3]], positions(2)
  end

  def test_moves_several_cards_to_head_of_other_lane
    place(2, 1, 'next', 1)
    place(2, 3, 'next', 2)
    place(2, 7, 'wip', 1)

    move(lane_key: 'wip', issue_ids: [1, 3], visible_issue_ids: [1, 3, 7])

    assert_response :success
    assert_equal [[1, 'wip', 1], [3, 'wip', 2], [7, 'wip', 3]], positions(2)
  end

  def test_moves_several_cards_to_bottom
    place(2, 1, 'next', 1)
    place(2, 3, 'next', 2)
    place(2, 7, 'next', 3)

    move(issue_ids: [1, 3], visible_issue_ids: [7, 1, 3])

    assert_response :success
    assert_equal [[7, 'next', 1], [1, 'next', 2], [3, 'next', 3]], positions(2)
  end

  # 複数枚のドラッグ（設計メモ 4.33）。別々の枠から集める。移動元の枠の位置は変えない
  def place_in_three_lanes
    Issue.where(id: 2).update_all(assigned_to_id: 2)
    place(2, 1, 'next', 1)
    place(2, 2, 'next', 2)
    place(2, 3, 'wip', 1)
    place(2, 7, 'back', 1)
  end

  def test_gathers_cards_from_several_lanes
    @board.update!(group_family: false)
    place_in_three_lanes

    move(lane_key: 'back', issue_ids: [1, 3], visible_issue_ids: [1, 3, 7])

    assert_response :no_content
    assert_equal [[1, 'back', 1], [3, 'back', 2], [7, 'back', 3], [2, 'next', 2]], positions(2)
  end

  # 落とした枠にもともとあるカードも、落とした位置に集める
  def test_gathers_cards_from_several_lanes_including_destination
    @board.update!(group_family: false)
    place_in_three_lanes

    move(lane_key: 'next', issue_ids: [1, 3, 7], visible_issue_ids: [2, 1, 3, 7])

    assert_response :no_content
    assert_equal [2, 1, 3, 7].each.with_index(1).map { |id, index| [id, 'next', index] }, positions(2)
  end

  def test_duplicated_ids_are_merged
    move(issue_ids: [3], visible_issue_ids: [3, 3, '3', 1])

    assert_response :success
    assert_equal [[3, 'next', 1], [1, 'next', 2]], positions(2)
  end

  # 消えた枠の位置を持つカードは既定の枠に出ているので、既定の枠の隣のカードにできる（設計メモ 4.3）。
  def test_card_of_removed_lane_is_in_default_lane
    place(2, 1, 'gone', 1)

    move(issue_ids: [3], visible_issue_ids: [1, 3])

    assert_response :success
    assert_equal [[1, 'next', 1], [3, 'next', 2]], positions(2)
  end

  def test_accepts_ids_as_strings
    move(row_user_id: '2', issue_ids: ['3'], visible_issue_ids: %w[1 3])

    assert_response :success
    assert_equal [[1, 'next', 1], [3, 'next', 2]], positions(2)
  end

  def test_card_without_position_in_closed_lane_can_be_a_neighbour
    Issue.find(7).update_columns(status_id: 5, closed_on: Time.current) # 5: Closed。位置がなければ done に出る

    move(lane_key: 'done', issue_ids: [3], visible_issue_ids: [7, 3])

    assert_response :success
    assert_equal [[7, 'done', 1], [3, 'done', 2]], positions(2)
  end

  # Review Focus 1: 同じチケットの別の行の位置は変わらない。
  def test_moving_in_one_row_keeps_position_in_other_row
    field = IssueCustomField.create!(name: 'レビュアー', field_format: 'user', multiple: true, is_for_all: true,
                                     trackers: Tracker.all)
    Issue.find(1).tap { |i| i.custom_field_values = { field.id => %w[2 3] } }.save!
    place(3, 1, 'next', 1)

    move(row_field: "cf_#{field.id}", lane_key: 'wip', issue_ids: [1], visible_issue_ids: [1])

    assert_response :success
    assert_equal [[1, 'wip', 1]], positions(2)
    assert_equal [[1, 'next', 1]], positions(3)
  end

  def test_child_project_uses_ancestor_board
    child = child_project
    Issue.find(5).update_columns(assigned_to_id: 2)

    move(project: child, issue_ids: [5], visible_issue_ids: [5])

    assert_response :success
    assert_equal [[5, 'next', 1]], positions(2)
  end

  # モジュールはタブを出すかどうかだけを決める（設計メモ 4.7）。
  def test_parent_board_can_move_issue_of_child_without_module
    assert_not Project.find(3).module_enabled?(:personal_kanban)
    Issue.find(5).update_columns(assigned_to_id: 2)

    move(issue_ids: [5], visible_issue_ids: [5])

    assert_response :success
    assert_equal [[5, 'next', 1]], positions(2)
  end

  # --- 権限（設計メモ 4.7） ---

  # Review Focus 5: own だけで他人の行を並べ替えると 403 になり、位置は変わらない。
  def test_own_permission_cannot_move_others_row
    place(3, 2, 'next', 1)

    assert_unchanged { move(row_user_id: 3, lane_key: 'wip', issue_ids: [2], visible_issue_ids: [2]) }

    assert_response :forbidden
    assert_equal [[2, 'next', 1]], positions(3)
  end

  def test_others_permission_can_move_others_row
    Role.find(1).add_permission!(:manage_others_personal_kanban)

    move(row_user_id: 3, lane_key: 'wip', issue_ids: [2], visible_issue_ids: [2])

    assert_response :success
    assert_equal [[2, 'wip', 1]], positions(3)
  end

  def test_others_permission_alone_can_move_own_row
    Role.find(1).remove_permission!(:manage_own_personal_kanban)
    Role.find(1).add_permission!(:manage_others_personal_kanban)

    move(issue_ids: [3], visible_issue_ids: [3])

    assert_response :success
  end

  def test_own_permission_can_move_row_of_own_group
    group = Group.find(10)
    group.users << User.find(2)
    Issue.find(3).update_columns(assigned_to_id: group.id)

    move(row_user_id: group.id, issue_ids: [3], visible_issue_ids: [3])

    assert_response :success
    assert_equal [[3, 'next', 1]], positions(group.id)
  end

  def test_own_permission_cannot_move_row_of_other_group
    Issue.find(3).update_columns(assigned_to_id: 11) # jsmith は B Team に属さない

    assert_unchanged { move(row_user_id: 11, issue_ids: [3], visible_issue_ids: [3]) }

    assert_response :forbidden
  end

  def test_view_permission_alone_cannot_move
    Role.find(1).remove_permission!(:manage_own_personal_kanban)

    assert_unchanged { move(issue_ids: [3], visible_issue_ids: [3]) }

    assert_response :forbidden
  end

  def test_forbidden_when_module_is_disabled
    @project.disable_module!(:personal_kanban)

    assert_unchanged { move(issue_ids: [3], visible_issue_ids: [3]) }

    assert_response :forbidden
  end

  # JSON の要求には、本体の require_login がログイン画面へ送らずに 403 を返す（REST API が無効なとき）。
  def test_forbidden_when_project_is_closed
    @project.close

    assert_unchanged { move(issue_ids: [3], visible_issue_ids: [3]) }

    assert_response :forbidden
  end

  def test_anonymous_user_cannot_move
    @request.session[:user_id] = nil

    assert_unchanged { move(issue_ids: [3], visible_issue_ids: [3]) }

    assert_response :forbidden
  end

  # --- ボード ---

  def test_not_found_without_board
    @board.destroy

    move(issue_ids: [3], visible_issue_ids: [3])

    assert_response :not_found
  end

  # --- 入力の検証（422） ---

  def assert_rejected(**body)
    assert_unchanged { move(**body) }

    assert_response 422, "入力: #{body.inspect}"
    assert_kind_of Array, response.parsed_body['errors'], "入力: #{body.inspect}"
  end

  def test_rejects_unknown_lane
    assert_rejected(lane_key: 'nope', issue_ids: [3], visible_issue_ids: [3])
  end

  def test_rejects_ids_that_are_not_integers
    assert_rejected(issue_ids: ['3x'], visible_issue_ids: [3])
    assert_rejected(issue_ids: [3.5], visible_issue_ids: [3])
    assert_rejected(issue_ids: [3], visible_issue_ids: %w[3 a])
    assert_rejected(row_user_id: '2abc', issue_ids: [3], visible_issue_ids: [3])
    assert_rejected(issue_ids: [3], visible_issue_ids: '3')
    assert_rejected(issue_ids: [3], visible_issue_ids: [{ 'id' => 3 }])
    assert_rejected(issue_ids: [3], visible_issue_ids: [3, 2**40]) # integer の列に収まらない
  end

  def test_rejects_malformed_values
    assert_rejected(issue_ids: [3], visible_issue_ids: [3] + (1..500).to_a) # 501 件
    assert_rejected(issue_ids: [3], visible_issue_ids: { '0' => 3 })
    assert_rejected(row_field: nil, issue_ids: [3], visible_issue_ids: [3])
  end

  def test_rejects_missing_values
    assert_rejected(issue_ids: nil, visible_issue_ids: [3])
    assert_rejected(issue_ids: [3], visible_issue_ids: [])
    assert_rejected(row_user_id: nil, issue_ids: [3], visible_issue_ids: [3])
  end

  # --- 同じ枠の親子（設計メモ 4.32） ---

  # 1 の子を 7 にする。どちらも jsmith の行。
  def make_family
    Issue.find(1).update_columns(root_id: 1, lft: 1, rgt: 4)
    Issue.find(7).update_columns(root_id: 1, parent_id: 1, lft: 2, rgt: 3)
  end

  # 保存が 1, 3, 7（表示は 1, 7, 3）の枠で、2 を 7 と 3 の間に落とす
  def test_card_dropped_below_a_family_is_stored_after_the_parent
    make_family
    Issue.where(id: 2).update_all(assigned_to_id: 2)
    [1, 3, 7].each.with_index(1) { |id, index| place(2, id, 'next', index) }

    move(issue_ids: [2], visible_issue_ids: [1, 7, 2, 3])

    assert_response :success
    assert_equal [1, 2, 3, 7], positions(2).map(&:first)
  end

  def test_same_drop_without_grouping_is_stored_after_the_previous_card
    make_family
    @board.update!(group_family: false)
    Issue.where(id: 2).update_all(assigned_to_id: 2)
    [1, 3, 7].each.with_index(1) { |id, index| place(2, id, 'next', index) }

    move(issue_ids: [2], visible_issue_ids: [1, 3, 7, 2])

    assert_response :no_content
    assert_equal [1, 3, 7, 2], positions(2).map(&:first)
  end

  # 親を別の枠へ動かしても、子は元の枠に残る。移動元の枠の位置も変えない
  def test_moving_parent_to_other_lane_leaves_its_child
    make_family
    [1, 3, 7].each.with_index(1) { |id, index| place(2, id, 'next', index) }

    move(lane_key: 'wip', issue_ids: [1], visible_issue_ids: [1])

    assert_response :success
    assert_equal [[3, 'next', 2], [7, 'next', 3], [1, 'wip', 1]], positions(2)
  end

  # 親（next）とほかのカード（wip）を、子のいる枠に集める。画面では子が親の下に入る（1, 7, 3）が、
  # 動かしていない子の位置は前のままで、保存した順（7, 1, 3）を返す
  def test_gathers_cards_from_several_lanes_around_a_child
    make_family
    place_in_three_lanes

    move(lane_key: 'back', issue_ids: [1, 3], visible_issue_ids: [1, 7, 3])

    assert_response :success
    assert_equal [7, 1, 3], response.parsed_body['issue_ids']
    assert_equal [[7, 'back', 1], [1, 'back', 2], [3, 'back', 3], [2, 'next', 2]], positions(2)
  end

  # 画面の順ではなく、保存した順を返す（画面はこれを覚えて、まとめ直すのに使う）
  def test_returns_stored_order_of_visible_cards
    make_family
    Issue.where(id: 2).update_all(assigned_to_id: 2)
    [1, 3, 7].each.with_index(1) { |id, index| place(2, id, 'next', index) }
    place(2, 8, 'next', 4) # 画面に出ていないカード

    move(issue_ids: [2], visible_issue_ids: [1, 7, 2, 3])

    assert_equal({ 'issue_ids' => [1, 2, 3, 7] }, response.parsed_body)
  end

  # 親子をまとめないボードでは、動かすカードは送った並びの中で続いていること（間にほかのカードを挟まない）。
  def test_rejects_moved_issues_that_are_not_contiguous
    @board.update!(group_family: false)
    assert_rejected(issue_ids: [1, 7], visible_issue_ids: [1, 3, 7])
  end

  def test_rejects_issue_ids_that_are_not_an_array
    assert_rejected(issue_ids: 3, visible_issue_ids: [3])
    assert_rejected(issue_ids: [], visible_issue_ids: [3])
    assert_rejected(issue_ids: [3, 3], visible_issue_ids: [3])
  end

  # 前の形（issue_id の1件）は受け付けない。読み直す前の画面から送られたときは、再読み込みを促すエラーになる。
  def test_rejects_former_single_issue_id
    assert_rejected(issue_id: 3, visible_issue_ids: [3])
  end

  def test_rejects_when_one_of_moved_issues_is_not_in_row
    assert_rejected(issue_ids: [3, 2], visible_issue_ids: [3, 2]) # 2 は dlopper の行
  end

  def test_rejects_visible_issue_ids_without_moved_issue
    assert_rejected(issue_ids: [3], visible_issue_ids: [1])
  end

  # row_field を送らないクライアントは、設定の既定値に関係なく担当者の行として扱う（設計メモ 4.23）
  def test_row_field_omitted_means_assignee_even_if_project_default_is_custom_field
    field = IssueCustomField.create!(name: 'レビュアー', field_format: 'user', is_for_all: true, trackers: Tracker.all)
    PersonalKanbanProjectSetting.create!(project_id: 1, row_field: "cf_#{field.id}")

    move(lane_key: 'wip', issue_ids: [3], visible_issue_ids: [3])

    assert_response :success
    assert_equal [[3, 'wip', 1]], positions(2)
  end

  # 行のグループの既定値に関係なく、並べ替えは今の行の判定のまま（設計メモ 4.24）
  def test_row_group_setting_does_not_affect_moves
    PersonalKanbanProjectSetting.create!(project_id: 1, row_group: '10') # jsmith はメンバーでない

    move(lane_key: 'wip', issue_ids: [3], visible_issue_ids: [3])

    assert_response :success
    assert_equal [[3, 'wip', 1]], positions(2)
  end

  def test_rejects_unknown_row_field
    assert_rejected(row_field: 'cf_9999', issue_ids: [3], visible_issue_ids: [3])
  end

  # 子プロジェクトだけで使うフィールドは、親のボードの「行にする項目」に出ないので、API でも受けない。
  def test_rejects_row_field_not_available_in_project
    field = IssueCustomField.create!(name: '子だけ', field_format: 'user', is_for_all: false, projects: [Project.find(3)],
                                     trackers: Tracker.all)
    CustomValue.create!(custom_field: field, customized: Issue.find(5), value: '2')

    assert_rejected(row_field: "cf_#{field.id}", issue_ids: [5], visible_issue_ids: [5])
  end

  def test_rejects_row_field_hidden_from_user
    field = IssueCustomField.create!(name: 'レビュアー', field_format: 'user', is_for_all: true, trackers: Tracker.all,
                                     visible: false, role_ids: [2]) # Developer だけ。jsmith は Manager
    CustomValue.create!(custom_field: field, customized: Issue.find(3), value: '2')

    assert_rejected(row_field: "cf_#{field.id}", issue_ids: [3], visible_issue_ids: [3])
  end

  def test_rejects_unknown_row_user
    Role.find(1).add_permission!(:manage_others_personal_kanban)

    assert_rejected(row_user_id: 999_999, issue_ids: [3], visible_issue_ids: [3])
  end

  def test_rejects_issue_outside_project
    Issue.find(4).update_columns(assigned_to_id: 2) # onlinestore。jsmith には見える

    assert_rejected(issue_ids: [4], visible_issue_ids: [4])
    assert_rejected(issue_ids: [3], visible_issue_ids: [3, 4])
  end

  def test_child_project_rejects_issue_of_parent
    child = child_project

    assert_unchanged { move(project: child, issue_ids: [3], visible_issue_ids: [3]) }

    assert_response 422
  end

  def test_rejects_issue_not_visible_to_user
    Role.find(2).add_permission!(:view_personal_kanban, :manage_others_personal_kanban)
    @request.session[:user_id] = 3 # dlopper: project 1 の Developer。private-child(5) のメンバーではない
    Issue.find(6).update_columns(assigned_to_id: 2) # private-child のチケット

    assert_rejected(issue_ids: [6], visible_issue_ids: [6])
    assert_rejected(issue_ids: [3], visible_issue_ids: [3, 6])
  end

  def test_rejects_moved_issue_not_in_row
    assert_rejected(issue_ids: [2], visible_issue_ids: [2]) # 2 は dlopper の行
    assert_rejected(issue_ids: [2], visible_issue_ids: [1, 2]) # 1 は jsmith の行の next にある
  end

  def test_rejects_visible_issue_not_in_row
    assert_rejected(issue_ids: [3], visible_issue_ids: [3, 2])
  end

  def test_rejects_visible_issue_in_other_lane
    place(2, 1, 'wip', 1)

    assert_rejected(issue_ids: [3], visible_issue_ids: [1, 3])
  end

  def test_rejects_closed_issue_without_position_outside_closed_lane
    Issue.find(7).update_columns(status_id: 5, closed_on: Time.current) # 位置がなければ done に出る

    assert_rejected(issue_ids: [3], visible_issue_ids: [7, 3])
  end

  def test_rejects_unassigned_row
    assert_rejected(row_user_id: '', issue_ids: [5], visible_issue_ids: [5])
  end
end
