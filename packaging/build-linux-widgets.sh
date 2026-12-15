#!/bin/sh
# Build the installable packages for the widgets that are not Electron, and the one-file installer for everything else.
#
#   sh integrations/packaging/build-linux-widgets.sh [output-dir]
#
#   shulgo-xfce    the tray icon, Python 3 and GTK 3: .deb, .rpm, Arch. What 32-bit Linux has to use, because Electron
#                  has shipped no 32-bit Linux build since version 4.
#   shulgo-gnome   the GNOME top-bar widget and the ShulGo window, GJS and GTK 4: .deb, .rpm, Arch
#   shulgo-gtk2    the same tray icon for a 2007 desktop, Python 2.5 and PyGTK: .deb
#   ShulGo-linux-any.run   the first two for any distribution at all, into a home folder (anywhere/setup.sh)
#   ShulGo-Setup-Windows-7-8.exe   the PowerShell tray icon for Windows 7 and 8 (windows-tray/shulgo-tray.nsi), where
#                  makensis is installed: it runs on Linux, so this needs no Windows
#
# Nothing in any of them is compiled, so each is architecture-independent: one file serves i686, x86_64 and arm64 alike.
# Installing and removing is then the system's own job: apt, dnf, zypper, pacman or the software centre.
#
# Needs fpm (gem install fpm), rpmbuild for the .rpm, and bsdtar for the Arch packages.

set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-$here/dist-linux-widgets}
mkdir -p "$out"

say() { printf '\n== %s\n' "$1"; }

# The version the program itself reports, rather than one written down twice and left to disagree
# with it.
version_of() {
    [ -f "$1" ] || { echo ""; return 0; }
    # u'...' as well as '...': the GNOME 2 widget is Python 2 and writes its version as a unicode
    # literal. u* rather than u\? because BSD sed and GNU sed disagree about \? and this script
    # runs on both.
    sed -n "s/^VERSION = u*'\\([^']*\\)'.*/\\1/p" "$1" | head -1
}

command -v fpm >/dev/null 2>&1 || { echo "fpm is not installed: gem install fpm" >&2; exit 1; }

MAINTAINER='ShulGo <info@shulgo.com>'
URL='https://shulgo.com'

# The same three packages from one staged tree. $1 is the name, $2 the version, $3 the description; the dependencies are in
# deb_needs, rpm_needs and arch_needs, because every family names the same libraries differently.
#
# The .rpm is one file for Fedora, RHEL and openSUSE. openSUSE packs the part of GTK that Python and GJS read separately,
# and asks for nothing when it isn't there, so there the dependency is on that part: "(this if zypper else that)". rpm has
# understood those since 4.13, which is 2016. Fedora keeps the piece about X11 in gobject-introspection and doesn't ask for
# it either; without it Python says GTK 3 is missing.
#
# `owns` is the folders that are only ours: rpm leaves a folder behind, empty, unless the package says so.
packages() {
    name=$1 version=$2 about=$3

    # shellcheck disable=SC2086  # the lists are built to be split
    ( IFS='|'; fpm -f -s dir -t deb --name "$name" --version "$version" --architecture all \
        --maintainer "$MAINTAINER" --url "$URL" --description "$about" --category utils --license "$LICENSE" \
        $(flags --depends "$deb_needs") $(flags --deb-recommends "$deb_wants") \
        $(flags --conflicts "$conflicts") $(flags --replaces "$conflicts") \
        --chdir "$stage" --package "$out/${name}_${version}_all.deb" . )

    ( IFS='|'; fpm -f -s dir -t rpm --name "$name" --version "$version" --architecture noarch \
        --maintainer "$MAINTAINER" --url "$URL" --description "$about" --category Applications/Internet --license "$LICENSE" \
        --rpm-os linux $(flags --directories "$owns") $(flags --depends "$rpm_needs") $(flags --conflicts "$conflicts") \
        --chdir "$stage" --package "$out/${name}-${version}.noarch.rpm" . )

    ( IFS='|'; fpm -f -s dir -t pacman --name "$name" --version "$version" --architecture any \
        --maintainer "$MAINTAINER" --url "$URL" --description "$about" --license "$LICENSE" \
        $(flags --depends "$arch_needs") $(flags --conflicts "$conflicts") \
        --chdir "$stage" --package "$out/${name}-${version}-any.pkg.tar.zst" . )
}
# flags --depends 'a|b' prints --depends|a|--depends|b, for a caller splitting on |
flags() {
    ( IFS='|'; for it in $2; do printf '%s|%s|' "$1" "$it"; done )
}
LICENSE='Proprietary'

# ---- ShulGo for Xfce: Python 3, GTK 3 ----------------------------------------------------------

xfce_version=$(version_of "$here/shulgo-xfce/shulgo_xfce/__main__.py")
[ -n "$xfce_version" ] || { echo "could not read shulgo-xfce's version" >&2; exit 1; }
say "shulgo-xfce $xfce_version"

stage=$(mktemp -d)
make -s -C "$here/shulgo-xfce" install DESTDIR="$stage" PREFIX=/usr

