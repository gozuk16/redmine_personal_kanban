# frozen_string_literal: true

# ボードの表示（設計メモ 4.5・4.6）。チケットの絞り込みは本体の IssueQuery をそのまま使う。
class PersonalKanbanController < ApplicationController
  # URL の条件に数えないパラメータ（設計メモ 4.11・4.14）。ボード画面だけの選択と、ボードでは効かない表示項目（c）。
  NON_CONDITION_PARAMS = %w[row_field row_group closed_range c].freeze

  menu_item :personal_kanban
  before_action :find_project_by_project_id, :authorize

  helper :queries
  include QueriesHelper
  helper :issues
  helper :custom_fields
  helper :personal_kanban
  helper :personal_kanban_card_fields
  helper :personal_kanban_footer

  # 件数の上限（設計メモ 4.28）。全体設定で変えられる。
  def self.issue_limit
    RedminePersonalKanban::IssueLimit.value
  end

  def show
    @board = PersonalKanbanBoard.for_project(@project)
    return unless @board

    retrieve_board_query
    apply_board_scope
    apply_card_columns
    read_view_options
    @board_view = build_board_view if @query.valid?
  end

  private

  # ボード画面だけの選択（行にする項目、終了済みのチケット）。指定がないか知らない値なら既定に戻す。
  # 行にする項目の既定は、プロジェクトの設定 → 祖先 → 全体設定 → 担当者（設計メモ 4.23）。
  def read_view_options
    @row_field_options = RedminePersonalKanban::RowField.options(@project)
    @row_field = params[:row_field]
    @row_field = RedminePersonalKanban::RowField.default_for(@project) unless @row_field_options.rassoc(@row_field)
    read_row_group
    @closed_filter = RedminePersonalKanban::ClosedFilter.find(params[:closed_range])
  end

  # 行のグループ（設計メモ 4.24）。URL の値が「絞らない」か使えるグループならそれ、なければ既定値。
  def read_row_group
    @row_group_options = RedminePersonalKanban::RowGroup.options
    value = params[:row_group]
    return @row_group = nil if value == RedminePersonalKanban::RowGroup::NONE

    @row_group = RedminePersonalKanban::RowGroup.find(value) || RedminePersonalKanban::RowGroup.default_for(@project)
  end

  # 何も指定せずに開いたときは、ボード設定の既定のクエリを使う（設計メモ 4.11）。
  # URL で条件を指定したときと、既定のクエリを使えないときは、本体と同じく URL からクエリを作る。
  def retrieve_board_query
    if @board.default_query_id.present? && !url_conditions?
      @default_query = @board.default_query_for(User.current)
      @default_query_unusable = @default_query.nil?
    end
    # 第2引数 false: チケット一覧のセッション上のクエリを上書きしない。
    return retrieve_query(IssueQuery, false) unless @default_query

    # 本体の retrieve_query は全体と表示中のプロジェクトのクエリしか探さないので、ボードの側で読む。
    # 子プロジェクトで親のボードを使うときも、親のプロジェクトのクエリを使えるようにするため。
    # 本体の query_id の場合と同じく、project の付け替えとフィルターの追加はメモリ上だけで、保存しない。
    @query = @default_query
    @query.project = @project
  end

  def url_conditions?
    (request.query_parameters.keys - NON_CONDITION_PARAMS).any?
  end

  # 保存済みのクエリを使わず、URL でステータスも指定せずに開いたとき（「クリア」を含む）はステータスを「すべて」にし、
  # 子孫のプロジェクトを常に含める（設計メモ 4.2・4.5）。
  # ステータスの指定がなければ、本体の build_from_params はステータスを既定の「未完了」のまま残すため。
  def apply_board_scope
    @query.add_filter('status_id', '*', ['']) if @query.new_record? && !status_in_url?
    @query.add_filter('subproject_id', '*', ['']) unless @query.has_filter?('subproject_id')
  end

  # カードの項目は、クエリの表示項目ではなくプロジェクトごとの設定で決める（設計メモ 4.14）。
  # 表示項目に入れておくと、本体の IssueQuery#issues が作業時間などをまとめて読む。保存はしない。
  # 項目なし（空の配列）は、本体が「既定の表示項目」と扱わないよう、常に出す ID だけにする。
  def apply_card_columns
    names = RedminePersonalKanban::CardColumns.resolve(@project).names
    @query.column_names = names && (names.presence || %w[id])
  end

  # f・fields で送られたフィルター、または本体の短縮形（?status_id=o）のステータス。
  def status_in_url?
    params[:f].present? || params[:fields].present? || params[:status_id].present?
  end

  def build_board_view
    issues = board_issues
    @root_issues = @board.show_root_issue ? root_issues_of(issues) : {}
    @card_assignees = card_assignees(issues)
    @recent_update = RedminePersonalKanban::RecentUpdate.new(User.current, issues.map(&:id))
    @card_labels = RedminePersonalKanban::CardLabels.new(User.current, issues)
    positions = PersonalKanbanPosition.where(board_project_id: @board.project_id, issue_id: issues.map(&:id))
    RedminePersonalKanban::BoardView.new(board: @board, issues: issues, row_field: @row_field,
                                         positions: positions.to_a, current_user: User.current, row_group: @row_group)
  end

  # 上限を超えたら @over_limit を立て、上限までを返す。
  # 条件を付けて上限までの ID を先に取り、その ID でチケットを読む（設計メモ 4.24）。本体の issues に上限と
  # 関連の読み込み（include）を一緒に渡すと、Rails は ID を取った後の読み込みにも同じ条件を付ける。そこに行の
  # グループの副問い合わせが入ると、PostgreSQL が遅い計画を選ぶため（5 万件で約 800 ms。分けると約 40 ms）。
  # 行のグループで絞らないときも、読み方を 1 つにするため同じにする（速さは変わらない）。
  def board_issues
    limit = self.class.issue_limit
    conditions = board_conditions
    ids = @query.issue_ids(limit: limit + 1, conditions: conditions)
    @over_limit = ids.size > limit
    # 検索結果の件数（設計メモ 4.29）
    @board_issue_count, @filter_issue_count =
      RedminePersonalKanban::IssueCount.counts(@query, conditions, ids, over_limit: @over_limit)
    return [] if ids.empty?

    # トラッカーはカードのフッター（設計メモ 4.18）と、行にするカスタムフィールドを見られるかの判定に使う
    @query.issues(conditions: { id: ids.first(limit) },
                  include: @row_field == 'assigned_to' ? %i[tracker] : %i[custom_values tracker])
  end

  # クエリに足す条件: 終了済みのチケットの範囲と、行のグループ（設計メモ 4.24。上限を絞った後の件数で数えるため）。
  def board_conditions
    [@closed_filter.conditions(@board, User.current),
     RedminePersonalKanban::RowGroup.issue_conditions(@row_group, @row_field, User.current)]
      .compact.map { |conditions| "(#{Issue.sanitize_sql(conditions)})" }.join(' AND ').presence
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
