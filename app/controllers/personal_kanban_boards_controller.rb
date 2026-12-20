# frozen_string_literal: true

# プロジェクト設定の「パーソナルカンバン」タブから、ボード設定を作成・更新・削除する（設計メモ 4.4）。
class PersonalKanbanBoardsController < ApplicationController
  menu_item :settings
  before_action :find_project_by_project_id, :authorize

  def update
    @personal_kanban_board = PersonalKanbanBoard.find_by(project_id: @project.id) ||
                             PersonalKanbanBoard.build_for(@project)
    @personal_kanban_board.apply_form(board_params)
    if @personal_kanban_board.save
      flash[:notice] = l(:notice_successful_update)
      redirect_to_settings
    else
      render :edit, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotUnique
    # 一意制約に当たるのは、ほかのユーザーが同時にこのプロジェクトのボード設定を作成したときだけ。
    flash[:error] = l(:notice_personal_kanban_board_created_concurrently)
    redirect_to_settings
  end

  def destroy
    PersonalKanbanBoard.find_by(project_id: @project.id)&.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to_settings
  end

  private

  # board がない、または Hash でないときは空として扱い、検証エラーの画面を出す。
  def board_params
    permitted = params.permit(board: [:columns_count, :default_lane_key, :closed_lane_key, :in_progress_lane_key,
                                      :closed_range_mode, :closed_range_days, :week_start, :default_query_id,
                                      :show_root_issue, { lanes: %i[key name], in_progress_status_ids: [] }])
    permitted[:board].to_h
  end

  def redirect_to_settings
    redirect_to settings_project_path(@project, 'personal_kanban')
  end
end
