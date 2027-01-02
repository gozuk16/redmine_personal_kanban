# frozen_string_literal: true

module RedminePersonalKanban
  module Patches
    # チケットの詳細の属性欄で、ラベルにしたフィールドの値を札にし、変えられるなら付け外しのボタンを添える（設計メモ 4.36）。
    # 本体でこのメソッドを使うのは属性欄だけ。メール・PDF・履歴は別のメソッドなので、文字のまま。
    module CustomFieldsHelperPatch
      def custom_field_value_tag(value)
        return super unless value.customized.is_a?(Issue)

        @personal_kanban_label_badges ||= LabelBadges.new(self)
        field = value.custom_field
        return super unless @personal_kanban_label_badges.label_field?(field)

        badges = @personal_kanban_label_badges.render(field, Array.wrap(value.value), value.customized) || super
        personal_kanban_with_label_button(field, value.customized, badges)
      end

      private

      # ボタンは本体の詳細画面だけに出す（本体のコンテキストメニューの JS と CSS が要る）。札がなくても出す
      def personal_kanban_with_label_button(field, issue, badges)
        return badges unless controller.is_a?(IssuesController)

        menus = (@personal_kanban_label_menus ||= {})
        menus[issue] ||= LabelMenu.new([issue], User.current, on_board: false)
        items = menus[issue].items_of(field)
        return badges unless items

        render(partial: 'personal_kanban/label_button',
               locals: { field: field, issue: issue, badges: badges, items: items })
      end
    end
  end
end
