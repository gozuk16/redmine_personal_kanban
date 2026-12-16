# frozen_string_literal: true

# ボードを条件なしで開いたときに使う既定のクエリ（設計メモ 4.11）。
class AddDefaultQueryIdToPersonalKanbanBoards < ActiveRecord::Migration[6.1]
  def change
    add_column :personal_kanban_boards, :default_query_id, :integer
  end
end
