# frozen_string_literal: true

# カードのラベルの付け外しの API（設計メモ 4.34）。カードのメニューの「適用」につき 1 回呼ばれる。
# 1 枚ずつ保存し、保存できたカードの新しい中身と、保存できなかったカードの番号と理由を返す。
# 権限は、表示中のプロジェクトのボードを見る権限と、チケットごとの本体の編集の権限（LabelSaver）。
class PersonalKanbanLabelsController < ApplicationController
  include RedminePersonalKanban::CardData

  before_action :find_project_by_project_id, :authorize, :find_board, :parse_change, :find_field

  def update
    saver = RedminePersonalKanban::LabelSaver.new(user: User.current, project: @project, field: @field, change: @change)
    results = @change.issue_ids.index_with { |id| saver.save(id) }
    failures = results.select { |_, result| result.status == :failed }
    # 変える必要のなかったカードも、画面のほうが古いので返す
    render json: { cards: cards(results.keys - failures.keys), error: error_text(results, failures) }
  end

  private

  def find_board
    @board = PersonalKanbanBoard.for_project(@project)
    render_404 unless @board
  end

  def parse_change
    @change = RedminePersonalKanban::LabelChange.parse(params, max_cards: PersonalKanbanController.issue_limit)
    render_invalid unless @change
  end

  # ラベルにしたフィールドと、その値であること。どのチケットのプロジェクトでも見えないフィールドは、ないものと同じ応答にする。
  def find_field
    @field = RedminePersonalKanban::Labels.fields.find { |field| field.id == @change.field_id }
    render_invalid unless @field && (@change.value_ids - @field.enumerations.map(&:id)).empty? && field_visible?
  end

  def field_visible?
    project_ids = Issue.visible.where(id: @change.issue_ids, project_id: @project.self_and_descendants.select(:id))
                       .distinct.pluck(:project_id)
    Project.where(id: project_ids).any? { |project| @field.visible_by?(project, User.current) }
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

  # 「5 枚中 4 枚を変更しました。」と、理由ごとの「#312: 期日を入力してください」。全部保存できたら nil。
  def error_text(results, failures)
    return if failures.empty?

    reasons = failures.keys.group_by { |id| failures[id].reason }
    lines = reasons.map { |reason, ids| "#{ids.map { |id| "##{id}" }.join(', ')}: #{reason}" }
    [summary(results.values.map(&:status)), *lines].join("\n")
  end

  # 変える必要のなかったカードがあれば、その枚数も書く（書かないと、数が合わないように見える）
  def summary(statuses)
    unchanged = statuses.count(:unchanged)
    key = :error_personal_kanban_labels_partly_saved
    key = :error_personal_kanban_labels_partly_saved_with_unchanged if unchanged.positive?
    l(key, total: statuses.size, changed: statuses.count(:changed), unchanged: unchanged)
  end

  # 本文に errors を付けた 422（画面が古い）。並べ替え API と同じ形。
  def render_invalid
    render json: { errors: [l(:error_personal_kanban_invalid_labels)] }, status: 422
  end
end
