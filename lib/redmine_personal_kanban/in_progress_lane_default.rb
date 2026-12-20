# frozen_string_literal: true

module RedminePersonalKanban
  # 進行中チケットの枠が「ない」か「空」の、保存済みの全体設定のテンプレートと作成済みのボードに、
  # 名前が組み込みの進行中の枠の名前と完全一致する枠がちょうど 1 つあれば、それを進行中の枠にする
  # （ユーザー決定 2026-12-20。Q9-1・Q9-2 の A。db/migrate/011）。表示は変わらない（Q-B の B2）。
  # down は、進行中の枠が名前の一致するただ 1 つの枠なら空に戻す（書き換えたかどうかは記録しないため、同じ規則で戻す）。
  module InProgressLaneDefault
    NAMES = ['いまやってる（WIP）', 'Doing (WIP)'].freeze
    SETTING_NAME = 'plugin_redmine_personal_kanban'

    # マイグレーションの時点の表だけを読み書きする。モデルの検証と、後から足す列に左右されないため。
    class Board < ActiveRecord::Base
      self.table_name = 'personal_kanban_boards'
    end

    module_function

    def up
      Board.reset_column_information
      Board.where(in_progress_lane_key: [nil, '']).find_each do |board|
        key = matching_key(parse_lanes(board.lanes))
        board.update_column(:in_progress_lane_key, key) if key
      end
      update_template { |template, index| template['in_progress_lane_index'].blank? ? index.to_s : nil }
    end

    def down
      Board.reset_column_information
      Board.where.not(in_progress_lane_key: [nil, '']).find_each do |board|
        key = matching_key(parse_lanes(board.lanes))
        board.update_column(:in_progress_lane_key, nil) if key && key == board.in_progress_lane_key
      end
      update_template { |template, index| template['in_progress_lane_index'].to_s == index.to_s ? '' : nil }
    end

    # 名前が一致するただ 1 つの枠のキー。なければ nil。
    def matching_key(lanes)
      matches = Array(lanes).select { |lane| NAMES.include?(lane['name']) }
      matches.first['key'] if matches.size == 1
    end

    # 全体設定は、保存したことがあるときだけ書き換える（保存していなければ組み込みのテンプレートを使うため）。
    # ブロックは、テンプレートと名前の一致する枠の添字を受け取り、新しい in_progress_lane_index（変えないなら nil）を返す。
    def update_template
      return unless Setting.exists?(name: SETTING_NAME)

      settings = Setting.plugin_redmine_personal_kanban
      template = settings['default_template']
      index = matching_index(template['lanes']) if template.is_a?(Hash)
      value = index && yield(template, index)
      return if value.nil?

      Setting.plugin_redmine_personal_kanban =
        settings.to_h.merge('default_template' => template.to_h.merge('in_progress_lane_index' => value))
    end

    # テンプレートの枠の名前のうち、一致するただ 1 つの添字。なければ nil。
    def matching_index(names)
      return unless names.is_a?(Array)

      matches = names.each_index.select { |i| NAMES.include?(names[i]) }
      matches.first if matches.size == 1
    end

    # 形の壊れた値は書き換えない（表示のときと同じく、検証で無効になる値として残す）。
    def parse_lanes(raw)
      lanes = JSON.parse(raw.to_s)
      lanes if lanes.is_a?(Array) && lanes.all? { |lane| lane.is_a?(Hash) }
    rescue JSON::ParserError
      nil
    end
    private_class_method :matching_key, :update_template, :matching_index, :parse_lanes
  end
end
