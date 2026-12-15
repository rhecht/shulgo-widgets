#!/bin/sh
# ShulGo for any Linux: into your own home folder, with no administrator and no package manager.
#
#   sh ShulGo-linux-any.run                 install (or update), and start it
#   sh ShulGo-linux-any.run --uninstall     take it out again
#
#   --gnome, --tray    the GNOME top-bar widget, or the tray icon; otherwise it looks at the desktop you are in
#   --keep / --forget  with --uninstall: keep, or delete, your place and the key for this computer, without asking
#
# The .deb, .rpm and Arch packages are the better way in where they fit, because the system then knows about ShulGo.
# This is for everywhere else: Alpine, Void, Gentoo, Slackware, an arm64 or 32-bit machine with none of those. Nothing
# in it is compiled, so one file does for every processor. The tray icon is Python 3 and GTK 3.

set -eu

here=$(cd "$(dirname "$0")" && pwd)
data="${XDG_DATA_HOME:-$HOME/.local/share}"
conf="${XDG_CONFIG_HOME:-$HOME/.config}"
cache="${XDG_CACHE_HOME:-$HOME/.cache}"
ours="$data/shulgo"                      # the program, and the copy of this script that removes it
bin="$HOME/.local/bin"

say() { printf '%s\n' "$*"; }
stop() { printf 'ShulGo: %s\n' "$*" >&2; exit 1; }
has() { command -v "$1" >/dev/null 2>&1; }

what='' ; do=install ; mine=ask
for word in "$@"; do
    case "$word" in
        --gnome) what=gnome ;;
        --tray) what=tray ;;
        --uninstall) do=uninstall ;;
        --forget) mine=forget ;;
        --keep) mine=keep ;;
        -h|--help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
        *) stop "I don't know \"$word\". Try --help." ;;
    esac
done

[ "$(id -u)" != 0 ] || stop 'run this as yourself, without sudo. It goes into your own home folder.'

refresh_menus() {
    has update-desktop-database && update-desktop-database "$data/applications" 2>/dev/null || true
    has xfce4-panel && pgrep -x xfdesktop >/dev/null 2>&1 && xfdesktop --reload 2>/dev/null || true
}
stop_running() { has pkill && pkill -u "$(id -u)" -f 'python3 -s -m shulgo_xfce' 2>/dev/null || true; }

# A yes or no, in a window when there is one, since the menu entry has no terminal to ask in.
ask() {
    if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        if has zenity; then zenity --question --title=ShulGo --text="$1" --ok-label="$2" --cancel-label="$3" 2>/dev/null; return $?; fi
        if has kdialog; then kdialog --title ShulGo --yesno "$1" --yes-label "$2" --no-label "$3" 2>/dev/null; return $?; fi
        if python3 -c 'import gi; gi.require_version("Gtk", "3.0")' 2>/dev/null; then
            python3 - "$1" "$2" "$3" <<'PY'
import sys, gi
gi.require_version('Gtk', '3.0')
from gi.repository import Gtk
d = Gtk.MessageDialog(title='ShulGo', message_type=Gtk.MessageType.QUESTION, text=sys.argv[1])
d.add_button(sys.argv[3], 1)
d.add_button(sys.argv[2], 0)
sys.exit(0 if d.run() == 0 else 1)
PY
            return $?
        fi
    fi
    [ -t 0 ] || return 1
    printf '%s [y/N] ' "$1"; read -r answer
    case "$answer" in [Yy]*) return 0 ;; *) return 1 ;; esac
}

# ---- taking it out ------------------------------------------------------------------------------

if [ "$do" = uninstall ]; then
    [ -e "$ours" ] || stop 'it was not installed this way. Remove it in your software centre or package manager.'
    if [ "$mine" = ask ]; then
        ask 'Remove ShulGo from this computer?' Remove Cancel || { say 'Nothing was changed.'; exit 0; }
        if ask 'Also forget your place, and the key that links this computer to your ShulGo account? Keep them if you are reinstalling.' Forget Keep; then mine=forget; else mine=keep; fi
    fi
    stop_running
    if [ -x "$ours/jewbuntu/install.sh" ]; then
        has gnome-extensions && gnome-extensions disable jewbuntu@shulgo.com 2>/dev/null || true
        bash "$ours/jewbuntu/install.sh" --uninstall >/dev/null || true
    fi
    rm -f "$bin/shulgo-xfce" "$bin/shulgo-bar" "$conf/autostart/shulgo-xfce.desktop" \
        "$data/applications/shulgo-xfce.desktop" "$data/applications/shulgo-uninstall.desktop" \
        "$data/icons/hicolor/scalable/apps/shulgo.svg"
    rm -rf "$ours"
    if [ "$mine" = forget ]; then
        rm -f "$conf"/jewbuntu/shulgo*.conf "$cache"/jewbuntu/shulgo*
        rmdir "$conf/jewbuntu" "$cache/jewbuntu" 2>/dev/null || true
        has dconf && dconf reset -f /com/shulgo/ShulGo/ 2>/dev/null || true
        say 'This computer is still on your ShulGo account until you unlink it: https://shulgo.com/account/devices'
    fi
    refresh_menus
    say 'ShulGo is gone from this computer.'
    exit 0
