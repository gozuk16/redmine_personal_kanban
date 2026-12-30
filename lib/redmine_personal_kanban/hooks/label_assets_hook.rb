# frozen_string_literal: true

module RedminePersonalKanban
  module Hooks
    # 札の CSS と、本体のコンテキストメニューからラベルを付け外しする JS を読み込む（設計メモ 4.36）。札もメニューも、
    # ほかのプラグインの画面や、後から読み込まれる行にも出るので、画面を限らない。ラベルのフィールドを選んでいなければ、何も足さない。
    class LabelAssetsHook < Redmine::Hook::ViewListener
      PLUGIN = 'redmine_personal_kanban'
      SCRIPTS = %w[personal_kanban_labels personal_kanban_label_menu personal_kanban_list_labels].freeze

      def view_layouts_base_html_head(context)
        return if Labels.selected_ids.empty?

        stylesheet = stylesheet_link_tag('personal_kanban_labels', plugin: PLUGIN)
        # ボードは、保存した後の動きが違うので、自分の JS を使う（personal_kanban.js）
        return stylesheet if context[:controller].is_a?(PersonalKanbanController)

        safe_join([stylesheet, javascript_include_tag(*SCRIPTS, plugin: PLUGIN)], "\n")
      end
    end
  end
end
