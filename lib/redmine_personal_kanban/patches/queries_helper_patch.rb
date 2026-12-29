# frozen_string_literal: true

module RedminePersonalKanban
  module Patches
    # チケットの表の列のうち、ラベルにしたフィールドを札にする（設計メモ 4.36）。
    # チケット一覧、マイページのチケットのブロック、6.x の子チケット・関連するチケットの表が、このメソッドで列を描く。
    module QueriesHelperPatch
      def column_content(column, item)
        return super unless item.is_a?(Issue) && column.respond_to?(:custom_field)

        personal_kanban_label_cell(column, item) || super
      end

      private

      # 札にしない列と、札がないときは nil
      def personal_kanban_label_cell(column, issue)
        # ガントは行の高さが決まっているので、文字のままにする
        return if controller.is_a?(GanttsController)

        @personal_kanban_label_badges ||= LabelBadges.new(self)
        field = column.custom_field
        return unless @personal_kanban_label_badges.label_field?(field)

        # 見る人に見えないフィールドでは、value_object は nil
        values = Array.wrap(column.value_object(issue)).map(&:value)
        @personal_kanban_label_badges.render(field, values, issue)
      end
    end
  end
end
