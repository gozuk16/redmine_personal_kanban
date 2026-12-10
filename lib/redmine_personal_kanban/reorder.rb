# frozen_string_literal: true

module RedminePersonalKanban
  # 1回のドロップで、移動先の枠の新しい順序を求める（設計メモ 4.3 の手順 1〜4）。
  module Reorder
    module_function

    # lane_ids:    移動先の枠で位置レコードを持つカード（position 順。フィルターで隠れたカードを含む）
    # visible_ids: ドロップ後に移動先の枠で見えているカードの順（moved_id を含む）
    # 戻り値:      移動先の枠の新しい全順序
    def call(lane_ids:, visible_ids:, moved_id:)
      visible = visible_ids.uniq
      index = visible.index(moved_id)
      raise ArgumentError, "moved_id #{moved_id} is not in visible_ids" unless index

      order = (lane_ids + (visible - lane_ids)) - [moved_id]
      order.insert(insertion_index(order, visible, index), moved_id)
    end

    # 見えている直前のカードの直後。先頭なら直後のカードの直前。どちらもなければ末尾。
    def insertion_index(order, visible, index)
      return order.index(visible[index - 1]) + 1 if index.positive?
      return order.index(visible[index + 1]) if index + 1 < visible.size

      order.size
    end
  end
end
