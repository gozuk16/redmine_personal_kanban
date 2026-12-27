'use strict';
// 複数枚のドラッグ（設計メモ 4.33）。node --test で実行する（make test-js）。
const test = require('node:test');
const assert = require('node:assert/strict');
const CardMove = require('../../assets/javascripts/personal_kanban_card_move.js');
const Families = require('../../assets/javascripts/personal_kanban_families.js');

// 選んだカード（画面の並びの順）。行 2 に #3・#7・#9、行 5 に #3（同じチケット）と #20
const selected = [
  { row: '2', id: 3 }, { row: '2', id: 7 }, { row: '2', id: 9 }, { row: '5', id: 3 }, { row: '5', id: 20 }
];

test('選んだカードをつかむと、同じ行の選んだカードを画面の並びの順で動かす。別の行のカードは数だけ数える', () => {
  assert.deepEqual(CardMove.dragged({ row: '2', id: 7 }, selected), { ids: [3, 7, 9], selected: 5 });
  assert.deepEqual(CardMove.dragged({ row: '5', id: 20 }, selected), { ids: [3, 20], selected: 5 });
});

test('選んでいないカードをつかむと、その 1 枚だけを動かす', () => {
  assert.deepEqual(CardMove.dragged({ row: '2', id: 8 }, selected), { ids: [8], selected: 1 });
  assert.deepEqual(CardMove.dragged({ row: '2', id: 20 }, selected), { ids: [20], selected: 1 }); // 選んだのは行 5 の #20
  assert.deepEqual(CardMove.dragged({ row: '2', id: 8 }, []), { ids: [8], selected: 1 });
});

test('1 枚だけ選んだカードをつかむと、その 1 枚を動かす', () => {
  assert.deepEqual(CardMove.dragged({ row: '2', id: 3 }, [{ row: '2', id: 3 }]), { ids: [3], selected: 1 });
});

test('落とした位置に、選んだカードを続けて入れる（枠の先頭・途中・末尾・空の枠）', () => {
  assert.deepEqual(CardMove.droppedIds([7, 1, 2], 7, [3, 7, 9]), [3, 7, 9, 1, 2]);
  assert.deepEqual(CardMove.droppedIds([1, 7, 2], 7, [3, 7, 9]), [1, 3, 7, 9, 2]);
  assert.deepEqual(CardMove.droppedIds([1, 2, 7], 7, [3, 7, 9]), [1, 2, 3, 7, 9]);
  assert.deepEqual(CardMove.droppedIds([7], 7, [3, 7, 9]), [3, 7, 9]);
});

test('落とした枠にもともとある選んだカードも、落とした位置に集める', () => {
  assert.deepEqual(CardMove.droppedIds([3, 1, 7, 2, 9], 7, [3, 7, 9]), [1, 3, 7, 9, 2]);
  assert.deepEqual(CardMove.droppedIds([3, 7, 9, 1], 7, [3, 7, 9]), [3, 7, 9, 1]);
});

test('1 枚なら、落とした並びのまま', () => {
  assert.deepEqual(CardMove.droppedIds([1, 7, 2], 7, [7]), [1, 7, 2]);
});

test('どこに落としても、選んだカードは続き、ほかのカードの順は変わらない', () => {
  const lane = [1, 2, 3, 4, 5]; // 4・5 は折りたたんで隠れたカードとみなしてもよい（並びには入っている）
  for (let mask = 1; mask < 32; mask += 1) {
    const inLane = lane.filter((id, index) => mask & (1 << index));
    for (const moved of [inLane, [...inLane, 8, 9]]) {
      for (const grabbed of moved) {
        const others = lane.filter((id) => id !== grabbed);
        for (let at = 0; at <= others.length; at += 1) {
          const ids = CardMove.droppedIds([...others.slice(0, at), grabbed, ...others.slice(at)], grabbed, moved);
          const first = ids.indexOf(moved[0]);
          assert.deepEqual(ids.slice(first, first + moved.length), moved);
          assert.deepEqual(ids.filter((id) => !moved.includes(id)), lane.filter((id) => !moved.includes(id)));
        }
      }
    }
  }
});

test('元の位置: 選んでいないカードとの前後が変わらなければ、元の位置とみなす', () => {
  assert.equal(CardMove.samePlace([1, 3, 2, 7], [1, 3, 2, 7], 3, [3, 7]), true);
  assert.equal(CardMove.samePlace([1, 3, 7, 2], [1, 7, 3, 2], 3, [3, 7]), true); // 選んだカードを越えただけ
  assert.equal(CardMove.samePlace([1, 3, 2, 7], [1, 2, 3, 7], 3, [3, 7]), false);
  assert.equal(CardMove.samePlace([1, 3, 2, 7], [3, 1, 2, 7], 3, [3, 7]), false);
});

test('元の位置: 別の枠へ落としたら、元の位置ではない', () => {
  assert.equal(CardMove.samePlace([1, 2], [3], 3, [3, 7]), false);
  assert.equal(CardMove.samePlace([], [3], 3, [3, 7]), false);
});

// 1 > 2 > 3 と 1 > 4。5・8・9 は別の木
const ancestors = { 2: [1], 3: [2, 1], 4: [1] };
const drop = (laneIds, grabbed, moved) => Families.arrange(CardMove.droppedIds(laneIds, grabbed, moved), ancestors);

test('親子をまとめるボード: 落とした枠に親がいれば、子は親の下に入り、ほかのカードは落とした位置に残る', () => {
  assert.deepEqual(drop([1, 5, 8, 9], 8, [2, 8]), [1, 2, 5, 8, 9]);
});

test('親子をまとめるボード: 親と子を別々の枠から集めると、親の下にまとまる', () => {
  assert.deepEqual(drop([5, 2, 8], 2, [2, 1]), [5, 1, 2, 8]);
});

test('親子をまとめるボード: 選んでいない子孫は動かず、枠に残っていれば親の下に付いてくる', () => {
  assert.deepEqual(drop([4, 5, 8, 1], 1, [1, 9]), [5, 8, 1, 4, 9]); // 同じ枠の中で 1 を一番下へ
  assert.deepEqual(drop([8, 1], 1, [1, 9]), [8, 1, 9]); // 別の枠へ。4 は元の枠に残る
});
