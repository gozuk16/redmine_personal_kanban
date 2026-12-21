# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 完了したチケットを完了の枠へまとめて移す（設計メモ 4.25）の、入力の解釈と画面の件数。
class CollectClosedTest < ActiveSupport::TestCase
  fixtures :projects, :users, :trackers, :projects_trackers, :issue_statuses, :enumerations, :issues

  Row = RedminePersonalKanban::BoardView::Row

  def board(closed_lane_key: 'done')
    PersonalKanbanBoard.new(
      project_id: 1, columns_count: 1,
      lanes: [{ 'key' => 'next', 'name' => '次にやる' }, { 'key' => 'done', 'name' => 'DONE' }],
      default_lane_key: 'next', closed_lane_key: closed_lane_key, week_start: 1
    )
  end

  def parse(cards, max_cards: 3)
    RedminePersonalKanban::CollectClosed.parse(ActionController::Parameters.new(cards: cards), max_cards: max_cards)
  end

  # --- parse ---

  def test_parse_groups_issue_ids_by_row
    cards = [{ row_user_id: 2, issue_id: 8 }, { row_user_id: '3', issue_id: '8' }, { row_user_id: 2, issue_id: 11 }]

    assert_equal({ 2 => [8, 11], 3 => [8] }, parse(cards))
  end

  def test_parse_merges_duplicated_cards
    assert_equal({ 2 => [8] }, parse([{ row_user_id: 2, issue_id: 8 }, { row_user_id: 2, issue_id: 8 }]))
  end

  def test_parse_rejects_malformed_cards
    [nil, 'cards', [], [1], [{ issue_id: 8 }], [{ row_user_id: 2, issue_id: 'x' }],
     [{ row_user_id: 0, issue_id: 8 }]].each do |cards|
      assert_nil parse(cards), cards.inspect
    end
  end

  def test_parse_rejects_too_many_cards
    cards = Array.new(4) { |i| { row_user_id: 2, issue_id: i + 1 } }

    assert_nil parse(cards)
    assert_not_nil parse(cards.first(3))
  end

  # --- lane_name ---

  def test_lane_name_is_name_of_closed_lane
    assert_equal 'DONE', RedminePersonalKanban::CollectClosed.lane_name(board)
  end

  def test_lane_name_is_nil_without_closed_lane
    assert_nil RedminePersonalKanban::CollectClosed.lane_name(board(closed_lane_key: ''))
    assert_nil RedminePersonalKanban::CollectClosed.lane_name(board(closed_lane_key: 'gone'))
  end

  # --- count ---

  # 8・11 は終了済み、1 は未完了。完了の枠にある 12 は数えない。
  def test_count_is_closed_cards_outside_closed_lane
    rows = [Row.new(User.find(2), { 'next' => Issue.find([1, 8]), 'done' => Issue.find([12]) }),
            Row.new(User.find(3), { 'next' => Issue.find([8, 11]), 'done' => [] })]

    assert_equal 3, RedminePersonalKanban::CollectClosed.count(board, rows)
  end
end
