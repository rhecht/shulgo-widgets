#!/bin/sh
# Install each Linux package on a real distribution, use it, remove it, and see that nothing is left behind.
#
#   docker run --rm -v "$PWD/packages:/p:ro" -v "$PWD/packaging:/t:ro" fedora sh /t/try-packages.sh /p
#
# Run as root in a throwaway container: it installs and removes things with the container's own package manager. Which
# packages are tried follows from that. shulgo-gnome is skipped where the distribution is too old for it (GNOME 45).

set -eu
dir=$1
say() { printf '\n== %s\n' "$*"; }
bad() { printf '\nFAILED: %s\n' "$*" >&2; exit 1; }

if command -v apt-get >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    ending=_all.deb
    put_in() { apt-get install -y -qq --no-install-recommends "$1" >/tmp/log 2>&1 || { tail -20 /tmp/log; return 1; }; }
    take_out() { apt-get purge -y -qq "$1" >/tmp/log 2>&1 || { tail -20 /tmp/log; return 1; }; }
elif command -v dnf >/dev/null 2>&1; then
    ending=.noarch.rpm
    put_in() { dnf install -y -q --setopt=install_weak_deps=False "$1" >/tmp/log 2>&1 || { tail -20 /tmp/log; return 1; }; }
    take_out() { dnf remove -y -q --noautoremove "$1" >/tmp/log 2>&1 || { tail -20 /tmp/log; return 1; }; }
elif command -v zypper >/dev/null 2>&1; then
    ending=.noarch.rpm
    put_in() { zypper -n -q --no-gpg-checks install --no-recommends --allow-unsigned-rpm "$1" >/tmp/log 2>&1 || { tail -20 /tmp/log; return 1; }; }
    take_out() { zypper -n -q remove "$1" >/tmp/log 2>&1 || { tail -20 /tmp/log; return 1; }; }
elif command -v pacman >/dev/null 2>&1; then
    ending=-any.pkg.tar.zst
    # Pacman's own sandbox can't start inside some containers, and this one is already thrown away afterwards.
    sed -i 's/^#\?DisableSandbox.*/DisableSandbox/' /etc/pacman.conf
    pacman -Sy --noconfirm >/tmp/log 2>&1 || { tail -20 /tmp/log; bad 'pacman could not fetch its lists'; }
    put_in() { pacman -U --noconfirm "$1" >/tmp/log 2>&1 || { tail -20 /tmp/log; return 1; }; }
    take_out() { pacman -R --noconfirm "$1" >/tmp/log 2>&1 || { tail -20 /tmp/log; return 1; }; }
else
    bad 'no package manager I know here'
fi
. /etc/os-release
say "${PRETTY_NAME:-$ID}, $(uname -m)"

# Ours and nobody else's, wherever a package might leave it.
left() { find / -xdev \( -path /proc -o -path /sys -o -path "$dir" -o -path /t -o -path /tmp -o -path /var \) -prune -o \( -iname '*shulgo*' \) -print 2>/dev/null; }

# As somebody ordinary, with a home of their own: run by root, Python would leave compiled copies beside the program.
somebody() { HOME=/tmp/home python3 -c 'import os, sys; os.setgid(65534); os.setuid(65534); os.execvp(sys.argv[1], sys.argv[1:])' "$@"; }
mkdir -p /tmp/home && chmod 777 /tmp/home

file=$(ls "$dir"/shulgo-xfce*"$ending")
say "installing $(basename "$file")"
put_in "$file" || bad 'shulgo-xfce would not install'
[ -f /usr/share/applications/shulgo-xfce.desktop ] || bad 'no menu entry'
[ -f /etc/xdg/autostart/shulgo-xfce.desktop ] || bad 'it would not start at login'
somebody shulgo-xfce --check || bad 'shulgo-xfce does not run'
somebody shulgo-xfce --check | grep -q 'tray library: Ayatana' || bad 'the tray library did not come with it'
say 'removing it'
take_out shulgo-xfce || bad 'shulgo-xfce would not uninstall'
[ -z "$(left)" ] || { left; bad 'it left those behind'; }
say 'shulgo-xfce: installed, ran, removed, nothing left'

file=$(ls "$dir"/shulgo-gnome*"$ending")
say "installing $(basename "$file")"
if put_in "$file"; then
    [ -f /usr/share/applications/com.shulgo.ShulGo.desktop ] || bad 'no menu entry'
    [ "$(gsettings get com.shulgo.ShulGo tefillah)" = "'next'" ] || bad 'the settings schema was not compiled'
    gjs -c "const v = imports.gi.versions; v.Gtk = '4.0'; v.Adw = '1'; v.Soup = '3.0'; const { Gtk, Adw, Soup } = imports.gi;
        print('GTK ' + Gtk.get_major_version() + '.' + Gtk.get_minor_version() + ', libadwaita ' + Adw.MAJOR_VERSION + '.' + Adw.MINOR_VERSION);" \
        || bad 'something the ShulGo window needs did not come with it'
    say 'removing it'
    take_out shulgo-gnome || bad 'shulgo-gnome would not uninstall'
    [ -z "$(left)" ] || { left; bad 'it left those behind'; }
    say 'shulgo-gnome: installed, ran, removed, nothing left'
elif [ "${GNOME_TOO_OLD:-}" = yes ]; then
    say 'shulgo-gnome: this distribution has an older GNOME, so it refused, as it should'
else
    bad 'shulgo-gnome would not install'
fi
