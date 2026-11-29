# the-script

A one-command setup for my Arch Linux desktop: MangoWC, a light Wayland compositor, with the
Noctalia shell (bar, launcher, notifications, control center, lock screen), dark, and set up so games see
the screen's real resolution. Windows open full size; tap Super to search for an app, Alt+Tab to switch. LibreWolf,
KeePassXC, Syncthing, Tailscale and printing set up. Desktop only: nothing from the media server is in here.

## Quick start

On an Arch machine with a normal user that has `sudo`, and a network connection:

```sh
sudo pacman -S --needed git        # if you don't have it yet
git clone https://github.com/5TN1rcZRS79VAEFuUCRB/the-script.git
cd the-script
./install.sh
```

Then restart: the Noctalia login screen (greetd) comes up; pick Mango and log in. On a machine that had
GNOME, the first Mango login removes GNOME, GDM and the patched mutter in the background (a notification
says if it fails). Older desktops' leftovers from earlier versions of this repo (Plasma, LXQt, Hyprland,
niri, AeroThemePlasma) go too.

Games: Mango gives X11 apps (everything through Proton) the screen's real pixels at any scale
(`xwayland_ignore_scale`), so at 150% on 4K a game sees 3840x2160, with no patched compositor; X11 apps
get the scale as a DPI (`Xft.dpi`) instead.

### Options

| Option | What it does |
| --- | --- |
| `--steam` | Also install Steam plus the matching 32-bit graphics libraries. Needs `[multilib]` enabled in `/etc/pacman.conf`. |
| `--no-packages` | Skip the pacman step. |

Re-running the installer is safe. Anything it would overwrite is copied to
`~/.desktop-backup/<timestamp>/` first.

Display scale: the-script-mango sets it once per machine, at the first Mango login: each monitor at its
best resolution and refresh rate, 125% on a laptop or a 1440p monitor, 150% on 4K. Change it in
`~/.config/mango/monitors.conf` (Mango reloads it when you save).

## What gets installed

