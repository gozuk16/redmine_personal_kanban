# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# カードの詳細のパネル（設計メモ 4.12・4.27）。件名・ステータス・担当者・説明と、新しいコメント 10 件
class PersonalKanbanNotesControllerTest < Redmine::ControllerTest
  tests PersonalKanbanNotesController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :groups_users,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :enumerations, :issues, :versions, :workflows, :journals, :journal_details, :issue_relations

  def setup
    @project = Project.find(1) # ecookbook > subproject1(3)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:view_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
    @issue = Issue.find(3) # project 1。fixtures のコメントはない
    @base = Time.utc(2026, 12, 1, 9, 0, 0)
  end

  def note(text, hours:, user: User.find(2), private_notes: false, issue: @issue)
    Journal.create!(journalized: issue, user: user, notes: text, private_notes: private_notes,
                    created_on: @base + hours.hours)
  end

  def show_notes(issue = @issue, project = @project)
    get :show, params: { project_id: project.identifier, issue_id: issue.id }
  end

  def note_texts
    css_select('.personal-kanban-note .wiki').map { |wiki| wiki.text.strip }
  end

  def test_shows_ten_newest_notes_by_created_on
    notes = (1..11).map { |n| note("#{n}番目", hours: n) }
    # 本文を後から直しても、作成日時の順のまま
    notes[1].update_columns(updated_on: @base + 20.hours)

    show_notes

    assert_response :success
    assert_equal (2..11).map { |n| "#{n}番目" }.reverse, note_texts
  end

  def test_skips_journals_without_notes
    note('本文あり', hours: 1)
    journal = Journal.create!(journalized: @issue, user: User.find(2), notes: '', created_on: @base + 2.hours)
    JournalDetail.create!(journal: journal, property: 'attr', prop_key: 'status_id', old_value: '1', value: '2')

    show_notes

    assert_equal %w[本文あり], note_texts
  end

  def test_note_has_author_time_and_link_to_note
    note('最初', hours: 1)
    # 本文のない変更履歴も、チケット画面のコメントの番号には数える
    detail_only = Journal.create!(journalized: @issue, user: User.find(2), notes: '', created_on: @base + 2.hours)
    JournalDetail.create!(journal: detail_only, property: 'attr', prop_key: 'done_ratio', value: '10')
    note('三番目', hours: 3, user: User.find(3))

    show_notes

    assert_select '.personal-kanban-note', 2
    assert_select '.personal-kanban-note:first-child' do
      assert_select 'a[href=?]', '/issues/3#note-3', text: '#3'
      assert_select 'a.user', text: 'Dave Lopper'
      assert_select '.personal-kanban-note-time', text: %r{12/01/2026}
    end
  end

  def test_renders_notes_with_text_formatting
    note('**強調**', hours: 1)

    with_settings(text_formatting: 'common_mark') { show_notes }

    assert_select '.personal-kanban-note .wiki strong', text: '強調'
  end

  # リンクは、ボードのプロジェクトではなく、チケットのプロジェクトを基準に解決する（チケット画面と同じ）
  def test_wiki_links_in_notes_of_subproject_issue_point_to_its_project
    child_issue = Issue.find(5) # project 3（subproject1）
    Wiki.create!(project: child_issue.project, start_page: 'Start')
    note('[[Spec]]', hours: 1, issue: child_issue)

    show_notes(child_issue)

    assert_select '.personal-kanban-note .wiki a[href=?]', '/projects/subproject1/wiki/Spec'
  end

  def test_notes_are_sanitized
    note('<script>alert(1)</script>', hours: 1)

    show_notes

    assert_select '.personal-kanban-note .wiki script', 0
    assert_not_includes response.body, '<script>alert(1)</script>'
  end

  def test_does_not_mix_notes_of_other_issues
    note('このチケット', hours: 1)
    note('別のチケット', hours: 2, issue: Issue.find(2))

    show_notes

    assert_equal %w[このチケット], note_texts
  end

  def test_skips_whitespace_only_notes
    note('本文あり', hours: 1)
    note("  \n ", hours: 2)

    show_notes

    assert_equal %w[本文あり], note_texts
  end

  # --- 見出し（番号・件名・ステータス・担当者）と説明 ---

  def test_title_has_issue_number_linking_to_issue_and_subject
    show_notes

    assert_select 'h3.personal-kanban-detail-title', text: "#3 #{@issue.subject}" do
      assert_select 'a[href=?]', '/issues/3', text: '#3'
    end
    assert_select 'h4', text: 'Comments'
  end

  def test_shows_status_and_assignee
    @issue.update_columns(assigned_to_id: 3)

    show_notes

    assert_select '.personal-kanban-detail-status', text: "Status: #{@issue.status.name}"
    assert_select '.personal-kanban-detail-assignee', text: 'Assignee: Dave Lopper' do
      assert_select 'a.user[href=?]', '/users/3'
    end
  end

  def test_group_assignee_is_shown_by_name
    with_settings issue_group_assignment: '1' do
      @issue.update_columns(assigned_to_id: 10)

      show_notes

      assert_select '.personal-kanban-detail-assignee', text: 'Assignee: A Team'
    end
  end

  def test_unassigned_issue_shows_dash
    @issue.update_columns(assigned_to_id: nil)

    show_notes

    assert_select '.personal-kanban-detail-assignee', text: 'Assignee: -'
  end

  def test_description_is_rendered_with_text_formatting_and_can_be_collapsed
    @issue.update_columns(description: '**説明の強調**')

    with_settings(text_formatting: 'common_mark') { show_notes }

    assert_select 'details.personal-kanban-detail-description[open]' do
      assert_select 'summary', text: 'Description'
      assert_select '.wiki strong', text: '説明の強調'
    end
  end

  def test_description_is_sanitized
    @issue.update_columns(description: '<script>alert(2)</script>')

    show_notes

    assert_select '.personal-kanban-detail-description script', 0
    assert_not_includes response.body, '<script>alert(2)</script>'
  end

  def test_blank_description_is_not_shown
    @issue.update_columns(description: " \n")

    show_notes

    assert_select '.personal-kanban-detail-description', 0
  end

  def test_links_to_all_notes_on_issue_page
    note('本文', hours: 1)

    show_notes

    assert_select '.personal-kanban-notes-all a[href=?]', '/issues/3', text: 'See all'
  end

  # チケット番号、コメントの番号、「すべて見る」は別のタブで開く。ボードとパネルを残したまま読めるように（設計メモ 4.27）。
  # 行き先はどれも同じ Redmine の画面なので、本体の内部リンク（ヘルプの「詳細」など）と同じく rel は付けない
  def test_issue_note_and_all_notes_links_open_in_new_tab
    note('本文', hours: 1)

    show_notes

    assert_select '.personal-kanban-detail-title a[href=?][target=_blank]', '/issues/3', text: '#3'
    assert_select '.personal-kanban-note-header a[href=?][target=_blank]', '/issues/3#note-1', text: '#1'
    assert_select '.personal-kanban-notes-all a[href=?][target=_blank]', '/issues/3', text: 'See all'
    assert_select 'a[rel]', 0
  end

  # 担当者・コメントを書いた人の名前と、説明・コメントの本文の中のリンクは、今のタブで開く
  def test_other_links_in_panel_open_in_same_tab
    @issue.update_columns(assigned_to_id: 3, description: 'See #1')
    note('Related to #2', hours: 1)

    show_notes

    assert_select '.personal-kanban-detail-assignee a.user', text: 'Dave Lopper'
    assert_select '.personal-kanban-note-header a.user', text: 'John Smith'
    assert_select '.personal-kanban-detail-description .wiki a.issue[href=?]', '/issues/1'
    assert_select '.personal-kanban-note .wiki a.issue[href=?]', '/issues/2'
    assert_select '.personal-kanban-detail-assignee a[target], .personal-kanban-note-header a.user[target]', 0
    assert_select '.wiki a[target]', 0
  end

  def test_says_no_data_without_notes
    show_notes

    assert_response :success
    assert_select '.personal-kanban-note', 0
    assert_select '.nodata'
    assert_select '.personal-kanban-notes-all a[href=?]', '/issues/3'
  end

  def test_response_has_no_layout
    show_notes

    assert_not_includes response.body, '<html'
    assert_select '#sidebar', 0
  end

  # --- 非公開のコメント（本体の visible_journals_with_index と同じ規則） ---

  def test_private_note_is_shown_with_mark_to_user_with_view_private_notes
    note('非公開の本文', hours: 1, user: User.find(3), private_notes: true)

    show_notes

    assert_equal %w[非公開の本文], note_texts
    assert_select '.personal-kanban-note.private-notes .badge-private', text: 'Private'
  end

  def test_private_note_is_hidden_without_view_private_notes
    Role.find(1).remove_permission!(:view_private_notes)
    note('公開', hours: 1)
    note('他人の非公開', hours: 2, user: User.find(3), private_notes: true)

    show_notes

    assert_equal %w[公開], note_texts
  end

  def test_own_private_note_is_shown_without_view_private_notes
    Role.find(1).remove_permission!(:view_private_notes)
    note('自分の非公開', hours: 1, private_notes: true)

    show_notes

    assert_equal %w[自分の非公開], note_texts
    assert_select '.badge-private'
  end

  def test_hidden_private_notes_do_not_count_toward_ten
    Role.find(1).remove_permission!(:view_private_notes)
    (1..10).each { |n| note("#{n}番目", hours: n) }
    note('非公開', hours: 11, user: User.find(3), private_notes: true)

    show_notes

    assert_equal (1..10).map { |n| "#{n}番目" }.reverse, note_texts
  end

  def test_public_note_has_no_private_mark
    note('公開', hours: 1)

    show_notes

    assert_select '.badge-private', 0
    assert_select '.private-notes', 0
  end

  # --- 親子・関連（設計メモ 4.31） ---

  def related_item(issue)
    ".personal-kanban-related-item[data-issue-id='#{issue.id}']"
  end

  def test_shows_family_and_relations_with_kind_and_link_in_new_tab
    parent = Issue.generate!(project_id: 1, subject: '親の件名')
    issue = Issue.generate!(project_id: 1, parent_issue_id: parent.id)
    child = Issue.generate!(project_id: 1, parent_issue_id: issue.id)
    other = Issue.generate!(project_id: 1)
    IssueRelation.create!(issue_from: other, issue_to: issue, relation_type: IssueRelation::TYPE_BLOCKS)

    show_notes(issue)

    assert_select 'details.personal-kanban-related[open] summary', text: 'Family and related issues'
    assert_select '.personal-kanban-related-item', 3
    assert_select "#{related_item(parent)}[data-related=family]" do
      assert_select '.personal-kanban-related-kind', text: 'Parent'
      assert_select 'a.issue[target=_blank][href=?]', "/issues/#{parent.id}", text: "##{parent.id} 親の件名"
    end
    assert_select "#{related_item(child)}[data-related=family] .personal-kanban-related-kind", text: 'Child'
    assert_select "#{related_item(other)}[data-related=relation] .personal-kanban-related-kind", text: 'Blocked by'
  end

  # 位置は JS がボードのカードを探して入れる。見つからなければ、この文言のまま残る
  def test_related_issue_is_not_on_board_until_js_finds_card
    parent = Issue.generate!(project_id: 1)

    show_notes(Issue.generate!(project_id: 1, parent_issue_id: parent.id))

    assert_select "#{related_item(parent)} .personal-kanban-related-places", text: 'Not on the board'
  end

  def test_closed_related_issue_has_closed_class
    child = Issue.generate!(project_id: 1, parent_issue_id: @issue.id)
    child.update_columns(status_id: 5)

    show_notes

    assert_select "#{related_item(child)} a.issue.closed"
  end

  # 番号だけでも、見えないチケットがあることが伝わるので、どこにも出さない
  def test_invisible_related_issues_leave_no_trace
    parent = Issue.generate!(project_id: 1, subject: '見えない親')
    issue = Issue.generate!(project_id: 1, parent_issue_id: parent.id)
    other = Issue.generate!(project_id: 1, subject: '見えない関連')
    IssueRelation.create!(issue_from: issue, issue_to: other, relation_type: IssueRelation::TYPE_RELATES)
    Role.find(1).update!(issues_visibility: 'default')
    [parent, other].each { |hidden| hidden.update_columns(is_private: true, author_id: 1, assigned_to_id: nil) }

    show_notes(issue)

    assert_response :success
    assert_select '.personal-kanban-related', 0
    [parent, other].each do |hidden|
      assert_not_includes response.body, hidden.subject
      assert_no_match(/\b#{hidden.id}\b/, response.body)
    end
  end

  def test_no_related_section_without_relatives
    show_notes(Issue.generate!(project_id: 1))

    assert_select '.personal-kanban-related', 0
  end

  # --- 権限と 404 ---

  def test_forbidden_without_view_personal_kanban
    Role.find(1).remove_permission!(:view_personal_kanban)

    show_notes

    assert_response :forbidden
  end

  def test_forbidden_when_module_is_disabled
    @project.disable_module!(:personal_kanban)

    show_notes

    assert_response :forbidden
  end

  # 読み込みの途中でセッションが切れたとき、ログイン画面の HTML をサイドバーに入れないよう 401 で返る
  def test_anonymous_xhr_gets_unauthorized
    @request.session[:user_id] = nil

    get :show, params: { project_id: @project.identifier, issue_id: @issue.id }, xhr: true

    assert_response :unauthorized
  end

  def test_not_found_for_issue_outside_project_tree
    show_notes(Issue.find(4)) # project 2（onlinestore）

    assert_response :not_found
  end

  def test_not_found_for_invisible_issue
    issue = Issue.find(3)
    issue.update_columns(is_private: true, author_id: 1, assigned_to_id: nil)
    Role.find(1).update!(issues_visibility: 'own')

    show_notes(issue)

    assert_response :not_found
  end

  def test_not_found_for_missing_issue
    get :show, params: { project_id: @project.identifier, issue_id: 999_999 }

    assert_response :not_found
  end

  def test_shows_notes_of_issue_in_subproject
    child_issue = Issue.find(5) # project 3（subproject1。ecookbook の子）
    note('子のコメント', hours: 1, issue: child_issue)

    show_notes(child_issue)

    assert_response :success
    assert_equal %w[子のコメント], note_texts
  end

  def test_anonymous_user_is_redirected_to_login
    @request.session[:user_id] = nil

    show_notes

    assert_response :redirect
  end
end
