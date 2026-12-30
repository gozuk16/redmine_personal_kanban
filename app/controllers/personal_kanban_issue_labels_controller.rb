# frozen_string_literal: true

# チケット一覧など、ボード以外の画面からのラベルの付け外しの API（設計メモ 4.36）。メニューの「適用」につき 1 回呼ばれる。
# 1 件ずつ保存し、保存できなかったチケットの番号と理由を返す。画面は、応答の後に読み直す（personal_kanban_list_labels.js）。
# ボードもモジュールも要らない。権限は、チケットごとの本体の編集の権限だけを見る（LabelSaver）。
class PersonalKanbanIssueLabelsController < ApplicationController
  include RedminePersonalKanban::LabelRequest

  before_action :check_issue_count, :parse_change, :find_field

  def update
    results = save_labels
    error = error_text(results)
    # 本体の一括編集と同じ知らせ。読み直した画面に出る
    flash[:notice] = l(:notice_successful_update) if error.nil? && results.values.any? { |r| r.status == :changed }
    render json: { error: error }
  end

  private

  # ボードと違い、一覧では上限より多く選べることがある（1 ページの件数の設定、ほかのプラグインの画面）
  def check_issue_count
    limit = PersonalKanbanController.issue_limit
    ids = params[:issue_ids]
    return unless ids.is_a?(Array) && ids.size > limit

    render_invalid(l(:error_personal_kanban_labels_too_many, count: limit))
  end
end
