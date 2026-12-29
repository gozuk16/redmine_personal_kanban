# frozen_string_literal: true

module RedminePersonalKanban
  module Patches
    # チケットの詳細の属性欄で、ラベルにしたフィールドの値を札にする（設計メモ 4.36）。
    # 本体でこのメソッドを使うのは属性欄だけ。メール・PDF・履歴は別のメソッドなので、文字のまま。
    module CustomFieldsHelperPatch
      def custom_field_value_tag(value)
        return super unless value.customized.is_a?(Issue)

        @personal_kanban_label_badges ||= LabelBadges.new(self)
        field = value.custom_field
        return super unless @personal_kanban_label_badges.label_field?(field)

        @personal_kanban_label_badges.render(field, Array.wrap(value.value), value.customized) || super
      end
    end
  end
end
