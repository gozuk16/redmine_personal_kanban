# frozen_string_literal: true

module RedminePersonalKanban
  # カードのメニュー（設計メモ 4.26）。ボード画面の form が本体のコンテキストメニューの要求に添える値
  # （personal_kanban[project_id・row_user_id・lane_key・at_top・at_bottom]）から、出す項目を決める。
  # 値は personal_kanban.js が、選んだカードが同じ行・同じ枠にあるときだけ書く。
  # 項目を押したあとは、並べ替え API がもう一度すべてを確かめるので、ここでは出してよいかだけを見る。
  class CardMenu
    FIELDS = %i[project_id row_user_id lane_key at_top at_bottom].freeze

    attr_reader :lanes, :lane_key, :at_top, :at_bottom

    # 出してよければ CardMenu、だめなら nil。
    def self.build(params, user)
      return unless params.is_a?(ActionController::Parameters)

      # 知らないキーは捨てる（action_on_unpermitted_parameters を :raise にした環境でも例外にしない）
      values = params.slice(*FIELDS).permit(*FIELDS)
      project = viewable_project(values[:project_id], user)
      board = project && PersonalKanbanBoard.for_project(project)
      return unless board&.lane?(values[:lane_key]) && movable_row?(user, project, values[:row_user_id])

      new(board, values)
    end

    def self.viewable_project(id, user)
      project = Project.find_by(id: Move.to_id(id))
      project if project && user.allowed_to?(:view_personal_kanban, project)
    end

    def self.movable_row?(user, project, id)
      row_user_id = Move.to_id(id)
      row_user_id && RowPermission.allowed?(user, project, row_user_id)
    end

    # lanes は [[枠のキー, 名前], ...]（ボードの枠の順）
    def initialize(board, values)
      @lanes = board.lanes.map { |lane| [lane['key'], lane['name']] }
      @lane_key = values[:lane_key]
      @at_top = values[:at_top] == '1'
      @at_bottom = values[:at_bottom] == '1'
    end
  end
end
