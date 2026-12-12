# frozen_string_literal: true

module RedminePersonalKanban
  # 行を並べ替えてよいか（設計メモ 4.7）。並べ替え API とボード画面のドラッグの可否で同じ判定を使う。
  module RowPermission
    # 自分の行と、自分が属するグループの行は manage_own で足りる。ほかの行は manage_others が要る。
    # manage_others は「他人の行も」なので、それだけで自分の行も並べ替えられる。
    def self.allowed?(user, project, row_user_id)
      return true if user.allowed_to?(:manage_others_personal_kanban, project)

      # groups は一度読めば user に残る。ボード画面で行ごとに SQL を出さないため、group_ids は使わない。
      own = row_user_id == user.id || user.groups.any? { |group| group.id == row_user_id }
      own && user.allowed_to?(:manage_own_personal_kanban, project)
    end
  end
end
