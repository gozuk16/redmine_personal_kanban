# frozen_string_literal: true

module RedminePersonalKanban
  # チケットを行（行フィールドのユーザーまたはグループ）と枠に振り分ける（設計メモ 4.3・4.5）。
  class BoardView
    # principal が nil なら「未割り当て」行。lanes はボードの全枠を、枠の順に持つ。
    # orders は {チケットの ID => 親子をまとめる前の、枠の中での順}。まとめないボードでは空。
    Row = Struct.new(:principal, :lanes, :orders) do
      def sortable?
        !principal.nil?
      end
    end

    # row_field は "assigned_to" か "cf_<id>"（ユーザー型のチケットのカスタムフィールド）。
    # positions はこのボードの位置レコード。行と関係ないものが混ざっていてもよい。
    # row_group は行のグループ（設計メモ 4.24）。nil なら絞らない。並べ替え API は渡さない（行の判定は今のまま）。
    def initialize(board:, issues:, row_field:, positions:, current_user:, row_group: nil)
      @board = board
      @issues = issues
      @row_field = row_field
      @row_group = row_group
      @positions = positions.index_by { |position| [position.user_id, position.issue_id] }
      @current_user = current_user
    end

    # 行の並び: ログインユーザー、それ以外の名前順、未割り当て。
    def rows
      @rows ||= issues_by_principal
                .select { |principal, _| in_row_group?(principal) }
                .sort_by { |principal, _| row_order(principal) }
                .map { |principal, issues| build_row(principal, lanes_for(principal, issues)) }
    end

    # 同じ枠の親子のまとめ方（設計メモ 4.32）。まとめないボードでは、どのチケットにも親がないものとして扱う。
    def families
      @families ||= Families.new(@board.group_family ? @issues : [])
    end

    private

    # 行のグループで絞るときは、メンバーのユーザーとグループ自身の行だけを残す（ほかのグループ・未割り当て・
    # メンバーでない自分の行は隠す。Q8-4〜6 の A）。
    def in_row_group?(principal)
      return true unless @row_group

      principal == @row_group || (principal.is_a?(User) && row_group_member_ids.include?(principal.id))
    end

    def row_group_member_ids
      @row_group_member_ids ||= @row_group.user_ids.to_set
    end

    # 行フィールドの値が空か、そのユーザーがいなければ未割り当て（nil）にする。
    def issues_by_principal
      ids_by_issue = @issues.to_h { |issue| [issue, principal_ids(issue)] }
      principals = Principal.where(id: ids_by_issue.values.flatten.uniq).index_by(&:id)
      ids_by_issue.each_with_object({}) do |(issue, ids), rows|
        row_principals(principals, ids).each { |principal| (rows[principal] ||= []) << issue }
      end
    end

    def row_principals(principals, ids)
      found = principals.values_at(*ids).compact
      found.empty? ? [nil] : found
    end

    # カスタムフィールドは、見る人がそのチケットのプロジェクトで見られるときだけ値を使う。
    # 見られなければ未割り当てにする（本体のチケット一覧で、その列が空になるのと同じ）。
    def principal_ids(issue)
      return [issue.assigned_to_id].compact if @row_field == 'assigned_to'
      return [] unless custom_field&.visible_by?(issue.project, @current_user)

      Array(issue.custom_field_value(custom_field)).filter_map { |id| id.to_i if id.present? }.uniq
    end

    def custom_field
      return @custom_field if defined?(@custom_field)

      @custom_field = IssueCustomField.find_by(id: @row_field.delete_prefix('cf_'), field_format: 'user')
    end

    # 並べたときに、ログインユーザー → 名前順の他の行 → 未割り当て の順になる値。
    def row_order(principal)
      return [2] if principal.nil?
      return [0] if principal == @current_user

      [1, principal]
    end

    def lanes_for(principal, issues)
      lanes = @board.lane_keys.index_with { [] }
      placed = issues.map { |issue| [issue, principal && position_for(principal, issue)] }
      placed.sort_by { |issue, position| card_order(issue, position) }.each do |issue, position|
        lanes[@board.resolve_lane(position&.lane_key, closed: issue.closed?)] << issue
      end
      lanes
    end

    def build_row(principal, lanes)
      orders = @board.group_family ? lanes.values.flat_map { |issues| issues.map(&:id).each_with_index.to_a }.to_h : {}
      Row.new(principal, lanes.transform_values { |issues| arrange(issues) }, orders)
    end

    def arrange(issues)
      by_id = issues.index_by(&:id)
      by_id.values_at(*families.arrange(by_id.keys))
    end

    # 枠がボードにない位置レコードは、ないものとして扱う（設計メモ 4.3）。
    def position_for(principal, issue)
      position = @positions[[principal.id, issue.id]]
      position if position && @board.lane?(position.lane_key)
    end

    # 位置レコードのあるカードを position 順に先に、ないカードを後ろに、役割（未完了は新規、終了済みは完了）の並び順で
    # （設計メモ 4.22）。表示では進行中かどうかを見ない（Q-B の B2）。
    def card_order(issue, position)
      return [0, position.position, issue.id] if position

      [1, *@board.sort_key(issue, issue.closed? ? :closed : :default)]
    end
  end
end
