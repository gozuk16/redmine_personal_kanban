# frozen_string_literal: true

# カードに ROOT のチケット（最上位の親）を出すか（設計メモ 4.13）。
class AddShowRootIssueToPersonalKanbanBoards < ActiveRecord::Migration[6.1]
  def change
    add_column :personal_kanban_boards, :show_root_issue, :boolean, null: false, default: true
  end
end
