/*
 * パーソナルカンバン: 本体のコンテキストメニューの「ラベル」の操作（設計メモ 4.34・4.36）。ボードと、チケット一覧や詳細などの画面で使う。
 * 項目は本体のメニューの先頭にサーバーが描く（LabelMenu）。続けて選び、「適用」で 1 回だけ保存する。
 * メニューを閉じれば、本体がメニューの中身を捨てるので、選んだ内容も残らない。
 */
(function ($) {
  'use strict';

  var MARK = 'personal_kanban[labels]';

  // options:
  //   root: メニューを開く要素を含む要素。本体の document の処理（メニューの要求を送る）より先に動くよう、document より内側にする
  //   isSaving(): 保存中なら true。その間は項目を出さず、適用もしない
  //   save(body, $menu, finished): 保存する。終わったら finished を呼ぶ（キーボードの操作なら、フォーカスを戻す）
  // 詳細の属性欄のボタン（.personal-kanban-label-button）があれば、ラベルだけのメニューを開けるようにする
  function enable(options) {
    var Labels = window.PersonalKanbanLabels;
    // 部品を読めなかったときは、印を書かない（項目が出ない）
    if (!Labels) return;
    var opener = null; // メニューを開いたカードか行か、詳細のボタン。キーボードで適用か Esc を押したら、フォーカスを戻す

    // 印は、メニューの要求に添える値。サーバーは、印があるときだけ項目を描く
    function writeMark($form, value) {
      var $mark = $form.find('input[name="' + MARK + '"]');
      if (!$mark.length) $mark = $('<input type="hidden">').attr('name', MARK).appendTo($form);
      $mark.val(value);
    }

    function onOpen(event) {
      var $target = $(event.target).closest('.hascontextmenu');
      opener = $target[0] || null;
      writeMark($(event.target).closest('form[data-cm-url]'), $target.length && !options.isSaving() ? '1' : '');
    }
    $(options.root).on('contextmenu', onOpen).on('click', '.js-contextmenu', onOpen);

    // 保存に失敗したときに見せたエラーから、画面を動かさない（preventScroll）
    function focusOpener() {
      var button = $(opener).is('button') ? opener : $(opener).find('.js-contextmenu')[0];
      if (button) button.focus({ preventScroll: true });
    }

    // 中身は、ボタンの隣の template にある。本体のメニューの要素に写すので、外を押して閉じる動きは本体のまま
    function openFromButton(button) {
      var menu = $('#context-menu')[0];
      if (!menu || options.isSaving()) return;
      opener = button;
      $(menu).empty().append(document.importNode($(button).siblings('template')[0].content, true)).show();
      var position = Labels.menuPosition(button.getBoundingClientRect(), menu.getBoundingClientRect(),
        { width: document.documentElement.clientWidth, height: window.innerHeight });
      $(menu).css({ left: position.left + window.pageXOffset, top: position.top + window.pageYOffset });
      $(menu).find('.personal-kanban-label-item').first().trigger('focus');
    }
    // 同じ click で、本体の document の処理がメニューを閉じるので、その後に開く
    $(options.root).on('click', '.personal-kanban-label-button', function () {
      window.setTimeout(openFromButton, 0, this);
    });
    $('.personal-kanban-label-button').prop('hidden', false);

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
      if (!changes.any || options.isSaving()) return;
      $('#context-menu').hide();
      options.save({
        issue_ids: JSON.parse($menu.attr('data-issue-ids')),
        field_id: Number($menu.attr('data-field-id')),
        add_value_ids: changes.add,
        remove_value_ids: changes.remove
      }, $menu, byKeyboard ? focusOpener : $.noop);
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

    // 本体の CSS では、サブメニューは :hover でしか開かない。タッチ（とペン）では、タップで開け閉めする。開くのは 1 つだけ
    $(document).on('pointerup', '#context-menu li.personal-kanban-label-menu > a.submenu', function (event) {
      if (event.originalEvent.pointerType === 'mouse') return;
      $(this).parent().toggleClass('personal-kanban-open').siblings().removeClass('personal-kanban-open');
    });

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
      event.stopPropagation(); // Esc でボードの右端のパネルまで閉じない
    });
  }

  window.PersonalKanbanLabelMenu = { enable: enable };
})(jQuery);
