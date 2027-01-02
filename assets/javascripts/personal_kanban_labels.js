/*
 * パーソナルカンバン: カードのメニューの「ラベル」（設計メモ 4.34）。DOM に触れない部分だけを置き、node --test で確かめる。
 * 値の状態は aria-checked の値で表す: 'true'（全部に付いている）、'mixed'（一部だけ）、'false'（付いていない）。
 */
(function (root, factory) {
  'use strict';
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.PersonalKanbanLabels = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  // カードの class のうち、チケットの状態で決まるもの（PersonalKanbanHelper#personal_kanban_card_state_classes）
  var STATE_CLASS = /^(status-\d+|priority-\d+|closed|personal-kanban-updated-(today|yesterday))$/;

  // 押した後の状態。一部だけの値は「全部に付ける → 全部から外す → 元のまま」の順。無効にした値は、外すか元のまま。
  function next(initial, state, inactive) {
    var states = initial === 'mixed' ? ['mixed', 'true', 'false'] : [initial, initial === 'true' ? 'false' : 'true'];
    if (inactive) states = [initial, 'false'];
    return states[(states.indexOf(state) + 1) % states.length];
  }

  // items: [{ id, initial, state }]。元と違う値だけを送る
  function changes(items) {
    function changedTo(state) {
      return items.filter(function (item) { return item.state === state && item.initial !== state; })
        .map(function (item) { return item.id; });
    }
    var add = changedTo('true');
    var remove = changedTo('false');
    return { add: add, remove: remove, any: add.length + remove.length > 0 };
  }

  // 差し替えた後のカードの class。選択・字下げ・折りたたみ・親子の強調など、画面の側で付けたものは残す
  function cardClasses(current, stateClasses) {
    return current.filter(function (name) { return !STATE_CLASS.test(name); }).concat(stateClasses);
  }

  // ボタンから開くメニューの左上の位置。ボタンの下に出し、入らなければ上に、上にも入らなければ画面の下端に合わせる。
  // どれも画面（ビューポート）の座標
  function menuPosition(button, menu, view) {
    var top = button.bottom;
    if (top + menu.height > view.height) {
      top = button.top >= menu.height ? button.top - menu.height : Math.max(0, view.height - menu.height);
    }
    return { left: Math.max(0, Math.min(button.left, view.width - menu.width)), top: top };
  }

  return { next: next, changes: changes, cardClasses: cardClasses, menuPosition: menuPosition };
});
