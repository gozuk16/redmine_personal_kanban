# frozen_string_literal: true

# 並べ替え API（設計メモ 4.3・4.7）。1回のドロップにつき1回呼ばれ、移動先の枠の順番を保存する。
# 権限は表示中のプロジェクト（URL のプロジェクト）で判定する。
class PersonalKanbanPositionsController < ApplicationController
  before_action :find_project_by_project_id, :authorize, :parse_move, :authorize_row, :find_board, :find_cards

  def update
    PersonalKanbanPosition.move!(board: @board, user: @principal, issue: @issue, lane_key: @move.lane_key,
                                 visible_ids: @move.visible_ids)
    head :no_content
  end

  private

  def parse_move
    @move = RedminePersonalKanban::Move.parse(params, max_cards: PersonalKanbanController.issue_limit)
    render_invalid_move unless @move
  end

  # 自分の行と、自分が属するグループの行は manage_own で足りる。ほかの行は manage_others が要る。
  def authorize_row
    own = @move.row_user_id == User.current.id || User.current.group_ids.include?(@move.row_user_id)
    return if own || User.current.allowed_to?(:manage_others_personal_kanban, @project)

    deny_access
  end

  def find_board
    @board = PersonalKanbanBoard.for_project(@project)
    render_404 unless @board
  end

  # 送られたカードが画面のとおりかを確かめる（設計メモ 4.7）。違えば 422 にし、位置は変えない。
  def find_cards
    @principal = find_principal
    issues = find_issues
    row = @principal && issues && row_for(@principal, issues)
    return render_invalid_move unless row && cards_in_place?(row)

    @issue = issues.find { |issue| issue.id == @move.issue_id }
  end

  # 行のユーザーかグループ。枠と行にする項目が、このボードで選べるものであること。
  def find_principal
    return unless @board.lane?(@move.lane_key) && row_field_option?

    Principal.where(type: %w[User Group]).find_by(id: @move.row_user_id)
  end

  # ボード画面の「行にする項目」と同じ選択肢。
  def row_field_option?
    RedminePersonalKanban::RowField.options(@project).rassoc(@move.row_field)
  end

  # 送られたチケット。どれも見えていて、表示中のプロジェクトの配下にあること。
  def find_issues
    issues = Issue.visible.where(id: @move.visible_ids, project_id: @project.self_and_descendants.select(:id)).to_a
    issues if issues.size == @move.visible_ids.size
  end

  # 画面と同じ振り分け（BoardView）で作った、principal の行。送られたカードがその行に1枚もなければ nil。
  def row_for(principal, issues)
    positions = PersonalKanbanPosition.where(board_project_id: @board.project_id, user_id: principal.id,
                                             issue_id: issues.map(&:id))
    view = RedminePersonalKanban::BoardView.new(board: @board, issues: issues, row_field: @move.row_field,
                                                positions: positions.to_a, current_user: User.current)
    view.rows.find { |row| row.principal == principal }
  end

  # 動かすチケットは行のどこかに、ほかのカードは移動先の枠にある。
  def cards_in_place?(row)
    lane_ids = row.lanes[@move.lane_key].map(&:id)
    row.lanes.values.flatten.map(&:id).include?(@move.issue_id) &&
      (@move.visible_ids - [@move.issue_id] - lane_ids).empty?
  end

  # :unprocessable_entity は Rack 3.1 で :unprocessable_content に名前が変わったので、数値で書く。
  def render_invalid_move
    render json: { errors: [l(:error_personal_kanban_invalid_move)] }, status: 422
  end
end
