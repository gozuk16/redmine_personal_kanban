# frozen_string_literal: true

# プロジェクト設定の「パーソナルカンバン」タブから、行にする項目の既定値を保存する（設計メモ 4.23）。
# row_field_mode が inherit なら自分の値を消して親をたどり、custom ならボード画面と同じ選択肢から選んだ値を持つ。
class PersonalKanbanRowFieldsController < ApplicationController
  MODES = %w[inherit custom].freeze

  menu_item :settings
  before_action :find_project_by_project_id, :authorize

  def update
    mode = params[:row_field_mode]
    value = params[:row_field]
    return head :unprocessable_entity unless MODES.include?(mode)
    return head :unprocessable_entity if mode == 'custom' && !selectable?(value)

    PersonalKanbanProjectSetting.save_for(@project, row_field: mode == 'custom' ? value : nil)
    flash[:notice] = l(:notice_successful_update)
    redirect_to settings_project_path(@project, 'personal_kanban')
  end

  private

  def selectable?(value)
    value.is_a?(String) && RedminePersonalKanban::RowField.options(@project).rassoc(value)
  end
end
