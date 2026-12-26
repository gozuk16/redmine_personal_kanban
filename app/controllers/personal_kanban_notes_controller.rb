# frozen_string_literal: true

# カードの詳細のパネル（設計メモ 4.12・4.27）。ボードで1枚だけ選んだカードのチケットの見出し（番号・件名・ステータス・
# 担当者）、親子と関連するチケット（設計メモ 4.31）、説明、新しいコメントを、HTML の部品で返す。
class PersonalKanbanNotesController < ApplicationController
  NOTES_LIMIT = 10

  before_action :find_project_by_project_id, :authorize, :find_board_issue

  def show
    # 本体と同じ規則で見えるコメント（非公開のコメントを含む）。作成日時の古い順で、indice はチケット画面の番号。
    # 古い順なので、末尾の NOTES_LIMIT 件を逆にすると新しい順になる。
    @notes = @issue.visible_journals_with_index.select { |journal| journal.notes.present? }
                   .last(NOTES_LIMIT).reverse
    @related_issues = RedminePersonalKanban::RelatedIssues.for_issue(@issue, User.current)
    render layout: false
  end

  private

  # 見えないチケットと、表示中のプロジェクトの配下にないチケットは 404。
  def find_board_issue
    @issue = Issue.visible.where(project_id: @project.self_and_descendants.select(:id)).find_by(id: params[:issue_id])
    render_404 unless @issue
  end
end
