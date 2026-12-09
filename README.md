# the-script

One command that sets up my Arch Linux desktop: the MangoWC compositor with the Noctalia shell, colors
taken from the wallpaper, and every window full size. Tap Super to search and Alt+Tab to switch. It also
sets up Brave, KeePassXC with Syncthing, Tailscale and printing, and keeps itself up to date.

## Install

On Arch, as a normal user with `sudo`:

```sh
sudo pacman -S --needed git
git clone https://github.com/5TN1rcZRS79VAEFuUCRB/the-script.git
cd the-script
./install.sh
```

Then restart, and log in from the Noctalia login screen. If the machine had GNOME before, the first login
removes it in the background. Leftovers from older versions of this repo get cleaned up as well.

| Option | What it does |
| --- | --- |
| `--steam` | Also install Steam and its 32-bit graphics libraries (needs `[multilib]` in `/etc/pacman.conf`) |
| `--no-packages` | Skip installing packages |

Running it again is safe: any file it would overwrite is copied to `~/.desktop-backup/<timestamp>/`
first.

## Keys

| Action | Keys |
| --- | --- |
| Search for apps, files, math, emoji | tap `Super` |
| Switch windows | `Alt+Tab`, `Alt+Shift+Tab` |
| Two windows side by side | drag a title bar to the left or right edge; drag it back to the middle for full size |
| Move a window from anywhere in it | `Super` + drag |
| Close | `Super+Q`, `Alt+F4` |
| Fullscreen, float | `Super+F`, `Super+Space` |
| See all windows | `Super+Tab` |
| Resize a floating window | `Super` + right-drag |
| Terminal, files, browser | `Super+Enter`, `Super+E`, `Super+B` |
| Lock, power menu | `Super+L`, `Super+Escape` |
| Clipboard history | `Super+V` |
| Screenshot | `Print` (all monitors), `Super+Shift+S` (a region) |

The desktop has one workspace, and windows open full size with no gaps or outlines. The full list of
keys is at the top of `~/.config/mango/config.conf`. Put your own changes in
`~/.config/mango/local.conf`, which the-script never touches.

## What it sets up

- Desktop
  - MangoWC, built with a small patch (`pkg/mangowm/`) that adds the drag-to-edge split and makes
    Alt+Tab work from fullscreen windows. `pkg/build-patched.sh` rebuilds it whenever Arch updates
    Mango.
  - Noctalia: the bar, launcher, notifications, control center, lock screen and login screen (greetd).
  - foot (terminal), Files, Text Editor and Image Viewer.
- Look
  - A 12-hour clock, and bigger terminal text than foot's default.
  - Colors come from the wallpaper and follow it if you change it. They cover the bar, the lock and login
    screens, the terminal, GTK and Qt apps, and the Alt+Tab switcher.
  - The wallpaper is a photo by Antoine Lamielle (see License).
  - Unused launchers are hidden from search.
- Display
  - At the first login, each monitor gets its best resolution and refresh rate, at 125% scale on a laptop
    or 1440p screen and 150% on 4K. You can change this in `~/.config/mango/monitors.conf`.
  - Games and other X11 apps still get the screen's real resolution.
  - Steam's in-game overlay is scaled to match (`steam-overlay-scale`, which runs again after Steam
    updates; 64-bit games only).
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
  - `ccb`/`ccbench` compare Claude Code models and effort levels on your own sessions. They only run
    where Claude Code is installed; see `ccbench --help`.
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
Hyprland and GNOME again before moving to MangoWC.

## License

The scripts and configuration are under the GPL v3.0 or later (see `LICENSE`). The wallpaper
(`home/.local/share/wallpapers/the-script.jpg`) is Antoine Lamielle's photo [from Wikimedia
Commons](https://commons.wikimedia.org/wiki/File:2017-04_Circumpolar_trails_sunset_at_La_Hague_lighthouse.jpg),
under CC BY-SA 4.0, cropped to 3840x2160.
