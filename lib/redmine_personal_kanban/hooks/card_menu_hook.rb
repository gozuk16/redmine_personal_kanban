# frozen_string_literal: true

module RedminePersonalKanban
  module Hooks
    # 本体のコンテキストメニューの先頭に、カードのメニューの項目を足す（設計メモ 4.26）。
    class CardMenuHook < Redmine::Hook::ViewListener
      def view_issues_context_menu_start(context)
        menu = CardMenu.build(context[:controller].params[:personal_kanban], User.current)
        return '' unless menu

        context[:hook_caller].render(partial: 'personal_kanban/card_menu', locals: { menu: menu })
      end
    end
  end
end
