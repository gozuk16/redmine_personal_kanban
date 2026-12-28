# frozen_string_literal: true

module RedminePersonalKanban
  # ラベルの付け外しの API の入力（設計メモ 4.34）。形が正しければ ID を整数に直して返し、正しくなければ nil を返す。
  # フィールドと値がラベルのものか、チケットを変えてよいかは、ここでは見ない（PersonalKanbanLabelsController・LabelSaver）。
  LabelChange = Struct.new(:issue_ids, :field_id, :add, :remove, keyword_init: true) do
    def self.parse(params, max_cards:)
      issue_ids = Move.to_ids(params[:issue_ids], max_cards)
      add = value_ids(params[:add_value_ids])
      remove = value_ids(params[:remove_value_ids])
      return unless issue_ids && add && remove

      # 同じチケットのカードが複数の行に出ていて、両方を選んでいることがある
      change = new(issue_ids: issue_ids.uniq, field_id: Move.to_id(params[:field_id]), add: add, remove: remove)
      change if change.well_formed?
    end

    # 空の配列も受ける（付けるだけ、外すだけ）
    def self.value_ids(values)
      values.map { |value| Move.to_id(value) }.uniq if values.is_a?(Array)
    end
    private_class_method :value_ids

    def well_formed?
      [field_id, *issue_ids, *value_ids].none?(&:nil?) && value_ids.any? && (add & remove).empty?
    end

    def value_ids
      add + remove
    end

    # 今の値（ID の配列）に足し引きした値。ほかの値は残る。
    def apply_to(current)
      (current | add) - remove
    end
  end
end
