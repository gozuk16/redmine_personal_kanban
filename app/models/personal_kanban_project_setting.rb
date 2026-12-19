# frozen_string_literal: true

# プロジェクトごとの設定（設計メモ 4.14）。いまはカードの項目だけを持つ。
# ボード設定（PersonalKanbanBoard）とは別に持つので、子は親のボードを借りたまま項目だけを変えられる。
class PersonalKanbanProjectSetting < (defined?(ApplicationRecord) ? ApplicationRecord : ActiveRecord::Base)
  belongs_to :project

  validates :project, presence: true
  validates :project_id, uniqueness: true
  validate :validate_card_columns

  # 項目名の配列。nil は「親の設定を使う」、空の配列は「項目なし」。形が壊れていれば nil。
  def card_columns
    value = JSON.parse(self[:card_columns].to_s)
    value if value.is_a?(Array) && value.all?(String)
  rescue JSON::ParserError
    nil
  end

  def card_columns=(names)
    self[:card_columns] = names&.to_json
  end

  private

  def validate_card_columns
    errors.add(:card_columns, :invalid) if self[:card_columns] && card_columns.nil?
  end
end
