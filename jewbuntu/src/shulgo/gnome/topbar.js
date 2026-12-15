/**
 * Putting the widget in the top bar, from the ShulGo window.
 *
 * A package can install a Shell extension for everybody, but only a person can switch it on, and the switch lives in a
 * separate app that many distributions don't ship. So the ShulGo window has it.
 *
 * The list of extensions that are on is an ordinary setting the Shell watches. One it has already found starts at once;
 * one that was installed since login is only found at the next login, so `running` is what tells the two apart.
 */

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

export const UUID = 'jewbuntu@shulgo.com';

function shell() {
    const schema = Gio.SettingsSchemaSource.get_default()?.lookup('org.gnome.shell', true);

    return schema?.has_key('enabled-extensions') ? new Gio.Settings({ settings_schema: schema }) : null;
}

function installed() {
    return [GLib.get_user_data_dir(), ...GLib.get_system_data_dirs()].some((dir) => GLib.file_test(
        GLib.build_filenamev([dir, 'gnome-shell', 'extensions', UUID, 'metadata.json']), GLib.FileTest.EXISTS));
}

/** Is there a GNOME top bar here to be in, and the widget to put there? */
export function available() {
    const desktops = (GLib.getenv('XDG_CURRENT_DESKTOP') ?? '').split(':');

    return desktops.includes('GNOME') && installed() && shell() !== null;
}

export function isOn() {
    const settings = shell();

    return Boolean(settings)
        && settings.get_strv('enabled-extensions').includes(UUID)
        && !settings.get_strv('disabled-extensions').includes(UUID);
}

export function turn(on) {
    const settings = shell();
    const without = (key) => settings.get_strv(key).filter((id) => id !== UUID);
    settings.set_strv('enabled-extensions', on ? [...without('enabled-extensions'), UUID] : without('enabled-extensions'));
    if (on)
        settings.set_strv('disabled-extensions', without('disabled-extensions'));
    Gio.Settings.sync();
}

/** Whether the Shell that is running now knows about the widget, or will only find it at the next login. */
export function known() {
    try {
        const [info] = Gio.DBus.session.call_sync('org.gnome.Shell.Extensions', '/org/gnome/Shell/Extensions',
            'org.gnome.Shell.Extensions', 'GetExtensionInfo', new GLib.Variant('(s)', [UUID]),
            new GLib.VariantType('(a{sv})'), Gio.DBusCallFlags.NONE, 2000, null).deepUnpack();

        return Object.keys(info).length > 0;
    } catch {
        return false;
    }
}
