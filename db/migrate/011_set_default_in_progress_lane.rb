# frozen_string_literal: true

# 進行中チケットの枠が「ない」か「空」の、保存済みの全体設定のテンプレートと作成済みのボードに、
# 名前が「いまやってる（WIP）」か「Doing (WIP)」と完全一致する枠がちょうど 1 つあれば、それを進行中の枠にする
# （ユーザー決定 2026-12-20）。
class SetDefaultInProgressLane < ActiveRecord::Migration[6.1]
  def up
    RedminePersonalKanban::InProgressLaneDefault.up
  end

  # 何もしない（Q9-5 の A）。書き換えたかを記録しないので、戻そうとすると利用者が選んだ進行中の枠まで消す。
  # 入れた進行中の枠は 0.2.0 でもそのまま使える値で、表示も変えないため、残しても困らない。
  def down; end
end
