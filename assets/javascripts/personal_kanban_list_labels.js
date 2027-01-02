/*
 * パーソナルカンバン: ボード以外の画面（チケット一覧など）の本体のコンテキストメニューと、詳細の属性欄のボタンからの、ラベルの付け外し（設計メモ 4.36）。
 * 本体のメニューが出る画面なら、ほかのプラグインの画面でも動く（form[data-cm-url] の中の .hascontextmenu）。
 * 適用した後は、本体のメニューと同じく画面を読み直す。
 */
(function ($) {
  'use strict';

  // 一部だけ保存できなかったときの理由。画面を読み直した後に出すために、タブごとの記憶に置く
  var ERROR_KEY = 'redmine_personal_kanban.labels_error';
  var saving = false;

  // 本体の flash と同じ見た目で、#content の先頭に出す
  function showError(message) {
    hideError();
    var $error = $('<div class="flash error personal-kanban-error" role="alert"></div>').text(message);
    $error.prependTo('#content')[0].scrollIntoView({ block: 'nearest' });
  }

  function hideError() {
    $('.personal-kanban-error').remove();
  }

  // 記憶に触れるだけで例外になるブラウザの設定がある。置けなければ false
  function storeError(message) {
    try {
      window.sessionStorage.setItem(ERROR_KEY, message);
      return true;
    } catch (e) {
      return false;
    }
  }

  function takeError() {
    try {
      var message = window.sessionStorage.getItem(ERROR_KEY);
      window.sessionStorage.removeItem(ERROR_KEY);
      return message;
    } catch (e) {
      return null;
    }
  }

  // 理由を置けなかったときは、読み直すと理由が消えるので、読み直さずに出す
  function finish(error) {
    if (error && !storeError(error)) showError(error);
    else window.location.reload();
  }

  // 選択の表示では探さない。6.x の本体は、複数を選んで「…」を押すと、対象は全部のまま、表示だけを 1 件にするため
  // 詳細の属性欄の札（.personal-kanban-label-edit）も、同じチケットなら含める
  function rowsOf(issueIds) {
    return $('.hascontextmenu, .personal-kanban-label-edit').filter(function () {
      var id = $(this).attr('data-issue-id') || $(this).find('input[name="ids[]"]').val();
      return issueIds.indexOf(Number(id)) >= 0;
    });
  }

  function save(body, $menu, finished) {
    var $rows = rowsOf(body.issue_ids);
    hideError();
    saving = true;
    $rows.addClass('personal-kanban-saving').attr('aria-busy', 'true');
    $.ajax({
      url: $menu.attr('data-url'),
      type: 'PATCH',
      contentType: 'application/json',
      dataType: 'json',
      headers: { 'X-CSRF-Token': $('meta[name="csrf-token"]').attr('content') },
      data: JSON.stringify(body)
    })
      .done(function (response) { finish(response.error); })
      .fail(function (xhr) {
        // 本文に errors がある 422 は入力不正。ほか（通信、セッション切れなど）は、保存できたか分からない
        var errors = xhr.responseJSON && xhr.responseJSON.errors;
        showError(errors && errors.length ? errors.join(' ') : $menu.attr('data-error-message'));
      })
      .always(function () {
        $rows.removeClass('personal-kanban-saving').removeAttr('aria-busy');
        saving = false;
        finished();
      });
  }

  $(function () {
    var error = takeError();
    if (error) showError(error);
    if (!window.PersonalKanbanLabelMenu) return;
    window.PersonalKanbanLabelMenu.enable({ root: '#content', isSaving: function () { return saving; }, save: save });
  });
})(jQuery);
