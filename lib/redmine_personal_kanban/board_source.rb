# frozen_string_literal: true

module RedminePersonalKanban
  # ボードの持ち主プロジェクトを、見る人に出してよい形で書く（設計メモ 4.2）。
  # 閲覧できないプロジェクトの名前は出さない（非公開の親の下に公開の子を置ける）。
  module BoardSource
    extend Redmine::I18n

    def self.name_for(project, user = User.current)
      if project.visible?(user)
        l(:label_personal_kanban_quoted_project, name: project.name)
      else
        l(:label_personal_kanban_hidden_ancestor)
      end
    end
  end
end
