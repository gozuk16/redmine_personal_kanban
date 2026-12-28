/*
 * パーソナルカンバン: ドラッグアンドドロップと、カードのメニュー（設計メモ 4.26）でカードを並べ替える（設計メモ 4.7）。
 * 並べ替えられる行（.movable）の中だけで、枠をまたいで動かせる。別の行へは動かせない。
 * 選んだカードをつかむと、同じ行の選んだカードをまとめて動かす（設計メモ 4.33）。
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

  // 同じ枠の親子をまとめる（設計メモ 4.32）。規則は personal_kanban_families.js。親子をまとめないボードでは
  // カードに data-lane-order がなく、何もしない。部品を読めなかったときも同じ（読み直せば正しくまとまる）。
  function groupsFamilies($cards) {
    return Boolean(window.PersonalKanbanFamilies) && $cards.is('[data-lane-order]');
  }

  function ancestorsOf($cards) {
    var ancestors = {};
    $cards.each(function () {
      var ids = $(this).attr('data-ancestor-ids');
      if (ids) ancestors[$(this).attr('data-issue-id')] = ids.split(' ').map(Number);
    });
    return ancestors;
  }

  // 段ごとに足していく class。字下げは 3 段まで。サーバーの PersonalKanbanHelper::NESTED_CLASSES と同じ。
  var NESTED_CLASSES = ['personal-kanban-nested', 'personal-kanban-nested-deep', 'personal-kanban-nested-deeper'];

  // 枠のカードをまとめた並びに置き直し、字下げを直す。toOrder が新しい並びを返す
  function placeLane($lane, toOrder) {
    var $list = $lane.children('.personal-kanban-cards');
    var $cards = $list.children('.personal-kanban-card');
    if (!groupsFamilies($cards)) return;
    var ancestors = ancestorsOf($cards);
    var ids = cardIds($lane);
    var order = toOrder(ids, ancestors, $cards);
    var cards = order.map(function (id) { return $cards[ids.indexOf(id)]; });
    if (order.join() !== ids.join()) $list.prepend(cards); // 帯（ほか N 件）の前に置く
    window.PersonalKanbanFamilies.depths(order, ancestors).forEach(function (depth, index) {
      NESTED_CLASSES.forEach(function (name, level) { $(cards[index]).toggleClass(name, depth > level); });
    });
  }

  // カードを落とした枠: 落とした並びのまままとめる
  function arrangeDropped($lane) {
    placeLane($lane, function (ids, ancestors) { return window.PersonalKanbanFamilies.arrange(ids, ancestors); });
  }

  // ほかの枠: 保存した順からまとめ直す。親が出ていった枠に残った子は、自分の保存した位置に戻る（読み直したときと同じ）
  function arrangeStored($lane) {
    placeLane($lane, function (ids, ancestors, $cards) {
      var orders = {};
      $cards.each(function () { orders[$(this).attr('data-issue-id')] = Number($(this).attr('data-lane-order')); });
      return window.PersonalKanbanFamilies.displayOrder(ids, orders, ancestors);
    });
  }

  // 並べ替え API の応答（移動先の枠のカードの、保存した順）を覚えて、行のどの枠も保存した順からまとめ直す
  // まとめないボードでは応答に中身がない。
  function applySaved($row, $lane, response) {
    if (!response) return;
    response.issue_ids.forEach(function (id, index) {
      $lane.find('.personal-kanban-card[data-issue-id="' + id + '"]').attr('data-lane-order', index);
    });
    $row.find('.personal-kanban-lane').each(function () { arrangeStored($(this)); });
  }

  // 件数と、件数で変わる折りたたみの見せ方を直す
  function updateCounts($board, $row) {
    $row.find('.personal-kanban-lane').each(function () {
      $(this).find('.personal-kanban-lane-count').text($(this).find('.personal-kanban-card').length);
      renderCollapse($board, $(this));
    });
    renderCollectClosed();
    $(document).trigger('personal-kanban:moved');
  }

  // URL に .json を付けない（付けるとセッションが使われず 403 になる）。CSRF トークンはヘッダーで送る。
  function sendJson(url, type, body) {
    return $.ajax({
      url: url,
      type: type,
      contentType: 'application/json',
      dataType: 'json',
      headers: { 'X-CSRF-Token': $('meta[name="csrf-token"]').attr('content') },
      data: JSON.stringify(body)
    });
  }

  function save($board, $lane, movedIds) {
    return sendJson($board.attr('data-positions-url'), 'PATCH', {
      row_user_id: Number($lane.closest('.personal-kanban-row').attr('data-row-user-id')),
      lane_key: $lane.attr('data-lane-key'),
      issue_ids: movedIds,
      visible_issue_ids: cardIds($lane),
      row_field: $board.attr('data-row-field')
    });
  }

  // 本文に errors がある 422 は入力不正（画面が古い）。本文のない 422 は CSRF 検査の失敗（セッション切れなど）。
  // どちらも、ほかの失敗（権限、通信）も、再読み込みを促す。$source の data-error-message が既定の文言。
  function errorMessage($source, xhr, attribute) {
    var errors = xhr.responseJSON && xhr.responseJSON.errors;
    return errors && errors.length ? errors.join(' ') : $source.attr(attribute || 'data-error-message');
  }

  // 完了したチケットを完了の枠へまとめて移す（設計メモ 4.25）。対象は、並べ替えられる行の、完了の枠の外にある
  // 終了済みのカード。折りたたんで隠したカードも含む（画面の件数と同じ）。
  function collectClosedLink() {
    return $('.personal-kanban-collect-closed');
  }

  // 保存中（ドラッグ・カードのメニュー・ラベル・完了をまとめて移す要求の応答待ち）。その間は、完了をまとめて移すリンクと
  // カードのメニューの項目を押しても何もしない。保存より先に届くと画面と違う結果になり、二度押すと同じ要求を二度送るため。
  var saving = false;

  function closedCards($link) {
    var closedKey = $link.attr('data-closed-lane-key');
    return $('.personal-kanban-row.movable .personal-kanban-lane').filter(function () {
      return $(this).attr('data-lane-key') !== closedKey;
    }).find('.personal-kanban-card.closed').map(function () {
      return {
        row_user_id: Number($(this).closest('.personal-kanban-row').attr('data-row-user-id')),
        issue_id: Number($(this).attr('data-issue-id'))
      };
    }).get();
  }

  // ドラッグで対象が増減するので、そのたびに出すかどうかを直す。0 件なら隠す（本体の右上のリンクと同じく、
  // できない操作は出さない）。
  function renderCollectClosed() {
    var $link = collectClosedLink();
    if (!$link.length) return;
    $link.prop('hidden', closedCards($link).length === 0);
  }

  // 移したら画面を読み直す。並べていないカードの並び順はサーバーの規則で決まり、結果の通知も flash で出るため。
  function enableCollectClosed() {
    var $link = collectClosedLink();
    $link.on('click', function (event) {
      event.preventDefault();
      if (saving) return;
      var cards = closedCards($link);
      if (!cards.length || !window.confirm($link.attr('data-confirm-message').replace('%{count}', cards.length))) return;
      hideError();
      saving = true;
      sendJson($link.attr('data-url'), 'POST', { cards: cards })
        .done(function () {
          window.location.reload();
        })
        .fail(function (xhr) {
          saving = false;
          showError(errorMessage($link, xhr));
          renderCollectClosed();
        });
    });
  }

  // カードのメニュー（一番上へ・一番下へ・枠へ移動。設計メモ 4.26）。項目は本体のコンテキストメニューの先頭に
  // サーバーが描く（Hooks::CardMenuHook）。出すかどうかは、メニューの要求に添える値（form の personal_kanban[...]）で決まる。
  // 判定と送る並びは personal_kanban_card_move.js。

  // メニューの対象になるカード。本体の context_menu.js は、押したカードが選ばれていなければ、それだけを選び直す。
  function menuCards($board, $card) {
    return $card.hasClass('context-menu-selection') ? $board.find('.personal-kanban-card.context-menu-selection') : $card;
  }

  // 動かしたあとの並びを親子でまとめる関数。まとめないボードでは、並びをそのまま返す
  function familyArranger($cards) {
    var ancestors = groupsFamilies($cards) ? ancestorsOf($cards) : {};
    return function (ids) {
      return window.PersonalKanbanFamilies ? window.PersonalKanbanFamilies.arrange(ids, ancestors) : ids;
    };
  }

  function cardSelection($cards) {
    var $lane = $cards.first().closest('.personal-kanban-lane');
    return {
      rowUserIds: $cards.map(function () { return $(this).closest('.personal-kanban-row').attr('data-row-user-id') || ''; }).get(),
      laneKeys: $cards.map(function () { return $(this).closest('.personal-kanban-lane').attr('data-lane-key'); }).get(),
      movable: $cards.closest('.personal-kanban-row').not('.movable').length === 0,
      laneIds: cardIds($lane),
      movedIds: $cards.map(function () { return Number($(this).attr('data-issue-id')); }).get(),
      arrange: familyArranger($cards.closest('.personal-kanban-row').find('.personal-kanban-card'))
    };
  }

  // 「枠へ移動」と「ラベル」のサブメニューは、本体の CSS では :hover でしか開かない。タッチ（とペン）では、タップで
  // 開け閉めする。開くのは 1 つだけ
  function enableSubmenuTap() {
    var submenus = '#context-menu li.personal-kanban-move-lanes > a.submenu, #context-menu li.personal-kanban-label-menu > a.submenu';
    $(document).on('pointerup', submenus, function (event) {
      if (event.originalEvent.pointerType === 'mouse') return;
      $(this).parent().toggleClass('personal-kanban-open').siblings().removeClass('personal-kanban-open');
    });
  }

  function enableCardMenu($board) {
    var CardMove = window.PersonalKanbanCardMove;
    // 部品を読めなかったときは、値を書かない（本体のメニューだけが出る）
    if (!CardMove) return;
    var $form = $board.closest('form');

    function writeFields(fields) {
      ['row_user_id', 'lane_key', 'at_top', 'at_bottom'].forEach(function (name) {
        $form.find('input[name="personal_kanban[' + name + ']"]').val(fields ? fields[name] : '');
      });
    }

    // ボードの要素の処理は、本体の document の処理（メニューの要求を送る）より先に動く
    function onOpen(event) {
      var $card = $(event.target).closest('.personal-kanban-card.hascontextmenu');
      writeFields($card.length && !saving ? CardMove.menuFields(cardSelection(menuCards($board, $card))) : null);
    }
    $board.on('contextmenu', onOpen).on('click', '.js-contextmenu', onOpen);

    $(document).on('click', '#context-menu a.personal-kanban-move', function (event) {
      event.preventDefault();
      var $link = $(this);
      var $cards = $board.find('.personal-kanban-card.context-menu-selection');
      var selection = cardSelection($cards);
      if ($link.hasClass('disabled') || saving || !CardMove.menuFields(selection)) return;
      var action = $link.attr('data-move');
      var $row = $cards.first().closest('.personal-kanban-row');
      var $to = action !== 'lane' ? $cards.first().closest('.personal-kanban-lane')
        : $row.find('.personal-kanban-lane').filter(function () {
          return $(this).attr('data-lane-key') === $link.attr('data-lane-key');
        });
      if (!$to.length) return;
      var ids = CardMove.visibleIds(action, selection.laneIds, selection.movedIds, cardIds($to));
      moveCards($board, $row, $to, selection, selection.arrange(ids));
    });
  }

  // カードのメニューの「ラベル」（設計メモ 4.34）。項目は本体のコンテキストメニューの先頭にサーバーが描く（LabelMenu）。
  // 続けて選び、「適用」で 1 回だけ保存する。メニューを閉じれば、本体がメニューの中身を捨てるので、選んだ内容も残らない。
  function enableLabelMenu($board) {
    var Labels = window.PersonalKanbanLabels;
    // 部品を読めなかったときは、印を書かない（項目が出ない）
    if (!Labels) return;
    var $mark = $board.closest('form').find('input[name="personal_kanban[labels]"]');
    var opener = null; // メニューを開いたカード。キーボードで適用か Esc を押したら、フォーカスを戻す

    function onOpen(event) {
      var $card = $(event.target).closest('.personal-kanban-card.hascontextmenu');
      opener = $card[0] || null;
      $mark.val($card.length && !saving ? '1' : '');
    }
    $board.on('contextmenu', onOpen).on('click', '.js-contextmenu', onOpen);

    // 保存に失敗したときに見せたエラーから、画面を動かさない（preventScroll）
    function focusOpener() {
      var button = $(opener).find('.js-contextmenu')[0];
      if (button) button.focus({ preventScroll: true });
    }

    function changesOf($menu) {
      return Labels.changes($menu.find('.personal-kanban-label-item').map(function () {
        return { id: Number($(this).attr('data-value-id')), initial: $(this).attr('data-state'), state: $(this).attr('aria-checked') };
      }).get());
    }

    function toggle($item) {
      $item.attr('aria-checked', Labels.next($item.attr('data-state'), $item.attr('aria-checked'), $item.is('[data-inactive]')));
      var $menu = $item.closest('.personal-kanban-label-menu');
      var any = changesOf($menu).any;
      $menu.find('.personal-kanban-label-apply').toggleClass('disabled', !any).attr('aria-disabled', String(!any));
    }

    function apply($menu, byKeyboard) {
      var changes = changesOf($menu);
      if (!changes.any || saving) return;
      $('#context-menu').hide();
      saveLabels($board, {
        issue_ids: JSON.parse($menu.attr('data-issue-ids')),
        field_id: Number($menu.attr('data-field-id')),
        add_value_ids: changes.add,
        remove_value_ids: changes.remove,
        row_field: $board.attr('data-row-field')
      }, byKeyboard ? focusOpener : $.noop);
    }

    function openMenu($menu) {
      $menu.addClass('personal-kanban-open').siblings().removeClass('personal-kanban-open');
      $menu.find('.personal-kanban-label-item').first().trigger('focus');
    }

    function activate($menu, $link, byKeyboard) {
      if ($link.hasClass('personal-kanban-label-item')) toggle($link);
      else if ($link.hasClass('personal-kanban-label-apply')) apply($menu, byKeyboard);
      else if ($link.hasClass('submenu') && byKeyboard) openMenu($menu);
    }

    // 本体の document の処理は、メニューの中を押しても、メニューを閉じるか選択を外す。その手前の #content で止める
    // （#context-menu は、本体があとから #content の中に作る）。detail が 0 の click は、読み上げソフトなどの操作
    $('#content').on('click', '#context-menu .personal-kanban-label-menu', function (event) {
      event.preventDefault();
      event.stopPropagation();
      activate($(this), $(event.target).closest('a'), event.originalEvent.detail === 0);
    });

    // Enter は、リンクの click に任せず、ここで受ける（Firefox では click の detail が 1 になり、マウスと見分けられない）。
    // サブメニューの中では、↑↓ で移り、スペースでも選び、← で「ラベル」に戻る。Esc は選んだ内容を捨てて閉じる
    $('#content').on('keydown', '#context-menu .personal-kanban-label-menu', function (event) {
      var $menu = $(this);
      var $link = $(event.target).closest('a');
      var $items = $menu.find('ul a');
      var index = $items.index($link);
      if (event.key === 'Enter' || event.key === ' ') activate($menu, $link, true);
      else if (event.key === 'Escape') {
        $('#context-menu').hide();
        focusOpener();
      } else if (index < 0) return;
      else if (event.key === 'ArrowDown') $items.eq((index + 1) % $items.length).trigger('focus');
      else if (event.key === 'ArrowUp') $items.eq(index - 1).trigger('focus');
      else if (event.key === 'ArrowLeft') $menu.removeClass('personal-kanban-open').children('a.submenu').trigger('focus');
      else return;
      event.preventDefault();
      event.stopPropagation(); // Esc で右端のパネルまで閉じない
    });
  }

  function cardsOfIssue($board, issueId) {
    return $board.find('.personal-kanban-card[data-issue-id="' + issueId + '"]');
  }

  // 保存できたカードだけを差し替え、できなかったカードは番号と理由を出す。並びと件数は、次に読み直すまで変えない。
  function saveLabels($board, body, finished) {
    var $lists = $.fn.sortable ? $board.find('.personal-kanban-cards.ui-sortable') : $();
    var $cards = $(body.issue_ids.map(function (id) { return cardsOfIssue($board, id).get(); })
      .reduce(function (all, cards) { return all.concat(cards); }, []));
    hideError();
    saving = true;
    $lists.sortable('disable');
    $cards.addClass('personal-kanban-saving').attr('aria-busy', 'true');
    sendJson($board.attr('data-labels-url'), 'PATCH', body)
      .done(function (response) {
        response.cards.forEach(function (card) {
          cardsOfIssue($board, card.id).each(function () { replaceCard($(this), card); });
        });
        if (response.error) showError(response.error);
      })
      .fail(function (xhr) {
        showError(errorMessage($board, xhr, 'data-labels-error-message'));
      })
      .always(function () {
        $cards.removeClass('personal-kanban-saving').removeAttr('aria-busy');
        $lists.sortable('enable');
        saving = false;
        renderCollectClosed();
        finished();
      });
  }

  // 本体は、画面を開いたときにある要素だけに吹き出し（jQuery UI の tooltip）を付ける。後から入れた中身にも、同じ形で付ける
  function enableTooltips($element) {
    if (typeof window.setupHoverTooltips === 'function') window.setupHoverTooltips($element); // 6.x
    else if ($.fn.tooltip) {
      $element.find('[title]:not(.no-tooltip)')
        .tooltip({ show: { delay: 400 }, position: { my: 'center bottom-5', at: 'center top' } });
    }
  }

  // カードの外側の要素は残して、中身と、チケットの状態で決まる class・色だけを差し替える。選択・字下げ・折りたたみ・
  // 並びの情報は外側の要素にあり、ドラッグとメニューの処理もそこで受けるので、そのまま使える。
  function replaceCard($card, card) {
    $card.html(card.html)
      .attr({ 'class': window.PersonalKanbanLabels.cardClasses($card.attr('class').split(/\s+/), card.classes).join(' '), style: card.style });
    // 本体のメニューが送る ids[]。選択に合わせる
    $card.find('input[name="ids[]"]').prop('checked', $card.hasClass('context-menu-selection'));
    enableTooltips($card);
  }

  // 保存できたら、移動先の枠のカードを送った並びに置き直す。失敗したら動かさずにエラーを出す。
  function moveCards($board, $row, $to, selection, ids) {
    // jQuery UI を読めなかったときは、ドラッグが有効になっていない（止めるものがない）
    var $lists = $.fn.sortable ? $row.find('.personal-kanban-cards.ui-sortable') : $();
    hideError();
    saving = true;
    $lists.sortable('disable');
    sendJson($board.attr('data-positions-url'), 'PATCH', {
      row_user_id: Number(selection.rowUserIds[0]),
      lane_key: $to.attr('data-lane-key'),
      issue_ids: selection.movedIds,
      visible_issue_ids: ids,
      row_field: $board.attr('data-row-field')
    })
      .done(function (response) {
        var $list = $to.children('.personal-kanban-cards');
        ids.forEach(function (id) {
          $list.append($row.find('.personal-kanban-card[data-issue-id="' + id + '"]'));
        });
        applySaved($row, $to, response);
        updateCounts($board, $row);
      })
      .fail(function (xhr) {
        showError(errorMessage($board, xhr));
      })
      .always(function () {
        $lists.sortable('enable');
        saving = false;
        renderCollectClosed();
      });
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

  // 枠の折りたたみ（ユーザー決定 2026-12-19）。折りたたんだ枠は上から data-collapsed-visible-cards 件だけを見せ、
  // 残りは隠して「ほか N 件」の帯にまとめる。帯を押すと広がる。隠したカードは DOM に残すので、
  // 並べ替えの保存（visible_issue_ids）には隠したカードも並び順どおりに入る。
  // 開閉は行（担当者）と枠ごとに、このブラウザの localStorage に覚える（personal_kanban_lane_states.js。設計メモ 4.19）。
  // 記録のない枠は、カードが見せる枚数を超えていれば折りたたんで開く。
  function collapseId($lane) {
    var userId = $lane.closest('.personal-kanban-row').attr('data-row-user-id') || 'unassigned';
    return userId + ':' + $lane.attr('data-lane-key');
  }

  // localStorage そのものに触れるだけで例外になるブラウザの設定があるので、取り出しも守る
  function laneStorage() {
    try {
      return window.localStorage;
    } catch (e) {
      return null;
    }
  }

  function renderCollapse($board, $lane) {
    var visible = Number($board.attr('data-collapsed-visible-cards'));
    var collapsed = $lane.hasClass('personal-kanban-lane-collapsed');
    var $list = $lane.children('.personal-kanban-cards');
    var $cards = $list.children('.personal-kanban-card');
    var stacked = collapsed ? Math.max($cards.length - visible, 0) : 0;
    var label = $board.attr(collapsed ? 'data-expand-label' : 'data-collapse-label');

    // 隠したカードは右クリックのメニューの対象から外す。本体の context_menu.js は Shift クリックの範囲選択で
    // .hascontextmenu を DOM の順に全部たどるので、外さないと見えないチケットまで一括操作に入るため
    $cards.each(function (index) {
      var stackedCard = collapsed && index >= visible;
      $(this).toggleClass('personal-kanban-card-stacked', stackedCard).toggleClass('hascontextmenu', !stackedCard);
      if (stackedCard) $(this).removeClass('context-menu-selection').find('input[name="ids[]"]').prop('checked', false);
    });
    $lane.find('.personal-kanban-lane-toggle')
      .prop('hidden', $cards.length <= visible)
      .attr({ 'aria-expanded': String(!collapsed), 'aria-label': label, title: label });
    var $more = $list.children('.personal-kanban-lane-more');
    if (!$more.length) $more = $('<button type="button" class="personal-kanban-lane-more"></button>');
    // 帯はいつもカードの後ろに置く。ドラッグで空の枠に落ちたカードは、帯の後ろに入るため
    $more.text($board.attr('data-more-cards-label').replace('%{count}', stacked))
      .prop('hidden', stacked === 0)
      .appendTo($list);
  }

  // 開くか閉じるかは、画面を開いたときだけ決める。ドラッグで 4 枚目を落としても、その場では折りたたまない
  // （落としたカードが隠れてしまうため）。
  function enableCollapse($board) {
    var LaneStates = window.PersonalKanbanLaneStates;
    // 部品を読めなかったとき（配信の失敗など）は、折りたたまずに出すだけにして、ドラッグなどは止めない
    if (!LaneStates) return;
    var storage = laneStorage(); // null でも、部品が例外を受け止めて「記録なし」として動く
    var key = $board.attr('data-lane-states-storage-key');
    var states = LaneStates.load(storage, key, $board.attr('data-legacy-collapse-storage-key'));
    var visible = Number($board.attr('data-collapsed-visible-cards'));
    var $lanes = $board.find('.personal-kanban-lane');
    var laneKeys = $lanes.map(function () { return $(this).attr('data-lane-key'); }).get();
    $lanes.each(function () {
      var $lane = $(this);
      var cardCount = $lane.find('.personal-kanban-card').length;
      $lane.toggleClass('personal-kanban-lane-collapsed', LaneStates.collapsed(states, collapseId($lane), cardCount, visible));
      renderCollapse($board, $lane);
    });
    function setCollapsed($lane, collapsed) {
      $lane.toggleClass('personal-kanban-lane-collapsed', collapsed);
      states = LaneStates.remember(storage, key, states, collapseId($lane), collapsed, laneKeys);
      renderCollapse($board, $lane);
    }

    // パネルの「親子・関連」から、帯にまとめたカードへ移るとき（enableRelated）。ボタンの click を起こすと、
    // 本体の context_menu.js が選択を外してパネルが消えるので、別のイベントで受ける
    $board.on('personal-kanban:expand', '.personal-kanban-lane', function () {
      setCollapsed($(this), false);
    });
    $board.on('click', '.personal-kanban-lane-toggle, .personal-kanban-lane-more', function () {
      var $lane = $(this).closest('.personal-kanban-lane');
      var collapsed = $(this).hasClass('personal-kanban-lane-toggle') && !$lane.hasClass('personal-kanban-lane-collapsed');
      setCollapsed($lane, collapsed);
      // 帯から広げると帯が消えるので、キーボードの操作が続けられるようボタンへ移す
      if (!collapsed) $lane.find('.personal-kanban-lane-toggle').trigger('focus');
    });
  }

  function inside($element, event) {
    var offset = $element.offset();
    return event.pageX >= offset.left && event.pageX <= offset.left + $element.outerWidth() &&
      event.pageY >= offset.top && event.pageY <= offset.top + $element.outerHeight();
  }

  // 複数枚のドラッグ（設計メモ 4.33）。sortable が動かすのは、つかんだ 1 枚だけ。同じ行の選んだほかのカードは、
  // ドラッグ中は元の場所で薄くし、離したときに落とした位置へ集める。動かすカードの計算は personal_kanban_card_move.js。
  function cardRef($card) {
    return { row: $card.closest('.personal-kanban-row').attr('data-row-user-id') || '', id: Number($card.attr('data-issue-id')) };
  }

  // ドラッグで動かすカード（{ ids, selected }）。部品を読めなかったときは、つかんだ 1 枚だけ
  function draggedCards($board, $card) {
    var grabbed = cardRef($card);
    if (!window.PersonalKanbanCardMove) return { ids: [grabbed.id], selected: 1 };
    var selected = $board.find('.personal-kanban-card.context-menu-selection').map(function () { return cardRef($(this)); }).get();
    return window.PersonalKanbanCardMove.dragged(grabbed, selected);
  }

  function cardsOf($row, ids) {
    return ids.map(function (id) { return $row.find('.personal-kanban-card[data-issue-id="' + id + '"]')[0]; });
  }

  // つかんだカードに枚数を出し、一緒に動くカードを薄くする。別の行のカードも選んでいれば「3 / 5 枚」のように出す
  function markDragged($board, $row, $card, dragged) {
    if (dragged.selected < 2) return;
    var count = dragged.ids.length === dragged.selected ? dragged.selected : dragged.ids.length + ' / ' + dragged.selected;
    $card.attr('data-drag-count', $board.attr('data-drag-count-label').replace('%{count}', count));
    $(cardsOf($row, dragged.ids)).not($card).addClass('personal-kanban-drag-companion');
  }

  function unmarkDragged($row, $card) {
    $card.removeAttr('data-drag-count');
    $row.find('.personal-kanban-drag-companion').removeClass('personal-kanban-drag-companion');
  }

  // 落としたカードが折りたたんだ帯に隠れるなら、枠を広げる。隠れると選択が外れ、続けて動かしたときに一部だけが動くため
  function expandIfHidden($board, $lane, movedIds) {
    if (!$lane.hasClass('personal-kanban-lane-collapsed')) return;
    var hidden = cardIds($lane).slice(Number($board.attr('data-collapsed-visible-cards')));
    if (hidden.some(function (id) { return movedIds.indexOf(id) >= 0; })) $lane.trigger('personal-kanban:expand');
  }

  // ドラッグ中の移動先パレット（設計メモ 4.35）。行の枠の名前を画面と同じ並びで、つかんだ場所の斜め上に出す。
  // つかんだカードはパレットの下を通るので、要素のイベントでなく、ポインタの座標で当たりを決める。
  // 部品を読めなかったときは null（パレットなしでドラッグできる）
  function openPalette($board, $row, $card, event) {
    var Palette = window.PersonalKanbanPalette;
    if (!Palette) return null;
    var $lanes = $row.find('.personal-kanban-lane');
    var columns = Number($row.find('.personal-kanban-lanes')[0].style.getPropertyValue('--pk-columns'));
    var viewport = { width: document.documentElement.clientWidth, height: window.innerHeight };
    var $cells = $($lanes.map(function () {
      return $('<div class="personal-kanban-palette-lane"></div>')
        .toggleClass('current', $.contains(this, $card[0]))
        .append($('<span></span>').text($(this).find('.personal-kanban-lane-name').text()))[0];
    }).get());
    var $palette = $('<div class="personal-kanban-palette" aria-hidden="true"></div>')
      .append($('<div class="personal-kanban-palette-label"></div>').text($board.attr('data-palette-label')))
      .append($('<div class="personal-kanban-palette-lanes"></div>').css('--pk-columns', columns).append($cells))
      .css('width', Palette.width(columns, viewport.width))
      .appendTo('body');
    var size = { width: $palette.outerWidth(), height: $palette.outerHeight() };
    $palette.css(Palette.position({ x: event.clientX, y: event.clientY }, size, viewport));

    function indexAt(event, $elements) {
      var rects = $elements.map(function () { return this.getBoundingClientRect(); }).get();
      return Palette.cellAt({ x: event.clientX, y: event.clientY }, rects);
    }
    function covers(event) {
      return indexAt(event, $palette) === 0;
    }
    return {
      covers: covers,
      laneAt: function (event) {
        var index = indexAt(event, $cells);
        return index < 0 ? $() : $lanes.eq(index);
      },
      highlight: function (event) {
        var index = indexAt(event, $cells);
        $cells.each(function (i) { $(this).toggleClass('over', i === index); });
        $row.toggleClass('personal-kanban-over-palette', covers(event));
      },
      close: function () {
        $palette.remove();
        $row.removeClass('personal-kanban-over-palette');
      }
    };
  }

  // ドラッグ中の Esc で取り消す。本体と詳細のパネルの Esc より先に受ける。戻り値は、受けるのをやめる関数。
  // 取り消した後にボタンを離すと click が起き、戻ったカードのリンクが開いたり選択が変わったりするので、その 1 回を止める
  function onDragEscape(cancel) {
    function swallowClick(event) {
      event.preventDefault();
      event.stopPropagation();
    }
    function onKeydown(event) {
      if (event.key !== 'Escape') return;
      event.preventDefault();
      event.stopPropagation();
      document.addEventListener('click', swallowClick, true);
      document.addEventListener('mouseup', function () {
        // click は mouseup のすぐ後に起きる
        setTimeout(function () { document.removeEventListener('click', swallowClick, true); }, 0);
      }, { capture: true, once: true });
      cancel();
    }
    document.addEventListener('keydown', onKeydown, true);
    return function () { document.removeEventListener('keydown', onKeydown, true); };
  }

  function enableRow($board, $row) {
    var $lists = $row.find('.personal-kanban-cards');
    var before;
    var cardsBefore; // 動かす前の、枠ごとのカード。保存に失敗したら戻す
    var dragged; // 動かすカード。つかんだときに決める（保存中に選択を変えても影響しない）
    var palette; // 移動先パレット。ドラッグ中だけある
    var stopEscape; // ドラッグ中の Esc を受けるのをやめる関数
    function restore() {
      $lists.each(function (index) {
        $(this).prepend(cardsBefore[index]);
        arrangeStored($(this).closest('.personal-kanban-lane'));
      });
    }
    // 複数枚のドラッグで、つかんだカードを元の位置で離したか。わずかに動いただけで、ほかの枠のカードが集まるのを防ぐ
    function droppedInPlace($card, $lane) {
      var idsBefore = cardsBefore[$lists.index($card.parent())].map(function (card) { return cardRef($(card)).id; });
      return window.PersonalKanbanCardMove.samePlace(idsBefore, cardIds($lane), cardRef($card).id, dragged.ids);
    }
    // 一緒に動かすカードを、つかんだカードの落ちた位置に集める
    function gather($card, $lane) {
      var ids = window.PersonalKanbanCardMove.droppedIds(cardIds($lane), cardRef($card).id, dragged.ids);
      $lane.children('.personal-kanban-cards').prepend(cardsOf($row, ids)); // 帯（ほか N 件）の前に置く
    }
    $lists.sortable({
      connectWith: $lists,
      // 折りたたんで隠したカードはつかめず、その間にも落とせない。落とせるのは見えているカードの間と、その直後
      items: '> .personal-kanban-card:not(.personal-kanban-card-stacked)',
      placeholder: 'personal-kanban-card-placeholder',
      forcePlaceholderSize: true,
      tolerance: 'pointer',
      // ドラッグ中だけ、カードを落とせる枠（同じ行の枠）の背景を変える（ユーザー決定 2026-12-12）。
      start: function (event, ui) {
        before = rowOrder($row);
        dragged = draggedCards($board, ui.item);
        markDragged($board, $row, ui.item, dragged);
        cardsBefore = $lists.map(function () { return [$(this).children('.personal-kanban-card').get()]; }).get();
        hideError();
        $row.addClass('personal-kanban-dragging');
        $row.find('.personal-kanban-lane').each(function () {
          $(this).css('min-height', $(this).height());
        });
        var $origin = $(this);
        palette = openPalette($board, $row, ui.item, event);
        stopEscape = onDragEscape(function () { $origin.sortable('cancel'); });
      },
      sort: function (event) {
        if (palette) palette.highlight(event);
      },
      // stop は、動かし始めた枠でだけ1回起きる。cancel もその枠に対して呼ぶ。
      // Esc で取り消したときも起き、そのイベントには座標がないので、枠の外で離したのと同じになる。
      stop: function (event, ui) {
        var $origin = $(this);
        // 枠の並びの外（行の見出しを含む）で離したら元に戻す。途中で通った枠に落ちると、狙っていない枠へ動いてしまうため。
        // 枠の高さを戻す前に確かめる。戻すと枠が縮み、枠の中で離した位置が外に出ることがあるため。
        // パレットの上で離したときは、下に隠れた枠でなく、マスの枠の先頭に入れる。マスの外なら元に戻す。
        var $picked = palette ? palette.laneAt(event) : $();
        var released = $picked.length > 0 ||
          (inside($row.find('.personal-kanban-lanes'), event) && !(palette && palette.covers(event)));
        stopEscape();
        if (palette) palette.close();
        if ($picked.length) $picked.children('.personal-kanban-cards').prepend(ui.item);
        $row.removeClass('personal-kanban-dragging');
        unmarkDragged($row, ui.item);
        $row.find('.personal-kanban-lane').css('min-height', '');
        var $lane = ui.item.closest('.personal-kanban-lane');
        var several = dragged.ids.length > 1;
        if (!released || (several && !$picked.length && droppedInPlace(ui.item, $lane))) {
          $origin.sortable('cancel');
        } else {
          // カードが出ていった枠（集める前に調べる）
          var $left = $origin.add($(cardsOf($row, dragged.ids)).parent()).closest('.personal-kanban-lane').not($lane);
          if (several) gather(ui.item, $lane);
          arrangeDropped($lane);
          $left.each(function () { arrangeStored($(this)); });
        }
        if (rowOrder($row) === before) return;

        if (several) expandIfHidden($board, $lane, dragged.ids);
        updateCounts($board, $row);
        // 応答を待つ間は動かせない。続けて動かすと、失敗したときに戻す位置がずれるため。
        // 完了をまとめて移すリンクとカードのメニューも止める（saving）。
        $lists.sortable('disable');
        saving = true;
        save($board, $lane, dragged.ids)
          .done(function (response) {
            if (!response) return;
            applySaved($row, $lane, response);
            updateCounts($board, $row);
          })
          .fail(function (xhr) {
            $origin.sortable('cancel');
            restore();
            updateCounts($board, $row);
            showError(errorMessage($board, xhr));
          })
          .always(function () {
            $lists.sortable('enable');
            saving = false;
            renderCollectClosed();
          });
      }
    });
  }

  // 選んだカードの親子と関連するチケット（設計メモ 4.31）。パネルに読み込んだ一覧（.personal-kanban-related-item）を
  // もとに、ボードのカードを強調し、一覧の「ボードにない」をカードの位置（行 / 枠）のボタンに置き換える。
  // ボタンを押すと、そのカードまで画面を動かす。選択は変えないので、続けてほかのカードへも移れる。
  function enableRelated($body, closePanel) {
    var Related = window.PersonalKanbanRelated;

    function boardCards() {
      return $('.personal-kanban-board .personal-kanban-card');
    }

    function issueIds($elements) {
      return $elements.map(function () { return $(this).attr('data-issue-id'); }).get();
    }

    function highlight($items) {
      var $cards = boardCards();
      var items = $items.map(function () {
        return { issueId: $(this).attr('data-issue-id'), related: $(this).attr('data-related') };
      }).get();
      Related.highlights(items, issueIds($cards)).forEach(function (related, index) {
        $cards.eq(index)
          .toggleClass('personal-kanban-related-family', related === 'family')
          .toggleClass('personal-kanban-related-relation', related === 'relation');
      });
    }

    function placeButton(card) {
      var row = $(card).closest('.personal-kanban-row').find('.personal-kanban-row-name').text().trim();
      var lane = $(card).closest('.personal-kanban-lane').find('.personal-kanban-lane-name').text().trim();
      return $('<button type="button" class="personal-kanban-related-place"></button>')
        .text(row + ' / ' + lane).data('card', card);
    }

    function renderPlaces() {
      var $cards = boardCards();
      var ids = issueIds($cards);
      $body.find('.personal-kanban-related-item').each(function () {
        var buttons = Related.cardIndexes($(this).attr('data-issue-id'), ids).map(function (index) {
          return placeButton($cards[index]);
        });
        if (buttons.length) $(this).find('.personal-kanban-related-places').empty().append(buttons);
      });
    }

    // 移った先のカードの印。別の位置へ移るか、選択が変わるまで残す
    function markJumped($card) {
      boardCards().removeClass('personal-kanban-related-jumped');
      $card.addClass('personal-kanban-related-jumped');
    }

    function jumpTo(card) {
      var $card = $(card);
      if ($card.hasClass('personal-kanban-card-stacked')) {
        $card.closest('.personal-kanban-lane').trigger('personal-kanban:expand');
      }
      // パネルの下に隠れるカードへ移るときは、パネルを閉じる（選択と強調は残る）
      if (Related.covered(card.getBoundingClientRect(), $body.parent()[0].getBoundingClientRect())) closePanel();
      var still = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
      card.scrollIntoView({ block: 'center', behavior: still ? 'auto' : 'smooth' });
      markJumped($card);
    }

    $body.on('click', '.personal-kanban-related-place', function () {
      jumpTo($(this).data('card'));
    });
    // カードを動かしたら、一覧の位置を直す
    $(document).on('personal-kanban:moved', renderPlaces);

    return {
      show: function () {
        highlight($body.find('.personal-kanban-related-item'));
        renderPlaces();
      },
      clear: function () {
        highlight($());
        markJumped($());
      }
    };
  }

  // カードの詳細のパネル（設計メモ 4.27）。1 枚だけ選んでいればそのチケットの詳細を読み込んで右端に出し、
  // 選択がないか複数なら隠す。開け閉めの判定は PersonalKanbanDetail。選択は本体の context_menu.js が document の
  // click で変えるので、その処理が済んでから（setTimeout）数える。右クリックと「…」ボタンでも選択が変わる。
  function enableDetail($panel) {
    var Detail = window.PersonalKanbanDetail;
    var $body = $panel.find('.personal-kanban-detail-body');
    var $main = $('#main');
    var $header = $('#header');
    var state = Detail.initialState();
    var request = null;
    var related = enableRelated($body, close);

    function cancelRequest() {
      var old = request;
      request = null; // abort の fail で、古い応答と見分けられるよう先に外す
      if (old) old.abort();
    }

    // パネルの上端をヘッダーの下に合わせる（スクロールしたら画面の上端）。本体の狭い画面の表示ではヘッダーが
    // 画面の上に固定され、パネルの × を覆うので、その下に出す
    function place() {
      if ($panel.prop('hidden')) return;
      var fixedTop = $header.css('position') === 'fixed' ? $header[0].getBoundingClientRect().bottom : 0;
      $panel.css('top', Detail.panelTop($main.offset().top, $(window).scrollTop(), fixedTop) + 'px');
    }

    function hide() {
      cancelRequest();
      $body.empty();
      $panel.prop('hidden', true).removeAttr('aria-busy');
    }

    function load(issueId) {
      cancelRequest();
      related.clear();
      $body.empty();
      $panel.prop('hidden', false).attr('aria-busy', 'true').scrollTop(0);
      place();
      var current = request = $.ajax({
        url: $panel.attr('data-url').replace('__ISSUE_ID__', encodeURIComponent(issueId)),
        dataType: 'html'
      });
      current
        .done(function (html) {
          if (request !== current) return;
          $body.html(html);
          related.show();
        })
        .fail(function () {
          if (request !== current) return; // 別のカードを選んで捨てた応答
          // 読めなかったとき（権限の変更、チケットの移動など）は隠し、次の選択で読み直す
          state = Detail.failed(state);
          hide();
        })
        .always(function () {
          if (request === current) {
            request = null;
            $panel.removeAttr('aria-busy');
          }
        });
    }

    function refresh(onCard) {
      var ids = $('.personal-kanban-card.context-menu-selection').map(function () {
        return $(this).attr('data-issue-id');
      }).get();
      var result = Detail.next(state, { ids: ids, onCard: onCard });
      state = result.state;
      if (result.action === 'hide') {
        related.clear();
        hide();
      } else if (result.action === 'load') load(result.issueId);
    }

    // × と Esc で閉じる。選択と、親子・関連の強調はそのまま残す（右クリックのメニューで続けて操作できる）。パネルに隠れたカードは、
    // 閉じれば操作できる。同じカードをもう一度クリックすれば開く
    function close() {
      state = Detail.dismiss(state);
      hide();
    }

    $(document).on('click contextmenu', function (event) {
      var onCard = $(event.target).closest('.personal-kanban-card').length > 0;
      setTimeout(function () { refresh(onCard); }, 0);
    });
    // カードを動かして折りたたんだ帯に隠れると、選択が外れる（renderCollapse）。click は起きないので、ここで数え直す
    $(document).on('personal-kanban:moved', function () { refresh(false); });
    $(document).on('keydown', function (event) {
      if ($panel.prop('hidden')) return;
      if (Detail.closesOnKey({ key: event.key, targetTag: event.target.tagName, editable: event.target.isContentEditable })) {
        close();
      }
    });
    $(window).on('scroll resize', place);
    $panel.find('.personal-kanban-detail-close').on('click', close);
    // パネルの中のクリック（本文の範囲選択を含む）は、本体の選択の解除に届かせない。届くとパネルが消えるため。
    // リンクはそのまま開く。
    $panel.on('click', function (event) {
      event.stopPropagation();
    });
  }

  $(function () {
    var $detail = $('#personal-kanban-detail');
    if ($detail.length) enableDetail($detail);

    var $board = $('.personal-kanban-board');
    if (!$board.length) return;
    enableCollapse($board);
    enableCollectClosed();
    enableSubmenuTap();
    enableCardMenu($board);
    enableLabelMenu($board);
    if (!$.fn.sortable) return;

    $board.find('.personal-kanban-row.movable').each(function () {
      enableRow($board, $(this));
    });
  });
})(jQuery);
