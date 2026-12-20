# frozen_string_literal: true

# プロジェクトごとの設定。カードの項目（設計メモ 4.14）、行にする項目（設計メモ 4.23）、行のグループ（設計メモ 4.24）を持つ。
# どれも null なら「親の設定を使う」。すべて null になったら行を消す。
# ボード設定（PersonalKanbanBoard）とは別に持つので、子は親のボードを借りたまま項目だけを変えられる。
class PersonalKanbanProjectSetting < (defined?(ApplicationRecord) ? ApplicationRecord : ActiveRecord::Base)
  belongs_to :project

  validates :project, presence: true
  validates :project_id, uniqueness: true
  validate :validate_card_columns
  validates :row_field, format: { with: RedminePersonalKanban::RowField::FORMAT }, allow_nil: true
  validates :row_group, format: { with: RedminePersonalKanban::RowGroup::FORMAT }, allow_nil: true

  # project の設定の一部（attrs）を書き、すべて null になったら消す。形の壊れたカードの項目は null とみなす。
  # 行をロックして読むので、カードの項目と行にする項目を同時に保存しても、片方の変更は消えない。
  # ほかのユーザーが同時に作成して一意の検証か一意制約に当たったら、1回だけ読み直して上書きする。
  def self.save_for(project, **attrs)
    attempts = 0
    begin
      transaction { write_for(project, attrs) }
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid => e
      attempts += 1
      retry if attempts < 2 && taken?(e)
      raise
    end
  end

  def self.write_for(project, attrs)
    setting = lock.find_by(project_id: project.id) || new(project_id: project.id)
    setting.card_columns = nil if setting.card_columns.nil?
    setting.assign_attributes(attrs)
    setting.empty? ? setting.persisted? && setting.destroy : setting.save!
  end
  private_class_method :write_for

  def self.taken?(error)
    error.is_a?(ActiveRecord::RecordNotUnique) || error.record.errors.of_kind?(:project_id, :taken)
  end
  private_class_method :taken?

  # どの値も持たない（すべて「親の設定を使う」）
  def empty?
    card_columns.nil? && row_field.nil? && row_group.nil?
  end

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
