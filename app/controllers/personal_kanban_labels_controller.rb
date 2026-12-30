# frozen_string_literal: true

# カードのラベルの付け外しの API（設計メモ 4.34）。カードのメニューの「適用」につき 1 回呼ばれる。
# 1 枚ずつ保存し、保存できたカードの新しい中身と、保存できなかったカードの番号と理由を返す。
# 権限は、表示中のプロジェクトのボードを見る権限と、チケットごとの本体の編集の権限（LabelSaver）。
class PersonalKanbanLabelsController < ApplicationController
  include RedminePersonalKanban::CardData
  include RedminePersonalKanban::LabelRequest

  before_action :find_project_by_project_id, :authorize, :find_board, :parse_change, :find_field

  def update
    results = save_labels
    saved = results.reject { |_, result| result.status == :failed }
    # 変える必要のなかったカードも、画面のほうが古いので返す
    render json: { cards: cards(saved.keys), error: error_text(results) }
  end

  private

  def find_board
    @board = PersonalKanbanBoard.for_project(@project)
    render_404 unless @board
  end

  # カードの新しい中身。外側の要素は画面のものを残すので、その class（サーバーが決めるもの）と style は別に返す。
  def cards(ids)
    return [] if ids.empty?

    @query = IssueQuery.new(name: '_', project: @project)
    @query.filters = {}
    include_subprojects
    apply_card_columns
    issues = @query.issues(conditions: { id: ids }, include: %i[custom_values tracker])
    load_card_data(issues)
    columns = helpers.personal_kanban_card_columns(@query, row_field)
    issues.map { |issue| card(issue, columns) }
  end

  def card(issue, columns)
    { id: issue.id,
      classes: helpers.personal_kanban_card_state_classes(issue),
      style: helpers.personal_kanban_status_color_style(issue).to_s,
      html: render_to_string(partial: 'personal_kanban/card_content', formats: [:html],
                             locals: { issue: issue, columns: columns }) }
  end

  # 画面で行にしている項目。カードの項目の行には出さない。知らない値なら既定に戻す。
  def row_field
    option = RedminePersonalKanban::RowField.options(@project).rassoc(params[:row_field])
    option ? option.last : RedminePersonalKanban::RowField.default_for(@project)
  end
end
