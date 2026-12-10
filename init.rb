# frozen_string_literal: true

Redmine::Plugin.register :redmine_personal_kanban do
  name 'Redmine Personal Kanban'
  author 'gozuk16'
  description '各ユーザーが「実際にやる順番」でチケットを並べる、個人のフローのためのカンバン'
  version '0.0.1'
  url 'https://github.com/gozuk16/redmine_personal_kanban'
  requires_redmine version_or_higher: '5.1.0'

  project_module :personal_kanban do
    permission :view_personal_kanban, { personal_kanban: [:show] }, read: true
    permission :manage_own_personal_kanban, {}
    permission :manage_others_personal_kanban, {}
    permission :configure_personal_kanban, {}
  end

  menu :project_menu, :personal_kanban,
       { controller: 'personal_kanban', action: 'show' },
       caption: :label_personal_kanban, after: :issues, param: :project_id
end

RedminePersonalKanban::Patches::CleanupPatch.apply
