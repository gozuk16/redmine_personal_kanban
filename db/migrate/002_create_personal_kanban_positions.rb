# frozen_string_literal: true

class CreatePersonalKanbanPositions < ActiveRecord::Migration[6.1]
  def change
    create_table :personal_kanban_positions do |t|
      t.integer :board_project_id, null: false
      t.integer :user_id, null: false
      t.integer :issue_id, null: false
      t.string :lane_key, null: false
      t.integer :position, null: false
      t.timestamps
    end
    add_index :personal_kanban_positions, %i[board_project_id user_id issue_id], unique: true,
                                                                                 name: 'index_pk_positions_unique'
    add_index :personal_kanban_positions, %i[board_project_id user_id lane_key position],
              name: 'index_pk_positions_on_lane'
    add_index :personal_kanban_positions, :issue_id
    add_index :personal_kanban_positions, :user_id
  end
end