conflicts=''
owns='/usr/lib/shulgo-xfce|/usr/share/doc/shulgo-xfce'
deb_needs='python3|python3-gi|gir1.2-gtk-3.0|gir1.2-ayatanaappindicator3-0.1'
deb_wants='xfce4-genmon-plugin|gir1.2-dbusmenu-gtk3-0.4'
rpm_needs='python3|python3-gobject|(girepository-1_0 if zypper else gobject-introspection)|(typelib-1_0-Gtk-3_0 if zypper else gtk3)|(typelib-1_0-AyatanaAppIndicator3-0_1 if zypper else libayatana-appindicator-gtk3)'
arch_needs='python|python-gobject|gtk3|libayatana-appindicator'
packages shulgo-xfce "$xfce_version" "The next minyan near you in the tray, and any other day's, with upcoming events, mikvaos and today's zmanim, from ShulGo."
rm -rf "$stage"

# ---- ShulGo for GNOME: GJS, GTK 4, libadwaita --------------------------------------------------
# Jewbuntu has had this half as its own jewbuntu-shulgo since before there was a package for anybody else. They are the
# same files in the same places, so one of them has to go when the other comes.

gnome_version=$(sed -n "s/^const VERSION = '\([^']*\)'.*/\1/p" "$here/jewbuntu/app/main.js")
[ -n "$gnome_version" ] || { echo "could not read shulgo-gnome's version" >&2; exit 1; }
say "shulgo-gnome $gnome_version"

stage=$(mktemp -d)
make -s -C "$here/jewbuntu" install DESTDIR="$stage" PREFIX=/usr

conflicts='jewbuntu-shulgo'
owns='/usr/share/shulgo-gnome|/usr/share/gnome-shell/extensions/jewbuntu@shulgo.com|/usr/share/doc/shulgo-gnome'
deb_needs='gjs (>= 1.76)|gir1.2-soup-3.0|gir1.2-gtk-4.0|gir1.2-adw-1 (>= 1.4)|libglib2.0-bin'
deb_wants='gnome-shell (>= 45)'
rpm_needs='gjs|(girepository-1_0 if zypper else gobject-introspection)|(typelib-1_0-Gtk-4_0 if zypper else gtk4)|(typelib-1_0-Adw-1 if zypper else libadwaita)|(typelib-1_0-Soup-3_0 if zypper else libsoup3)'
arch_needs='gjs|gtk4|libadwaita|libsoup3'
packages shulgo-gnome "$gnome_version" "The next minyan near you in GNOME's top bar, and any other day's, with upcoming events, mikvaos and zmanim, from ShulGo."
rm -rf "$stage"

# ---- any other Linux ---------------------------------------------------------------------------

say "ShulGo-linux-any.run $xfce_version"
stage=$(mktemp -d)
mkdir "$stage/shulgo-xfce"
cp "$here/packaging/anywhere/setup.sh" "$stage/"
cp -R "$here/shulgo-core" "$here/jewbuntu" "$stage/"
cp -R "$here/shulgo-xfce/shulgo_xfce" "$here/shulgo-xfce/bin" "$here/shulgo-xfce/packaging" "$stage/shulgo-xfce/"
find "$stage" \( -name __pycache__ -o -name tests -o -name node_modules -o -name build \) -prune -exec rm -rf {} +
find "$stage" -type l -exec rm -f {} +
name=ShulGo-linux-any.run
lines=$(( $(wc -l < "$here/packaging/anywhere/head.sh") + 1 ))
sed -e "s/@VERSION@/$xfce_version/" -e "s/@NAME@/$name/" -e "s/@LINES@/$lines/" "$here/packaging/anywhere/head.sh" > "$out/$name"
tar -C "$stage" -cf - . | gzip -9 >> "$out/$name"
chmod 755 "$out/$name"
rm -rf "$stage"

# ---- ShulGo for GNOME 2: Python 2.5, PyGTK 2.12 ------------------------------------------------
# For Jewbuntu Classic and anything else of that age. A .deb only: these machines run Ubuntu 7.10,
# and there is no 2007 RPM distribution anybody is still installing onto.

gtk2_version=$(version_of "$here/shulgo-gtk2/shulgo_gtk2/main.py")
[ -n "$gtk2_version" ] || { echo "could not read shulgo-gtk2's version" >&2; exit 1; }
say "shulgo-gtk2 $gtk2_version"

stage=$(mktemp -d)
make -s -C "$here/shulgo-gtk2" install DESTDIR="$stage" PREFIX=/usr

# gzip, not xz. dpkg learned to read xz-compressed packages around 2010; the desktop this is for is
# from 2007 and would refuse the package outright with today's default. Shipping a .deb it cannot
# open would defeat the only reason for building one.
fpm -f -s dir -t deb \
    --name shulgo-gtk2 --version "$gtk2_version" --architecture all \
    --maintainer "$MAINTAINER" --url "$URL" --category utils \
    --description "The next minyan near you, in the notification area of an older desktop." \
    --depends python --depends python-gtk2 --depends python-simplejson \
    --deb-compression gz \
    --chdir "$stage" \
    --package "$out/shulgo-gtk2_${gtk2_version}_all.deb" .

rm -rf "$stage"

# ---- Windows 7 and 8 ---------------------------------------------------------------------------

if command -v makensis >/dev/null 2>&1; then
    tray_version=$(sed -n "s/^\$Version *= '\([^']*\)'.*/\1/p" "$here/windows-tray/shulgo-tray.ps1")
    [ -n "$tray_version" ] || { echo "could not read the Windows tray's version" >&2; exit 1; }
    say "ShulGo for Windows 7 and 8 $tray_version"
    makensis -V2 -DVERSION="$tray_version" -DOUT="$out/ShulGo-Setup-Windows-7-8.exe" "$here/windows-tray/shulgo-tray.nsi"
else
    say 'no makensis here, so no installer for Windows 7 and 8'
fi

say "built into $out"
ls -lh "$out"
