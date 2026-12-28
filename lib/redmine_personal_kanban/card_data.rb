# frozen_string_literal: true

module RedminePersonalKanban
  # カード（personal_kanban/_card）を描くのに要るもの。ボード画面と、ラベルを変えたカードを差し替える API で使う
  # （設計メモ 4.34）。コントローラーに include する。@project・@board・@query が要る。
  module CardData
    extend ActiveSupport::Concern

    included do
      helper :queries
      include QueriesHelper
      helper :issues
      helper :custom_fields
      helper :personal_kanban
      helper :personal_kanban_card_fields
      helper :personal_kanban_footer
    end

    private

    # 子孫のプロジェクトを常に含める（設計メモ 4.2・4.5）。
    def include_subprojects
      @query.add_filter('subproject_id', '*', ['']) unless @query.has_filter?('subproject_id')
    end

    # カードの項目は、クエリの表示項目ではなくプロジェクトごとの設定で決める（設計メモ 4.14）。
    # 表示項目に入れておくと、本体の IssueQuery#issues が作業時間などをまとめて読む。保存はしない。
    # 項目なし（空の配列）は、本体が「既定の表示項目」と扱わないよう、常に出す ID だけにする。
    def apply_card_columns
      names = CardColumns.resolve(@project).names
      @query.column_names = names && (names.presence || %w[id])
    end

    def load_card_data(issues)
      @root_issues = @board.show_root_issue ? root_issues_of(issues) : {}
      @card_assignees = card_assignees(issues)
      @recent_update = RecentUpdate.new(User.current, issues.map(&:id))
      @card_labels = CardLabels.new(User.current, issues)
    end

    # カードのフッターの担当者（設計メモ 4.18）。{principal_id => User か Group}。カードごとに読まず、まとめて読む。
    # Gravatar が ON なら、アバターに使うメールアドレスも一緒に読む。
    def card_assignees(issues)
      ids = issues.filter_map(&:assigned_to_id).uniq
      return {} if ids.empty?

      users = User.where(id: ids)
      users = users.preload(:email_address) if Setting.gravatar_enabled?
      (users.to_a + Group.where(id: ids).to_a).index_by(&:id)
    end

    # カードに出す ROOT のチケット（設計メモ 4.13）。{root_id => Issue}。
    # 見る人が見られない ROOT は入れない。カードごとに読まず、まとめて読む。
    def root_issues_of(issues)
      ids = issues.filter_map { |issue| issue.root_id if issue.root_id && issue.root_id != issue.id }.uniq
      ids.empty? ? {} : Issue.visible.where(id: ids).index_by(&:id)
    end
  end
end
