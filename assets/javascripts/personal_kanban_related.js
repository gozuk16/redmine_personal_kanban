/*
 * パーソナルカンバン: 選んだカードの親子と関連するチケット（設計メモ 4.31）。DOM に触れない部分だけを置き、
 * node --test で確かめる。パネルの「親子・関連」の一覧と、ボードのカードを突き合わせる。
 */
(function (root, factory) {
  'use strict';
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.PersonalKanbanRelated = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  // items: パネルの一覧 [{ issueId, related（'family' か 'relation'） }]
  // cardIds: ボードのカードのチケット ID（DOM の順。同じチケットが複数の行に出ることがある）
  // 返す値: カードごとの強調（'family'・'relation'・null）。両方に当たれば親子を優先する
  function highlights(items, cardIds) {
    var related = {};
    items.forEach(function (item) {
      if (related[item.issueId] !== 'family') related[item.issueId] = item.related;
    });
    return cardIds.map(function (id) { return related[id] || null; });
  }

  // チケットのカードの、cardIds の中での添字。ボードになければ空
  function cardIndexes(issueId, cardIds) {
    return cardIds.reduce(function (found, id, index) {
      return id === issueId ? found.concat(index) : found;
    }, []);
  }

  // カードの幅の半分より多くが、画面の右端のパネルに隠れるか。cardRect・panelRect は left と right を持つ
  function covered(cardRect, panelRect) {
    return panelRect.left < (cardRect.left + cardRect.right) / 2;
  }

  return { highlights: highlights, cardIndexes: cardIndexes, covered: covered };
});
