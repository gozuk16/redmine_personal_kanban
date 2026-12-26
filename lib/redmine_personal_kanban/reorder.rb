# frozen_string_literal: true

module RedminePersonalKanban
  # 1回の移動で、移動先の枠の新しい順序を求める（設計メモ 4.3 の手順 1〜4・4.32）。
  # 動かすカードは1枚（ドラッグ）か、複数枚（カードのメニュー。設計メモ 4.26。親子をまとめるボードでは子孫も一緒に動く）。
  module Reorder
    module_function

    # lane_ids:    移動先の枠で位置レコードを持つカード（position 順。フィルターで隠れたカードを含む）
    # visible_ids: 移動後に移動先の枠で見えているカードの順（moved_ids を含む）
    # moved_ids:   動かすカード
    # parents:     {カード => visible_ids の中の親}（Families#parents）。親子をまとめないボードでは空
    # 戻り値:      移動先の枠の新しい全順序。動かすカード以外の相対順は変わらない
    def call(lane_ids:, visible_ids:, moved_ids:, parents: {})
      visible = visible_ids.uniq
      moved = moved_in_order(visible, moved_ids)
      order = (lane_ids + (visible - lane_ids)) - moved
      # 親が同じカード（親のないカードどうしも兄弟とみなす）の、見えている順
      siblings = visible.group_by { |id| parents[id] }
      previous = previous_siblings(siblings.values)
      # 見えている順に1枚ずつ入れるので、前にあるカードはいつも入れ終わっている
      moved.each { |id| order.insert(insertion_index(order, previous[id], siblings, parents[id]), id) }
      order
    end

    # 動かすカードを見えている順に並べる。見えていないカードがあれば ArgumentError。
    def moved_in_order(visible, moved_ids)
      moved = visible & moved_ids
      return moved if moved.any? && (moved_ids - moved).empty?

      raise ArgumentError, "moved_ids #{moved_ids.inspect} are not in visible_ids"
    end

    # {カード => 直前の兄弟}。先頭のカードは入れない。
    def previous_siblings(groups)
      groups.flat_map { |ids| ids.each_cons(2).map(&:reverse) }.to_h
    end

    # 直前の兄弟の直後。なければ、動かさない兄弟のうち最初のものの直前。それもなければ親の直後、親もなければ末尾。
    def insertion_index(order, previous, siblings, parent)
      following = (siblings[parent] & order).first unless previous
      return order.index(following) if following

      index = order.index(previous || parent)
      index ? index + 1 : order.size
    end
  end
end
