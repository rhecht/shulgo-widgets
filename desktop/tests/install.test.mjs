/* node --test integrations/desktop/tests/*.test.mjs */
import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

const home = mkdtempSync(join(tmpdir(), 'shulgo-'));
process.env.XDG_CONFIG_HOME = join(home, 'config');
process.env.XDG_DATA_HOME = join(home, 'a "data" home');
const { appImagePaths, autostartFile, installAppImage, isLooseAppImage, setAutostart, uninstallPlan } = await import('../src/main/install.js');

const answers = (map) => (command, args) => map[[command, ...args].join(' ')] ?? '';
const linux = (map, env = {}) => uninstallPlan({ platform: 'linux', exe: '/opt/ShulGo/shulgo-desktop', env, query: answers(map) });

test('an AppImage installs itself into the menu, with an uninstall there, and knows it has', () => {
    const file = join(home, 'Downloaded.AppImage');
    writeFileSync(file, 'program');
    writeFileSync(join(home, 'icon.png'), 'icon');
    assert.equal(isLooseAppImage(file), true);
    assert.equal(isLooseAppImage(''), false);

    const program = installAppImage(file, join(home, 'icon.png'));
    assert.equal(isLooseAppImage(program), false);
    assert.equal(readFileSync(program, 'utf8'), 'program');
    assert.ok(statSync(program).mode & 0o100);
    const menu = readFileSync(appImagePaths().menu, 'utf8');
    assert.match(menu, /^Exec=".*a \\"data\\" home.*ShulGo\.AppImage" --show$/m);
    assert.match(menu, /^Exec=".*ShulGo\.AppImage" --remove$/m);

    // and over the top of itself, which is what an update is
    writeFileSync(file, 'newer');
    installAppImage(file, join(home, 'icon.png'));
    assert.equal(readFileSync(program, 'utf8'), 'newer');

    assert.deepEqual(linux({}, { APPIMAGE: program }), { kind: 'files', paths: Object.values(appImagePaths()) });
    assert.deepEqual(linux({}, { APPIMAGE: file }), { kind: 'trash', path: file });
});

test('opening at login on Linux is a file, put there and taken away', () => {
    setAutostart(true, '/opt/Shul Go/shulgo-desktop');
    assert.match(readFileSync(autostartFile(), 'utf8'), /^Exec="\/opt\/Shul Go\/shulgo-desktop"$/m);
    setAutostart(false);
    setAutostart(false);
    assert.equal(existsSync(autostartFile()), false);
});

test('each system is asked to uninstall its own package', () => {
    const root = { 'sh -c command -v pkexec': '/usr/bin/pkexec' };
    assert.deepEqual(linux({ ...root, 'dpkg -S /opt/ShulGo/shulgo-desktop': 'shulgo-desktop: /opt/ShulGo/shulgo-desktop' }),
        { kind: 'run', command: 'pkexec', args: ['apt-get', 'remove', '-y', 'shulgo-desktop'], say: 'sudo apt-get remove -y shulgo-desktop' });
    const rpm = { ...root, 'rpm -qf --qf %{NAME} /opt/ShulGo/shulgo-desktop': 'shulgo-desktop' };
    assert.deepEqual(linux({ ...rpm, 'sh -c command -v dnf': '/usr/bin/dnf' }).args, ['dnf', 'remove', '-y', 'shulgo-desktop']);
    assert.deepEqual(linux({ ...rpm, 'sh -c command -v zypper': '/usr/bin/zypper' }).args, ['zypper', '--non-interactive', 'remove', 'shulgo-desktop']);
    assert.deepEqual(linux({ ...root, 'pacman -Qqo /opt/ShulGo/shulgo-desktop': 'shulgo-desktop' }).args, ['pacman', '-R', '--noconfirm', 'shulgo-desktop']);
    assert.equal(linux({ 'pacman -Qqo /opt/ShulGo/shulgo-desktop': 'shulgo-desktop' }).command, null);
    assert.equal(linux({}), null);
});

test('a Mac and Windows', () => {
    assert.deepEqual(uninstallPlan({ platform: 'darwin', exe: '/Applications/ShulGo.app/Contents/MacOS/ShulGo' }),
        { kind: 'trash', path: '/Applications/ShulGo.app' });
    const windows = (exists, env = {}) => uninstallPlan({ platform: 'win32', exe: '/p/ShulGo.exe', env, exists: () => exists });
    assert.equal(windows(true).command, '/p/Uninstall ShulGo.exe');
    assert.equal(windows(false), null);
    assert.equal(windows(true, { PORTABLE_EXECUTABLE_FILE: 'C:\\x\\ShulGo.exe' }).kind, 'show');
});
