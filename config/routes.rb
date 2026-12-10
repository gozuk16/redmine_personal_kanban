# frozen_string_literal: true

get 'projects/:project_id/personal_kanban', to: 'personal_kanban#show', as: 'project_personal_kanban'

resources :projects, only: [] do
  resource :personal_kanban_board, path: 'personal_kanban/board', controller: 'personal_kanban_boards',
                                   only: %i[update destroy]
end
