/*
 * パーソナルカンバン: 同じ枠の親子をまとめて並べる規則（設計メモ 4.32）。DOM に触れない部分だけを置き、node --test で
 * 確かめる。サーバーの RedminePersonalKanban::Families と同じ規則にする。
 * 親は「同じ枠に出ているカードの中で、いちばん近い祖先」。ancestors は { カードの ID: [祖先の ID（近い順）] } で、
 * 親子をまとめないボードでは空になり、どのカードにも親がないものとして動く。
 */
(function (root, factory) {
  'use strict';
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.PersonalKanbanFamilies = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  // ids の中にいる祖先（近い順）
  function ancestorsIn(id, members, ancestors) {
    return (ancestors[id] || []).filter(function (ancestor) { return members.has(ancestor); });
  }

  // 親のすぐ後ろに子孫を続けた並び。兄弟と、まとまりどうしの順は ids のまま。
  function arrange(ids, ancestors) {
    var members = new Set(ids);
    var children = new Map();
    ids.forEach(function (id) {
      var parent = ancestorsIn(id, members, ancestors)[0];
      if (!children.has(parent)) children.set(parent, []);
      children.get(parent).push(id);
    });
    var arranged = [];
    (function walk(parent) {
      (children.get(parent) || []).forEach(function (id) {
        arranged.push(id);
        walk(id);
      });
    })(undefined);
    return arranged;
  }

  // ids の順の、枠の中での段。まとまりの先頭は 0。
  function depths(ids, ancestors) {
    var members = new Set(ids);
    return ids.map(function (id) { return ancestorsIn(id, members, ancestors).length; });
  }

  // movedIds と、同じ枠（laneIds）にあるその子孫。枠の中の並びのまま返す。
  function withDescendants(laneIds, movedIds, ancestors) {
    var moved = new Set(movedIds);
    return laneIds.filter(function (id) {
      return moved.has(id) || ancestorsIn(id, moved, ancestors).length > 0;
    });
  }

  return { arrange: arrange, depths: depths, withDescendants: withDescendants };
});
