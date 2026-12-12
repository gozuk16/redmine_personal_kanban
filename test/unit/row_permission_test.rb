# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 並べ替え API とボード画面のドラッグの可否で共通の判定。
class RowPermissionTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :groups_users, :enabled_modules

  def setup
    @project = Project.find(1)
    @project.enable_module!(:personal_kanban)
    @user = User.find(2) # jsmith: project 1 の Manager（role 1）
    @group = Group.find(10)
    @group.users << @user
    @other_group = Group.find(11)
  end

  def allowed?(row_user_id)
    RedminePersonalKanban::RowPermission.allowed?(@user, @project, row_user_id)
  end

  def test_own_permission_allows_own_row_and_row_of_own_group_only
    Role.find(1).add_permission!(:manage_own_personal_kanban)

    assert allowed?(@user.id)
    assert allowed?(@group.id)
    assert_not allowed?(3)
    assert_not allowed?(@other_group.id)
  end

  def test_others_permission_allows_every_row
    Role.find(1).add_permission!(:manage_others_personal_kanban)

    assert allowed?(@user.id)
    assert allowed?(@group.id)
    assert allowed?(3)
    assert allowed?(@other_group.id)
  end

  def test_no_row_without_manage_permission
    assert_not allowed?(@user.id)
    assert_not allowed?(@group.id)
    assert_not allowed?(3)
  end
end
