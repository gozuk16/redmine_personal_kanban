# frozen_string_literal: true

# 枠の役割（新規・進行中・完了）ごとの並び順（設計メモ 4.22）。既にあるボードは既定値にする。
class AddSortOrdersToPersonalKanbanBoards < ActiveRecord::Migration[6.1]
  def change
    add_column :personal_kanban_boards, :default_sort_order, :string, null: false, default: 'id_asc'
    add_column :personal_kanban_boards, :in_progress_sort_order, :string, null: false, default: 'updated_on_desc'
    add_column :personal_kanban_boards, :closed_sort_order, :string, null: false, default: 'updated_on_desc'
  end
end
