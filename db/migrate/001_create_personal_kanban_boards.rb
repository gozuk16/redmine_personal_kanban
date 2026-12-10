# frozen_string_literal: true

class CreatePersonalKanbanBoards < ActiveRecord::Migration[6.1]
  def change
    create_table :personal_kanban_boards do |t|
      t.integer :project_id, null: false
      t.integer :columns_count, null: false
      t.text :lanes, null: false
      t.string :default_lane_key, null: false
      t.string :closed_lane_key
      t.string :closed_range_mode, null: false, default: 'days'
      t.integer :closed_range_days, null: false, default: 7
      t.integer :week_start, null: false
      t.timestamps
    end
    add_index :personal_kanban_boards, :project_id, unique: true
  end
end
