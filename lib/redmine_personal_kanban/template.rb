# frozen_string_literal: true

module RedminePersonalKanban
  # 全体設定の「既定の枠テンプレート」（新しいボード設定の初期値。設計メモ 4.4）。
  #   { 'columns_count' => 4, 'lanes' => [枠の名前, ...], 'default_lane_index' => 4 or nil,
  #     'closed_lane_index' => 2 or nil }
  # default_lane_index が nil なら、ボードは先頭の枠を既定の枠にする（ユーザー決定 2026-12-12）。
  module Template
    BUILTIN_DEFAULT_LANE_INDEX = 4 # バックログ
    BUILTIN_CLOSED_LANE_INDEX = 2 # クローズ（DONE）

    module_function

    def builtin
      names = ::I18n.t(:personal_kanban_default_lane_names)
      { 'columns_count' => names.size / LaneGrid::ROWS, 'lanes' => names,
        'default_lane_index' => BUILTIN_DEFAULT_LANE_INDEX, 'closed_lane_index' => BUILTIN_CLOSED_LANE_INDEX }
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
      names = names.map { |n| n.to_s.strip.first(PersonalKanbanBoard::LANE_NAME_MAX).presence || new_lane_name }
      names = LaneGrid.reshape(names, from: from, to: to) do
        new_lane_name
      end
      { 'columns_count' => to, 'lanes' => names,
        'default_lane_index' => lane_index(raw['default_lane_index'], from, to),
        'closed_lane_index' => lane_index(raw['closed_lane_index'], from, to) }
    end
    private_class_method :build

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
