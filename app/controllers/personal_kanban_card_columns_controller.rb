# frozen_string_literal: true

# プロジェクト設定の「パーソナルカンバン」タブから、カードの項目を保存する（設計メモ 4.14）。
# card_columns_mode が inherit なら自分の設定を消して親をたどり、custom なら選んだ項目（空なら項目なし）を持つ。
class PersonalKanbanCardColumnsController < ApplicationController
  MODES = %w[inherit custom].freeze

  menu_item :settings
  before_action :find_project_by_project_id, :authorize

  def update
    mode = params[:card_columns_mode]
    return head :unprocessable_entity unless MODES.include?(mode)

    if mode == 'custom'
      save_columns(RedminePersonalKanban::CardColumns.sanitize(params[:card_columns], @project))
    else
      PersonalKanbanProjectSetting.where(project_id: @project.id).delete_all
    end
    flash[:notice] = l(:notice_successful_update)
    redirect_to settings_project_path(@project, 'personal_kanban')
  end

  private

  # ほかのユーザーが同時に作成して一意の検証か一意制約に当たったら、1回だけ読み直して上書きする。
  def save_columns(names)
    attempts = 0
    begin
      setting = PersonalKanbanProjectSetting.find_or_initialize_by(project_id: @project.id)
      setting.card_columns = names
      setting.save!
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      attempts += 1
      retry if attempts < 2
      raise
    end
  end
end