fi

# ---- putting it in ------------------------------------------------------------------------------

for there in /usr/bin/shulgo-xfce /usr/bin/shulgo; do
    [ ! -e "$there" ] || stop "it is already here, from your package manager ($there). Update it, or remove it, there."
done

if [ -z "$what" ]; then
    what=tray
    case ":${XDG_CURRENT_DESKTOP:-}:" in
        *:GNOME:*) has gnome-shell && has gjs && [ "$(gnome-shell --version | sed 's/[^0-9]*\([0-9]*\).*/\1/')" -ge 45 ] && what=gnome || true ;;
    esac
fi

if [ "$what" = tray ]; then
    python3 -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' 2>/dev/null || {
        if has apk; then how='sudo apk add python3 py3-gobject3 gtk+3.0'
        elif has xbps-install; then how='sudo xbps-install -S python3-gobject gtk+3'
        elif has emerge; then how='sudo emerge dev-python/pygobject x11-libs/gtk+:3'
        elif has apt-get; then how='sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1'
        elif has dnf; then how='sudo dnf install python3-gobject gtk3 libayatana-appindicator-gtk3'
        elif has zypper; then how='sudo zypper install python3-gobject python3-gobject-Gdk typelib-1_0-Gtk-3_0'
        elif has pacman; then how='sudo pacman -S python-gobject gtk3 libayatana-appindicator'
        else how='Install "PyGObject" (Python 3) and GTK 3 from your distribution.'; fi
        stop "it needs Python 3 with GTK 3, which this computer doesn't have yet. Nothing was installed. First:
  $how"
    }
fi

stop_running
rm -rf "$ours.new"
mkdir -p "$ours.new" "$bin" "$data/applications" "$data/icons/hicolor/scalable/apps"
cp "$here/setup.sh" "$ours.new/"

if [ "$what" = gnome ]; then
    cp -R "$here/jewbuntu" "$here/shulgo-core" "$ours.new/"
    rm -rf "$ours"; mv "$ours.new" "$ours"
    bash "$ours/jewbuntu/install.sh" --all >/dev/null
else
    cp -R "$here/shulgo-xfce/shulgo_xfce" "$ours.new/"
    rm -rf "$ours"; mv "$ours.new" "$ours"
    sed "s|/usr/lib/shulgo-xfce|$ours|" "$here/shulgo-xfce/bin/shulgo-xfce" > "$bin/shulgo-xfce"
    cp "$here/shulgo-xfce/bin/shulgo-bar" "$bin/shulgo-bar"
    chmod 755 "$bin/shulgo-xfce" "$bin/shulgo-bar"
    mkdir -p "$conf/autostart"
    # The whole path, because a home folder's bin is not on a desktop's PATH everywhere.
    sed "s|^Exec=shulgo-xfce|Exec=\"$bin/shulgo-xfce\"|" "$here/shulgo-xfce/packaging/shulgo-xfce.desktop" > "$data/applications/shulgo-xfce.desktop"
    sed "s|^Exec=shulgo-xfce|Exec=\"$bin/shulgo-xfce\"|" "$here/shulgo-xfce/packaging/shulgo-xfce-autostart.desktop" > "$conf/autostart/shulgo-xfce.desktop"
    cp "$here/shulgo-xfce/packaging/shulgo.svg" "$data/icons/hicolor/scalable/apps/shulgo.svg"
fi

icon=shulgo; [ "$what" = tray ] || icon=com.shulgo.ShulGo
cat > "$data/applications/shulgo-uninstall.desktop" <<ENTRY
[Desktop Entry]
Type=Application
Name=Uninstall ShulGo
Comment=Remove ShulGo from this computer
Exec=sh "$ours/setup.sh" --uninstall
Icon=$icon
Terminal=false
Categories=Utility;Network;
ENTRY
refresh_menus

if [ "$what" = gnome ]; then
    say 'ShulGo is installed. Open "ShulGo" from your apps; it offers to put the next minyan in the top bar.'
else
    say 'ShulGo is installed, and starts when you log in. "ShulGo" and "Uninstall ShulGo" are in your menu.'
    if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        if has setsid; then setsid "$bin/shulgo-xfce" >/dev/null 2>&1 & else nohup "$bin/shulgo-xfce" >/dev/null 2>&1 & fi
    fi
fi
