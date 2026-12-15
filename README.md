# ShulGo on your desktop

The next minyan near you, beside the clock, with upcoming events, mikvaos and today's zmanim. And for
planning ahead: the minyanim for today, tomorrow or any day in the next month. Built on
[ShulGo](https://shulgo.com)'s public API.

**To install it, go to [shulgo.com/download](https://shulgo.com/download).** It picks the file for your
computer and gives the steps to install and uninstall it. The same files are on the
[releases page](https://github.com/rhecht/shulgo-widgets/releases).

| | what it is | packaged as |
| --- | --- | --- |
| [`desktop/`](desktop) | an Electron menu-bar / tray app for macOS, Windows 10 and 11, and 64-bit Linux | `.dmg`, `.exe`, `.deb`, `.rpm`, `.pacman`, AppImage |
| [`jewbuntu/`](jewbuntu) | a GNOME Shell extension and a GTK 4 window, for GNOME 45 and later | `shulgo-gnome`: `.deb`, `.rpm`, Arch |
| [`shulgo-xfce/`](shulgo-xfce) | a light Python 3 and GTK 3 tray widget for Xfce, any other tray, and 32-bit Linux | `.deb`, `.rpm`, Arch, and one `.run` for any other Linux |
| [`shulgo-gtk2/`](shulgo-gtk2) | the same for a 2007 desktop: Python 2.5 and PyGTK | `.deb` |
| [`windows-tray/`](windows-tray) | a PowerShell tray widget for Windows 7, 8 and 8.1 | `.exe` |
| [`wordpress/`](wordpress) | a plugin that puts your shul's times on your own site with a shortcode | |
| [`shulgo-core/`](shulgo-core) | the shared part: the API client, the offline cache, the wording | |
| [`packaging/`](packaging) | builds everything that isn't Electron, and tries every package on a real system | |

`shulgo-core` has no platform imports at all. Each platform hands it four things — a transport, a
settings store, a locator and a storage adapter — and gets the same behaviour in return, so a minyan
list says the same thing on GNOME as it does on a Mac. [Its README](shulgo-core/README.md) spells out
the contract if you want to carry it somewhere new.

The Python and PowerShell ones can't import any of that: the machines they are for have no usable
JavaScript engine. The two Python ones carry a hand port instead, held to the original by a test that
runs the real `format.js` under node and insists the Python produces the same strings.

## Building it

[The workflow](.github/workflows/desktop.yml) builds all of it, then installs each package on the system
it is for, starts it, uninstalls it and checks that nothing is left. A release can't be made from a
build that fails any of that. By hand:

```sh
cd desktop && npm ci && npm run dist                    # for the system you are on
sh packaging/build-linux-widgets.sh packages            # everything else; needs fpm, rpmbuild, bsdtar, makensis
docker run --rm -v "$PWD/packages:/p:ro" -v "$PWD/packaging:/t:ro" fedora sh /t/try-packages.sh /p
```

To try a widget without a key or a network, `node tools/pretend-shulgo.mjs` is a ShulGo with made-up
shuls in it. Point the widget's API address at `http://localhost:8099/api/v1`.

`jewbuntu/install.sh` still installs the GNOME half from a checkout, for one person, with no
administrator; `./install.sh --uninstall` takes it out.

Nothing is code-signed yet, so a Mac or Windows PC warns the first time.
[shulgo.com/download](https://shulgo.com/download) says what to choose.

**WordPress**

Copy `wordpress/shulgo-minyanim` into `wp-content/plugins`, switch it on, then put
`[shulgo_times shul="your-shul"]` in a page.

## Linking it to ShulGo

Choose **Link this computer** in the widget. It shows a short code; approve it at
[shulgo.com/link](https://shulgo.com/link), on a phone or anywhere you are signed in. That gives the
widget a key of its own, which you can take back at any time at
[your devices](https://shulgo.com/account/devices). A key from ShulGo can be pasted into Settings instead.

The key is never kept in GSettings or dconf, and never reaches a renderer process. It lives in a file
only you can read — `~/.config/jewbuntu/shulgo.conf` on Linux, `shulgo.conf` in the app's data
directory on macOS — and `SHULGO_API_KEY` in the environment overrides it, so a test run needn't touch
the saved one.

One honest limit: **mikvaos need a first-party key.** mikvah.org's terms restrict that data, so the
keys the public form issues light up minyanim, events and zmanim, but not the mikvaos tab.

## When ShulGo can't be reached

The last good answer is written down, and shown again under a friendly strip saying you're offline or
ShulGo isn't answering, with the time it was taken. Countdowns keep ticking. A 4xx — a bad key, a
forbidden tab — is never papered over with stale data, because that would hide a real answer. If
nothing has been saved yet you get a resting state rather than an error.

This was tried on a real desktop with the network pulled out, and both halves recovered on their own
when it came back.

## Licence

Not settled yet. Until it is, treat this as "all rights reserved": you can read it, and you can build
and run it for yourself, but nothing here grants you the right to redistribute it.

The WordPress plugin's own header declares GPL-2.0-or-later, because WordPress.org requires it, and a
GNOME Shell extension has to be GPL-compatible to go on extensions.gnome.org. So a GPL licence is the
likely answer — but it hasn't been chosen, and this file won't pretend otherwise.

## Where this comes from

The code is developed inside ShulGo's own (private) repository and mirrored out here. Issues and
patches are welcome; they may take a detour on the way in.
