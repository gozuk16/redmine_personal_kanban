# frozen_string_literal: true

# 進行中チケットの枠が「ない」か「空」の、保存済みの全体設定のテンプレートと作成済みのボードに、
# 名前が「いまやってる（WIP）」か「Doing (WIP)」と完全一致する枠がちょうど 1 つあれば、それを進行中の枠にする
# （ユーザー決定 2026-12-20）。down は、進行中の枠が名前の一致するただ 1 つの枠なら空に戻す。
class SetDefaultInProgressLane < ActiveRecord::Migration[6.1]
  def up
    RedminePersonalKanban::InProgressLaneDefault.up
  end

  def down
    RedminePersonalKanban::InProgressLaneDefault.down
  end
end
