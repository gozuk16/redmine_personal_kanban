# frozen_string_literal: true

module RedminePersonalKanban
  # 全体設定の「既定の枠テンプレート」（新しいボード設定の初期値。設計メモ 4.4）。
  #   { 'columns_count' => 4, 'lanes' => [枠の名前, ...], 'default_lane_index' => 4 or nil,
  #     'closed_lane_index' => 2 or nil, 'in_progress_lane_index' => 1 or nil, 'in_progress_status_ids' => [2, ...],
  #     'default_sort_order' => 'id_asc', 'in_progress_sort_order' => ..., 'closed_sort_order' => ... }
  # default_lane_index（新規チケットの枠）が nil なら、ボードは先頭の枠にする（ユーザー決定 2026-12-12）。
  # in_progress_lane_index・closed_lane_index が nil なら「新規チケットの枠と同じ」。
  # in_progress_status_ids を保存していなければ（進行中の枠ができる前の全体設定を含む）、名前で選ぶ（設計メモ 4.20）。
  # 並び順を保存していないか読めなければ、役割ごとの既定値（設計メモ 4.22）。
  module Template
    BUILTIN_DEFAULT_LANE_INDEX = 4 # バックログ
    BUILTIN_CLOSED_LANE_INDEX = 2 # 完了（DONE）
    BUILTIN_IN_PROGRESS_LANE_INDEX = 1 # いまやってる（WIP）
    # 枠の役割（新規・進行中・完了チケットの枠）の添字
    ROLE_INDEXES = %w[default_lane_index in_progress_lane_index closed_lane_index].freeze

    module_function

    def builtin
      names = ::I18n.t(:personal_kanban_default_lane_names)
      { 'columns_count' => names.size / LaneGrid::ROWS, 'lanes' => names,
        'default_lane_index' => BUILTIN_DEFAULT_LANE_INDEX, 'closed_lane_index' => BUILTIN_CLOSED_LANE_INDEX,
        'in_progress_lane_index' => BUILTIN_IN_PROGRESS_LANE_INDEX,
        'in_progress_status_ids' => InProgress.default_status_ids, **sort_orders({}) }
    end

    def new_lane_name
      ::I18n.t(:label_personal_kanban_new_lane)
    end

    # 設定画面から保存された値を、使える形に整える。列数を変えて保存した値は、枠の数を列数に合わせる。
    # 読めない値なら builtin を返す。
    def normalize(raw)
      names = raw.is_a?(Hash) ? raw['lanes'] : nil
      return builtin unless names.is_a?(Array) && names.size.even?

      from = names.size / LaneGrid::ROWS
      return builtin unless PersonalKanbanBoard::COLUMNS_RANGE.cover?(from)

      build(names, from, raw)
    end

    def build(names, from, raw)
      to = raw['columns_count'].to_i
      to = from unless PersonalKanbanBoard::COLUMNS_RANGE.cover?(to)
      { 'columns_count' => to, 'lanes' => lane_names(names, from, to),
        **ROLE_INDEXES.to_h { |role| [role, lane_index(raw[role], from, to)] },
        'in_progress_status_ids' => InProgress.normalize_status_ids(raw['in_progress_status_ids']),
        **sort_orders(raw) }
    end
    private_class_method :build

    def sort_orders(raw)
      SortOrder::ROLES.to_h do |role|
        name = SortOrder.attribute(role).to_s
        [name, SortOrder.normalize(raw[name], role)]
      end
    end
    private_class_method :sort_orders

    def lane_names(names, from, to)
      names = names.map { |n| n.to_s.strip.first(PersonalKanbanBoard::LANE_NAME_MAX).presence || new_lane_name }
      LaneGrid.reshape(names, from: from, to: to) { new_lane_name }
    end
    private_class_method :lane_names

    # 列数を変える前の枠の添字を、変えた後の添字に写す。空か、消えた枠を指していたら nil。
    def lane_index(value, from, to)
      indexes = (0...(from * LaneGrid::ROWS)).to_a
      index = Integer(value.to_s, exception: false)
      return nil unless indexes.include?(index)

      LaneGrid.reshape(indexes, from: from, to: to) { nil }.index(index)
    end
    private_class_method :lane_index
  end
end
