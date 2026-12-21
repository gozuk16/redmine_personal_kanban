# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class PersonalKanbanPositionTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :groups_users, :members, :member_roles, :roles,
           :trackers, :projects_trackers, :issue_statuses, :issue_categories, :enumerations,
           :issues, :enabled_modules, :versions, :workflows

  def setup
    @board = create_board(1)
    @user = User.find(2)
  end

  def create_board(project_id)
    PersonalKanbanBoard.create!(
      project_id: project_id, columns_count: 1,
      lanes: [{ 'key' => 'next', 'name' => '次にやる' }, { 'key' => 'done', 'name' => 'クローズ' }],
      default_lane_key: 'next', week_start: 1
    )
  end

  def place(issue_id, lane_key, position, user: @user, board: @board)
    PersonalKanbanPosition.create!(board_project_id: board.project_id, user_id: user.id,
                                   issue_id: issue_id, lane_key: lane_key, position: position)
  end

  def move(issue_ids, lane_key, visible_ids, user: @user, board: @board)
    PersonalKanbanPosition.move!(board: board, user: user, issues: Issue.find(Array(issue_ids)),
                                 lane_key: lane_key, visible_ids: visible_ids)
  end

  # [[issue_id, position], ...]（枠内の position 順）
  def lane(lane_key, user: @user, board: @board)
    PersonalKanbanPosition.where(board_project_id: board.project_id, user_id: user.id, lane_key: lane_key)
                          .order(:position, :issue_id).pluck(:issue_id, :position)
  end

  # --- move! ---

  def test_move_renumbers_destination_lane_from_one
    place(1, 'next', 10)
    place(2, 'next', 20)

    move(3, 'next', [1, 3, 2])

    assert_equal [[1, 1], [3, 2], [2, 3]], lane('next')
  end

  def test_move_several_cards_from_other_lanes
    place(1, 'next', 1)
    place(2, 'wip', 1)
    place(3, 'next', 2)

    move([1, 2], 'next', [1, 2, 3])

    assert_equal [[1, 1], [2, 2], [3, 3]], lane('next')
    assert_equal [], lane('wip')
  end

  def test_move_within_same_lane
    place(1, 'next', 1)
    place(2, 'next', 2)
    place(3, 'next', 3)

    move(3, 'next', [3, 1, 2])

    assert_equal [[3, 1], [1, 2], [2, 3]], lane('next')
  end

  def test_move_from_other_lane_changes_lane_key
    place(1, 'next', 1)
    place(2, 'next', 2)
    place(3, 'done', 1)

    move(1, 'done', [3, 1])

    assert_equal [[3, 1], [1, 2]], lane('done')
    assert_equal [[2, 2]], lane('next'), '移動元の枠は振り直さない'
  end

  def test_move_keeps_hidden_cards_relative_order
    place(1, 'next', 1)
    place(5, 'next', 2) # フィルターで隠れている
    place(2, 'next', 3)

    move(3, 'next', [2, 3, 1])

    assert_equal [[1, 1], [5, 2], [2, 3], [3, 4]], lane('next')
  end

  def test_move_creates_records_for_unplaced_visible_cards
    place(1, 'next', 1)

    move(3, 'next', [1, 2, 3])

    assert_equal [[1, 1], [2, 2], [3, 3]], lane('next')
  end

  def test_move_does_not_touch_other_users_rows
    other = User.find(3)
    place(1, 'next', 1, user: other)
    place(2, 'next', 2, user: other)
    place(1, 'next', 1)
    place(2, 'next', 2)

    move(1, 'next', [2, 1])

    assert_equal [[2, 1], [1, 2]], lane('next')
    assert_equal [[1, 1], [2, 2]], lane('next', user: other)
  end

  def test_move_does_not_touch_other_boards
    other_board = create_board(2)
    place(1, 'next', 1, board: other_board)
    place(2, 'next', 2, board: other_board)
    place(1, 'next', 1)
    place(2, 'next', 2)

    move(1, 'next', [2, 1])

    assert_equal [[1, 1], [2, 2]], lane('next', board: other_board)
  end

  def test_move_for_group_row
    group = Group.find(10)

    move(1, 'next', [1], user: group)

    assert_equal [[1, 1]], lane('next', user: group)
  end

  def test_move_treats_record_in_removed_lane_as_unplaced
    place(1, 'next', 1)
    place(2, 'gone', 1) # 削除された枠の位置レコード

    move(3, 'next', [1, 2, 3])

    assert_equal [[1, 1], [2, 2], [3, 3]], lane('next')
    assert_equal 1, PersonalKanbanPosition.where(issue_id: 2, user_id: @user.id).count
  end

  def test_move_rejects_unknown_lane
    assert_raises(ArgumentError) { move(1, 'gone', [1]) }
  end

  def test_move_rejects_issue_missing_from_visible_ids
    assert_raises(ArgumentError) { move(1, 'next', [2]) }
  end

  def test_position_is_unique_per_board_user_issue
    place(1, 'next', 1)

    assert_raises(ActiveRecord::RecordInvalid) { place(1, 'done', 1) }
  end

  def test_database_rejects_duplicate_position
    place(1, 'next', 1)
    duplicate = PersonalKanbanPosition.new(board_project_id: @board.project_id, user_id: @user.id,
                                           issue_id: 1, lane_key: 'done', position: 1)

    assert_raises(ActiveRecord::RecordNotUnique) { duplicate.save!(validate: false) }
  end

  # --- 後始末 ---

  def test_destroying_issue_removes_its_positions
    issue = Issue.generate!(project_id: 1)
    place(issue.id, 'next', 1)
    place(1, 'next', 2)

    issue.destroy

    assert_equal [1], PersonalKanbanPosition.pluck(:issue_id)
  end

  def test_destroying_parent_issue_removes_child_positions
    parent = Issue.generate!(project_id: 1)
    child = Issue.generate!(project_id: 1, parent_issue_id: parent.id)
    place(child.id, 'next', 1)

    parent.reload.destroy

    assert_equal 0, PersonalKanbanPosition.count
  end

  def test_destroying_user_removes_its_positions
    user = User.generate!
    place(1, 'next', 1, user: user)
    place(1, 'next', 1)

    user.destroy

    assert_equal [@user.id], PersonalKanbanPosition.pluck(:user_id)
  end

  def test_destroying_group_removes_its_positions
    group = Group.generate!
    place(1, 'next', 1, user: group)

    group.destroy

    assert_equal 0, PersonalKanbanPosition.count
  end

  def test_destroying_project_removes_its_board_and_positions
    other_board = create_board(2)
    # チケット 4 はプロジェクト 2 のもの。プロジェクト 1 を消してもチケットは残るので、ボードの後始末だけを確かめられる。
    place(4, 'next', 1)
    place(4, 'next', 1, board: other_board)

    Project.find(1).destroy

    assert_not PersonalKanbanBoard.exists?(project_id: 1)
    assert_equal [2], PersonalKanbanPosition.pluck(:board_project_id)
  end

  def test_destroying_parent_project_removes_child_board
    create_board(5)

    Project.find(1).destroy

    assert_not PersonalKanbanBoard.exists?(project_id: 5)
  end

  def test_destroying_board_removes_its_positions
    other_board = create_board(2)
    place(1, 'next', 1)
    place(1, 'next', 1, board: other_board)

    @board.destroy

    assert_equal [2], PersonalKanbanPosition.pluck(:board_project_id)
  end

  # --- collect_closed!（設計メモ 4.25） ---

  def test_collect_closed_removes_positions_outside_closed_lane
    @board.update!(closed_lane_key: 'done')
    other = User.find(3)
    place(8, 'next', 1)
    place(11, 'done', 1)
    place(1, 'next', 2)
    place(8, 'next', 1, user: other)

    count = PersonalKanbanPosition.collect_closed!(board: @board, issue_ids_by_user: { @user.id => [8, 11] })

    assert_equal 1, count
    assert_equal [[1, 2]], lane('next')
    assert_equal [[11, 1]], lane('done')
    assert_equal [[8, 1]], lane('next', user: other)
  end

  def test_collect_closed_keeps_positions_of_other_boards
    @board.update!(closed_lane_key: 'done')
    other_board = create_board(2)
    place(8, 'next', 1)
    place(8, 'next', 1, board: other_board)

    PersonalKanbanPosition.collect_closed!(board: @board, issue_ids_by_user: { @user.id => [8] })

    assert_empty lane('next')
    assert_equal [[8, 1]], lane('next', board: other_board)
  end

  def test_collect_closed_requires_closed_lane
    assert_raises(ArgumentError) do
      PersonalKanbanPosition.collect_closed!(board: @board, issue_ids_by_user: { @user.id => [8] })
    end
  end
end
