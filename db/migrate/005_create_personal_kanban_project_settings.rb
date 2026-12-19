# frozen_string_literal: true

# プロジェクトごとのカードの項目（設計メモ 4.14）。card_columns は項目名の JSON 配列。null なら親の設定を使う。
class CreatePersonalKanbanProjectSettings < ActiveRecord::Migration[6.1]
  def change
    create_table :personal_kanban_project_settings do |t|
      t.integer :project_id, null: false
      t.text :card_columns
      t.timestamps
    end
    add_index :personal_kanban_project_settings, :project_id, unique: true
  end
end
