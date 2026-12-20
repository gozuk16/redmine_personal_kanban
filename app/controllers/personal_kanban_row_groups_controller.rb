# frozen_string_literal: true

# プロジェクト設定の「パーソナルカンバン」タブから、行のグループの既定値を保存する（設計メモ 4.24）。
# row_group_mode が inherit なら自分の値を消して親をたどり、custom なら「絞らない」か使えるグループを持つ。
class PersonalKanbanRowGroupsController < ApplicationController
  MODES = %w[inherit custom].freeze

  menu_item :settings
  before_action :find_project_by_project_id, :authorize

  def update
    mode = params[:row_group_mode]
    value = params[:row_group]
    return head :unprocessable_entity unless MODES.include?(mode)
    return head :unprocessable_entity if mode == 'custom' && !RedminePersonalKanban::RowGroup.usable?(value)

    PersonalKanbanProjectSetting.save_for(@project, row_group: mode == 'custom' ? value : nil)
    flash[:notice] = l(:notice_successful_update)
    redirect_to settings_project_path(@project, 'personal_kanban')
  end
end
