# frozen_string_literal: true

# 進行中チケットの枠と、進行中とみなすステータス（設計メモ 4.20）。
# 既にあるボードの進行中の枠は空（新規チケットの枠と同じ）にして、今の表示を変えない。
# 進行中とみなすステータスは、新しいボードの初期値と同じく、名前に「進行中」か「In Progress」を含む未完了のステータスにする。
class AddInProgressToPersonalKanbanBoards < ActiveRecord::Migration[6.1]
  # アプリのモデルと部品に頼らない（後でそれらが変わっても、このマイグレーションが同じに動くように）
  class Board < ActiveRecord::Base
    self.table_name = 'personal_kanban_boards'
  end

  class Status < ActiveRecord::Base
    self.table_name = 'issue_statuses'
  end

  NAME_PATTERNS = ['進行中', 'in progress'].freeze

  def up
    add_column :personal_kanban_boards, :in_progress_lane_key, :string
    add_column :personal_kanban_boards, :in_progress_status_ids, :text
    Board.reset_column_information
    Board.update_all(in_progress_status_ids: default_status_ids.to_json)
  end

  def default_status_ids
    Status.where(is_closed: false).order(:position).select do |status|
      NAME_PATTERNS.any? { |pattern| status.name.downcase.include?(pattern) }
    end.map(&:id)
  end

  def down
    remove_column :personal_kanban_boards, :in_progress_status_ids
    remove_column :personal_kanban_boards, :in_progress_lane_key
  end
end
