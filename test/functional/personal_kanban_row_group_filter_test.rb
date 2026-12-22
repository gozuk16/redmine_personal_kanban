# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 行のグループの絞り込み（設計メモ 4.24。PR 10）を、ボード画面を通して確かめる。
# チケットを取ってくる段階（SQL）の絞り込みが、行の組み立て（BoardView）の絞り込みと同じ結果になることを、
# いろいろなデータで比べる。比べる相手は「絞らずに表示した画面から、メンバーとグループ自身の行だけを残したもの」。
class PersonalKanbanRowGroupFilterTest < Redmine::ControllerTest
  tests PersonalKanbanController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :groups_users,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :enumerations, :issues, :versions, :workflows, :custom_fields, :custom_fields_projects,
           :custom_fields_trackers, :custom_values, :queries

  def setup
    @project = Project.find(1) # ecookbook > subproject1(3)・private-child(5)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:view_personal_kanban) # Manager
    Role.find(2).add_permission!(:view_personal_kanban) # Developer
    Role.non_member.add_permission!(:view_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
    @board = PersonalKanbanBoard.create!(
      project: @project, columns_count: 2,
      lanes: %w[next wip done back].map { |key| { 'key' => key, 'name' => "枠#{key}" } },
      default_lane_key: 'next', closed_lane_key: 'done', week_start: 1
    )
  end

  def show(**params)
    get :show, params: { project_id: @project.identifier }.merge(params)
    assert_response :success
  end

  # 画面に出たカードの [行の principal の ID（未割り当ては 0）, チケット ID] の並べ替えた一覧
  def cards
    css_select('.personal-kanban-row').flat_map do |row|
      principal_id = row['data-row-user-id'].to_i
      css_select(row, '.personal-kanban-card').map { |card| [principal_id, card['data-issue-id'].to_i] }
    end.sort
  end

  def row_ids
    css_select('.personal-kanban-row').map { |row| row['data-row-user-id']&.to_i }
  end

  def selected_row_field
    css_select('select#row_field option[selected]').first&.[]('value')
  end

  def group_of(name, user_ids)
    Group.create!(lastname: name).tap { |group| group.users << User.where(id: user_ids).to_a }
  end

  def user_field(**attrs)
    IssueCustomField.create!({ name: "Reviewer #{IssueCustomField.count}", field_format: 'user', multiple: true,
                               is_for_all: true, trackers: Tracker.all, visible: true }.merge(attrs))
  end

  def new_issue(project_id, assigned_to_id: nil, tracker: nil)
    project = Project.find(project_id)
    Issue.generate!(project: project, tracker: tracker || project.trackers.first).tap do |issue|
      Issue.where(id: issue.id).update_all(assigned_to_id: assigned_to_id)
    end
  end

  def set_values(issue, field, user_ids)
    user_ids.each { |id| CustomValue.create!(customized: issue, custom_field: field, value: id.to_s) }
  end

  # --- SQL と BoardView の一致（テストの抜け 1） ---

  # 乱数でチケット・担当者・カスタムフィールドの値・終了を作り、見る人・行にする項目・終了済みの範囲・グループの
  # 組み合わせごとに、「グループで絞った画面」と「絞らない画面からメンバーとグループ自身の行だけを残したもの」を比べる。
  # 上限を小さくした画面でも、絞った後のチケットから ID の新しい順（本体の既定の並び）に上限まで選ぶことを確かめる。
  # SQL が行に出ないチケットまで取ると、上限の枠をそれで使ってしまい、ここで食い違う。
  def test_sql_filter_agrees_with_board_view_on_random_data
    # 5（dlopper2）はロック中。8 は既存のグループ 10・11 のメンバーで、G1 と G2 の両方にも入る
    groups = [group_of('G1', [3, 4, 5, 8]), group_of('G2', [2, 8])]
    fields = [
      user_field(trackers: Tracker.where(id: [1, 2]).to_a), # トラッカー 3 では使えない
      # 子プロジェクト 3 では使えない。Manager（role 1）だけが見られる
      user_field(is_for_all: false, projects: Project.where(id: [1, 5]).to_a, visible: false, role_ids: [1])
    ]
    generate_random_issues(Random.new(20_261_223), groups, fields)

    compared = Hash.new(0)
    # jsmith（project 1・5 の Manager）、dlopper（project 1 の Developer）、管理者、どのプロジェクトのメンバーでもない人
    [2, 3, 1, 7].product(['assigned_to'] + fields.map { |field| "cf_#{field.id}" }, %w[board all])
                .each do |user_id, row_field, closed_range|
      @request.session[:user_id] = user_id
      kind = row_field == 'assigned_to' ? :assignee : :custom_field
      compared[kind] += compare_row_groups(groups, row_field: row_field, closed_range: closed_range)
    end
    # 比べたデータが空振りしていないこと
    assert_operator compared[:assignee], :>, 20
    assert_operator compared[:custom_field], :>, 20
  end

  # 40 件のチケットを、親（1）と子（3、非公開の 5）のプロジェクトに、いろいろなトラッカー・担当者（ロック中の人、
  # グループを含む）・カスタムフィールドの値（0〜3 個）で作り、既存のチケットも含めて一部を終了済みにする。
  def generate_random_issues(random, groups, fields)
    assignees = [2, 3, 4, 5, 8, 10, *groups.map(&:id), nil]
    40.times do
      issue = new_issue([1, 3, 5].sample(random: random), assigned_to_id: assignees.sample(random: random),
                                                          tracker: Tracker.find([1, 2, 3].sample(random: random)))
      fields.each { |field| set_values(issue, field, [1, 2, 3, 4, 5, 8].sample(random.rand(0..3), random: random)) }
    end
    Issue.where(project_id: [1, 3, 5]).order(:id).pluck(:id).each do |id|
      closed_on = [1.day.ago, 30.days.ago, nil, nil].sample(random: random) # 範囲内に終了・範囲より前に終了・未完了
      Issue.where(id: id).update_all(status_id: 5, closed_on: closed_on) if closed_on
    end
  end

  # 絞らない画面を基準に、グループごとに絞った画面と、上限を半分にした画面を比べる。比べたカードの枚数を返す。
  # 見る人に見えない項目は選べない（既定の項目に戻る）ので、比べない。
  def compare_row_groups(groups, **params)
    show(**params, row_group: 'none')
    return 0 unless selected_row_field == params[:row_field]

    unfiltered = cards
    groups.sum do |group|
      keep = group.user_ids + [group.id]
      expected = unfiltered.select { |card| keep.include?(card.first) }
      label = "user=#{@request.session[:user_id]} #{params} #{group.lastname}"

      show(**params, row_group: group.id.to_s)
      assert_equal expected, cards, label
      assert_select '.personal-kanban-over-limit', 0
      assert_limit_keeps_newest(expected, params.merge(row_group: group.id.to_s), label)
      expected.size
    end
  end

  # 上限を半分にすると、絞った後のチケットから ID の新しい順（本体の既定の並び）に上限まで選び、警告を出す
  def assert_limit_keeps_newest(expected, params, label)
    issue_ids = expected.map(&:last).uniq.sort.reverse
    return if issue_ids.size < 2

    limit = issue_ids.size / 2
    PersonalKanbanController.stubs(:issue_limit).returns(limit)
    show(**params)
    PersonalKanbanController.unstub(:issue_limit)
    kept = issue_ids.first(limit)
    assert_equal expected.select { |card| kept.include?(card.last) }, cards, "#{label} limit=#{limit}"
    assert_select '.personal-kanban-over-limit', 1
  end

  # --- 子プロジェクトでカスタムフィールドを使えないとき（テストの抜け 4） ---

  # 子プロジェクト（3）のチケットは、値がメンバーでも行に出ず、上限の数にも入らない
  def test_custom_field_rows_skip_child_project_without_the_field
    group = group_of('Selection', [3])
    field = user_field(is_for_all: false, projects: [@project])
    parent_issue = new_issue(1).tap { |issue| set_values(issue, field, [3]) }
    child_issues = Array.new(2) { new_issue(3).tap { |issue| set_values(issue, field, [3]) } }
    row_field = "cf_#{field.id}"

    show(row_field: row_field, row_group: 'none', closed_range: 'all')
    assert_equal [parent_issue.id], cards.select { |principal_id, _| principal_id == 3 }.map(&:last)
    assert_empty child_issues.map(&:id) - cards.select { |principal_id, _| principal_id.zero? }.map(&:last),
                 '絞らなければ、子のチケットは未割り当ての行に出る'

    PersonalKanbanController.stubs(:issue_limit).returns(1)
    show(row_field: row_field, row_group: group.id.to_s, closed_range: 'all')

    assert_equal [[3, parent_issue.id]], cards
    assert_select '.personal-kanban-over-limit', 0
  end

  # --- 保存済みクエリのフィルターとの組み合わせ（テストの抜け 5） ---

  def saved_query(filters)
    IssueQuery.create!(name: '保存', project: @project, visibility: IssueQuery::VISIBILITY_PUBLIC,
                       filters: { 'status_id' => { operator: '*', values: [''] } }.merge(filters))
  end

  # 保存済みクエリの担当者のフィルターと、行のグループは AND
  def test_row_group_and_saved_query_assignee_filter_are_combined
    group = group_of('Selection', [3, 4])
    Issue.where(project_id: [1, 3]).update_all(assigned_to_id: 2)
    Issue.where(id: [1, 2]).update_all(assigned_to_id: 3)
    Issue.where(id: [3]).update_all(assigned_to_id: 4)
    query = saved_query('assigned_to_id' => { operator: '=', values: %w[3] })

    show(query_id: query.id, row_group: group.id.to_s, closed_range: 'all')

    assert_equal [[3, 1], [3, 2]], cards
  end

  # 保存済みクエリの「担当者のグループ」と行のグループは AND。行のグループでは、フィルターのグループ自身の行は隠れる
  def test_row_group_and_saved_query_member_of_group_filter_are_combined
    Issue.where(project_id: [1, 3]).update_all(assigned_to_id: 2)
    Issue.where(id: [1]).update_all(assigned_to_id: 8) # グループ 10 のメンバー
    Issue.where(id: [2]).update_all(assigned_to_id: 10) # グループ 10 自身
    Issue.where(id: [3]).update_all(assigned_to_id: 3)
    query = saved_query('member_of_group' => { operator: '=', values: %w[10] })

    show(query_id: query.id, row_group: group_of('With 8', [8, 3]).id.to_s, closed_range: 'all')
    assert_equal [[8, 1]], cards

    show(query_id: query.id, row_group: group_of('Without 8', [3]).id.to_s, closed_range: 'all')
    assert_empty cards
  end

  # --- ユーザーを見られる範囲が限られた人に、グループが見えるとき（テストの抜け 7） ---

  # 見えるプロジェクトのメンバーのグループは、選べて、絞れる
  def test_group_visible_through_project_membership_filters_rows
    Role.update_all(users_visibility: 'members_of_visible_projects')
    group = group_of('Selection', [3])
    Member.create!(principal: group, project: @project, role_ids: [2])
    hidden = group_of('Hidden', [3])
    Issue.where(project_id: [1, 3]).update_all(assigned_to_id: 2)
    Issue.where(id: [1, 2]).update_all(assigned_to_id: 3)

    show(row_group: group.id.to_s, closed_range: 'all')

    assert_select "select#row_group option[value='#{group.id}'][selected]"
    assert_select "select#row_group option[value='#{hidden.id}']", 0
    assert_equal [3], row_ids
    assert_equal [[3, 1], [3, 2]], cards
  end
end
