# frozen_string_literal: true

module RedminePersonalKanban
  module Hooks
    # 本体のコンテキストメニューの先頭に、カードのメニューの項目を足す（並べ替えは設計メモ 4.26、ラベルは 4.34）。
    # ラベルの項目は、チケット一覧など、本体のメニューが出るほかの画面にも足す（4.36）。
    class CardMenuHook < Redmine::Hook::ViewListener
      def view_issues_context_menu_start(context)
        fields = context[:controller].params[:personal_kanban]
        view = context[:hook_caller]
        view.safe_join([render_menu(view, 'card_menu', CardMenu.build(fields, User.current)),
                        render_menu(view, 'label_menu', LabelMenu.build(fields, context[:issues], User.current))])
      end

      private

      def render_menu(view, partial, menu)
        view.render(partial: "personal_kanban/#{partial}", locals: { menu: menu }) if menu
      end
    end
  end
end
