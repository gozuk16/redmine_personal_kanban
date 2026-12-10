# frozen_string_literal: true

# ボード × 行のユーザー（またはグループ）× チケットの、枠と枠内の順番（設計メモ 4.3）。
class PersonalKanbanPosition < (defined?(ApplicationRecord) ? ApplicationRecord : ActiveRecord::Base)
  validates :lane_key, presence: true
  validates :position, numericality: { only_integer: true }
  validates :issue_id, uniqueness: { scope: %i[board_project_id user_id] }

  # issue を lane_key の枠へ動かし、移動先の枠の position を 1 から振り直す。移動元の枠は振り直さない。
  def self.move!(board:, user:, issue:, lane_key:, visible_ids:)
    raise ArgumentError, "unknown lane: #{lane_key.inspect}" unless board.lane?(lane_key)

    transaction do
      # 同じボードの並べ替えを直列にする。同時に振り直すと position が重なるため。
      PersonalKanbanBoard.lock.find(board.id)
      scope = where(board_project_id: board.project_id, user_id: user.id)
      lane_ids = scope.where(lane_key: lane_key).order(:position, :issue_id).pluck(:issue_id)
      order = RedminePersonalKanban::Reorder.call(lane_ids: lane_ids, visible_ids: visible_ids, moved_id: issue.id)
      save_order!(scope, lane_key, order)
    end
  end

  # 変わったレコードだけ保存する。Rails 6.1 は値が同じでも一意性の検証で SELECT を発行するため。
  def self.save_order!(scope, lane_key, order)
    existing = scope.where(issue_id: order).index_by(&:issue_id)
    order.each.with_index(1) do |issue_id, position|
      record = existing[issue_id] || scope.new(issue_id: issue_id)
      record.assign_attributes(lane_key: lane_key, position: position)
      record.save! if record.changed?
    end
  end
  private_class_method :save_order!
end
