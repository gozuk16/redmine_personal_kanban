# frozen_string_literal: true

# 並べ替え API（設計メモ 4.3・4.7・4.26）。1回のドロップか、カードのメニューの1回の操作につき1回呼ばれ、
# 移動先の枠の順番を保存する。動かすカードは1枚か、同じ行の複数枚。
# 権限は表示中のプロジェクト（URL のプロジェクト）で判定する。
class PersonalKanbanPositionsController < ApplicationController
  before_action :find_project_by_project_id, :authorize, :parse_move, :authorize_row, :find_board,
                :check_contiguous

  # 送られたカードの確認と保存を、同じボードのロックの中で行う。ロックの外で確かめると、
  # その間に別の人が動かしたカードを、移動先の枠へ黙って戻してしまうため。
  def update
    PersonalKanbanPosition.transaction do
      PersonalKanbanBoard.lock.find(@board.id)
      principal, issues, parents = find_cards
      next render_invalid_move unless principal

      order = PersonalKanbanPosition.move!(board: @board, user: principal, issues: issues, lane_key: @move.lane_key,
                                           visible_ids: @move.visible_ids, parents: parents)
      render_moved(order)
    end
  end

  private

  def parse_move
    @move = RedminePersonalKanban::Move.parse(params, max_cards: PersonalKanbanController.issue_limit)
    render_invalid_move unless @move
  end

  def authorize_row
    deny_access unless RedminePersonalKanban::RowPermission.allowed?(User.current, @project, @move.row_user_id)
  end

  def find_board
    @board = PersonalKanbanBoard.for_project(@project)
    render_404 unless @board
  end

  # 親子をまとめるボードでは、動かした子が移動先の親の下に入るので、動かすカードが続いているとは限らない（設計メモ 4.32）。
  def check_contiguous
    render_invalid_move unless @board.group_family || @move.contiguous?
  end

  # 送られたカードが画面のとおりなら [行のユーザー, 動かすチケットの配列, 枠の中の親子]、違えば nil（設計メモ 4.7・4.32）。
  def find_cards
    principal = find_principal
    issues = find_issues
    return unless principal && issues

    view = view_for(principal, issues)
    row = view.rows.find { |candidate| candidate.principal == principal }
    return unless row && cards_in_place?(row)

    [principal, issues.select { |issue| @move.issue_ids.include?(issue.id) }, view.families.parents(@move.visible_ids)]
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
    # BoardView が読む関連を先に読む（カードごとに SQL を出さないため）。
    issues = Issue.visible.includes(:status, :project, :tracker, :custom_values)
                  .where(id: @move.visible_ids, project_id: @project.self_and_descendants.select(:id)).to_a
    issues if issues.size == @move.visible_ids.size
  end

  # 画面と同じ振り分け。
  def view_for(principal, issues)
    positions = PersonalKanbanPosition.where(board_project_id: @board.project_id, user_id: principal.id,
                                             issue_id: issues.map(&:id))
    RedminePersonalKanban::BoardView.new(board: @board, issues: issues, row_field: @move.row_field,
                                         positions: positions.to_a, current_user: User.current)
  end

  # 動かすチケットはどれも行のどこかに、ほかのカードは移動先の枠にある。
  def cards_in_place?(row)
    lane_ids = row.lanes[@move.lane_key].map(&:id)
    (@move.issue_ids - row.lanes.values.flatten.map(&:id)).empty? &&
      (@move.visible_ids - @move.issue_ids - lane_ids).empty?
  end

  # 親子をまとめるボードでは、送られたカードの保存した順を返す（設計メモ 4.32）。画面の順は、これをまとめたもの。
  def render_moved(order)
    return head :no_content unless @board.group_family

    render json: { issue_ids: order & @move.visible_ids }
  end

  # :unprocessable_entity は Rack 3.1 で :unprocessable_content に名前が変わったので、数値で書く。
  def render_invalid_move
    render json: { errors: [l(:error_personal_kanban_invalid_move)] }, status: 422
  end
end
