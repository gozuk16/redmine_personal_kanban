# frozen_string_literal: true

module RedminePersonalKanban
  module Hooks
    # 札の CSS を読み込む（設計メモ 4.36）。札は、ほかのプラグインの画面や、後から読み込まれる行にも出るので、
    # 画面を限らない。ラベルのフィールドを選んでいなければ、何も足さない。
    class LabelStylesheetHook < Redmine::Hook::ViewListener
      def view_layouts_base_html_head(_context)
        return if Labels.selected_ids.empty?

        stylesheet_link_tag('personal_kanban_labels', plugin: 'redmine_personal_kanban')
      end
    end
  end
end
