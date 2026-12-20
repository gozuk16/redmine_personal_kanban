# frozen_string_literal: true

# プロジェクトごとの「行にする項目」の既定値（設計メモ 4.23）。null なら親の設定を使う。
class AddRowFieldToPersonalKanbanProjectSettings < ActiveRecord::Migration[6.1]
  def change
    add_column :personal_kanban_project_settings, :row_field, :string
  end
end
