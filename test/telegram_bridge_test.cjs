const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

function loadBridge(webApp) {
  const events = new Map();
  const style = new Map();
  const window = {
    Telegram: webApp ? { WebApp: webApp } : undefined,
    document: {
      documentElement: { style: { setProperty: (key, value) => style.set(key, value) } },
      getElementById: () => ({ addEventListener: (key, callback) => events.set(key, callback) }),
    },
  };
  const script = path.join(__dirname, '../web/telegram_bridge.js');
  if (fs.existsSync(script)) vm.runInNewContext(fs.readFileSync(script, 'utf8'), { window });
  return { window, events, style };
}

function telegramFixture() {
  const signals = [];
  const events = new Map();
  const app = {
    safeAreaInset: { top: 16 },
    contentSafeAreaInset: { top: 4, bottom: 8 },
    ready: () => signals.push('ready'),
    expand: () => signals.push('expand'),
    onEvent: (key, callback) => events.set(key, callback),
    BackButton: {
      show: () => signals.push('show'),
      hide: () => signals.push('hide'),
      onClick: (callback) => events.set('back', callback),
    },
  };
  return { app, signals, events };
}

test('works in a regular browser without Telegram', () => {
  const { window } = loadBridge();
  assert.ok(window.raspisanieTelegram);
  window.raspisanieTelegram.ready(() => assert.fail('Unexpected back event'));
  window.raspisanieTelegram.setBackVisible(true);
});

test('initializes after Flutter and handles a late Telegram SDK', () => {
  const { window, events, style } = loadBridge();
  const telegram = telegramFixture();
  let back = 0;
  assert.ok(window.raspisanieTelegram);
  window.raspisanieTelegram.ready(() => back++);
  window.raspisanieTelegram.setBackVisible(true);
  window.Telegram = { WebApp: telegram.app };
  events.get('load')();
  assert.deepEqual(telegram.signals, ['ready', 'expand', 'show']);
  telegram.events.get('back')();
  assert.equal(back, 1);
  assert.equal(style.get('--telegram-inset-top'), '20px');
  assert.equal(style.get('--telegram-inset-bottom'), '8px');
  telegram.app.safeAreaInset.top = 0;
  telegram.events.get('safeAreaChanged')();
  assert.equal(style.get('--telegram-inset-top'), '4px');
});

test('does not dismiss Telegram loading before the first Flutter frame', () => {
  const telegram = telegramFixture();
  const { window } = loadBridge(telegram.app);
  assert.ok(window.raspisanieTelegram);
  window.raspisanieTelegram.setBackVisible(true);
  assert.deepEqual(telegram.signals, []);
  window.raspisanieTelegram.ready(() => {});
  window.raspisanieTelegram.setBackVisible(false);
  assert.deepEqual(telegram.signals, ['ready', 'expand', 'show', 'hide']);
});

test('downloads a local file without passing its bytes to Telegram', () => {
  const { window } = loadBridge();
  const clicks = [];
  const anchor = {
    click() { clicks.push([this.href, this.download]); },
    remove() {},
  };
  window.document.createElement = () => anchor;
  window.document.body = { appendChild() {} };
  window.Blob = Blob;
  window.URL = {
    createObjectURL(blob) {
      assert.equal(blob.type, 'application/json');
      assert.equal(blob.size, 2);
      return 'blob:local-file';
    },
    revokeObjectURL(url) { assert.equal(url, 'blob:local-file'); },
  };
  window.setTimeout = (callback) => callback();
  window.raspisanieTelegram.downloadFile(new Uint8Array([123, 125]), 'backup.json', 'application/json');
  assert.deepEqual(clicks, [['blob:local-file', 'backup.json']]);
});
