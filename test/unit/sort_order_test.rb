# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 枠の役割ごとの並び順（設計メモ 4.22）
class SortOrderTest < ActiveSupport::TestCase
  def sort_order
    RedminePersonalKanban::SortOrder
  end

  Card = Struct.new(:id, :updated_on)

  def cards
    [Card.new(3, Time.utc(2026, 12, 1)), Card.new(1, Time.utc(2026, 12, 2)), Card.new(2, Time.utc(2026, 12, 1))]
  end

  def sorted_ids(order, role = :default)
    cards.sort_by { |card| sort_order.key(card, role, order) }.map(&:id)
  end

  def test_four_orders
    assert_equal [2, 3, 1], sorted_ids('updated_on_asc'), '更新日が同じなら # の昇順'
    assert_equal [1, 2, 3], sorted_ids('updated_on_desc'), '更新日が同じなら # の昇順'
    assert_equal [1, 2, 3], sorted_ids('id_asc')
    assert_equal [3, 2, 1], sorted_ids('id_desc')
  end

  def test_roles_come_in_order_of_new_in_progress_and_closed
    keys = [[Card.new(1, nil), :closed, 'id_asc'], [Card.new(2, nil), :default, 'id_desc'],
            [Card.new(3, nil), :in_progress, 'updated_on_desc']]

    sorted = keys.sort_by { |card, role, order| sort_order.key(card, role, order) }

    assert_equal([2, 3, 1], sorted.map { |card, _, _| card.id })
  end

  def test_card_without_updated_on_is_sorted
    assert_equal [5, 6], [Card.new(6, nil), Card.new(5, Time.utc(2026, 12, 1))]
      .sort_by { |card| sort_order.key(card, :default, 'updated_on_desc') }.map(&:id)
  end

  def test_normalize_falls_back_to_default_of_role
    assert_equal 'id_desc', sort_order.normalize('id_desc', :closed)
    [nil, '', 'nope', ['id_desc'], :id_desc].each do |value|
      assert_equal 'id_asc', sort_order.normalize(value, :default), value.inspect
      assert_equal 'updated_on_desc', sort_order.normalize(value, :in_progress), value.inspect
      assert_equal 'updated_on_desc', sort_order.normalize(value, :closed), value.inspect
    end
  end
end
