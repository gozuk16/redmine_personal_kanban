# frozen_string_literal: true

get 'projects/:project_id/personal_kanban', to: 'personal_kanban#show', as: 'project_personal_kanban'
