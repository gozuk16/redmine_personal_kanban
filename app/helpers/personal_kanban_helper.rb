# frozen_string_literal: true

module PersonalKanbanHelper
  # カードの項目の値。開始日・期日は、前日・当日・過ぎたで色の class と説明の title を付ける（設計メモ 4.15）。
  # 色の付いた期日は、日付の後ろにアイコンを足す（前日・当日は時計、過ぎたら「！」）。進捗率は、バーの右に数字も出す。
  def personal_kanban_card_value(column, issue, content)
    return progress_bar(issue.done_ratio, legend: "#{issue.done_ratio}%") if column.name == :done_ratio

    state = personal_kanban_date_urgency.state(issue, column.name)
    return content unless state

    content = safe_join([content, personal_kanban_date_icon(state)]) if column.name == :due_date
    tag.span(content, class: "personal-kanban-date-#{state}", title: l(:"text_personal_kanban_#{column.name}_#{state}"))
  end

  # 5.1 で描くアイコン。Tabler Icons の clock と alert-circle（MIT ライセンス。README の「同梱しているもの」）。
  # 6.x 本体の time・alert-circle と同じ形。{ 6.x のアイコン名 => [class, 線のパス] }
  PERSONAL_KANBAN_DATE_ICONS = {
    'time' => ['personal-kanban-clock', ['M3 12a9 9 0 1 0 18 0a9 9 0 0 0 -18 0', 'M12 7v5l3 3']],
    'alert-circle' => ['personal-kanban-alert', ['M3 12a9 9 0 1 0 18 0a9 9 0 0 0 -18 0', 'M12 8v4', 'M12 16h.01']]
  }.freeze

  # 期日のアイコン。過ぎたら「！」、前日・当日は時計。色は CSS で文字と同じ（currentColor）にする。
  # 意味は値の title で伝えるので読み上げない。6.x は本体の SVG のアイコン。5.1 の本体の時計は色付きの画像で
  # 色を変えられないので、同じ形の SVG を描く。
  def personal_kanban_date_icon(state)
    icon = state == :past ? 'alert-circle' : 'time'
    css_class, paths = PERSONAL_KANBAN_DATE_ICONS[icon]
    css_class = "personal-kanban-date-icon #{css_class}"
    return sprite_icon(icon, size: 14, css_class: css_class) if respond_to?(:sprite_icon)

    tag.svg(safe_join(paths.map { |d| tag.path(d: d) }), class: css_class, viewBox: '0 0 24 24', fill: 'none',
                                                         'stroke-linecap': 'round', 'stroke-linejoin': 'round',
                                                         aria: { hidden: true })
  end

  # 今日（見る人のタイムゾーン）と休業日を、1回の表示で1度だけ読む。
  def personal_kanban_date_urgency
    @personal_kanban_date_urgency ||= RedminePersonalKanban::DateUrgency.new(User.current.today)
  end

  # 今日・昨日に更新されたチケットの印（設計メモ 4.30）。:today・:yesterday か nil。
  # @recent_update（RecentUpdate）は、ボードのチケットの作業時間をまとめて読んでコントローラーが作る。
  def personal_kanban_recent_update(issue)
    @recent_update.state(issue)
  end

  # カードの class のうち、チケットの今の状態で決まるもの。ラベルを変えたカードを差し替えるときは、personal_kanban_labels.js が
  # これらだけを入れ替える。種類を足すときは、そちらの STATE_CLASS も直す。
  def personal_kanban_card_state_classes(issue)
    recent_update = personal_kanban_recent_update(issue)
    ["status-#{issue.status_id}", "priority-#{issue.priority_id}", ('closed' if issue.closed?),
     ("personal-kanban-updated-#{recent_update}" if recent_update)].compact
  end

  # 見出しの番号の後ろに出すバッジ。マウスを載せると更新日時が出る。作業時間の日付で付いた印なら、
  # その日付を次の行に出す（更新日のほうが新しく、作業時間が印を決めていなければ出さない）。
  def personal_kanban_recent_update_badge(issue, state)
    lines = [l(:text_personal_kanban_updated_on, time: format_time(issue.updated_on))]
    spent_on = @recent_update.marking_spent_on(issue)
    lines << l(:text_personal_kanban_time_logged_on, date: format_date(spent_on)) if spent_on
    tag.span(l(:"label_personal_kanban_updated_#{state}"), class: 'personal-kanban-updated-badge',
                                                           title: lines.join("\n"))
  end

  # 表示項目（カードの項目の設定。設計メモ 4.14）のうちカードに並べるもの。
  # 常に出す ID・件名・ステータス、行の見出しと重なる「行にする項目」、札で出すラベルのフィールド（4.34）は出さない。
  def personal_kanban_card_columns(query, row_field)
    hidden = RedminePersonalKanban::CardColumns::FIXED + RedminePersonalKanban::CardColumns::FOOTER +
             [row_field.to_sym] + @card_labels.column_names
    query.inline_columns.reject { |column| hidden.include?(column.name) }
  end

  # 折りたたんだ枠で見せるカードの数。これより多い枠にだけ折りたたみのボタンを出す（personal_kanban.js）。
  LANE_COLLAPSED_VISIBLE_CARDS = 3

  # 「終了済みのチケット」の選択肢（RedminePersonalKanban::ClosedFilter）。
  def personal_kanban_closed_filter_options(board)
    RedminePersonalKanban::ClosedFilter::OPTIONS.map { |option| [option.label(board), option.key] }
  end

  # カードに出す ROOT のチケット。ROOT 自身のカード、見えない ROOT、設定で表示しないときは nil。
  # ROOT 自身の判定は省けない。子のカードがあれば ROOT も @root_issues に入るため。
  def personal_kanban_root_issue(issue)
    @root_issues[issue.root_id] unless issue.root_id == issue.id
  end

  # 親の下に字下げするカードの class（設計メモ 4.32）。字下げは 3 段まで。personal_kanban.js の NESTED_CLASSES と同じ。
  NESTED_CLASSES = %w[personal-kanban-nested personal-kanban-nested-deep personal-kanban-nested-deeper].freeze

  def personal_kanban_nested_classes(depth)
    NESTED_CLASSES.first(depth)
  end

  # ステータス ID → カードの左端の色（RedminePersonalKanban::StatusColors）。全体設定の画面でも使う。
  def personal_kanban_status_colors
    @personal_kanban_status_colors ||=
      RedminePersonalKanban::StatusColors.resolve(IssueStatus.sorted.to_a,
                                                  Setting.plugin_redmine_personal_kanban['status_colors'])
  end

  # カードの style。ステータスが見つからなければ nil（CSS の既定の色になる）。
  def personal_kanban_status_color_style(issue)
    color = personal_kanban_status_colors[issue.status_id]
    "--pk-status-color: #{color}" if color
  end

  # ドラッグで並べ替えられる行か。未割り当て行と、並べ替えの権限のない行は動かせない。
  def personal_kanban_row_movable?(row)
    row.sortable? && RedminePersonalKanban::RowPermission.allowed?(User.current, @project, row.principal.id)
  end

  # 完了したチケットを完了の枠へまとめて移すリンク（設計メモ 4.25）。完了チケットの枠がないか、並べ替えられる行が
  # なければ出さない。件数は、並べ替えられる行の完了の枠の外にある終了済みのカード。ドラッグのあとは
  # personal_kanban.js が数え直し、押したときに送るカードもそこで集める。
  def personal_kanban_collect_closed_link(board, board_view)
    lane = RedminePersonalKanban::CollectClosed.lane_name(board)
    rows = board_view.rows.select { |row| personal_kanban_row_movable?(row) }
    return if lane.nil? || rows.empty?

    render partial: 'personal_kanban/collect_closed_link',
           locals: { board: board, lane: lane, count: RedminePersonalKanban::CollectClosed.count(board, rows) }
  end

  def personal_kanban_row_name(principal)
    principal ? principal.name : l(:label_personal_kanban_unassigned)
  end

  # 6.x はアイコンを SVG のスプライトで描く。5.1 には sprite_icon がないので文字だけにする。
  def personal_kanban_icon(icon, label = nil, **options)
    respond_to?(:sprite_icon) ? sprite_icon(icon, label, **options) : label.to_s
  end
end
