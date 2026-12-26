'use strict';
// 同じ枠の親子をまとめる規則（設計メモ 4.32）。サーバーの test/unit/families_test.rb と同じ例で確かめる。
const test = require('node:test');
const assert = require('node:assert/strict');
const Families = require('../../assets/javascripts/personal_kanban_families.js');
const CardMove = require('../../assets/javascripts/personal_kanban_card_move.js');

// 1 > 2 > 3 と 1 > 4。5 は別の木。
const ancestors = { 2: [1], 3: [2, 1], 4: [1] };

test('親のすぐ後ろに子孫を続ける。兄弟と、まとまりどうしの順は変えない', () => {
  assert.deepEqual(Families.arrange([3, 5, 4, 1, 2], ancestors), [5, 1, 4, 2, 3]);
});

test('親が枠になければ、いちばん近い祖先の下に入れる。祖先もなければそのまま', () => {
  assert.deepEqual(Families.arrange([1, 5, 3], ancestors), [1, 3, 5]);
  assert.deepEqual(Families.arrange([3, 5], ancestors), [3, 5]);
});

test('段は、枠にいる祖先の数', () => {
  assert.deepEqual(Families.depths([1, 2, 3, 5], ancestors), [0, 1, 2, 0]);
  assert.deepEqual(Families.depths([1, 3], ancestors), [0, 1]);
});

test('親を動かすと同じ枠の子孫も動く', () => {
  assert.deepEqual(Families.withDescendants([5, 1, 4, 2, 3], [1], ancestors), [1, 4, 2, 3]);
  assert.deepEqual(Families.withDescendants([5, 1, 4, 2, 3], [2], ancestors), [2, 3]);
  assert.deepEqual(Families.withDescendants([5, 1, 4, 2, 3], [5, 3], ancestors), [5, 3]);
});

test('親子の情報がなければ、並びも動かすカードも変えない', () => {
  assert.deepEqual(Families.arrange([3, 1, 2], {}), [3, 1, 2]);
  assert.deepEqual(Families.depths([3, 1], {}), [0, 0]);
  assert.deepEqual(Families.withDescendants([3, 1, 2], [1], {}), [1]);
});

// カードのメニューとの組み合わせ。枠は 5, 1, 4, 2, 3
function menu(movedIds, laneIds = [5, 1, 4, 2, 3]) {
  const arrange = (ids) => Families.arrange(ids, ancestors);
  const selection = {
    rowUserIds: ['2'], laneKeys: ['wip'], movable: true, laneIds, arrange,
    movedIds: Families.withDescendants(laneIds, movedIds, ancestors)
  };
  const fields = CardMove.menuFields(selection);
  const move = (action, targetIds) => arrange(CardMove.visibleIds(action, laneIds, selection.movedIds, targetIds));
  return { atTop: fields.at_top, atBottom: fields.at_bottom, move };
}

test('メニュー: 子は兄弟の中で一番上・一番下へ動く', () => {
  assert.deepEqual(menu([2]).move('top'), [5, 1, 2, 3, 4]);
  assert.deepEqual(menu([4]).move('bottom'), [5, 1, 2, 3, 4]);
  assert.deepEqual([menu([4]).atTop, menu([4]).atBottom], ['1', '']);
  assert.deepEqual([menu([2]).atTop, menu([2]).atBottom], ['', '1']);
  assert.deepEqual([menu([3]).atTop, menu([3]).atBottom], ['1', '1']);
});

test('メニュー: 親はまとまりごと動く', () => {
  assert.deepEqual(menu([1]).move('top'), [1, 4, 2, 3, 5]);
  assert.deepEqual([menu([1]).atTop, menu([1]).atBottom], ['', '1']);
  assert.deepEqual(menu([1]).move('lane', [8]), [1, 4, 2, 3, 8]);
});

test('メニュー: 移動先の枠に親がいれば、その子として先頭に入る', () => {
  assert.deepEqual(menu([2], [5, 2, 3]).move('lane', [8, 1, 4]), [8, 1, 2, 3, 4]);
});
