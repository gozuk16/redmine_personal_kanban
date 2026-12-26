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

// サーバーが返す画面の順（保存した順をまとめたもの）と同じにする
test('保存した順からまとめ直す: 親が出ていった枠の子は、自分の保存した位置に戻る', () => {
  // 保存 P(1), X(11), Y(12), C(4)。画面は 1, 4, 11, 12
  const orders = { 1: 0, 11: 1, 12: 2, 4: 3 };
  assert.deepEqual(Families.displayOrder([1, 4, 11, 12], orders, ancestors), [1, 4, 11, 12]);
  assert.deepEqual(Families.displayOrder([4, 11, 12], orders, ancestors), [11, 12, 4]);
});

test('保存した順からまとめ直す: 間の親が抜けると、子は上の祖先の下で保存した位置に入る', () => {
  // 保存 1, 2, 4, 3。画面は 1, 2, 3, 4
  const orders = { 1: 0, 2: 1, 4: 2, 3: 3 };
  assert.deepEqual(Families.displayOrder([1, 2, 3, 4], orders, ancestors), [1, 2, 3, 4]);
  assert.deepEqual(Families.displayOrder([1, 3, 4], orders, ancestors), [1, 4, 3]);
});

test('親子の情報がなければ、並びを変えない', () => {
  assert.deepEqual(Families.arrange([3, 1, 2], {}), [3, 1, 2]);
  assert.deepEqual(Families.depths([3, 1], {}), [0, 0]);
});

// カードのメニューとの組み合わせ。動くのは選んだカードだけ。枠は 5, 1, 4, 2, 3
function menu(movedIds, laneIds = [5, 1, 4, 2, 3]) {
  const arrange = (ids) => Families.arrange(ids, ancestors);
  const fields = CardMove.menuFields({
    rowUserIds: ['2'], laneKeys: ['wip'], movable: true, laneIds, arrange, movedIds
  });
  const move = (action, targetIds) => arrange(CardMove.visibleIds(action, laneIds, movedIds, targetIds));
  return { ends: [fields.at_top, fields.at_bottom], move };
}

test('メニュー: 子は兄弟の中で一番上・一番下へ動く', () => {
  assert.deepEqual(menu([2]).move('top'), [5, 1, 2, 3, 4]);
  assert.deepEqual(menu([4]).move('bottom'), [5, 1, 2, 3, 4]);
  assert.deepEqual(menu([4]).ends, ['1', '']);
  assert.deepEqual(menu([2]).ends, ['', '1']);
  assert.deepEqual(menu([3]).ends, ['1', '1']);
});

test('メニュー: 親を同じ枠の中で動かすと、まとめの表示で子が付いてくる', () => {
  assert.deepEqual(menu([1]).move('top'), [1, 4, 2, 3, 5]);
  assert.deepEqual(menu([1]).ends, ['', '1']);
});

test('メニュー: 別の枠へ動くのは選んだカードだけ', () => {
  assert.deepEqual(menu([1]).move('lane', [8]), [1, 8]);
  assert.deepEqual(menu([1, 2]).move('lane', [8]), [1, 2, 8]);
});

test('メニュー: 移動先の枠に親や子がいれば、そこでまとまる', () => {
  assert.deepEqual(menu([2], [5, 2, 3]).move('lane', [8, 1, 4]), [8, 1, 2, 4]);
  assert.deepEqual(menu([1], [5, 1]).move('lane', [8, 4, 9, 3]), [1, 4, 3, 8, 9]);
});

test('メニュー: 親と子を選んだときの一番上・一番下は、選んだカードだけを動かして並びが変わるかで決める', () => {
  assert.deepEqual(menu([1, 4]).ends, ['', '']); // 1 は 5 の上へ、4 は兄弟の一番下へ動ける
  assert.deepEqual(menu([1, 4], [1, 4, 2, 3, 5]).ends, ['1', '']);
  assert.deepEqual(menu([1, 2], [1, 4, 2, 3, 5]).ends, ['', '']); // 2 は兄弟の一番上へ動ける
  assert.deepEqual(menu([1, 2], [5, 1, 4, 2, 3]).ends, ['', '1']);
});
