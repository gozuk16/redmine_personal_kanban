# frozen_string_literal: true

class PersonalKanbanController < ApplicationController
  menu_item :personal_kanban
  before_action :find_project_by_project_id, :authorize

  def show; end
end
