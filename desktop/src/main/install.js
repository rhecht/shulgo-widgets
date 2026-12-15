/* ShulGo as a program: starting at login, sitting in the applications menu, and coming off again.
 *
 * Every other way in does this for itself — the .dmg, the Windows installer, apt, dnf, pacman. Two
 * things are left to us. Electron can open an app at login on a Mac and on Windows and does nothing at
 * all on Linux, without saying so. And an AppImage is a bare file: no menu entry, no icon, nothing to
 * uninstall, which is fine for a tool and wrong for something a person expects to find again tomorrow.
 *
 * Nothing here needs Electron, so all of it can be tested under plain node.
 */

import { spawn, spawnSync } from 'node:child_process';
import { chmodSync, copyFileSync, existsSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join } from 'node:path';

const configHome = () => process.env.XDG_CONFIG_HOME || join(homedir(), '.config');
const dataHome = () => process.env.XDG_DATA_HOME || join(homedir(), '.local', 'share');

/** A path inside a .desktop file's Exec line, quoted the way the specification wants. */
const quoted = (path) => `"${String(path).replace(/(["`$\\])/g, '\\$1')}"`;

// ---- opening at login, on Linux ------------------------------------------------------------------

export const autostartFile = () => join(configHome(), 'autostart', 'shulgo-desktop.desktop');

export function setAutostart(on, program) {
    const file = autostartFile();
    if (!on) {
        rmSync(file, { force: true });

        return;
    }
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, [
        '[Desktop Entry]',
        'Type=Application',
        'Name=ShulGo',
        'Comment=The next minyan near you',
        `Exec=${quoted(program)}`,
        'Icon=shulgo-desktop',
        'X-GNOME-Autostart-enabled=true',
        '',
    ].join('\n'));
}

// ---- an AppImage, installed for the person running it ----------------------------------------------

export function appImagePaths() {
    return {
        program: join(dataHome(), 'shulgo', 'ShulGo.AppImage'),
        menu: join(dataHome(), 'applications', 'shulgo-desktop.desktop'),
        icon: join(dataHome(), 'icons', 'hicolor', '256x256', 'apps', 'shulgo-desktop.png'),
    };
}

/** Is this AppImage being run loose, rather than from where installing it would have put it? */
export function isLooseAppImage(appImage = process.env.APPIMAGE) {
    return Boolean(appImage) && appImage !== appImagePaths().program;
}

/** Copies the AppImage somewhere it will stay and puts it in the applications menu. No root. */
export function installAppImage(appImage, iconFile) {
    const to = appImagePaths();
    for (const path of Object.values(to))
        mkdirSync(dirname(path), { recursive: true });
    // Removed first: the one being replaced may be running, and writing into a running program fails.
    rmSync(to.program, { force: true });
    copyFileSync(appImage, to.program);
    chmodSync(to.program, 0o755);
    copyFileSync(iconFile, to.icon);
    writeFileSync(to.menu, [
        '[Desktop Entry]',
        'Type=Application',
        'Name=ShulGo',
        'GenericName=Minyan finder',
        'Comment=The next minyan near you',
        `Exec=${quoted(to.program)} --show`,
        `Icon=${to.icon}`,
        'Categories=Utility;Network;',
        'Keywords=minyan;shul;synagogue;zmanim;mikvah;davening;',
        'StartupWMClass=ShulGo',
        'Actions=remove;',
        '',
        '[Desktop Action remove]',
        'Name=Uninstall ShulGo',
        `Exec=${quoted(to.program)} --remove`,
        '',
    ].join('\n'));
    spawnSync('update-desktop-database', [dirname(to.menu)], { stdio: 'ignore' });

    return to.program;
}

// ---- taking the program itself off ------------------------------------------------------------------

const ask = (command, args) => {
    const answer = spawnSync(command, args, { encoding: 'utf8', env: { ...process.env, LC_ALL: 'C' } });

    return answer.status === 0 ? answer.stdout.trim() : '';
};

/**
 * How this copy of ShulGo is uninstalled, or null when there is nothing to uninstall (a checkout).
 *
 *   {kind: 'trash', path}        move this file or bundle to the Trash
 *   {kind: 'files', paths}       delete files we put there ourselves
 *   {kind: 'run', command, args} hand over to the system's own uninstaller
 *
 * `say` is the command in words, for a machine with no way to ask for a password on screen.
 */
export function uninstallPlan({ platform = process.platform, exe, env = process.env, query = ask, exists = existsSync } = {}) {
    if (platform === 'darwin')
        return { kind: 'trash', path: join(exe, '..', '..', '..') };

    if (platform === 'win32') {
        // The portable build unpacks itself somewhere temporary; the file the person has is this one.
        if (env.PORTABLE_EXECUTABLE_FILE)
            return { kind: 'show', path: env.PORTABLE_EXECUTABLE_FILE };
        const uninstaller = join(dirname(exe), 'Uninstall ShulGo.exe');

        return exists(uninstaller) ? { kind: 'run', command: uninstaller, args: [] } : null;
    }

    if (env.APPIMAGE) {
        const ours = appImagePaths();

        return env.APPIMAGE === ours.program
            ? { kind: 'files', paths: Object.values(ours) }
            : { kind: 'trash', path: env.APPIMAGE };
    }

    const has = (name) => query('sh', ['-c', `command -v ${name}`]) !== '';
    const asRoot = (words) => ({
        kind: 'run',
        command: has('pkexec') ? 'pkexec' : null,
        args: words,
        say: `sudo ${words.join(' ')}`,
    });

    const deb = query('dpkg', ['-S', exe]).split(':')[0];
    if (deb)
        return asRoot(['apt-get', 'remove', '-y', deb]);
    const rpm = query('rpm', ['-qf', '--qf', '%{NAME}', exe]);
    if (rpm) {
        if (has('dnf'))
            return asRoot(['dnf', 'remove', '-y', rpm]);
        if (has('zypper'))
            return asRoot(['zypper', '--non-interactive', 'remove', rpm]);

        return asRoot(['rpm', '-e', rpm]);
    }
    const arch = query('pacman', ['-Qqo', exe]);
    if (arch)
        return asRoot(['pacman', '-R', '--noconfirm', arch]);

    return null;
}

/** Starts another program and lets go of it, because this one is about to quit. */
export function handOver(command, args) {
    const child = spawn(command, args, { detached: true, stdio: 'ignore' });
    child.on('error', () => {});
    child.unref();
}
