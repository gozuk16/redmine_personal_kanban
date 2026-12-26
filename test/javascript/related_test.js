'use strict';
// 選んだカードの親子と関連するチケット（設計メモ 4.31）。node --test で実行する（make test-js）。
const test = require('node:test');
const assert = require('node:assert/strict');
const Related = require('../../assets/javascripts/personal_kanban_related.js');

const family = (issueId) => ({ issueId, related: 'family' });
const relation = (issueId) => ({ issueId, related: 'relation' });

test('親子と関連のカードを区別して強調し、ほかのカード（選んだカードを含む）は強調しない', () => {
  assert.deepEqual(Related.highlights([family('10'), family('13'), relation('40')], ['11', '10', '40', '99', '13']),
    [null, 'family', 'relation', null, 'family']);
});

test('複数の行に出ているチケットは、どのカードも強調する', () => {
  assert.deepEqual(Related.highlights([family('10')], ['10', '11', '10']), ['family', null, 'family']);
});

test('親子でもあり関連でもあるチケットは、並びによらず親子として強調する', () => {
  assert.deepEqual(Related.highlights([family('10'), relation('10')], ['10']), ['family']);
  assert.deepEqual(Related.highlights([relation('10'), family('10')], ['10']), ['family']);
});

test('一覧が空なら（選択を外したとき）、どのカードも強調しない', () => {
  assert.deepEqual(Related.highlights([], ['10', '11']), [null, null]);
});

test('カードの場所は、出ているカードの数だけある。ボードになければ空', () => {
  assert.deepEqual(Related.cardIndexes('10', ['10', '11', '10']), [0, 2]);
  assert.deepEqual(Related.cardIndexes('12', ['10', '11', '10']), []);
});

test('カードの半分より多くがパネルに隠れるときだけ、覆われているとみなす', () => {
  const card = { left: 800, right: 1000 };
  assert.equal(Related.covered(card, { left: 1040 }), false);
  assert.equal(Related.covered(card, { left: 950 }), false);
  assert.equal(Related.covered(card, { left: 850 }), true);
  assert.equal(Related.covered(card, { left: 0 }), true); // 狭い画面ではパネルが全幅
});
