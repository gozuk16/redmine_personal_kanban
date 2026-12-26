# frozen_string_literal: true

# プロジェクトごとのボード設定（設計メモ 4.2・4.4）。
# 6.x は ApplicationRecord で項目名を field_* のロケールから引く。5.1 には ApplicationRecord がなく、同じ処理が ActiveRecord::Base にある。
class PersonalKanbanBoard < (defined?(ApplicationRecord) ? ApplicationRecord : ActiveRecord::Base)
  ROWS = RedminePersonalKanban::LaneGrid::ROWS
  COLUMNS_RANGE = (1..8)

  belongs_to :project
  has_many :positions, class_name: 'PersonalKanbanPosition', foreign_key: :board_project_id,
                       primary_key: :project_id, inverse_of: false, dependent: :delete_all

  CLOSED_RANGE_DAYS_MAX = 3650
  LANE_NAME_MAX = 50

  validates :project, presence: true
  validates :project_id, uniqueness: true
  validates :columns_count, inclusion: { in: COLUMNS_RANGE }
  validates :closed_range_mode, inclusion: { in: RedminePersonalKanban::ClosedRange::MODES }
  validates :closed_range_days, numericality: { only_integer: true, greater_than_or_equal_to: 1,
                                                less_than_or_equal_to: CLOSED_RANGE_DAYS_MAX }
  validates :week_start, inclusion: { in: 1..7 }
  validates :show_root_issue, :group_family, inclusion: { in: [true, false] }
  validate :validate_lanes, :validate_lane_references, :validate_default_query
  include RedminePersonalKanban::BoardInProgress
  include RedminePersonalKanban::BoardSortOrders

  # 自分自身または最も近い祖先のボード。
  def self.for_project(project)
    joins(:project)
      .where(project_id: project.self_and_ancestors.select(:id))
      .order('projects.lft DESC')
      .first
  end

  # 既定のクエリに選べるクエリ（設計メモ 4.11）。公開のチケットのクエリで、全体のものか project のもの。
  # 本体のプロジェクト設定の「既定のクエリ」と同じ規則。
  def self.selectable_default_queries(project)
    IssueQuery.where(visibility: IssueQuery::VISIBILITY_PUBLIC, project_id: [nil, project&.id]).order(:name, :id)
  end

  # 引き継いでいる祖先のボード（自分自身は含めない）。
  def self.ancestor_board_for(project)
    project.parent && for_project(project.parent)
  end

  # 新しいボード（未保存）。引き継いでいた祖先のボードがあれば複写し、なければテンプレートから作る。
  def self.build_for(project)
    RedminePersonalKanban::BoardBuilder.build_for(project)
  end

  # [{"key" => ..., "name" => ...}, ...]。上段の左から右、次に下段の左から右。
  # 書き換えを黙って捨てないよう凍結して返す。変えるときは lanes= に新しい配列を渡す。
  # 形が壊れていれば空配列を返し、検証で無効にする。
  def lanes
    parsed_lanes || []
  end

  def lanes=(value)
    self[:lanes] = value&.to_json
  end

  def lane_keys
    lanes.pluck('key')
  end

  def lane?(key)
    key.present? && lane_keys.include?(key)
  end

  # 設定画面のフォームの値を反映する（保存はしない）。
  def apply_form(attrs)
    RedminePersonalKanban::BoardForm.apply(self, attrs)
  end

  # 既定のクエリ。設定がないか、削除された・選べなくなった・user が見られないときは nil。
  # クエリの削除で設定を空にする後始末は入れず、ここで確かめる（設計メモ 4.11）。
  def default_query_for(user)
    return if default_query_id.blank?

    query = self.class.selectable_default_queries(project).find_by(id: default_query_id)
    query if query&.visible?(user)
  end

  # 設定した既定のクエリが今も選べるか（検証と設定画面の注意書き）。見る人の権限は見ない。
  def default_query_selectable?
    default_query_id.blank? || self.class.selectable_default_queries(project).exists?(id: default_query_id)
  end

  # 位置レコードの枠がボードにない（または位置レコードがない）ときの置き場（設計メモ 4.3）。
  def resolve_lane(key, closed:)
    return key if lane?(key)

    closed ? closed_lane_key.presence || default_lane_key : default_lane_key
  end

  private

  # 送られた枠。キーの形が正しくないか重複していれば、新しいキーを振る。
  def validate_lanes
    current = parsed_lanes
    return errors.add(:lanes, :invalid) if current.nil?

    errors.add(:lanes, :lane_count_mismatch) unless current.size == columns_count.to_i * ROWS
    validate_lane_names(current.pluck('name'))
    validate_lane_keys
  end

  def validate_lane_names(names)
    errors.add(:lanes, :lane_name_blank) if names.any?(&:blank?)
    errors.add(:lanes, :lane_name_too_long, count: LANE_NAME_MAX) if names.any? { |name| name.size > LANE_NAME_MAX }
  end

  def validate_lane_keys
    keys = lane_keys
    errors.add(:lanes, :invalid) if keys.any?(&:blank?)
    errors.add(:lanes, :lane_key_taken) unless keys.uniq.size == keys.size
  end

  def validate_lane_references
    errors.add(:default_lane_key, :inclusion) unless lane?(default_lane_key)
    errors.add(:closed_lane_key, :inclusion) unless closed_lane_key.blank? || lane?(closed_lane_key)
    errors.add(:in_progress_lane_key, :inclusion) unless in_progress_lane_key.blank? || lane?(in_progress_lane_key)
  end

  def validate_default_query
    errors.add(:default_query_id, :inclusion) unless default_query_selectable?
  end

  # カラムの JSON を読む。形が壊れていれば nil。同じ文字列なら読み直さない。
  def parsed_lanes
    raw = self[:lanes]
    @parsed_lanes = [raw, parse_lanes(raw)] unless @parsed_lanes && @parsed_lanes.first == raw
    @parsed_lanes.last
  end

  def parse_lanes(raw)
    value = JSON.parse(raw.to_s)
    return nil unless value.is_a?(Array) && value.all? { |lane| lane_shape?(lane) }

    value.each(&:freeze).freeze
  rescue JSON::ParserError
    nil
  end

  def lane_shape?(lane)
    lane.is_a?(Hash) && lane.slice('key', 'name').values.all?(String)
  end
end
