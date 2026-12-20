# frozen_string_literal: true

module RedminePersonalKanban
  # 0.1.x の枠の名前の初期値を、新しい初期値に書き換える（ユーザー決定 2026-12-20。db/migrate/006）。
  # 書き換えるのは、古い初期値と完全に一致する名前だけ。利用者が付けた名前、枠のキー、配置は変えない。
  module LaneNameRename
    OLD_TO_NEW = {
      'レビュー待ち' => '作業待ち', 'クローズ（DONE）' => '完了（DONE）', 'クローズ待ち' => '完了待ち',
      'Awaiting review' => 'Awaiting work', 'Closed (DONE)' => 'Done (DONE)', 'Awaiting close' => 'Awaiting completion'
    }.freeze
    SETTING_NAME = 'plugin_redmine_personal_kanban'

    # マイグレーションの時点の表だけを読み書きする。モデルの検証と、後から足す列に左右されないため。
    class Board < ActiveRecord::Base
      self.table_name = 'personal_kanban_boards'
    end

    module_function

    # mapping は OLD_TO_NEW（up）か、その逆（down）。
    def apply(mapping)
      rename_boards(mapping)
      rename_template(mapping)
    end

    def rename_boards(mapping)
      Board.reset_column_information
      Board.find_each do |board|
        lanes = parse_lanes(board.lanes)
        next unless lanes

        renamed = lanes.map { |lane| lane.merge('name' => mapping.fetch(lane['name'], lane['name'])) }
        board.update_column(:lanes, renamed.to_json) if renamed != lanes
      end
    end

    # 全体設定は、保存したことがあるときだけ書き換える（保存していなければロケールの初期値を使うため）。
    def rename_template(mapping)
      return unless Setting.exists?(name: SETTING_NAME)

      settings = Setting.plugin_redmine_personal_kanban
      template = settings['default_template']
      return unless template.is_a?(Hash) && template['lanes'].is_a?(Array)

      renamed = template['lanes'].map { |name| mapping.fetch(name, name) }
      return if renamed == template['lanes']

      Setting.plugin_redmine_personal_kanban =
        settings.to_h.merge('default_template' => template.to_h.merge('lanes' => renamed))
    end

    # 形の壊れた値は書き換えない（表示のときと同じく、検証で無効になる値として残す）。
    def parse_lanes(raw)
      lanes = JSON.parse(raw.to_s)
      lanes if lanes.is_a?(Array) && lanes.all? { |lane| lane.is_a?(Hash) }
    rescue JSON::ParserError
      nil
    end
    private_class_method :rename_boards, :rename_template, :parse_lanes
  end
end