| Piece | Where it goes |
| --- | --- |
| MangoWC (the compositor: full-size windows, Alt+Tab switcher), Noctalia (bar, launcher, notifications, control center for Wi-Fi/Bluetooth/audio, lock screen, polkit prompts), greetd with the Noctalia greeter (login screen), foot (terminal), Files, Text Editor, Image Viewer | packages (`packages.txt`) |
| MangoWC rebuilt with the-script's patch (`pkg/mangowm/monocle-drag-split.patch`, built from Arch's own recipe by `pkg/build-patched.sh`): drag a window to the left or right edge to split the screen with the window used before it, and Alt+Tab out of fullscreen windows. After an Arch update brings the stock Mango, the-script-update builds the patched one again within minutes (it takes seconds); the new one runs from your next login | `pkg/`, installed as the `mangowm` package |
| Mango's settings: keys (listed at the top of the file), look, one workspace, floating dialogs. Your own additions go in `~/.config/mango/local.conf`, which the-script never touches | `~/.config/mango/config.conf` |
| `the-script-mango`, at every login: the monitors' modes and scale (first login only, see above), dark style for GTK apps, the wallpaper (first login only), Steam's overlay scale, and once, removes the desktop this machine had before | `~/.local/bin/the-script-mango` (run by `exec_once` in Mango's config) |
| Noctalia as a user service, started with the Mango session | `~/.config/systemd/user/noctalia.service` |
| The bar: full width, flat, without a workspace indicator (Noctalia's own settings window still changes anything, and wins) | `~/.config/noctalia/the-script.toml` |
| Colors made from the wallpaper (change it in Noctalia and they follow) for the bar, panels, lock and login screens, terminal, GTK apps, Qt apps that use the system palette, and the Alt+Tab switcher | `~/.config/noctalia/the-script.toml`, `~/.config/foot/foot.ini`, `~/.config/environment.d/50-the-script.conf`, `~/.config/qt{5,6}ct/` |
| The login screen: greetd running the Noctalia greeter | `/etc/greetd/config.toml` (needs sudo) |
| Wallpaper: star trails over La Hague lighthouse at sunset, by Antoine Lamielle ([Wikimedia Commons](https://commons.wikimedia.org/wiki/File:2017-04_Circumpolar_trails_sunset_at_La_Hague_lighthouse.jpg), CC BY-SA 4.0), cropped to 3840x2160 | `~/.local/share/wallpapers/the-script.jpg` |
| `mouse-dpi`: measures a mouse's real DPI as you slide it 10 cm along a ruler, next to the DPI it is set to (read from a Razer or Endgame Gear mouse), to compare two mice set alike | `~/.local/bin/mouse-dpi`, `/etc/udev/rules.d/70-mouse-dpi.rules` |
| LibreWolf (Firefox with privacy defaults) settings: dark everywhere, tabs in the title bar, no AI or sponsored content, fingerprinting protection that still lets sites see dark mode, and cookies kept when it closes so you stay logged in (`user.js`) | your LibreWolf profile directory |
| Your Firefox profile (bookmarks, history, site logins, open tabs, extensions) copied into LibreWolf once, by `librewolf-import-firefox`; if a browser is open, at the next login instead. The LibreWolf profile it replaces goes to the backup folder. Firefox stays installed until you remove it (`sudo pacman -Rs firefox`) | `~/.config/librewolf/librewolf/` |
| LibreWolf as the default browser, so links from other programs open there | `~/.config/mimeapps.list` |
| LibreWolf extensions: uBlock Origin (comes with LibreWolf) and Violentmonkey, installed by a policy (`policies.json`), which also makes Brave Search the default search engine (Startpage stays available as `@sp`). A policy file in /etc replaces LibreWolf's own, so `librewolf-policies` merges the two, again after each LibreWolf update (a pacman hook) | `/etc/librewolf/policies/`, `/usr/local/libexec/librewolf-policies`, `/etc/pacman.d/hooks/librewolf-policies.hook` (needs sudo) |
| `history-cleaner`: each time LibreWolf closes, and at login, deletes sites on a domain list (refreshed daily) from its history, cookies, site data, search-box entries and recently closed tabs; nothing is blocked. Run `history-cleaner` to clean right away (LibreWolf must be closed) | `~/.local/bin/history-cleaner`, `history-cleaner.service` |
| Always-visible userscript (`librewolf/always-visible.user.js`) — makes pages act focused/visible in the background. Imported into Violentmonkey by hand once (a policy can't seed its scripts) | Violentmonkey |
| The text console (the login screen, Ctrl+Alt+F2) powers the monitors off after 10 minutes without a key press; `console-idle` then switches the outputs off in the kernel until a key is pressed, so a DisplayPort monitor that drops off and comes back as it goes to sleep doesn't wake up again | `/etc/systemd/system/console-blank.service`, `console-idle.service`, `/usr/local/libexec/console-idle` (needs sudo) |
| `.local` hostnames over mDNS (`ssh user@machine.local`): Avahi enabled, `mdns_minimal` added to the `hosts:` line | `/etc/nsswitch.conf` (needs sudo) |
| Printing: CUPS with the HP DeskJet 2800 as the default printer (driverless, reached as `HP28C5C8E2CA90.local`; added once it is on) and the Canon MX920 (Gutenprint driver, since its own driverless mode fails, reached as `488E78000000.local`) | CUPS, `systemctl enable cups` (needs sudo) |
| Syncthing (keeps the KeePassXC database in sync), started now and at every login | `systemctl --user enable syncthing`. Pair devices and share the folder yourself at http://127.0.0.1:8384; keys are never in this repo |
| Auto-update: every 5 minutes `the-script-update.timer` pulls this clone and, on a new commit, re-runs `install.sh`. "Update the-script" (tap Super and search for it) does the same check right away. Failures show a notification (`journalctl --user -u the-script-update`). Needs passwordless sudo, which the installer sets up: anything running as you, and anyone who can push here, gets root | `~/.local/share/applications/the-script-update.desktop`, `~/.local/share/the-script` (link to the clone), `/etc/sudoers.d/10-the-script` (undo: delete it and `systemctl --user disable --now the-script-update.timer`) |
| Steam's in-game overlay follows the display scale (below) | `~/.local/bin/steam-overlay-scale`, `steam-overlay-scale.path` |
| `screenshot [file.png]`: saves a screenshot of every monitor with no dialog (grim) | `~/.local/bin/` |
| cc-bench: finds which Claude Code model and effort work best for you (only where Claude Code is installed; see below) | `~/.local/bin/ccb`, `~/.local/bin/ccbench`, `cc-bench.timer`, the status line and a SessionStart hook in `~/.claude/settings.json` |
| `discord-compress video.mp4 [MB]`: re-encodes a video under Discord's upload limit (10 MB by default) | `~/.local/bin/` |
| git commit name and email (GitHub noreply address) | `~/.gitconfig` (only `user.name` and `user.email`) |
| Tailscale, and `ssh arch-server` over it (no browser login; run `sudo tailscale up` once per machine) | `~/.ssh/config.d/`, `~/.ssh/known_hosts.d/`, plus an `Include` line at the top of your own `~/.ssh/config` |

## Keys

All of them are at the top of `~/.config/mango/config.conf`:

| Action | Keys |
| --- | --- |
| Search: apps, files, calculator, emoji | tap `Super` |
| Switch windows | `Alt+Tab`, `Alt+Shift+Tab` (hold Alt, let go to switch) |
| Two windows side by side | drag one by its title bar to the left or right edge: it takes that half, the window you used before it takes the other. Drag it back to the middle for full size again. `Super` + drag works anywhere in a window |
| Close a window | `Super+Q` or `Alt+F4` |
| Fullscreen, float | `Super+F`, `Super+Space` |
| See every window at once | `Super+Tab` |
| Resize a floating window | `Super` + right-drag |
| Terminal, files, browser | `Super+Enter`, `Super+E`, `Super+B` |
| Lock the screen, power menu | `Super+L`, `Super+Escape` |
| Clipboard history | `Super+V` |
| Screenshot | `Print` (every monitor), `Super+Shift+S` (a region) |

There is one workspace and every window opens full size, edge to edge with no outlines or gaps;
Alt+Tab is how you get around.

## School calendar

School work (Canvas and Schoology assignments, plus your own school to-dos) is on a calendar served by
arch-server over Tailscale, so it opens on the phone and in any browser on the tailnet; it is not part of
this repo (it lives in `/opt/school-cal` on arch-server). The old top-bar to-do list, its points, streak,
Anki count and workouts are gone; its data in `~/.local/share/dwm-todo` stays where it was, unused.

`install.sh` still installs Anki (with `mpv` for card audio). Its `pass_fail` add-on
(`~/.local/share/Anki2/addons21/pass_fail`) hides the Hard and Easy buttons and ignores the `2` and `4`
keys, so reviews are just Again (`1`) or Good (`3`/Space).

## Steam overlay scale

Steam's in-game overlay (Shift+Tab) ignores the display scale, so on a scaled 4K monitor it is drawn
tiny. `steam-overlay-scale` patches one value in Steam's 64-bit overlay library so the overlay uses
the largest monitor's scale. It runs at login, and `steam-overlay-scale.path` runs it again whenever a
Steam update replaces the library. Restart a running game to see the change. 32-bit games are not covered.

## cc-bench (Claude Code model and effort)

Compares Claude Code settings on your own sessions: how good the result was against how much of
your plan it used.

- `ccb` starts Claude Code on the next setting in an even rotation (Sonnet 5.5 high, Opus 5.5 medium,
  high and xhigh). Plain `claude` stays as it is; those sessions are graded too but kept apart from
  the fair comparison. The list is `ARMS` in `ccbench`.
- Usage comes from Claude Code's logs (exact tokens, priced at API rates). The status line shows the
  5-hour and weekly limits and records them, which turns usage into "% of your plan".
- Every 2 hours `cc-bench.timer` has Haiku 5.5 grade each finished session (idle 2 hours) from a
  condensed transcript, without telling it the model or effort: task type, difficulty, outcome,
  quality, efficiency and corrections. Grading costs well under a cent per session.
- `ccbench status` prints a summary; `ccbench report --open` opens the report
  (`~/.local/share/cc-bench/report.html`). Each machine grades its own sessions, then
  `cc-bench.timer` swaps data through arch-server over Tailscale ssh (`ccbench sync` does it by
  hand), so every machine's report, status and rotation cover all machines. A machine that's
  offline just shows the last copy it got.

## Not included on purpose

* **NVIDIA drivers.** The right package depends on your GPU and kernel: install it yourself
  (for example `sudo pacman -S nvidia-open`).
* **GPU/RGB lighting control** (hardware specific).
* **All server software** (Jellyfin, Radarr/Sonarr, Docker, Cloudflare and so on) and any
  passwords or API keys.

## Updating this repo

The installer copies files *from* this repo *to* your home directory. To keep the repo current
after changing your live setup, copy the changed file back into the matching path under
`home/` or `librewolf/` and commit it. Mango reloads its config when the file changes; Noctalia keeps
its own settings (`~/.config/noctalia`), which the-script leaves alone.

History: commit `a8ea1cd` is the last dwm version of this setup, and the repo was `niri-script` (the
niri window manager) before it became `the-script`. Installing the-script over niri-script retires
the niri helper scripts and services into the backup folder; niri's own settings in `~/.config` are
left in place, unused. After that it was a Windows 7-style Plasma desktop (AeroThemePlasma), then plain
GNOME for a few days (from `cf21cfb`), then plain Plasma, then LXQt on labwc (a classic Windows
2000-style look, `6b3af9a` to `433eff4`), then Hyprland with its own Quickshell bar (`34882ed`), then
Hyprland with Noctalia (`e56405c` to `4e66e73`), then GNOME again with a patched mutter for games, and
now MangoWC with Noctalia.

## License

The scripts, configuration and installer in this repository are under the GNU General Public License v3.0 or later (see `LICENSE`).
The wallpaper (`home/.local/share/wallpapers/the-script.jpg`) is Antoine Lamielle's photo, under CC BY-SA 4.0,
cropped and scaled to 3840x2160.
