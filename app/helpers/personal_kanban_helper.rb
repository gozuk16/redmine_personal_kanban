# frozen_string_literal: true

module PersonalKanbanHelper
  # カードに常に出す項目。表示項目で選ばれていても、ほかの項目と並べて出さない。
  CARD_FIXED_COLUMNS = %i[id subject status].freeze

  # 表示項目のうちカードに並べるもの。行にしている項目は行の見出しと重なるので出さない。
  def personal_kanban_card_columns(query, row_field)
    hidden = CARD_FIXED_COLUMNS + [row_field.to_sym]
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

  def personal_kanban_row_name(principal)
    principal ? principal.name : l(:label_personal_kanban_unassigned)
  end

  # 6.x はアイコンを SVG のスプライトで描く。5.1 には sprite_icon がないので文字だけにする。
  def personal_kanban_icon(icon, label = nil, **options)
    respond_to?(:sprite_icon) ? sprite_icon(icon, label, **options) : label.to_s
  end
end
