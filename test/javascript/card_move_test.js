'use strict';
// カードのメニュー（設計メモ 4.26）。node --test で実行する（make test-js）。
const test = require('node:test');
const assert = require('node:assert/strict');
const CardMove = require('../../assets/javascripts/personal_kanban_card_move.js');

// 選んだカード（DOM から集めたもの）。既定は、並べ替えられる行 2 の枠 wip の 1 枚（#3）。
function selection(overrides = {}) {
  return { rowUserIds: ['2'], laneKeys: ['wip'], movable: true, laneIds: [1, 3, 7], movedIds: [3], ...overrides };
}

test('同じ行・同じ枠のカードなら、行・枠と、一番上・一番下にあるかを返す', () => {
  assert.deepEqual(CardMove.menuFields(selection()),
    { row_user_id: '2', lane_key: 'wip', at_top: '', at_bottom: '' });
  assert.deepEqual(CardMove.menuFields(selection({ movedIds: [1] })),
    { row_user_id: '2', lane_key: 'wip', at_top: '1', at_bottom: '' });
  assert.deepEqual(CardMove.menuFields(selection({ movedIds: [7] })),
    { row_user_id: '2', lane_key: 'wip', at_top: '', at_bottom: '1' });
  assert.deepEqual(CardMove.menuFields(selection({ laneIds: [3], movedIds: [3] })),
    { row_user_id: '2', lane_key: 'wip', at_top: '1', at_bottom: '1' });
});

test('複数のカードは、枠の先頭（末尾）から続けて並んでいるときだけ一番上（一番下）とみなす', () => {
  const laneIds = [1, 3, 7, 9];
  assert.equal(CardMove.menuFields(selection({ laneIds, movedIds: [3, 1] })).at_top, '1');
  assert.equal(CardMove.menuFields(selection({ laneIds, movedIds: [1, 7] })).at_top, '');
  assert.equal(CardMove.menuFields(selection({ laneIds, movedIds: [9, 7] })).at_bottom, '1');
  assert.equal(CardMove.menuFields(selection({ laneIds, movedIds: [3, 9] })).at_bottom, '');
});

test('行や枠をまたいだ選択、並べ替えられない行、選択なしでは null（項目を出さない）', () => {
  assert.equal(CardMove.menuFields(selection({ rowUserIds: ['2', '3'] })), null);
  assert.equal(CardMove.menuFields(selection({ laneKeys: ['wip', 'next'] })), null);
  assert.equal(CardMove.menuFields(selection({ movable: false })), null);
  assert.equal(CardMove.menuFields(selection({ rowUserIds: [], laneKeys: [], movedIds: [] })), null);
});

test('一番上へ: 選んだカードを、枠の中の並びのまま先頭に置く', () => {
  assert.deepEqual(CardMove.visibleIds('top', [1, 3, 7, 9], [9, 3]), [3, 9, 1, 7]);
});

test('一番下へ: 選んだカードを、枠の中の並びのまま末尾に置く', () => {
  assert.deepEqual(CardMove.visibleIds('bottom', [1, 3, 7, 9], [7, 1]), [3, 9, 1, 7]);
});

test('枠へ移動: 選んだカードを、移動先の枠の先頭に置く', () => {
  assert.deepEqual(CardMove.visibleIds('lane', [1, 3, 7], [7, 3], [20, 21]), [3, 7, 20, 21]);
  assert.deepEqual(CardMove.visibleIds('lane', [1, 3, 7], [3], []), [3]);
});

test('知らない操作は例外', () => {
  assert.throws(() => CardMove.visibleIds('up', [1], [1]));
});
