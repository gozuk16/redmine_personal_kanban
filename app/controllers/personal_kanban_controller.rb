# frozen_string_literal: true

# ボードの表示（設計メモ 4.5・4.6）。チケットの絞り込みは本体の IssueQuery をそのまま使う。
class PersonalKanbanController < ApplicationController
  ISSUE_LIMIT = 500

  menu_item :personal_kanban
  before_action :find_project_by_project_id, :authorize

  helper :queries
  include QueriesHelper
  helper :issues
  helper :custom_fields
  helper :personal_kanban

  def self.issue_limit
    ISSUE_LIMIT
  end

  def show
    @board = PersonalKanbanBoard.for_project(@project)
    return unless @board

    # 第2引数 false: チケット一覧のセッション上のクエリを上書きしない。
    retrieve_query(IssueQuery, false)
    apply_board_scope
    read_view_options
    @board_view = build_board_view if @query.valid?
  end

  private

  # ボード画面だけの選択（行にする項目、終了済みのチケット）。知らない値なら既定に戻す。
  def read_view_options
    @row_field_options = row_field_options(@project)
    @row_field = @row_field_options.rassoc(params[:row_field]) ? params[:row_field] : 'assigned_to'
    @closed_filter = RedminePersonalKanban::ClosedFilter.find(params[:closed_range])
  end

  # 行にできる項目: 担当者と、このプロジェクトで使えるユーザー型のチケットのカスタムフィールド。
  def row_field_options(project)
    fields = project.all_issue_custom_fields.select do |field|
      field.field_format == 'user' && field.visible_by?(project, User.current)
    end
    [[l(:field_assigned_to), 'assigned_to']] + fields.map { |field| [field.name, "cf_#{field.id}"] }
  end

  # フィルターを指定せずに開いたとき（「クリア」を含む）はステータスを「すべて」にし、
  # 子孫のプロジェクトを常に含める（設計メモ 4.2・4.5）。
  # f がなければ、本体の build_from_params はステータスを既定の「未完了」のまま残すため。
  def apply_board_scope
    @query.add_filter('status_id', '*', ['']) if params[:query_id].blank? && params[:f].blank?
    @query.add_filter('subproject_id', '*', ['']) unless @query.has_filter?('subproject_id')
  end

  def build_board_view
    limit = self.class.issue_limit
    issues = @query.issues(limit: limit + 1, conditions: @closed_filter.conditions(@board, User.current),
                           include: @row_field == 'assigned_to' ? [] : %i[custom_values tracker])
    @over_limit = issues.size > limit
    issues = issues.first(limit)
    positions = PersonalKanbanPosition.where(board_project_id: @board.project_id, issue_id: issues.map(&:id))
    RedminePersonalKanban::BoardView.new(board: @board, issues: issues, row_field: @row_field,
                                         positions: positions.to_a, current_user: User.current)
  end
end
