# frozen_string_literal: true

module RedminePersonalKanban
  module Patches
    # プロジェクト設定に「パーソナルカンバン」タブを足す。configure_personal_kanban を持つ人にだけ出す。
    module ProjectsHelperPatch
      def project_settings_tabs
        tabs = super
        if User.current.allowed_to?(:configure_personal_kanban, @project)
          tabs << { name: 'personal_kanban', action: :configure_personal_kanban,
                    partial: 'personal_kanban_boards/settings_tab', label: :label_personal_kanban }
        end
        tabs
      end
    end
  end
end
