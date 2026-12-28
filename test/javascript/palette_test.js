'use strict';
// ドラッグ中の移動先パレット（設計メモ 4.35）。node --test で実行する（make test-js）。
const test = require('node:test');
const assert = require('node:assert/strict');
const Palette = require('../../assets/javascripts/personal_kanban_palette.js');

const view = { width: 1440, height: 800 };
const size = { width: 460, height: 110 };

test('つかんだ場所の右上に、ポインタから離して出す', () => {
  assert.deepEqual(Palette.position({ x: 100, y: 500 }, size, view), { left: 132, top: 358 });
});

test('右に入らなければ左、上に入らなければ下に出す', () => {
  assert.deepEqual(Palette.position({ x: 1200, y: 500 }, size, view), { left: 708, top: 358 });
  assert.deepEqual(Palette.position({ x: 100, y: 100 }, size, view), { left: 132, top: 132 });
  assert.deepEqual(Palette.position({ x: 1200, y: 100 }, size, view), { left: 708, top: 132 });
});

test('左右のどちらにも入らない狭い画面では、横は画面に収め、上下は離す', () => {
  const narrow = { width: 420, height: 760 };
  const width = Palette.width(4, narrow.width);
  assert.equal(width, 372);
  [10, 210, 410].forEach((x) => {
    assert.deepEqual(Palette.position({ x, y: 400 }, { width, height: 110 }, narrow), { left: 24, top: 258 });
  });
});

test('どこをつかんでも、画面の端の自動スクロールの範囲（20px）に入らず、ポインタに重ならない', () => {
  for (const [w, h] of [[1440, 800], [900, 600], [420, 760]]) {
    for (let columns = 1; columns <= 8; columns += 1) {
      const box = { width: Palette.width(columns, w), height: 110 };
      for (let x = 0; x <= w; x += 20) {
        for (let y = 0; y <= h; y += 20) {
          const { left, top } = Palette.position({ x, y }, box, { width: w, height: h });
          assert.ok(left > 20 && top > 20 && left + box.width < w - 20 && top + box.height < h - 20, `${w}x${h} ${columns} 列 (${x}, ${y})`);
          assert.ok(y < top || y > top + box.height, `重なる: ${w}x${h} ${columns} 列 (${x}, ${y})`);
        }
      }
    }
  }
});

test('幅は列の数で決まり、列が多ければマスを縮める', () => {
  assert.equal(Palette.width(4, 1440), 464);
  assert.equal(Palette.width(8, 1440), 700);
  assert.equal(Palette.width(1, 1440), 180); // 見出しが入る幅
});

test('ポインタの下のマスを返す。すき間と外は -1', () => {
  const cells = [{ left: 0, top: 0, right: 100, bottom: 40 }, { left: 104, top: 0, right: 204, bottom: 40 }];
  assert.equal(Palette.cellAt({ x: 50, y: 20 }, cells), 0);
  assert.equal(Palette.cellAt({ x: 104, y: 40 }, cells), 1);
  assert.equal(Palette.cellAt({ x: 102, y: 20 }, cells), -1);
  assert.equal(Palette.cellAt({ x: 50, y: 41 }, cells), -1);
});

test('座標のないイベント（Esc で取り消したとき）は、どこにも当たらない', () => {
  assert.equal(Palette.cellAt({ x: undefined, y: undefined }, [{ left: 0, top: 0, right: 100, bottom: 40 }]), -1);
});
