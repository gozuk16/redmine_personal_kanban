'use strict';

const test = require('node:test');
const assert = require('node:assert');
const Labels = require('../../assets/javascripts/personal_kanban_labels.js');

function cycle(initial, inactive, times) {
  const states = [initial];
  for (let i = 0; i < times; i += 1) states.push(Labels.next(initial, states[states.length - 1], inactive));
  return states;
}

test('付いていない値と、全部に付いている値は、押すたびに入れ替わる', () => {
  assert.deepStrictEqual(cycle('false', false, 2), ['false', 'true', 'false']);
  assert.deepStrictEqual(cycle('true', false, 2), ['true', 'false', 'true']);
});

test('一部だけに付いている値は、全部に付ける → 全部から外す → 元のまま、の順に変わる', () => {
  assert.deepStrictEqual(cycle('mixed', false, 3), ['mixed', 'true', 'false', 'mixed']);
});

test('無効にした値は、外すだけにする', () => {
  assert.deepStrictEqual(cycle('true', true, 2), ['true', 'false', 'true']);
  assert.deepStrictEqual(cycle('mixed', true, 2), ['mixed', 'false', 'mixed']);
});

test('元と違う値だけを、付ける値と外す値に分ける', () => {
  assert.deepStrictEqual(Labels.changes([
    { id: 1, initial: 'false', state: 'true' },
    { id: 2, initial: 'mixed', state: 'true' },
    { id: 3, initial: 'mixed', state: 'false' },
    { id: 4, initial: 'true', state: 'false' },
    { id: 5, initial: 'mixed', state: 'mixed' },
    { id: 6, initial: 'true', state: 'true' },
    { id: 7, initial: 'false', state: 'false' }
  ]), { add: [1, 2], remove: [3, 4], any: true });
  assert.strictEqual(Labels.changes([{ id: 1, initial: 'mixed', state: 'mixed' }]).any, false);
});

test('ボタンのメニューは、ボタンの下に出し、入らなければ上か画面の端に寄せる', () => {
  const menu = { width: 200, height: 300 };
  const at = (left, top, view) => Labels.menuPosition({ left: left, top: top, bottom: top + 20 }, menu, view);
  const view = { width: 1000, height: 800 };
  assert.deepStrictEqual(at(100, 200, view), { left: 100, top: 220 });
  assert.deepStrictEqual(at(900, 200, view), { left: 800, top: 220 });
  assert.deepStrictEqual(at(100, 700, view), { left: 100, top: 400 });
  assert.deepStrictEqual(at(100, 200, { width: 1000, height: 400 }), { left: 100, top: 100 });
  assert.deepStrictEqual(at(100, 200, { width: 150, height: 250 }), { left: 0, top: 0 });
});

test('差し替えるときは、サーバーが決める class だけを入れ替え、選択・字下げ・折りたたみの class は残す', () => {
  const current = ['personal-kanban-card', 'hascontextmenu', 'status-1', 'priority-4', 'closed', 'personal-kanban-updated-yesterday',
                   'personal-kanban-nested', 'context-menu-selection', 'personal-kanban-card-stacked', 'personal-kanban-related-family'];
  assert.deepStrictEqual(Labels.cardClasses(current, ['status-2', 'priority-4', 'personal-kanban-updated-today']),
    ['personal-kanban-card', 'hascontextmenu', 'personal-kanban-nested', 'context-menu-selection',
     'personal-kanban-card-stacked', 'personal-kanban-related-family', 'status-2', 'priority-4', 'personal-kanban-updated-today']);
});
