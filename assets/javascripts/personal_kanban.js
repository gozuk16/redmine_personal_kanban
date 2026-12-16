/*
 * パーソナルカンバン: ドラッグアンドドロップでカードを並べ替える（設計メモ 4.7）。
 * 並べ替えられる行（.movable）の中だけで、枠をまたいで動かせる。別の行へは動かせない。
 * 1回のドロップにつき並べ替え API を1回呼び、失敗したらカードを元の位置に戻してエラーを出す。
 */
(function ($) {
  'use strict';

  function cardIds($container) {
    return $container.find('.personal-kanban-card').map(function () {
      return Number($(this).attr('data-issue-id'));
    }).get();
  }

  // 行のカードの並び。ドロップの前後で同じなら、動かしていないので保存しない。
  function rowOrder($row) {
    return $row.find('.personal-kanban-lane').map(function () {
      return $(this).attr('data-lane-key') + ':' + cardIds($(this)).join(',');
    }).get().join('|');
  }

  function updateCounts($row) {
    $row.find('.personal-kanban-lane').each(function () {
      $(this).find('.personal-kanban-lane-count').text($(this).find('.personal-kanban-card').length);
    });
  }

  // URL に .json を付けない（付けるとセッションが使われず 403 になる）。CSRF トークンはヘッダーで送る。
  function save($board, $card) {
    var $lane = $card.closest('.personal-kanban-lane');
    return $.ajax({
      url: $board.attr('data-positions-url'),
      type: 'PATCH',
      contentType: 'application/json',
      dataType: 'json',
      headers: { 'X-CSRF-Token': $('meta[name="csrf-token"]').attr('content') },
      data: JSON.stringify({
        row_user_id: Number($card.closest('.personal-kanban-row').attr('data-row-user-id')),
        lane_key: $lane.attr('data-lane-key'),
        issue_id: Number($card.attr('data-issue-id')),
        visible_issue_ids: cardIds($lane),
        row_field: $board.attr('data-row-field')
      })
    });
  }

  // 本文に errors がある 422 は入力不正（画面が古い）。本文のない 422 は CSRF 検査の失敗（セッション切れなど）。
  // どちらも、ほかの失敗（権限、通信）も、再読み込みを促す。
  function errorMessage($board, xhr) {
    var errors = xhr.responseJSON && xhr.responseJSON.errors;
    return errors && errors.length ? errors.join(' ') : $board.attr('data-error-message');
  }

  // 本体の flash と同じ見た目で、#content の先頭に出す。消すのはここで出したものだけ。
  // 下のほうの行で失敗しても気付けるよう、エラーが見える位置まで画面を動かす（ユーザー決定 2026-12-12）。
  function showError(message) {
    hideError();
    var $error = $('<div class="flash error personal-kanban-error" role="alert"></div>').text(message);
    $error.prependTo('#content')[0].scrollIntoView({ block: 'nearest' });
  }

  function hideError() {
    $('.personal-kanban-error').remove();
  }

  function inside($element, event) {
    var offset = $element.offset();
    return event.pageX >= offset.left && event.pageX <= offset.left + $element.outerWidth() &&
      event.pageY >= offset.top && event.pageY <= offset.top + $element.outerHeight();
  }

  function enableRow($board, $row) {
    var $lists = $row.find('.personal-kanban-cards');
    var before;
    $lists.sortable({
      connectWith: $lists,
      items: '> .personal-kanban-card',
      placeholder: 'personal-kanban-card-placeholder',
      forcePlaceholderSize: true,
      tolerance: 'pointer',
      // ドラッグ中だけ、カードを落とせる枠（同じ行の枠）の背景を変える（ユーザー決定 2026-12-12）。
      start: function () {
        before = rowOrder($row);
        hideError();
        $row.addClass('personal-kanban-dragging');
        $row.find('.personal-kanban-lane').each(function () {
          $(this).css('min-height', $(this).height());
        });
      },
      // stop は、動かし始めた枠でだけ1回起きる。cancel もその枠に対して呼ぶ。
      stop: function (event, ui) {
        var $origin = $(this);
        // 枠の並びの外（行の見出しを含む）で離したら元に戻す。途中で通った枠に落ちると、狙っていない枠へ動いてしまうため。
        // 枠の高さを戻す前に確かめる。戻すと枠が縮み、枠の中で離した位置が外に出ることがあるため。
        var released = inside($row.find('.personal-kanban-lanes'), event);
        $row.removeClass('personal-kanban-dragging');
        $row.find('.personal-kanban-lane').css('min-height', '');
        if (!released) $origin.sortable('cancel');
        if (rowOrder($row) === before) return;

        updateCounts($row);
        // 応答を待つ間は動かせない。続けて動かすと、失敗したときに戻す位置がずれるため。
        $lists.sortable('disable');
        save($board, ui.item)
          .fail(function (xhr) {
            $origin.sortable('cancel');
            updateCounts($row);
            showError(errorMessage($board, xhr));
          })
          .always(function () {
            $lists.sortable('enable');
          });
      }
    });
  }

  // コメントのサイドバー（設計メモ 4.12）。1枚だけ選んでいればそのチケットのコメントを読み込み、
  // 複数なら案内を出し、選択がなければ欄を隠す。選択は本体の context_menu.js が document の click で変えるので、
  // その処理が済んでから（setTimeout）数える。右クリックと「…」ボタンでも選択が変わる。
  function enableNotes($section) {
    var $multiple = $section.find('.personal-kanban-notes-multiple');
    var $body = $section.find('.personal-kanban-notes-body');
    var shownKey = '';
    var request = null;

    function cancelRequest() {
      var old = request;
      request = null; // abort の fail で、古い応答と見分けられるよう先に外す
      if (old) old.abort();
    }

    function load(issueId) {
      var current = request = $.ajax({
        url: $section.attr('data-url').replace('__ISSUE_ID__', encodeURIComponent(issueId)),
        dataType: 'html'
      });
      current
        .done(function (html) {
          if (request === current) $body.html(html);
        })
        .fail(function () {
          if (request !== current) return; // 別のカードを選んで捨てた応答
          // 読めなかったとき（権限の変更、チケットの移動など）は欄を隠し、次の選択で読み直す
          shownKey = '';
          $section.prop('hidden', true);
        })
        .always(function () {
          if (request === current) request = null;
        });
    }

    function refresh() {
      var ids = $('.personal-kanban-card.context-menu-selection').map(function () {
        return $(this).attr('data-issue-id');
      }).get();
      var key = ids.join(',');
      if (key === shownKey) return;
      shownKey = key;
      cancelRequest();
      $body.empty();
      $section.prop('hidden', ids.length === 0);
      $multiple.prop('hidden', ids.length < 2);
      if (ids.length === 1) load(ids[0]);
    }

    $(document).on('click contextmenu', function () {
      setTimeout(refresh, 0);
    });
    // 欄の中のクリック（本文の範囲選択を含む）は、本体の選択の解除に届かせない。届くと欄が消えるため。
    // リンクはそのまま開く。
    $section.on('click', function (event) {
      event.stopPropagation();
    });
  }

  $(function () {
    var $notes = $('#personal-kanban-notes');
    if ($notes.length) enableNotes($notes);

    var $board = $('.personal-kanban-board');
    if (!$board.length || !$.fn.sortable) return;

    $board.find('.personal-kanban-row.movable').each(function () {
      enableRow($board, $(this));
    });
  });
})(jQuery);
