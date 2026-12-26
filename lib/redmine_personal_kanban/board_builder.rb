# frozen_string_literal: true

module RedminePersonalKanban
  # 新しいボード設定（未保存）の初期値を作る（設計メモ 4.2・4.8）。
  module BoardBuilder
    # 新しいボードの週の始まり。Redmine の設定や言語に関係なく月曜（ISO の 1。ユーザー決定 2026-12-12）。
    DEFAULT_WEEK_START = 1
    # 祖先のボードからそのまま複写する設定。
    COPIED_ATTRIBUTES = (%w[closed_range_mode closed_range_days week_start show_root_issue group_family] +
                         BoardSortOrders::ATTRIBUTES.map(&:to_s)).freeze
    # 枠の役割（新規・進行中・完了チケットの枠）。複写するときは新しいキーに写す。
    ROLE_KEYS = %i[default_lane_key in_progress_lane_key closed_lane_key].freeze

    module_function

    # 引き継いでいた祖先のボードがあれば複写し、なければ全体設定のテンプレートから作る。
    def build_for(project)
      inherited = PersonalKanbanBoard.ancestor_board_for(project)
      inherited ? copy_of(inherited, project) : from_template(project)
    end

    # 枠のキーだけ新しく振り、新規・進行中・完了チケットの枠は新しいキーに写す。
    def copy_of(source, project)
      lanes = lanes_named(source.lanes.pluck('name'))
      key_map = source.lane_keys.zip(lanes.pluck('key')).to_h
      PersonalKanbanBoard.new(
        project: project, columns_count: source.columns_count, lanes: lanes,
        **ROLE_KEYS.index_with { |role| key_map[source[role]] },
        in_progress_status_ids: source.in_progress_status_ids, default_query_id: copyable_query_id(source),
        **source.attributes.slice(*COPIED_ATTRIBUTES)
      )
    end

    # 複写元の既定のクエリは、公開の全体のクエリのときだけ引き継ぐ。
    # 祖先のプロジェクトのクエリは、子のボードでは選べないので空にする（設計メモ 4.11）。
    def copyable_query_id(source)
      return if source.default_query_id.blank?

      global = IssueQuery.where(visibility: IssueQuery::VISIBILITY_PUBLIC, project_id: nil)
      source.default_query_id if global.exists?(id: source.default_query_id)
    end

    def from_template(project)
      template = Template.normalize(Setting.plugin_redmine_personal_kanban['default_template'])
      lanes = lanes_named(template['lanes'])
      default_lane = lanes[template['default_lane_index'] || 0]
      PersonalKanbanBoard.new(
        project: project, columns_count: template['columns_count'], lanes: lanes,
        default_lane_key: default_lane['key'], closed_lane_key: lane_key_at(lanes, template['closed_lane_index']),
        in_progress_lane_key: lane_key_at(lanes, template['in_progress_lane_index']),
        in_progress_status_ids: template['in_progress_status_ids'], week_start: DEFAULT_WEEK_START,
        **template_sort_orders(template)
      )
    end

    def template_sort_orders(template)
      template.slice(*BoardSortOrders::ATTRIBUTES.map(&:to_s))
    end

    def lane_key_at(lanes, index)
      index && lanes[index]&.fetch('key')
    end

    # 名前ごとにボード内で重複しない新しいキーを振る。
    def lanes_named(names)
      keys = []
      names.map { |name| { 'key' => generate_key(keys).tap { |key| keys << key }, 'name' => name } }
    end

    # taken と重ならない枠のキー。
    def generate_key(taken)
      loop do
        key = SecureRandom.hex(4)
        return key unless taken.include?(key)
      end
    end
  end
end
