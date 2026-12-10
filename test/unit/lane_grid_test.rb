# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class LaneGridTest < ActiveSupport::TestCase
  def reshape(items, from, to)
    n = 0
    RedminePersonalKanban::LaneGrid.reshape(items, from: from, to: to) { "new#{n += 1}" }
  end

  def test_same_columns_keeps_items
    assert_equal %w[a b c d], reshape(%w[a b c d], 2, 2)
  end

  def test_fewer_columns_drops_right_end_of_each_row
    # 上段 a b c、下段 d e f
    assert_equal %w[a d], reshape(%w[a b c d e f], 3, 1)
    assert_equal %w[a b d e], reshape(%w[a b c d e f], 3, 2)
  end

  def test_more_columns_adds_to_right_end_of_each_row
    assert_equal %w[a new1 b new2], reshape(%w[a b], 1, 2)
  end
end
