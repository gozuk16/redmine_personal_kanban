# frozen_string_literal: true

# カードの項目の行（設計メモ 4.14・4.17）。値の色やアイコンは PersonalKanbanHelper#personal_kanban_card_value。
module PersonalKanbanCardFieldsHelper
  # カードの1行。css_classes は項目の class（まとめた行は2つ分）、caption はラベル、value は値の HTML。
  PersonalKanbanCardField = Struct.new(:css_classes, :caption, :value)

  # 1行にまとめる項目の組（設計メモ 4.17）。値はこの順に並べる。両方の値があるときだけまとめる。
  PERSONAL_KANBAN_PERIOD = %i[start_date due_date].freeze
  PERSONAL_KANBAN_HOURS = %i[spent_hours estimated_hours].freeze
  PERSONAL_KANBAN_TOTAL_HOURS = %i[total_spent_hours total_estimated_hours].freeze
  PERSONAL_KANBAN_COMBINED = [PERSONAL_KANBAN_PERIOD, PERSONAL_KANBAN_HOURS, PERSONAL_KANBAN_TOTAL_HOURS].freeze

  # カードに出す行。値が空の項目は出さない。組の両方に値があれば、先に来るほうの位置に1行で出す。
  # 合計でない工数の組と合計の組の両方をまとめて出し、値がすべて同じ（子チケットがないなど）なら合計の行を省く。
  def personal_kanban_card_fields(columns, issue)
    contents = columns.filter_map do |column|
      content = column_content(column, issue)
      [column, content] if content.present?
    end.to_h
    by_name = contents.keys.index_by(&:name)
    groups = PERSONAL_KANBAN_COMBINED.select { |names| names.all? { |name| by_name.key?(name) } }
    if personal_kanban_same_total_hours?(groups, by_name, issue)
      contents.except!(*by_name.values_at(*PERSONAL_KANBAN_TOTAL_HOURS))
      groups -= [PERSONAL_KANBAN_TOTAL_HOURS]
    end
    personal_kanban_build_fields(contents, by_name, groups, issue)
  end

  def personal_kanban_build_fields(contents, by_name, groups, issue)
    shown = []
    contents.filter_map do |column, content|
      group = groups.find { |names| names.include?(column.name) }
      next personal_kanban_single_field(column, issue, content) unless group
      next if shown.include?(group)

      shown << group
      personal_kanban_combined_field(group.map { |name| by_name[name] }, column, contents, issue)
    end
  end
  private :personal_kanban_build_fields

  def personal_kanban_single_field(column, issue, content)
    PersonalKanbanCardField.new(column.css_classes, column.caption, personal_kanban_card_value(column, issue, content))
  end
  private :personal_kanban_single_field

  # first は2つのうち項目の並びで先に来るほう。class はその順、値と見出しは組の順に並べる。
  def personal_kanban_combined_field(pair, first, contents, issue)
    classes = ([first] + (pair - [first])).map(&:css_classes).join(' ')
    values = pair.map { |column| personal_kanban_card_value(column, issue, contents[column]) }
    caption, separator = personal_kanban_combined_caption(pair)
    PersonalKanbanCardField.new(classes, caption, safe_join(values, separator))
  end
  private :personal_kanban_combined_field

  # [見出し, 値の区切り]。期間は「期間: 開始日〜期日」、工数は「予実: 3.00/8.00」「合計予実: 5.00/16.00」。
  def personal_kanban_combined_caption(pair)
    case pair.map(&:name)
    when PERSONAL_KANBAN_PERIOD then [l(:label_personal_kanban_period), l(:label_personal_kanban_period_separator)]
    when PERSONAL_KANBAN_HOURS then [l(:label_personal_kanban_hours), '/']
    else [l(:label_personal_kanban_total_hours), '/']
    end
  end
  private :personal_kanban_combined_caption

  # 表示する値（format_hours）で比べる。画面で同じに見えるなら省く。
  def personal_kanban_same_total_hours?(groups, by_name, issue)
    return false unless groups.include?(PERSONAL_KANBAN_HOURS) && groups.include?(PERSONAL_KANBAN_TOTAL_HOURS)

    PERSONAL_KANBAN_HOURS.zip(PERSONAL_KANBAN_TOTAL_HOURS).all? do |own, total|
      format_hours(by_name[own].value_object(issue)) == format_hours(by_name[total].value_object(issue))
    end
  end
  private :personal_kanban_same_total_hours?
end
