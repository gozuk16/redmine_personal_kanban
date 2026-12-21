# frozen_string_literal: true

module RedminePersonalKanban
  # 完了したチケットを完了の枠へまとめて移す（設計メモ 4.25）。API の入力の解釈と、ボタンに出す枠の名前と件数。
  # チケットが終了済みか、行を並べ替えてよいかの確認は PersonalKanbanCollectClosedController、
  # 位置の削除は PersonalKanbanPosition.collect_closed! が行う。
  module CollectClosed
    module_function

    # cards は [{ row_user_id:, issue_id: }, ...]。形が正しければ {行のユーザーの ID => [チケットの ID, ...]} を、
    # 正しくなければ nil を返す。
    def parse(params, max_cards:)
      cards = params[:cards]
      return unless cards.is_a?(Array) && cards.size.between?(1, max_cards)

      pairs = cards.map { |card| pair(card) }
      group(pairs) unless pairs.include?(nil)
    end

    def group(pairs)
      pairs.group_by(&:first).transform_values { |list| list.map(&:last).uniq }
    end

    def pair(card)
      return unless card.respond_to?(:key?)

      ids = [Move.to_id(card[:row_user_id]), Move.to_id(card[:issue_id])]
      ids unless ids.include?(nil)
    end

    # 完了チケットの枠の名前。完了チケットの枠がなければ nil（ボタンを出さない）。
    def lane_name(board)
      return unless board.lane?(board.closed_lane_key)

      board.lanes.find { |lane| lane['key'] == board.closed_lane_key }['name']
    end

    # rows（BoardView::Row）の、完了の枠の外にある終了済みのカードの数。
    def count(board, rows)
      rows.sum do |row|
        row.lanes.sum { |key, issues| key == board.closed_lane_key ? 0 : issues.count(&:closed?) }
      end
    end
  end
end
