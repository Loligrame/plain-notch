'use strict';
// Installs and removes the hooks in a throw-away home folder.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const CLI = path.join(__dirname, '..', 'bin', 'plain-notch.js');

function home(settings) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'plain-notch-'));
  fs.mkdirSync(path.join(dir, '.claude'));
  const file = path.join(dir, '.claude', 'settings.json');
  if (settings !== undefined) fs.writeFileSync(file, typeof settings === 'string' ? settings : JSON.stringify(settings));
  const run = (...args) =>
    spawnSync(process.execPath, [CLI, ...args], { encoding: 'utf8', env: { PATH: process.env.PATH, HOME: dir } });
  return { dir, file, run, read: () => JSON.parse(fs.readFileSync(file, 'utf8')) };
}

const yours = {
  model: 'opus',
  statusLine: { type: 'command', command: 'echo "it\'s $HOME"', padding: 0 },
  hooks: {
    Stop: [
      { hooks: [{ type: 'command', command: 'say done' }] },
      { hooks: [{ type: 'command', command: "curl 'http://127.0.0.1:7823/event?src=nosynotch'" }] },
    ],
  },
};

test('removing the hooks gives your settings back, Nosy Notch included', () => {
  const h = home(yours);
  assert.equal(h.run('hooks').status, 0);
  const on = h.read();
  assert.equal(on.hooks.Stop.length, 3);
  assert.match(on.statusLine.command, /7824\/usage\?src=plainnotch/);
  assert.equal(h.run('hooks', 'off').status, 0);
  assert.deepEqual(h.read(), yours);
});

test('installing twice changes nothing', () => {
  const h = home(yours);
  h.run('hooks');
  const once = h.read();
  h.run('hooks');
  assert.deepEqual(h.read(), once);
});

test('a wrapped status line still prints what yours prints', () => {
  const h = home(yours);
  h.run('hooks');
  const out = spawnSync('/bin/sh', ['-c', h.read().statusLine.command], { input: '{}', encoding: 'utf8', env: { PATH: process.env.PATH, HOME: h.dir } });
  assert.equal(out.stdout, `it's ${h.dir}\n`);
});

test('broken settings are left alone', () => {
  const h = home('{ oops');
  assert.notEqual(h.run('hooks').status, 0);
  assert.equal(fs.readFileSync(h.file, 'utf8'), '{ oops');
});

test('the approval token is private', () => {
  const h = home({});
  h.run('hooks');
  assert.equal(fs.statSync(path.join(h.dir, '.plainnotch', 'approval-token')).mode & 0o777, 0o600);
});
