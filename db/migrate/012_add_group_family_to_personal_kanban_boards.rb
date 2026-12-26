# frozen_string_literal: true

# 同じ枠の親子をまとめて出すか（設計メモ 4.32）。
class AddGroupFamilyToPersonalKanbanBoards < ActiveRecord::Migration[6.1]
  def change
    add_column :personal_kanban_boards, :group_family, :boolean, null: false, default: true
  end
end
