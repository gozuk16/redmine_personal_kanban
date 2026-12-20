'use strict';
// 枠の開閉の状態（設計メモ 4.19）。node --test で実行する（make test-js）。
const test = require('node:test');
const assert = require('node:assert/strict');
const LaneStates = require('../../assets/javascripts/personal_kanban_lane_states.js');

const KEY = 'redmine_personal_kanban.lane_states.1';
const LEGACY = 'redmine_personal_kanban.collapsed_lanes.1';

// localStorage と同じ口を持つ入れ物。throwing にすると、ブラウザの設定で使えないときを真似る
function storage(initial = {}, { throwing = false } = {}) {
  const data = { ...initial };
  const guard = () => { if (throwing) throw new Error('SecurityError'); };
  return {
    data,
    getItem(key) { guard(); return Object.prototype.hasOwnProperty.call(data, key) ? data[key] : null; },
    setItem(key, value) { guard(); data[key] = String(value); },
    removeItem(key) { guard(); delete data[key]; }
  };
}

test('記録がなければ空', () => {
  assert.deepEqual(LaneStates.load(storage(), KEY, LEGACY), {});
});

test('保存した開閉を読む。知らない値と形の壊れた記録は捨てる', () => {
  const store = storage({ [KEY]: JSON.stringify({ '5:aa': 'open', '5:bb': 'closed', '5:cc': 'maybe', '5:dd': 1 }) });
  assert.deepEqual(LaneStates.load(store, KEY, LEGACY), { '5:aa': 'open', '5:bb': 'closed' });
  assert.deepEqual(LaneStates.load(storage({ [KEY]: '{broken' }), KEY, LEGACY), {});
  assert.deepEqual(LaneStates.load(storage({ [KEY]: '["5:aa"]' }), KEY, LEGACY), {});
});

test('古い形式（閉じた枠の一覧）は、一覧にある枠を閉じた、ほかを記録なしとみなし、新しい形式に書き換える', () => {
  const store = storage({ [LEGACY]: JSON.stringify(['5:aa', 'unassigned:bb', 7]) });

  const states = LaneStates.load(store, KEY, LEGACY);

  assert.deepEqual(states, { '5:aa': 'closed', 'unassigned:bb': 'closed' });
  assert.deepEqual(JSON.parse(store.data[KEY]), states);
  assert.equal(store.data[LEGACY], undefined);
});

test('新しい形式を書けなければ、古い形式は消さずに残し、読み替えた状態は使う', () => {
  const store = storage({ [LEGACY]: JSON.stringify(['5:aa']) });
  store.setItem = () => { throw new Error('QuotaExceededError'); };

  assert.deepEqual(LaneStates.load(store, KEY, LEGACY), { '5:aa': 'closed' });
  assert.equal(store.data[LEGACY], JSON.stringify(['5:aa']));
  assert.equal(store.data[KEY], undefined);
});

test('新しい形式があれば、古い形式は読まない', () => {
  const store = storage({ [KEY]: JSON.stringify({ '5:aa': 'open' }), [LEGACY]: JSON.stringify(['5:aa']) });
  assert.deepEqual(LaneStates.load(store, KEY, LEGACY), { '5:aa': 'open' });
});

test('古い形式が壊れていれば記録なし', () => {
  assert.deepEqual(LaneStates.load(storage({ [LEGACY]: 'nope' }), KEY, LEGACY), {});
});

test('localStorage が使えなければ（例外を出す、取り出せず null）記録なしとして動く', () => {
  for (const store of [storage({}, { throwing: true }), null]) {
    assert.deepEqual(LaneStates.load(store, KEY, LEGACY), {});
    assert.deepEqual(LaneStates.remember(store, KEY, {}, '5:aa', true, ['aa']), { '5:aa': 'closed' });
  }
});

test('記録のない枠は、見せる枚数を超える（4 枚以上）ときだけ折りたたむ', () => {
  assert.equal(LaneStates.collapsed({}, '5:aa', 3, 3), false);
  assert.equal(LaneStates.collapsed({}, '5:aa', 4, 3), true);
  assert.equal(LaneStates.collapsed({}, '5:aa', 0, 3), false);
});

test('記録のある枠は、枚数に関係なく記録どおり', () => {
  assert.equal(LaneStates.collapsed({ '5:aa': 'open' }, '5:aa', 10, 3), false);
  assert.equal(LaneStates.collapsed({ '5:aa': 'closed' }, '5:aa', 10, 3), true);
  assert.equal(LaneStates.collapsed({ '5:aa': 'closed' }, '5:aa', 2, 3), true);
});

test('開け閉めを覚える。開いたことも記録する', () => {
  const store = storage();

  let states = LaneStates.remember(store, KEY, {}, '5:aa', true, ['aa', 'bb']);
  states = LaneStates.remember(store, KEY, states, '5:bb', false, ['aa', 'bb']);
  states = LaneStates.remember(store, KEY, states, '5:aa', false, ['aa', 'bb']);

  assert.deepEqual(states, { '5:aa': 'open', '5:bb': 'open' });
  assert.deepEqual(JSON.parse(store.data[KEY]), states);
});

test('このボードにない枠（作り直す前のボードの枠など）の記録は、保存のときに捨てる', () => {
  const store = storage();
  const old = { '5:gone': 'closed', 'unassigned:aa': 'open', '6:aa': 'closed' };

  const states = LaneStates.remember(store, KEY, old, '5:aa', true, ['aa']);

  assert.deepEqual(states, { 'unassigned:aa': 'open', '6:aa': 'closed', '5:aa': 'closed' });
});

test('枠のキーは最初の「:」の後ろ全部として掃除する', () => {
  const states = LaneStates.remember(storage(), KEY, { '5:a:b': 'open', '5:b': 'open' }, '6:a:b', true, ['a:b']);
  assert.deepEqual(states, { '5:a:b': 'open', '6:a:b': 'closed' });
});

test('記録の入れ物を書き換えない', () => {
  const states = Object.freeze({ '5:aa': 'open' });
  assert.doesNotThrow(() => LaneStates.remember(storage(), KEY, states, '5:aa', true, ['aa']));
  assert.deepEqual(states, { '5:aa': 'open' });
});
