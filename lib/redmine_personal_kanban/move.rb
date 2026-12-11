# frozen_string_literal: true

module RedminePersonalKanban
  # 並べ替え API の入力（設計メモ 4.3）。形が正しければ ID を整数に直して返し、正しくなければ nil を返す。
  # 行・枠・チケットがボードに合っているかは、ここでは見ない（PersonalKanbanPositionsController）。
  Move = Struct.new(:row_user_id, :lane_key, :issue_id, :visible_ids, :row_field, keyword_init: true) do
    # integer の列に収まらない ID は、DB に渡さずにここで弾く。
    max_id = (2**31) - 1

    # 正の整数か、その10進表記の文字列だけを ID とみなす（JSON の数値と文字列の両方を受ける）。
    define_singleton_method(:to_id) do |value|
      id = value.is_a?(String) && value.match?(/\A[1-9]\d*\z/) ? value.to_i : value
      id if id.is_a?(Integer) && id.between?(1, max_id)
    end

    def self.parse(params, max_cards:)
      ids = params[:visible_issue_ids]
      return unless ids.is_a?(Array) && ids.size.between?(1, max_cards)

      move = new(row_user_id: to_id(params[:row_user_id]), lane_key: params[:lane_key],
                 issue_id: to_id(params[:issue_id]), visible_ids: ids.map { |id| to_id(id) }.uniq,
                 row_field: params.fetch(:row_field, RowField::DEFAULT))
      move if move.well_formed?
    end

    # visible_ids はドロップ後に移動先の枠で見えている順で、動かすチケットを含む。
    def well_formed?
      lane_key.is_a?(String) && row_field.is_a?(String) &&
        [row_user_id, issue_id, *visible_ids].none?(&:nil?) && visible_ids.include?(issue_id)
    end
  end
end
