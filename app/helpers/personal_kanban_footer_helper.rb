# frozen_string_literal: true

# カードのフッター（設計メモ 4.18）。左にプロジェクトとトラッカー、右に優先度のアイコンと担当者。
module PersonalKanbanFooterHelper
  # 優先度のアイコン。Tabler Icons の arrow-down・arrow-up・chevrons-up（MIT ライセンス。README の「同梱しているもの」）。
  # 5.1 と 6.x で同じに見えるよう、どちらもプラグインの SVG で描く。
  PERSONAL_KANBAN_PRIORITY_PATHS = {
    low: ['M12 5l0 14', 'M18 13l-6 6', 'M6 13l6 6'],
    high: ['M12 5l0 14', 'M18 11l-6 -6', 'M6 11l6 -6'],
    highest: ['M7 11l5 -5l5 5', 'M7 17l5 -5l5 5']
  }.freeze

  # 通常の優先度と、段階の決まらない優先度、無効にした優先度は nil（何も出さない）。意味は title と aria-label で伝える。
  def personal_kanban_priority_icon(priority)
    level = RedminePersonalKanban::PriorityLevel.for(priority)
    return unless level

    paths = safe_join(PERSONAL_KANBAN_PRIORITY_PATHS[level].map { |d| tag.path(d: d) })
    svg = tag.svg(paths, viewBox: '0 0 24 24', fill: 'none', 'stroke-linecap': 'round', 'stroke-linejoin': 'round',
                         aria: { hidden: true })
    tag.span(svg, class: "personal-kanban-priority personal-kanban-priority-#{level}", title: priority.name,
                  role: 'img', aria: { label: priority.name })
  end

  # 担当者。利用者は Gravatar が ON なら本体のアバター、OFF（またはメールがない）ならログイン名。
  # グループはグループ名。マウスオーバーは「ユーザ名の表示形式」に従う名前。未割り当ては nil。
  # 担当者は PersonalKanbanController#card_assignees でまとめて読んだもの（@card_assignees）を使う。
  def personal_kanban_card_assignee(issue)
    principal = @card_assignees[issue.assigned_to_id]
    return unless principal

    content = principal.is_a?(User) ? personal_kanban_avatar(principal) || principal.login : principal.name
    tag.span(content, class: 'personal-kanban-assignee', title: principal.name)
  end

  # 6.x の本体は Gravatar が OFF でもイニシャルのアバターを出すので、ON のときだけ呼ぶ。
  # メールのない利用者では、5.1・6.x とも本体が nil を返す。
  def personal_kanban_avatar(user)
    avatar(user, size: 20).presence if Setting.gravatar_enabled?
  end
end
