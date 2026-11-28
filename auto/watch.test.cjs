const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { reconcile } = require('./watch.cjs');

test('patches the active cache again when the layout switches or the file is replaced', t => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'youku-watch-test-'));
  const first = path.join(root, 'version-1.js');
  const second = path.join(root, 'version-2.js');
  t.after(() => {
    for (const file of [first, second]) fs.rmSync(file, { force: true });
    fs.rmdirSync(root);
  });
  fs.writeFileSync(first, 'old cache');
  fs.writeFileSync(second, 'new cache');
  let active = first;
  const changes = [];
  const tick = reconcile(() => active, file => {
    const source = fs.readFileSync(file, 'utf8');
    if (source.startsWith('patched:')) return '已是所需状态';
    if (source === 'unsupported') throw new Error('无法唯一识别播放器结构。');
    fs.writeFileSync(file, `patched:${source}`);
    changes.push(source);
    return '已应用并校验';
  }, () => {});

  tick();
  assert.equal(fs.readFileSync(first, 'utf8'), 'old cache');
  tick();
  active = second;
  tick();
  tick();
  fs.writeFileSync(second, 'unsupported');
  tick();
  tick();
  assert.equal(fs.readFileSync(second, 'utf8'), 'unsupported');
  fs.writeFileSync(second, 'official cache restored');
  tick();
  tick();
  tick();
  tick();
  assert.deepEqual(changes, ['old cache', 'new cache', 'official cache restored']);
});
