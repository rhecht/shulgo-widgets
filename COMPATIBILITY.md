# ShulGo at a glance on the desktop — what runs where

A web page can't put text in the taskbar or menu bar. Each build below is a small program for one kind of desktop,
all on the same public API (`/api/v1/next`, `/api/v1/zmanim`) with a key from "Link this computer". Each asks
ShulGo every 15 minutes at most, keeps the last answer, counts down locally, and says how old the times are when
offline. None writes files on ShulGo's server.

| Desktop | Build | Where it shows | How it was tried |
|---|---|---|---|
| macOS 12+ (Intel, Apple silicon) | [`desktop/`](desktop) (Electron) | Menu bar: the next minyan's time as text; click for the list and zmanim | In daily use |
| Windows 10 / 11 (64-bit, 32-bit, ARM) | [`desktop/`](desktop) (Electron) | Notification area icon, tooltip and window | Every build installs the 64-bit one, starts it and uninstalls it. The 32-bit and ARM ones are only built |
| **Windows 7 SP1, 8, 8.1** | [`windows-tray/`](windows-tray) (PowerShell 2 + .NET 3.5, built in) | Notification area icon; tooltip = next minyan and minutes to go; right-click list; a window to pick a day | Every build installs, uses and uninstalls it, on a current Windows. Not yet on a real Windows 7. Needs TLS 1.2 (.NET 4.5+ or KB3140245) |
| GNOME 45+ (Ubuntu 24.04+, Fedora, Debian 13+, Jewbuntu) | [`jewbuntu/`](jewbuntu) | Top bar text and menu, and a window | On GNOME 50 and 51. Every build installs and uninstalls the package on five distributions |
| KDE, Cinnamon, MATE, LXQt, Budgie and other trays | [`desktop/`](desktop) (64-bit) or [`shulgo-xfce/`](shulgo-xfce) | Tray icon | LXQt, Mint and Cutefish, with Jewbuntu. Not KDE |
| Xfce / old 32-bit hardware (e.g. Pentium III, 256 MB) | [`shulgo-xfce/`](shulgo-xfce) (Python 3 + GTK3) | System tray + popup | On a Pentium III in emulation. Every build installs and uninstalls the package on five distributions |
| Ubuntu 7.10 (Jewbuntu Classic) | [`shulgo-gtk2/`](shulgo-gtk2) (Python 2.5 + PyGTK) | Notification area | On Ubuntu 7.10. Needs Jewbuntu Classic's own curl to reach shulgo.com |

**Taskbar text itself:** only the macOS menu bar and the GNOME top bar show live text. Windows shows an icon whose
tooltip and menu hold the times (Windows doesn't let programs write text into the taskbar).

## Not supported, and the fallback

- **Windows XP / Vista, macOS before 10.13, very old browsers:** no TLS 1.2, so they can't reach shulgo.com safely
  (we won't weaken the site's security for them). Fallback: a phone, or ShulGo's phone line (GO-2-SHUL).
- **Any computer with a browser but nothing installable:** bookmark `https://shulgo.com/next`. It's a plain page that
  works without JavaScript, or pin it as the browser's home page.
