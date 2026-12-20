# frozen_string_literal: true

# 枠の名前の初期値の変更（ユーザー決定 2026-12-20）を、保存済みの全体設定のテンプレートと作成済みのボードに反映する。
# 古い初期値と完全に一致する名前だけを書き換える。down は新しい名前と完全に一致するものを古い名前に戻す。
class RenameDefaultLaneNames < ActiveRecord::Migration[6.1]
  def up
    RedminePersonalKanban::LaneNameRename.apply(RedminePersonalKanban::LaneNameRename::OLD_TO_NEW)
  end

  def down
    RedminePersonalKanban::LaneNameRename.apply(RedminePersonalKanban::LaneNameRename::OLD_TO_NEW.invert)
  end
end
