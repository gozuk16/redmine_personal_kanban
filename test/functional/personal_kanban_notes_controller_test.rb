# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# コメントのサイドバー（設計メモ 4.12）
class PersonalKanbanNotesControllerTest < Redmine::ControllerTest
  tests PersonalKanbanNotesController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :groups_users,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :enumerations, :issues, :versions, :workflows, :journals, :journal_details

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

  def test_shows_three_newest_notes_by_created_on
    note('1番目', hours: 1)
    second = note('2番目', hours: 2)
    note('3番目', hours: 3)
    note('4番目', hours: 4)
    # 本文を後から直しても、作成日時の順のまま
    second.update_columns(updated_on: @base + 10.hours)

    show_notes

    assert_response :success
    assert_equal %w[4番目 3番目 2番目], note_texts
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

  def test_heading_has_issue_number_linking_to_issue
    show_notes

    assert_select 'h3', text: 'Comments #3' do
      assert_select 'a[href=?]', '/issues/3', text: '#3'
    end
  end

  def test_links_to_all_notes_on_issue_page
    note('本文', hours: 1)

    show_notes

    assert_select '.personal-kanban-notes-all a[href=?]', '/issues/3', text: 'See all'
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

  def test_hidden_private_notes_do_not_count_toward_three
    Role.find(1).remove_permission!(:view_private_notes)
    note('1番目', hours: 1)
    note('2番目', hours: 2)
    note('3番目', hours: 3)
    note('非公開', hours: 4, user: User.find(3), private_notes: true)

    show_notes

    assert_equal %w[3番目 2番目 1番目], note_texts
  end

  def test_public_note_has_no_private_mark
    note('公開', hours: 1)

    show_notes

    assert_select '.badge-private', 0
    assert_select '.private-notes', 0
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
