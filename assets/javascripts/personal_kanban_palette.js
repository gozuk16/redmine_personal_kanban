/*
 * パーソナルカンバン: ドラッグ中の移動先パレット（設計メモ 4.35）の、大きさ・位置・落とすマスの計算。
 * DOM に触れない部分だけを置き、node --test で確かめる。座標はすべて画面（viewport）の左上から。
 */
(function (root, factory) {
  'use strict';
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.PersonalKanbanPalette = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  var MARGIN = 24; // 画面の端との間。jQuery UI の sortable は、端から 20px 以内で画面を動かす
  var GAP = 32; // つかんだ場所との間
  var COLUMN_WIDTH = 116;
  var MIN_WIDTH = 180; // 見出しが入る幅
  var MAX_WIDTH = 700;

  function clamp(value, min, max) {
    return Math.max(min, Math.min(value, max));
  }

  function width(columns, viewportWidth) {
    return Math.min(clamp(columns * COLUMN_WIDTH, MIN_WIDTH, MAX_WIDTH), viewportWidth - MARGIN * 2);
  }

  // つかんだ場所の右上。右に入らなければ左、上に入らなければ下。左右のどちらにも入らなければ、横は画面に収める
  function position(pointer, size, viewport) {
    var right = pointer.x + GAP;
    var left = pointer.x - GAP - size.width;
    var above = pointer.y - GAP - size.height;
    var maxLeft = viewport.width - MARGIN - size.width;
    return {
      left: right <= maxLeft ? right : left >= MARGIN ? left : clamp(pointer.x - size.width / 2, MARGIN, maxLeft),
      top: above >= MARGIN ? above : pointer.y + GAP
    };
  }

  // ポインタの下のマスの番号。なければ -1。rects は getBoundingClientRect の形
  function cellAt(pointer, rects) {
    return rects.findIndex(function (rect) {
      return pointer.x >= rect.left && pointer.x <= rect.right && pointer.y >= rect.top && pointer.y <= rect.bottom;
    });
  }

  return { width: width, position: position, cellAt: cellAt };
});
