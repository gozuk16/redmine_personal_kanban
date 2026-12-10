# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class ReorderTest < ActiveSupport::TestCase
  # a, b, h（フィルターで隠れたカード）, m（動かしたカード）, u（位置レコードのない見えているカード）
  A = 1
  B = 2
  H = 3
  M = 4
  U = 5

  def reorder(lane_ids, visible_ids, moved_id = M)
    RedminePersonalKanban::Reorder.call(lane_ids: lane_ids, visible_ids: visible_ids, moved_id: moved_id)
  end

  def test_into_empty_lane
    assert_equal [M], reorder([], [M])
  end

  def test_to_head
    assert_equal [M, A, B], reorder([A, B], [M, A, B])
  end

  def test_to_tail
    assert_equal [A, B, M], reorder([A, B], [A, B, M])
  end

  def test_into_middle
    assert_equal [A, M, B], reorder([A, B], [A, M, B])
  end

  def test_keeps_hidden_card_relative_order
    # 見えているのは b, m, a。m を b の直後へ入れる。隠れた h と a・b の順は変えない。
    assert_equal [A, H, B, M], reorder([A, H, B], [B, M, A])
  end

  def test_to_head_with_hidden_card_in_front
    # 先頭へ置いたときは、直後のカード（a）の直前に入れる。a の前にいる隠れた h は前に残る。
    assert_equal [H, M, A], reorder([H, A], [M, A])
  end

  def test_within_same_lane
    assert_equal [M, A, B], reorder([A, M, B], [M, A, B])
    assert_equal [A, B, M], reorder([A, M, B], [A, B, M])
  end

  def test_appends_unplaced_visible_cards
    assert_equal [A, U, M], reorder([A], [A, U, M])
    assert_equal [M, A, U], reorder([A], [M, A, U])
  end

  def test_moved_card_without_record_in_lane
    # 動かしたカードが、移動先の枠に位置レコードを持たない（別の枠から来た）。
    assert_equal [A, M], reorder([A], [A, M])
  end

  def test_duplicate_visible_ids_are_ignored
    assert_equal [A, M, B], reorder([A, B], [A, M, M, B])
  end

  def test_moved_id_must_be_visible
    assert_raises(ArgumentError) { reorder([A], [A]) }
  end
end
