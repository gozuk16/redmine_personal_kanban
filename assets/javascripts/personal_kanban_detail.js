/*
 * パーソナルカンバン: カードの詳細のパネル（設計メモ 4.27）。DOM に触れない部分だけを置き、node --test で確かめる。
 * 1 枚だけ選ぶと開き、選択がないか複数なら隠す。× と Esc で閉じたら、同じカードをもう一度クリックするか、
 * 別のカードを選ぶまで開かない。
 */
(function (root, factory) {
  'use strict';
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.PersonalKanbanDetail = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  // shownKey: 最後に扱った選択（チケット ID をカンマでつないだもの）。dismissed: × か Esc で閉じたか。
  function initialState() {
    return { shownKey: '', dismissed: false };
  }

  // input: { ids（選んだカードのチケット ID）, onCard（カードの上のクリックか） }
  // 返す action: 'load'（issueId を読み込んで出す）、'hide'（隠す）、'none'（今のまま）
  function next(state, input) {
    var key = input.ids.join(',');
    if (input.ids.length !== 1) return { action: 'hide', state: { shownKey: key, dismissed: false } };
    if (key === state.shownKey && !(state.dismissed && input.onCard)) return { action: 'none', state: state };
    return { action: 'load', issueId: input.ids[0], state: { shownKey: key, dismissed: false } };
  }

  function dismiss(state) {
    return { shownKey: state.shownKey, dismissed: true };
  }

  // 読み込みに失敗したら隠し、次の選択で読み直す
  function failed(state) {
    return { shownKey: '', dismissed: state.dismissed };
  }

  // パネルの上端。本文（#main）の上端に合わせ、スクロールしてヘッダーが隠れたら画面の上端に付ける。
  // fixedTop: 画面の上に固定されたヘッダーの下端（本体の狭い画面の表示）。固定されていなければ 0
  function panelTop(mainTop, scrollY, fixedTop) {
    return Math.max(fixedTop || 0, mainTop - scrollY);
  }

  // event: { key, targetTag（大文字のタグ名）, editable（contenteditable か） }。入力欄の中の Esc は入力欄に任せる
  function closesOnKey(event) {
    if (event.key !== 'Escape' && event.key !== 'Esc') return false;
    if (event.editable) return false;
    return ['INPUT', 'SELECT', 'TEXTAREA'].indexOf(event.targetTag) < 0;
  }

  return { initialState: initialState, next: next, dismiss: dismiss, failed: failed, panelTop: panelTop,
           closesOnKey: closesOnKey };
});
