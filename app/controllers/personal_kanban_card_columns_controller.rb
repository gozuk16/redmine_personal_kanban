# frozen_string_literal: true

# プロジェクト設定の「パーソナルカンバン」タブから、カードの項目を保存する（設計メモ 4.14）。
# card_columns_mode が inherit なら自分の値を消して親をたどり（行にする項目の値は残す）、custom なら選んだ項目（空なら項目なし）を持つ。
class PersonalKanbanCardColumnsController < ApplicationController
  MODES = %w[inherit custom].freeze

  menu_item :settings
  before_action :find_project_by_project_id, :authorize

  def update
    mode = params[:card_columns_mode]
    return head :unprocessable_entity unless MODES.include?(mode)

    columns = (RedminePersonalKanban::CardColumns.sanitize(params[:card_columns], @project) if mode == 'custom')
    PersonalKanbanProjectSetting.save_for(@project, card_columns: columns)
    flash[:notice] = l(:notice_successful_update)
    redirect_to settings_project_path(@project, 'personal_kanban')
  end
end
