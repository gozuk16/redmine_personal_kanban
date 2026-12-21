# frozen_string_literal: true

module RedminePersonalKanban
  # 1回の移動で、移動先の枠の新しい順序を求める（設計メモ 4.3 の手順 1〜4）。
  # 動かすカードは1枚（ドラッグ）か、続けて並んだ複数枚（カードのメニュー。設計メモ 4.26）。
  module Reorder
    module_function

    # lane_ids:    移動先の枠で位置レコードを持つカード（position 順。フィルターで隠れたカードを含む）
    # visible_ids: 移動後に移動先の枠で見えているカードの順（moved_ids を含み、moved_ids は続けて並ぶ）
    # moved_ids:   動かすカード
    # 戻り値:      移動先の枠の新しい全順序。動かすカードは visible_ids の並びのまま入る
    def call(lane_ids:, visible_ids:, moved_ids:)
      visible = visible_ids.uniq
      first, last = block_range(visible, moved_ids.uniq)
      order = (lane_ids + (visible - lane_ids)) - moved_ids
      order.insert(insertion_index(order, visible, first, last), *visible[first..last])
    end

    # 動かすカードが visible の中で占める範囲 [最初, 最後]。見えていないか、間にほかのカードがあれば ArgumentError。
    def block_range(visible, moved)
      indexes = moved.map { |id| visible.index(id) }
      raise ArgumentError, "moved_ids #{moved.inspect} are not in visible_ids" if moved.empty? || indexes.any?(&:nil?)

      first, last = indexes.minmax
      raise ArgumentError, "moved_ids #{moved.inspect} are not contiguous" unless last - first + 1 == moved.size

      [first, last]
    end

    # 見えている直前のカードの直後。先頭なら直後のカードの直前。どちらもなければ末尾。
    def insertion_index(order, visible, first, last)
      return order.index(visible[first - 1]) + 1 if first.positive?
      return order.index(visible[last + 1]) if last + 1 < visible.size

      order.size
    end
  end
end
