# frozen_string_literal: true

get 'projects/:project_id/personal_kanban', to: 'personal_kanban#show', as: 'project_personal_kanban'
get 'projects/:project_id/personal_kanban/issues/:issue_id/notes',
    to: 'personal_kanban_notes#show', as: 'project_personal_kanban_issue_notes'
patch 'projects/:project_id/personal_kanban/positions',
      to: 'personal_kanban_positions#update', as: 'project_personal_kanban_positions'
patch 'projects/:project_id/personal_kanban/labels',
      to: 'personal_kanban_labels#update', as: 'project_personal_kanban_labels'
# チケット一覧など、ボード以外の画面から使う
patch 'personal_kanban/labels', to: 'personal_kanban_issue_labels#update', as: 'personal_kanban_issue_labels'
post 'projects/:project_id/personal_kanban/collect_closed',
     to: 'personal_kanban_collect_closed#create', as: 'project_personal_kanban_collect_closed'

resources :projects, only: [] do
  resource :personal_kanban_board, path: 'personal_kanban/board', controller: 'personal_kanban_boards',
                                   only: %i[update destroy] do
    post :replace_positions
  end
  resource :personal_kanban_card_columns, path: 'personal_kanban/card_columns',
                                          controller: 'personal_kanban_card_columns', only: :update
  resource :personal_kanban_row_field, path: 'personal_kanban/row_field',
                                       controller: 'personal_kanban_row_fields', only: :update
  resource :personal_kanban_row_group, path: 'personal_kanban/row_group',
                                       controller: 'personal_kanban_row_groups', only: :update
end
