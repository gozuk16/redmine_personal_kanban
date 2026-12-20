# frozen_string_literal: true

# プロジェクトごとの「行のグループ」の既定値（設計メモ 4.24）。null なら親の設定を使う、"none" なら絞らない。
class AddRowGroupToPersonalKanbanProjectSettings < ActiveRecord::Migration[6.1]
  def change
    add_column :personal_kanban_project_settings, :row_group, :string
  end
end
