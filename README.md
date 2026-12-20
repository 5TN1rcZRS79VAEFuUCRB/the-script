# the-script

One command that sets up my Arch Linux desktop: KDE Plasma with a dark theme and every window full size.
Tap Super for the app menu and Alt+Tab to switch. It also sets up Brave, KeePassXC with Syncthing, Tailscale and
printing, and keeps itself up to date.

## Install

On Arch, as a normal user with `sudo`:

```sh
sudo pacman -S --needed git
git clone https://github.com/5TN1rcZRS79VAEFuUCRB/the-script.git
cd the-script
./install.sh
```

Then restart and log in to Plasma. If the machine had an older version of this repo (MangoWC, GNOME or
LXQt), the first login removes that desktop in the background.

| Option | What it does |
| --- | --- |
| `--steam` | Also install Steam and its 32-bit graphics libraries (needs `[multilib]` in `/etc/pacman.conf`) |
| `--no-packages` | Skip installing packages |

Running it again is safe: any file it would overwrite is copied to `~/.desktop-backup/<timestamp>/`
first.

## Keys

| Action | Keys |
| --- | --- |
| App menu (type to search) | tap `Super` |
| Search for apps, files, math, emoji | `Alt+Space` |
| Switch windows | `Alt+Tab`, `Alt+Shift+Tab` |
| Two windows side by side | drag a title bar to the left or right edge, or `Super+Left`, `Super+Right`; drag it back to the middle for full size |
| Move a window from anywhere in it | `Super` + drag |
| Close | `Super+Q`, `Alt+F4` |
| Fullscreen | `Super+F` |
| Make a window smaller, or full size again | `Super+Space` |
| Resize a window that isn't full size | `Super` + right-drag |
| See all windows | `Super+Tab`, `Super+W` |
| Terminal, files, browser | `Super+Enter`, `Super+E`, `Super+B` |
| Lock, power menu | `Super+L`, `Super+Escape` |
| Clipboard history | `Super+V` |
| Screenshot | `Print` (all monitors), `Super+Shift+S` (a region); saved and copied to the clipboard |

Change these, and anything else, in System Settings. the-script sets each of them once, at the first
login, and leaves your changes alone after that.

## What it sets up

- Desktop
  - KDE Plasma on Wayland, with its login screen (Plasma Login Manager), which uses the desktop's monitor
    and mouse settings.
  - New windows open full size. A small KWin script (`the-script-halves`) does the side-by-side pairs:
    put one window on a half and the window used before it takes the other.
  - The taskbar has pinned apps and open windows on the left, and the tray and a 12-hour clock on the right.
  - Konsole (terminal), Dolphin (files), KWrite (text) and Gwenview (images).
- Look
  - Breeze Dark, the black Adwaita cursor, and bigger terminal text.
  - The wallpaper is a photo by Antoine Lamielle (see License).
  - Unused launchers are hidden from search.
- Display
  - At the first login, each monitor gets its best resolution and refresh rate, at 125% scale on a laptop
    or 1440p screen and 150% on 4K. Variable refresh rate (G-SYNC/FreeSync) is on for fullscreen apps only.
  - Steam's in-game overlay is scaled to match, when Steam is started from the app launcher
    (`overlay-scale.so`, preloaded by its launcher entry; Steam's files are not changed).
- Brave
  - Set as the default browser (Super+B), dark with the desktop, with Shields blocking ads and trackers.
  - A policy file turns off Rewards, Wallet, VPN, AI chat, Brave News and usage reports, leaves
    passwords to KeePassXC (its extension is added), and blocks notification and location requests.
  - `brave-update` installs Brave from the AUR and updates it daily, since `pacman -Syu` does not.
  - The Always-visible extension (`brave/always-visible`) keeps background tabs running at full speed.
  - LibreWolf's bookmarks and history are copied in once; LibreWolf is then removed (its folder stays).
  - `history-cleaner` removes sites on a list from the history whenever Brave closes.
- Apps
  - KeePassXC, kept in sync by Syncthing (pair devices yourself at http://127.0.0.1:8384).
  - Element, Proton VPN, and Anki with a pass/fail-only add-on.
- Network
  - Tailscale, with `ssh arch-server` over it (run `sudo tailscale up` once per machine).
  - `.local` hostnames over mDNS.
  - Printing: the HP DeskJet 2800 as the default printer, plus the Canon MX920.
- Updates
  - Every 5 minutes, `the-script-update.timer` pulls this repo and re-runs the installer when there is a
    new commit. You can also search for "Update the-script" to run it right away.
  - The installer sets up passwordless sudo for this. That means anything running as you, and anyone
    who can push to this repo, gets root. To undo it, delete `/etc/sudoers.d/10-the-script` and disable
    the timer.
- Small tools in `~/.local/bin`
  - `screenshot` saves every monitor without a dialog.
  - `discord-compress` shrinks a video to fit Discord's upload limit.
  - `mouse-dpi` measures a mouse's real DPI.
  - `webapp` opens a URL in its own browser window.
- Console
  - The login screen and the text console turn the monitors off after 10 minutes of no key presses or mouse movement (the computer itself doesn't sleep).

Your school calendar isn't in this repo. It runs on arch-server at `/opt/school-cal` and opens on the
tailnet at http://arch-server.tail9ce8cd.ts.net:8080.

## Not included

- NVIDIA drivers: which one you need depends on your GPU (for example `sudo pacman -S nvidia-open`).
- Server software, passwords and API keys.

## Changing it

The installer copies files from `home/`, `etc/`, `usr/` and `brave/` onto the machine. To keep a
change, copy the file back into the repo and commit it. Every machine picks it up within 5 minutes.

History: this setup used dwm (up to `a8ea1cd`), then niri (as `niri-script`), Plasma, GNOME, LXQt,
Hyprland, GNOME again and MangoWC before coming back to Plasma.

## License

The scripts and configuration are under the GPL v3.0 or later (see `LICENSE`). The wallpaper
(`home/.local/share/wallpapers/the-script.jpg`) is Antoine Lamielle's photo [from Wikimedia
Commons](https://commons.wikimedia.org/wiki/File:2017-04_Circumpolar_trails_sunset_at_La_Hague_lighthouse.jpg),
under CC BY-SA 4.0, cropped to 3840x2160.
