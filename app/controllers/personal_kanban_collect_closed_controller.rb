# frozen_string_literal: true

# 完了したチケットを完了の枠へまとめて移す API（設計メモ 4.25）。ボード画面のボタンが、画面に出ていて並べ替えられる行の、
# 完了の枠の外にある終了済みのカードを送る。権限は並べ替え API と同じく、表示中のプロジェクトで行ごとに判定する。
class PersonalKanbanCollectClosedController < ApplicationController
  # 1 枚のチケットが複数の行に出ることがある（複数の値を持つカスタムフィールド）ので、表示の上限より多く受ける。
  MAX_CARDS_PER_ISSUE = 10

  before_action :find_project_by_project_id, :authorize, :parse_cards, :authorize_rows, :find_board

  def self.max_cards
    PersonalKanbanController.issue_limit * MAX_CARDS_PER_ISSUE
  end

  # 確認と削除を、同じボードのロックの中で行う。完了の枠の設定は、ロックしてから読み直したものを使う。
  def create
    PersonalKanbanPosition.transaction do
      board = PersonalKanbanBoard.lock.find(@board.id)
      next render_invalid unless board.lane?(board.closed_lane_key) && closed_issues?

      count = PersonalKanbanPosition.collect_closed!(board: board, issue_ids_by_user: @cards)
      # 画面は応答のあとに読み直すので、そこで出す。
      flash[:notice] = l(:notice_personal_kanban_closed_collected,
                         count: count, lane: RedminePersonalKanban::CollectClosed.lane_name(board))
      head :no_content
    end
  end

  private

  def parse_cards
    @cards = RedminePersonalKanban::CollectClosed.parse(params, max_cards: self.class.max_cards)
    render_invalid unless @cards
  end

  def authorize_rows
    allowed = @cards.keys.all? do |user_id|
      RedminePersonalKanban::RowPermission.allowed?(User.current, @project, user_id)
    end
    deny_access unless allowed
  end

  def find_board
    @board = PersonalKanbanBoard.for_project(@project)
    render_404 unless @board
  end

  # 送られたチケットがどれも、見えていて、表示中のプロジェクトの配下にあり、終了済みであること。
  def closed_issues?
    ids = @cards.values.flatten.uniq
    Issue.visible.joins(:status).where(id: ids, project_id: @project.self_and_descendants.select(:id))
         .where(IssueStatus.table_name => { is_closed: true }).count == ids.size
  end

  # 本文に errors を付けた 422（画面が古い）。並べ替え API と同じ形。
  def render_invalid
    render json: { errors: [l(:error_personal_kanban_invalid_collect_closed)] }, status: 422
  end
end
