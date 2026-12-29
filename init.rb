# frozen_string_literal: true

Redmine::Plugin.register :redmine_personal_kanban do
  name 'Redmine Personal Kanban'
  author 'Kenichiro Gozu'
  description '各ユーザーが「実際にやる順番」でチケットを並べる、個人のフローのためのカンバン'
  version '0.6.0'
  url 'https://github.com/gozuk16/redmine_personal_kanban'
  requires_redmine version_or_higher: '5.1.0'

  # default_template が nil なら、ロケールの既定のテンプレートを使う（RedminePersonalKanban::Template）。
  # card_columns_mode が custom なら card_columns（カードの項目の名前の配列）を使う（RedminePersonalKanban::CardColumns）。
  # row_field は行にする項目の既定値（RedminePersonalKanban::RowField）。nil なら担当者。
  # row_group は行のグループの既定値（RedminePersonalKanban::RowGroup）。nil なら絞らない。
  # issue_limit はボードに出すチケットの件数の上限（RedminePersonalKanban::IssueLimit）。nil なら 500 件。
  # label_field_ids はカードのラベルにするチケットのカスタムフィールドの ID の配列、label_colors は値の ID ごとの色
  # （RedminePersonalKanban::Labels）。
  settings default: { 'status_colors' => {}, 'default_template' => nil,
                      'card_columns_mode' => nil, 'card_columns' => nil, 'row_field' => nil, 'row_group' => nil,
                      'issue_limit' => nil, 'label_field_ids' => [], 'label_colors' => {} },
           partial: 'settings/personal_kanban_settings'

  project_module :personal_kanban do
    # ラベルの付け外し（personal_kanban_labels）は、チケットごとの本体の編集の権限もコントローラーの中で確かめる。
    permission :view_personal_kanban, { personal_kanban: [:show], personal_kanban_notes: [:show],
                                        personal_kanban_labels: [:update] }, read: true
    # どちらも並べ替え API と、完了をまとめて移す API を呼べる。行が自分（または自分が属するグループ）以外なら
    # others が要る（コントローラで判定）。
    manage_actions = { personal_kanban_positions: [:update], personal_kanban_collect_closed: [:create] }
    permission :manage_own_personal_kanban, manage_actions, require: :loggedin
    permission :manage_others_personal_kanban, manage_actions, require: :loggedin
    permission :configure_personal_kanban, { projects: :settings,
                                             personal_kanban_boards: %i[update destroy replace_positions],
                                             personal_kanban_card_columns: [:update],
                                             personal_kanban_row_fields: [:update],
                                             personal_kanban_row_groups: [:update] },
               require: :member
  end

  menu :project_menu, :personal_kanban,
       { controller: 'personal_kanban', action: 'show' },
       caption: :label_personal_kanban, after: :issues, param: :project_id
end

RedminePersonalKanban::Patches::CleanupPatch.apply
# 読み込むとフックとして登録される（Redmine::Hook::Listener.inherited）。参照して読み込ませる
RedminePersonalKanban::Hooks::CardMenuHook # rubocop:disable Lint/Void
RedminePersonalKanban::Hooks::LabelStylesheetHook # rubocop:disable Lint/Void
ProjectsHelper.prepend(RedminePersonalKanban::Patches::ProjectsHelperPatch)
QueriesHelper.prepend(RedminePersonalKanban::Patches::QueriesHelperPatch)
CustomFieldsHelper.prepend(RedminePersonalKanban::Patches::CustomFieldsHelperPatch)
