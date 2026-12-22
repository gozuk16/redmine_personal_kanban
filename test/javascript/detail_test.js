'use strict';
// カードの詳細のパネルの開け閉め（設計メモ 4.27）。node --test で実行する（make test-js）。
const test = require('node:test');
const assert = require('node:assert/strict');
const Detail = require('../../assets/javascripts/personal_kanban_detail.js');

const CLOSED = Detail.initialState();

test('1 枚だけ選ぶと、そのチケットを読み込む', () => {
  assert.deepEqual(Detail.next(CLOSED, { ids: ['3'], onCard: true }),
    { action: 'load', issueId: '3', state: { shownKey: '3', dismissed: false } });
});

test('選択がないか、複数を選んでいるときは隠す', () => {
  const shown = { shownKey: '3', dismissed: false };
  assert.deepEqual(Detail.next(shown, { ids: [], onCard: false }),
    { action: 'hide', state: { shownKey: '', dismissed: false } });
  assert.deepEqual(Detail.next(shown, { ids: ['3', '5'], onCard: true }),
    { action: 'hide', state: { shownKey: '3,5', dismissed: false } });
});

test('選択が変わらなければ、何もしない（読み直さない）', () => {
  const shown = { shownKey: '3', dismissed: false };
  assert.deepEqual(Detail.next(shown, { ids: ['3'], onCard: false }), { action: 'none', state: shown });
  assert.deepEqual(Detail.next(shown, { ids: ['3'], onCard: true }), { action: 'none', state: shown });
});

test('閉じた後は、カードの外のクリックでは開かない。同じカードをもう一度クリックすれば開く', () => {
  const dismissed = Detail.dismiss({ shownKey: '3', dismissed: false });
  assert.deepEqual(dismissed, { shownKey: '3', dismissed: true });
  assert.deepEqual(Detail.next(dismissed, { ids: ['3'], onCard: false }), { action: 'none', state: dismissed });
  assert.deepEqual(Detail.next(dismissed, { ids: ['3'], onCard: true }),
    { action: 'load', issueId: '3', state: { shownKey: '3', dismissed: false } });
});

test('閉じた後でも、別のカードを選べば開く', () => {
  const dismissed = { shownKey: '3', dismissed: true };
  assert.deepEqual(Detail.next(dismissed, { ids: ['5'], onCard: false }),
    { action: 'load', issueId: '5', state: { shownKey: '5', dismissed: false } });
});

test('読み込みに失敗したら、次の選択で読み直せるように覚えた選択を消す', () => {
  assert.deepEqual(Detail.failed({ shownKey: '3', dismissed: false }), { shownKey: '', dismissed: false });
});

test('パネルの上端は、本文の上端（ヘッダーの下）に合わせ、スクロールしたら画面の上端に付ける', () => {
  assert.equal(Detail.panelTop(120, 0), 120);
  assert.equal(Detail.panelTop(120, 50), 70);
  assert.equal(Detail.panelTop(120, 500), 0);
});

test('狭い画面で本体のヘッダーが画面の上に固定されているときは、ヘッダーの下より上に出さない', () => {
  assert.equal(Detail.panelTop(64, 0, 64), 64);
  assert.equal(Detail.panelTop(64, 300, 64), 64);
  assert.equal(Detail.panelTop(120, 0, 64), 120);
});

test('Esc で閉じるのは、入力欄の外で押したときだけ', () => {
  assert.equal(Detail.closesOnKey({ key: 'Escape', targetTag: 'DIV' }), true);
  assert.equal(Detail.closesOnKey({ key: 'Esc', targetTag: 'BODY' }), true);
  assert.equal(Detail.closesOnKey({ key: 'Escape', targetTag: 'INPUT' }), false);
  assert.equal(Detail.closesOnKey({ key: 'Escape', targetTag: 'SELECT' }), false);
  assert.equal(Detail.closesOnKey({ key: 'Escape', targetTag: 'TEXTAREA' }), false);
  assert.equal(Detail.closesOnKey({ key: 'Escape', targetTag: 'DIV', editable: true }), false);
  assert.equal(Detail.closesOnKey({ key: 'Enter', targetTag: 'DIV' }), false);
});
