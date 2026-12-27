/*
 * パーソナルカンバン: カードのメニュー（一番上へ・一番下へ・枠へ移動。設計メモ 4.26）と、複数枚のドラッグ（4.33）。
 * DOM に触れない部分だけを置き、node --test で確かめる。
 * メニューは、選んだカードが同じ行・同じ枠にあるときだけ項目を出し、今の並びを保ったまま、まとめて動かす。
 * ドラッグは、つかんだカードと同じ行の選んだカードを、枠が別々でも、落とした位置に集める。
 * カードは、行の中で枠の DOM の順（折りたたんで隠したカードを含む）に並んだ ID で扱う。
 */
(function (root, factory) {
  'use strict';
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.PersonalKanbanCardMove = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  function unique(values) {
    return values.filter(function (value, index) { return values.indexOf(value) === index; });
  }

  // action（'top' か 'bottom'）で動かしても並びが変わらないか
  function unchanged(action, selection) {
    var ids = visibleIds(action, selection.laneIds, selection.movedIds);
    if (selection.arrange) ids = selection.arrange(ids);
    return ids.every(function (id, index) { return id === selection.laneIds[index]; });
  }

  // 本体のコンテキストメニューの要求に添える値（personal_kanban[...]）。項目を出さないときは null。
  // selection: { rowUserIds, laneKeys（選んだカードごと）, movable（行を並べ替えられるか）,
  //              laneIds（その枠のカードの ID の並び）, movedIds（動かすカードの ID）,
  //              arrange（並びを親子でまとめ直す関数。設計メモ 4.32。省くとまとめない） }
  function menuFields(selection) {
    var rows = unique(selection.rowUserIds);
    var lanes = unique(selection.laneKeys);
    if (!selection.movable || rows.length !== 1 || lanes.length !== 1 || !selection.movedIds.length) return null;
    return {
      row_user_id: rows[0],
      lane_key: lanes[0],
      at_top: unchanged('top', selection) ? '1' : '',
      at_bottom: unchanged('bottom', selection) ? '1' : ''
    };
  }

  // 並べ替え API に送る visible_issue_ids（移動先の枠の、移動後の並び）。選んだカードは枠の中の並びのまま続けて置く。
  // action: 'top' | 'bottom' | 'lane'。'lane' は移動先の枠（targetIds）の先頭に入れる。
  function visibleIds(action, laneIds, movedIds, targetIds) {
    var moved = laneIds.filter(function (id) { return movedIds.indexOf(id) >= 0; });
    var rest = laneIds.filter(function (id) { return movedIds.indexOf(id) < 0; });
    if (action === 'top') return moved.concat(rest);
    if (action === 'bottom') return rest.concat(moved);
    if (action === 'lane') return moved.concat(targetIds);
    throw new Error('unknown action: ' + action);
  }

  // ドラッグで動かすカード。grabbed（つかんだカード）と selected（選んだカード。画面の並びの順）は { row, id }。
  // 同じチケットが複数の行に出るので、行と ID の組で見分ける。
  // 戻り値の ids は動かすカードの ID（画面の並びの順）、selected は選んだ枚数（別の行のカードを含む）。
  function dragged(grabbed, selected) {
    var inRow = selected.filter(function (card) { return card.row === grabbed.row; });
    var ids = inRow.map(function (card) { return card.id; });
    if (ids.indexOf(grabbed.id) < 0) return { ids: [grabbed.id], selected: 1 };
    return { ids: ids, selected: selected.length };
  }

  // 落とした枠の新しい並び。laneIds は、つかんだカードだけを落とした並び。その位置に movedIds を続けて入れる
  function droppedIds(laneIds, grabbedId, movedIds) {
    var ids = [];
    laneIds.forEach(function (id) {
      if (id === grabbedId) ids = ids.concat(movedIds);
      else if (movedIds.indexOf(id) < 0) ids.push(id);
    });
    return ids;
  }

  // つかんだカードを元の位置で離したか。動かさないカードとの前後で決める。
  // laneIdsBefore は、離した枠の、つかむ前の並び（別の枠から来たなら、つかんだカードは入っていない）
  function samePlace(laneIdsBefore, laneIdsAfter, grabbedId, movedIds) {
    function restBefore(laneIds) {
      return laneIds.slice(0, laneIds.indexOf(grabbedId)).filter(function (id) { return movedIds.indexOf(id) < 0; }).length;
    }
    return laneIdsBefore.indexOf(grabbedId) >= 0 && restBefore(laneIdsBefore) === restBefore(laneIdsAfter);
  }

  return { menuFields: menuFields, visibleIds: visibleIds, dragged: dragged, droppedIds: droppedIds, samePlace: samePlace };
});
