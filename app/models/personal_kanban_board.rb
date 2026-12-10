# frozen_string_literal: true

# プロジェクトごとのボード設定（設計メモ 4.2・4.4）。
class PersonalKanbanBoard < ActiveRecord::Base
  ROWS = 2
  COLUMNS_RANGE = (1..8)

  belongs_to :project
  has_many :positions, class_name: 'PersonalKanbanPosition', foreign_key: :board_project_id,
                       primary_key: :project_id, inverse_of: false, dependent: :delete_all

  CLOSED_RANGE_DAYS_MAX = 3650

  validates :project, presence: true
  validates :project_id, uniqueness: true
  validates :columns_count, inclusion: { in: COLUMNS_RANGE }
  validates :closed_range_mode, inclusion: { in: RedminePersonalKanban::ClosedRange::MODES }
  validates :closed_range_days, numericality: { only_integer: true, greater_than_or_equal_to: 1,
                                                less_than_or_equal_to: CLOSED_RANGE_DAYS_MAX }
  validates :week_start, inclusion: { in: 1..7 }
  validate :validate_lanes, :validate_lane_references

  # 自分自身または最も近い祖先のボード。
  def self.for_project(project)
    joins(:project)
      .where(project_id: project.self_and_ancestors.select(:id))
      .order('projects.lft DESC')
      .first
  end

  # 新しいボード（未保存）。引き継いでいた祖先のボードがあれば複写し、なければテンプレートから作る。
  def self.build_for(project)
    inherited = project.parent && for_project(project.parent)
    inherited ? copy_of(inherited, project) : from_template(project)
  end

  def self.copy_of(source, project)
    lanes = lanes_named(source.lanes.pluck('name'))
    key_map = source.lane_keys.zip(lanes.pluck('key')).to_h
    new(
      project: project, columns_count: source.columns_count, lanes: lanes,
      default_lane_key: key_map[source.default_lane_key], closed_lane_key: key_map[source.closed_lane_key],
      closed_range_mode: source.closed_range_mode, closed_range_days: source.closed_range_days,
      week_start: source.week_start
    )
  end
  private_class_method :copy_of

  def self.from_template(project)
    template = default_template
    lanes = lanes_named(template['lanes'])
    new(
      project: project, columns_count: template['columns_count'], lanes: lanes,
      default_lane_key: lanes.first['key'], week_start: RedminePersonalKanban::ClosedRange.default_week_start
    )
  end
  private_class_method :from_template

  # 全体設定の既定の枠テンプレート。全体設定は Task 4 で足すまで、ロケールの既定を使う。
  def self.default_template
    names = ::I18n.t(:personal_kanban_default_lane_names)
    { 'columns_count' => names.size / ROWS, 'lanes' => names }
  end

  # 名前ごとにボード内で重複しない新しいキーを振る。
  def self.lanes_named(names)
    keys = []
    keys |= [SecureRandom.hex(4)] while keys.size < names.size
    names.zip(keys).map { |name, key| { 'key' => key, 'name' => name } }
  end
  private_class_method :lanes_named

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

  # 位置レコードの枠がボードにない（または位置レコードがない）ときの置き場（設計メモ 4.3）。
  def resolve_lane(key, closed:)
    return key if lane?(key)

    closed ? closed_lane_key.presence || default_lane_key : default_lane_key
  end

  private

  def validate_lanes
    keys = lane_keys
    errors.add(:lanes, :invalid) unless lanes_well_formed?
    errors.add(:lanes, :taken) unless keys.uniq.size == keys.size
  end

  def validate_lane_references
    errors.add(:default_lane_key, :inclusion) unless lane?(default_lane_key)
    errors.add(:closed_lane_key, :inclusion) unless closed_lane_key.blank? || lane?(closed_lane_key)
  end

  def lanes_well_formed?
    current = parsed_lanes
    !current.nil? && current.size == columns_count.to_i * ROWS &&
      current.all? { |lane| lane['key'].present? && lane['name'].present? }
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
