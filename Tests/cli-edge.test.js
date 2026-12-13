'use strict';
// Cases where the CLI could damage somebody's settings, each in a throw-away home folder.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const ROOT = path.join(__dirname, '..');
const CLI = path.join(ROOT, 'bin', 'plain-notch.js');

function home(settings) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'plain-notch-'));
  fs.mkdirSync(path.join(dir, '.claude'));
  const file = path.join(dir, '.claude', 'settings.json');
  const write = (value) => fs.writeFileSync(file, JSON.stringify(value));
  if (settings) write(settings);
  const run = (...args) =>
    spawnSync(process.execPath, [CLI, ...args], { encoding: 'utf8', env: { PATH: process.env.PATH, HOME: dir } });
  return { dir, file, run, write, read: () => JSON.parse(fs.readFileSync(file, 'utf8')) };
}

// What Nosy Notch 0.4.0 writes (`wrapStatusLine` in its bin/nosynotch.js).
const nosyWrap = (original) =>
  `nosynotch_in=$(cat); printf '%s\\n' "$nosynotch_in" | { curl -s -m 1 -X POST -H 'Content-Type: application/json' ` +
  `-H 'Expect:' --data-binary @- 'http://127.0.0.1:7823/usage?src=nosynotch' >/dev/null 2>&1; true; }; ` +
  `printf '%s\\n' "$nosynotch_in" | {\n${original}\n}`;

const line = (command) => ({ statusLine: { type: 'command', command } });

test('Nosy Notch first, Plain Notch second: removing Plain Notch gives Nosy Notch its status line back', () => {
  const before = line(nosyWrap('echo mine'));
  const h = home(before);
  h.run('hooks');
  h.run('hooks', 'off');
  assert.deepEqual(h.read(), before);
});

function plainThenNosy() {
  const h = home(line('echo mine'));
  h.run('hooks');
  const both = h.read();
  both.statusLine.command = nosyWrap(both.statusLine.command);
  h.write(both);
  return h;
}

test('Plain Notch first, Nosy Notch second: removing Plain Notch keeps your status line', () => {
  const h = plainThenNosy();
  h.run('hooks', 'off');
  assert.match(h.read().statusLine?.command ?? '(status line deleted)', /echo mine/);
});

test('Plain Notch first, Nosy Notch second: adding the hooks again keeps your status line', () => {
  const h = plainThenNosy();
  h.run('hooks');
  assert.match(h.read().statusLine?.command ?? '(status line deleted)', /echo mine/);
});

test('a status line that is not a command is left alone', () => {
  const h = home({ statusLine: { type: 'static', text: 'hi' } });
  h.run('hooks');
  assert.deepEqual(h.read().statusLine, { type: 'static', text: 'hi' });
  h.run('hooks', 'off');
  assert.deepEqual(h.read(), { statusLine: { type: 'static', text: 'hi' } });
});

test('awkward status lines come back unchanged and still work', () => {
  for (const command of ['echo a # comment', "printf '%s' \"$(cat)\"", 'cat <<X\nhi\nX', 'echo "}"', "echo 'été 🚀'"]) {
    const h = home(line(command));
    h.run('hooks');
    const sh = (c) => spawnSync('/bin/sh', ['-c', c], { input: '{"a":1}', encoding: 'utf8', env: { PATH: process.env.PATH } }).stdout.trim();
    assert.equal(sh(h.read().statusLine.command), sh(command), command);
    h.run('hooks', 'off');
    assert.deepEqual(h.read(), line(command));
  }
});

test('a hook of yours in the same group as ours survives', () => {
  const h = home({});
  h.run('hooks');
  const settings = h.read();
  settings.hooks.Stop[0].hooks.push({ type: 'command', command: 'say done' });
  h.write(settings);
  h.run('hooks', 'off');
  assert.match(JSON.stringify(h.read()), /say done/);
});

test('a hook of yours that only has plainnotch in its path survives', () => {
  const yours = { hooks: { Stop: [{ hooks: [{ type: 'command', command: '/Users/me/plainnotch-tools/log.sh' }] }] } };
  const h = home(yours);
  h.run('hooks');
  h.run('hooks', 'off');
  assert.deepEqual(h.read(), yours);
});

test('a linked settings file stays a link, and the backup is the original', () => {
  const h = home();
  const real = path.join(h.dir, 'dotfiles.json');
  fs.writeFileSync(real, '{"model":"opus"}');
  fs.symlinkSync(real, h.file);
  assert.equal(h.run('hooks').status, 0);
  assert.ok(fs.lstatSync(h.file).isSymbolicLink());
  assert.ok(JSON.parse(fs.readFileSync(real, 'utf8')).hooks.Stop);
  assert.equal(fs.readFileSync(`${h.file}.plainnotch.bak`, 'utf8'), '{"model":"opus"}');
  h.run('hooks');
  assert.equal(fs.readFileSync(`${h.file}.plainnotch.bak`, 'utf8'), '{"model":"opus"}');
});

test('settings that hold secrets stay private', () => {
  const h = home({ env: { KEY: 'x' } });
  fs.chmodSync(h.file, 0o600);
  h.run('hooks');
  for (const file of [h.file, `${h.file}.plainnotch.bak`]) assert.equal(fs.statSync(file).mode & 0o777, 0o600, file);
});

test('status, --help and --version write nothing', () => {
  const h = home();
  for (const arg of ['status', '--help', '--version']) assert.equal(h.run(arg).status, 0, arg);
  assert.deepEqual(fs.readdirSync(h.dir), ['.claude']);
});

// `buildFromSource` in the CLI compiles a copy of exactly these two entries when there is no release to download.
test('the sources the CLI copies are a package Swift accepts', () => {
  const copy = fs.mkdtempSync(path.join(os.tmpdir(), 'plain-notch-src-'));
  for (const entry of ['Package.swift', 'Sources']) fs.cpSync(path.join(ROOT, entry), path.join(copy, entry), { recursive: true });
  const out = spawnSync('swift', ['package', 'describe'], { cwd: copy, encoding: 'utf8' });
  assert.equal(out.status, 0, out.stderr.slice(0, 200));
});

test('the version is the same everywhere', () => {
  const { version } = require('../package.json');
  assert.match(fs.readFileSync(path.join(ROOT, 'Resources/Info.plist'), 'utf8'), new RegExp(`<string>${version.replaceAll('.', '\\.')}</string>`));
});
