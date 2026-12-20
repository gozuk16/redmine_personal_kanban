/*
 * パーソナルカンバン: 枠の開閉の状態（設計メモ 4.19）。DOM に触れない部分だけを置き、node --test で確かめる。
 * 状態は枠（"行のユーザーの ID:枠のキー"。未割り当ての行は "unassigned:枠のキー"）ごとに
 * "open"（開いた）か "closed"（閉じた）で、このブラウザの localStorage にプロジェクトごとに覚える。記録のない枠は、
 * カードが見せる枚数を超えていれば折りたたむ。枠のキーはボードを作るときに振られるので、
 * 作ったとき（作り直したときを含む）は、どの枠も記録なしから始まる。
 * localStorage が使えないとき（ブラウザの設定など）は、覚えないだけで同じように動く。
 */
(function (root, factory) {
  'use strict';
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.PersonalKanbanLaneStates = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  var STATES = { open: true, closed: true };

  function parse(raw) {
    try {
      return JSON.parse(raw);
    } catch (e) {
      return null;
    }
  }

  function isPlainObject(value) {
    return value !== null && typeof value === 'object' && !Array.isArray(value);
  }

  // 知らない値は捨てる
  function clean(value) {
    var states = {};
    Object.keys(value).forEach(function (id) {
      if (STATES[value[id]] === true) states[id] = value[id];
    });
    return states;
  }

  // 書けたら true。書けなければ（容量や設定）覚えないだけ
  function write(storage, key, states) {
    try {
      storage.setItem(key, JSON.stringify(states));
      return true;
    } catch (e) {
      return false;
    }
  }

  // 古い形式（閉じた枠の ID の一覧）は、一覧にある枠を閉じた、ほかを記録なしとみなし、新しい形式に書き換える。
  // 古い形式は、開いたままの枠と一度も触っていない枠を見分けられないため
  function migrate(storage, key, legacyKey) {
    var ids;
    try {
      ids = parse(storage.getItem(legacyKey));
    } catch (e) {
      return {};
    }
    if (!Array.isArray(ids)) return {};

    var states = {};
    ids.forEach(function (id) {
      if (typeof id === 'string') states[id] = 'closed';
    });
    // 新しい形式を書けたときだけ古い形式を消す。書けなければ、次に開いたときにまた読み替える
    if (!write(storage, key, states)) return states;
    try {
      storage.removeItem(legacyKey);
    } catch (e) { /* 消せなくても、新しい形式があれば読まない */ }
    return states;
  }

  // { 枠の ID: "open" | "closed" }。新しい形式がなければ古い形式を読み替える。
  function load(storage, key, legacyKey) {
    var raw;
    try {
      raw = storage.getItem(key);
    } catch (e) {
      return {};
    }
    if (raw === null) return migrate(storage, key, legacyKey);

    var value = parse(raw);
    return isPlainObject(value) ? clean(value) : {};
  }

  // 折りたたんで見せるか。記録があれば記録どおり、なければカードが見せる枚数を超えるときだけ折りたたむ。
  function collapsed(states, id, cardCount, visibleCards) {
    if (states[id] === 'closed') return true;
    if (states[id] === 'open') return false;
    return cardCount > visibleCards;
  }

  // 開け閉めを覚えて、新しい状態を返す（渡した状態は変えない）。
  // laneKeys はこのボードの枠のキー。ほかの枠（作り直す前のボードの枠など）の記録は、ここで捨てる。
  function remember(storage, key, states, id, isCollapsed, laneKeys) {
    var next = {};
    Object.keys(states).forEach(function (other) {
      var laneKey = other.slice(other.indexOf(':') + 1);
      if (other !== id && laneKeys.indexOf(laneKey) >= 0) next[other] = states[other];
    });
    next[id] = isCollapsed ? 'closed' : 'open';
    write(storage, key, next);
    return next;
  }

  return { load: load, collapsed: collapsed, remember: remember };
});
