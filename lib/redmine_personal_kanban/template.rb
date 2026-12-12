# frozen_string_literal: true

module RedminePersonalKanban
  # 全体設定の「既定の枠テンプレート」（新しいボード設定の初期値。設計メモ 4.4）。
  #   { 'columns_count' => 4, 'lanes' => [枠の名前, ...], 'closed_lane_index' => 2 or nil }
  module Template
    BUILTIN_CLOSED_LANE_INDEX = 2 # クローズ（DONE）
    BUILTIN_BACKLOG_INDEX = 4 # バックログ

    module_function

    # 新しいボードの既定の枠。テンプレートに「バックログ」（言語ごとの既定の名前）があればそれ、なければ先頭
    # （ユーザー決定 2026-12-12）。
    def default_lane_index(template)
      template['lanes'].index(builtin['lanes'][BUILTIN_BACKLOG_INDEX]) || 0
    end

    def builtin
      names = ::I18n.t(:personal_kanban_default_lane_names)
      { 'columns_count' => names.size / LaneGrid::ROWS, 'lanes' => names,
        'closed_lane_index' => BUILTIN_CLOSED_LANE_INDEX }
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
      { 'columns_count' => to, 'lanes' => names, 'closed_lane_index' => closed_index(raw, from, to) }
    end
    private_class_method :build

    # 列数を変えて消えた枠を指していたら nil。
    def closed_index(raw, from, to)
      indexes = (0...(from * LaneGrid::ROWS)).to_a
      index = Integer(raw['closed_lane_index'].to_s, exception: false)
      return nil unless indexes.include?(index)

      LaneGrid.reshape(indexes, from: from, to: to) { nil }.index(index)
    end
    private_class_method :closed_index
  end
end
