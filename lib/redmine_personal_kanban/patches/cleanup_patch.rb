# frozen_string_literal: true

module RedminePersonalKanban
  module Patches
    # チケット・ユーザー・グループ・プロジェクトの削除時に、位置レコード・ボード設定・プロジェクトの設定を消す（設計メモ 4.3・4.14）。
    module CleanupPatch
      module_function

      def apply
        Issue.after_destroy { PersonalKanbanPosition.where(issue_id: id).delete_all }
        # Principal に足したコールバックは、User と Group にも効く。
        Principal.after_destroy { PersonalKanbanPosition.where(user_id: id).delete_all }
        # ボード設定の削除で、そのボードの位置レコードも消える（PersonalKanbanBoard#positions）。
        Project.after_destroy do
          PersonalKanbanBoard.where(project_id: id).destroy_all
          PersonalKanbanProjectSetting.where(project_id: id).delete_all
        end
      end
    end
  end
end
