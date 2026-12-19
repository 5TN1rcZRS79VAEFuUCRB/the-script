#!/usr/bin/env bash
#
# the-script: recreates this desktop (MangoWC with the Noctalia shell, set up for games) on an Arch
# Linux machine. Run as your normal user (it calls sudo where it needs root):  ./install.sh
# Safe to re-run; anything it would overwrite is backed up first.

set -euo pipefail
cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"

DO_PACKAGES=1
WITH_STEAM=0

usage() {
	cat <<'EOF'
Usage: ./install.sh [options]

  --steam         also install Steam (needs the [multilib] repo enabled in
                  /etc/pacman.conf) and the matching 32-bit graphics libraries
  --no-packages   skip the pacman step
  -h, --help      this text
EOF
}

while [ $# -gt 0 ]; do
	case "$1" in
	--steam)       WITH_STEAM=1 ;;
	--no-packages) DO_PACKAGES=0 ;;
	-h|--help)     usage; exit 0 ;;
	*)             echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
	esac
	shift
done

say()  { printf '\n==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "run this as your normal user, not root (it uses sudo where needed)"
command -v pacman >/dev/null || die "this installer is for Arch Linux (pacman not found)"
command -v sudo   >/dev/null || die "sudo is required"

BACKUP="$HOME/.desktop-backup/$(date +%Y%m%d-%H%M%S)"
REPLACED=()

backup_if_different() { # dest src
	local dest=$1 src=$2 rel
	if [ -e "$dest" ] && ! cmp -s "$src" "$dest"; then
		rel=${dest#"$HOME"/}
		mkdir -p "$BACKUP/$(dirname "$rel")"
		cp -a "$dest" "$BACKUP/$rel"
		REPLACED+=("$rel")
	fi
}

place() { # src dest
	local src=$1 dest=$2 mode=644
	[ -x "$src" ] && mode=755
	backup_if_different "$dest" "$src"
	install -Dm"$mode" "$src" "$dest"
}

# Moves a file or folder of this user's into the backup, for things the-script no longer installs.
retire() { # path...
	local p rel
	for p in "$@"; do
		[ -e "$p" ] || [ -L "$p" ] || continue
		rel=${p#"$HOME"/}
		mkdir -p "$BACKUP/$(dirname "$rel")"
		mv "$p" "$BACKUP/$rel"
		REPLACED+=("$rel")
	done
}

# Root-owned files: an existing different one is kept next to it as .bak-<date>.
sudo_place() { # src dest
	local mode=644
	[ -x "$1" ] && mode=755
	cmp -s "$1" "$2" 2>/dev/null && return
	[ -e "$2" ] && sudo cp -a "$2" "$2.bak-$(date +%Y%m%d-%H%M%S)"
	sudo install -Dm"$mode" "$1" "$2"
	echo "Installed $2"
}

add_pam_line() { # file type line: put line after the file's last "type" line, unless it has one for that module
	local module tmp
	module=$(awk '{print $3}' <<<"$3")
	sudo grep -qE "^$2[[:space:]].*$module" "$1" 2>/dev/null && return 0
	sudo test -e "$1" || return 0
	tmp=$(mktemp)
	sudo awk -v t="$2" -v l="$3" '{ a[NR] = $0; if ($1 == t) last = NR }
		END { for (i = 1; i <= NR; i++) { print a[i]; if (i == last) print l } if (!last) print l }' "$1" > "$tmp"
	sudo cp -a "$1" "$1.bak-$(date +%Y%m%d-%H%M%S)"
	sudo install -m644 "$tmp" "$1"
	rm -f "$tmp"
	echo "Added to $1: $3"
}


# ---------------------------------------------------------------- passwordless sudo
# the-script-update re-runs this installer unattended when a commit is pushed, so its sudo calls
# cannot ask for a password. This makes the user root-equivalent without one: anything running as
# this user, and anyone who can push to the repo, gets root. Undo: sudo rm /etc/sudoers.d/10-the-script
SUDOERS=/etc/sudoers.d/10-the-script
if ! sudo test -e "$SUDOERS"; then
	say "Passwordless sudo for $(id -un) (lets the-script-update run this installer unattended)"
	tmp="$(mktemp)"
	echo "$(id -un) ALL=(ALL) NOPASSWD: ALL" > "$tmp"
	sudo visudo -cqf "$tmp" && sudo install -m440 "$tmp" "$SUDOERS"
	rm -f "$tmp"
fi
# The same rule under its name from niri-script, removed once the new one is in place.
sudo test -e "$SUDOERS" && sudo rm -f /etc/sudoers.d/10-niri-update

# ---------------------------------------------------------------- packages
listed() { sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$1" | grep -v '^$'; }
# Of the packages named, those packages.txt does not list (an old desktop's leftovers never take one of ours).
not_listed() { local l p; l=$(listed packages.txt); for p in "$@"; do grep -qx "$p" <<<"$l" || echo "$p"; done; }
# Of the packages named, those nothing else installed still needs (safe to remove together).
unneeded() {
	[ $# -gt 0 ] || return 0
	python3 - "$@" <<'EOF'
import subprocess, sys
cands = set(sys.argv[1:])
info = subprocess.run(["pacman", "-Qi", *cands], capture_output=True, text=True).stdout
req, name = {}, None
for line in info.splitlines():
    if line.startswith("Name"):
        name = line.split(":", 1)[1].strip()
    elif line.startswith("Required By") and name:
        v = line.split(":", 1)[1].split()
        req[name] = set() if v == ["None"] else set(v)
while True:
    drop = {p for p in cands if req.get(p, set()) - cands}
    if not drop:
        break
    cands -= drop
for p in sorted(cands):
    print(p)
EOF
}
if [ "$DO_PACKAGES" -eq 1 ]; then
	say "Installing packages (sudo password may be requested)"
	mapfile -t PKGS < <(listed packages.txt)
	# Only packages not installed yet. Naming an installed one to `pacman -S` upgrades it alone (a
	# partial upgrade), and --noconfirm even overrides IgnorePkg: that pulled a pinned xorg-server
	# forward and Xorg then crashed in the amdgpu driver. Upgrades stay with pacman -Syu.
	mapfile -t MISSING < <(pacman -T "${PKGS[@]}" || true)
	[ ${#MISSING[@]} -eq 0 ] || sudo pacman -S --noconfirm "${MISSING[@]}"
fi

# ---------------------------------------------------------------- leftovers from niri-script
# This repo was niri-script, a niri desktop, before it became the-script. Its scripts, services and
# autostart are retired into the backup folder (a niri session still running keeps working until you
# log out). Its niri, waybar and dunst settings in ~/.config stay where they are, unused.
MIGRATED=0
if [ -e "$HOME/.local/state/niri-script-installed" ] || [ -L "$HOME/.local/share/niri-script" ]; then
	say "Retiring niri-script's scripts and services"
	MIGRATED=1
	systemctl --user disable --now niri-update.timer niri-steam-overlay.path 2>/dev/null || true
	retire "$HOME"/.config/systemd/user/niri-{update.timer,steam-overlay.path,steam-overlay.service}
	retire "$HOME"/.local/bin/{dmenu,niri-audio,niri-down,niri-mouse,niri-net,niri-place,niri-power,niri-status,niri-tray,niri-todo,niri-update,niri-steam-overlay}
	retire "$HOME/.local/share/Anki2/addons21/niri_todo"
	rm -f "$HOME/.local/share/niri-script" "$HOME/.local/state/niri-script-installed"
	[ -e /etc/udev/rules.d/70-niri-mouse-dpi.rules ] && sudo rm -f /etc/udev/rules.d/70-niri-mouse-dpi.rules
	# niri-script's updater, which ran this, then flags niri to restart once idle. Without its helper
	# scripts a restarted niri has no bar, so the flags are cleared once it has set them.
	if [ -n "${XDG_RUNTIME_DIR:-}" ]; then
		systemd-run --user --collect -q --on-active=60 /usr/bin/rm -f \
			"$XDG_RUNTIME_DIR/niri-restart-session" "$XDG_RUNTIME_DIR/dwm-restart-session" || true
	fi
fi
# niri-update.service may be the unit running this installer. Removing its file now would make the
# daemon-reload below forget it is a oneshot, and systemd would kill this run on the default 90s start
# timeout. So it waits for a run that it did not start.
[ "$(systemctl --user show -p ActiveState --value niri-update.service 2>/dev/null)" = activating ] \
	|| retire "$HOME/.config/systemd/user/niri-update.service"
# niri itself and the packages only its session used. Not while a niri session is running.
NIRI_PKGS=(niri xwayland-satellite waybar dunst bemenu-wayland bemenu)
mapfile -t NIRI_HAVE < <(pacman -Qq "${NIRI_PKGS[@]}" 2>/dev/null || true)
if [ ${#NIRI_HAVE[@]} -gt 0 ] && ! pgrep -x niri >/dev/null; then
	say "Removing niri"
	sudo pacman -Rs --noconfirm "${NIRI_HAVE[@]}" || warn "could not remove niri; run: sudo pacman -Rs ${NIRI_HAVE[*]}"
fi

# ---------------------------------------------------------------- leftovers from AeroThemePlasma
# the-script was a Windows 7-style KDE Plasma desktop (AeroThemePlasma) before GNOME and plain Plasma.
# A machine that never left the Windows 7 desktop loses its add-ons here; Plasma goes below.
# aeroshell-libplasma-git stands in for libplasma, so libplasma replaces it (--ask=4: yes to the conflict).
AERO_PKGS=(aeroshell-libplasma-git aeroshell-workspace-git aeroshell-kwin-components-git aeroshell-smod-git
	aerothemeplasma-desktop-git aerothemeplasma-sounds-git aerothemeplasma-icons-git uac-polkit-agent-git
	ttf-selawik millennium kvantum)
mapfile -t AERO_HAVE < <(pacman -Qq "${AERO_PKGS[@]}" 2>/dev/null || true)
AERO=0
if [ ${#AERO_HAVE[@]} -gt 0 ]; then
	say "Removing AeroThemePlasma (Plasma stays)"
	AERO=1
	retire "$HOME"/.config/autostart/x-atpootb.desktop \
		"$HOME"/.local/share/plasma/plasmoids/io.gitgud.wackyideas.seventasks \
		"$HOME/.local/share/plasma/look-and-feel/authui7-dark" "$HOME/.local/share/color-schemes/Windows7AeroDark.colors" \
		"$HOME"/.config/Kvantum/{Windows7AeroDark,Windows7AeroKWin} "$HOME/.local/share/icons/Windows 7 Aero" \
		"$HOME/.local/share/wallpapers/windows7-harmony.jpg" "$HOME/.config/fontconfig/conf.d/50-segoe-ui-selawik.conf" \
		"$HOME/.local/share/Steam/millennium/themes/the-script"
	sudo rm -f /etc/sddm.conf.d/10-win7.conf /etc/pacman.d/hooks/element-msn-icon.hook
	# Element's own icon file still had Windows Live Messenger's icon copied over it, and on some machines a
	# NoExtract line in pacman.conf kept updates from replacing it. Without that line, reinstalling the
	# same version puts Element's icon back; if a newer one is out, that update does it instead.
	sudo sed -i '\|^NoExtract *= *usr/lib/element/build/icon.png$|d' /etc/pacman.conf
	sudo rm -f /usr/lib/element/build/icon.png.orig
	if pacman -Qkk element-desktop 2>&1 | grep -q 'build/icon.png' \
		&& [ "$(pacman -Q element-desktop | cut -d' ' -f2)" = "$(pacman -Si element-desktop 2>/dev/null | awk '/^Version/ {print $3}')" ]; then
		sudo pacman -S --noconfirm element-desktop >/dev/null || warn "could not restore Element's icon"
	fi
	if printf '%s\n' "${AERO_HAVE[@]}" | grep -qx aeroshell-libplasma-git; then
		sudo pacman -S --noconfirm --ask=4 libplasma || warn "could not put libplasma back in place of aeroshell-libplasma-git"
	fi
	mapfile -t AERO_HAVE < <(pacman -Qq "${AERO_PKGS[@]}" 2>/dev/null || true)
	if [ ${#AERO_HAVE[@]} -gt 0 ] && ! sudo pacman -Rs --noconfirm "${AERO_HAVE[@]}"; then
		warn "could not remove AeroThemePlasma; run: sudo pacman -Rs ${AERO_HAVE[*]}"
	fi
fi

# ---------------------------------------------------------------- leftovers from the first GNOME
# the-script was GNOME once before, with a ThinkPad look (gray folders, red accent, square title bars for
# KeePassXC and OBS through X11). Those leftovers go.
retire "$HOME"/.local/share/applications/{org.keepassxc.KeePassXC,com.obsproject.Studio}.desktop \
	"$HOME"/.local/share/backgrounds/{arch.svg,thinkpad.svg,thinkpad-20-dark.png,thinkpad-20-light.png}
rm -rf "$HOME/.local/share/icons/Adwaita-ThinkPad"   # made by install.sh, not yours
for f in "$HOME"/.config/gtk-{3,4}.0/gtk.css; do
	grep -q 'ThinkPad' "$f" 2>/dev/null && retire "$f"
done
rm -f "$HOME"/.local/state/the-script-{gnome-first-run,gnome-librewolf-dash,gnome-app-folders,gnome-app-folders-3,kde-pending}
sudo rm -f /etc/udev/rules.d/70-dwm-mouse-dpi.rules
systemctl --user disable --now display-wake.service >/dev/null 2>&1 || true
retire "$HOME/.local/bin/display-wake" "$HOME/.config/systemd/user/display-wake.service"

# ---------------------------------------------------------------- leftovers from KDE Plasma
# the-script was KDE Plasma before LXQt. Its login script, taskbar widget and settings files go now (a
# running Plasma keeps what it loaded until you log out). Plasma's own packages, SDDM and other desktops'
# leftovers (openbox, the X server from the dwm days) are removed by a run with no Plasma running:
# the-script-mango starts one at the first Mango login. SDDM goes once it isn't the login screen in use
# (after a restart into GDM). Settings of the removed apps in ~/.config stay, unused.
retire "$HOME/.local/bin/the-script-plasma" "$HOME/.config/autostart/the-script-plasma.desktop" \
	"$HOME/.local/share/plasma/plasmoids/local.todo" "$HOME/.local/share/plasma/plasmoids/local.niritodo" \
	"$HOME"/.local/share/applications/{kdesystemsettings,org.kde.kwrite}.desktop \
	"$HOME/.config/autostart/todo-lxqt.desktop" "$HOME/.icons/Adwaita-cursors"
rm -f "$HOME"/.local/state/the-script-plasma-*
# Plasma's GTK colors (gtk.css importing colors.css) would keep GTK apps in Breeze's.
for f in "$HOME"/.config/gtk-{3,4}.0/gtk.css; do
	grep -q 'colors.css' "$f" 2>/dev/null && retire "$f" "${f%/*}/colors.css"
done

KDE_PENDING="$HOME/.local/state/the-script-remove-kde"
mapfile -t KDE_PKGS < <({ pacman -Qgq plasma kde-applications 2>/dev/null
	printf '%s\n' plasma-desktop plasma-workspace kwin systemsettings plasma-nm plasma-pa plasma5support powerdevil \
		bluedevil kscreen breeze breeze-gtk breeze-cursors kde-gtk-config sddm-kcm \
		xdg-desktop-portal-kde dolphin konsole kate gwenview spectacle kdialog openbox obconf-qt \
		xorg-server xorg-xinit xf86-video-amdgpu xf86-video-ati xf86-video-intel xf86-video-nouveau \
		xf86-video-vesa xf86-video-fbdev xf86-input-libinput xf86-input-evdev
	systemctl is-active -q sddm 2>/dev/null || echo sddm; } | sort -u | xargs -r pacman -Qq 2>/dev/null || true)
mapfile -t KDE_PKGS < <(not_listed "${KDE_PKGS[@]}")
if [ ${#KDE_PKGS[@]} -gt 0 ] && pgrep -x plasmashell >/dev/null; then
	say "Plasma is running: it is removed after you log into Mango"
	mkdir -p "${KDE_PENDING%/*}" && touch "$KDE_PENDING"
elif [ ${#KDE_PKGS[@]} -gt 0 ]; then
	say "Removing Plasma, SDDM and other desktops' leftovers"
	# What packages.txt lists stays even where Plasma pulled it in first.
	mapfile -t keep < <(pacman -Qq $(listed packages.txt) 2>/dev/null || true)
	[ ${#keep[@]} -eq 0 ] || sudo pacman -D -q --asexplicit "${keep[@]}" >/dev/null
	# Only what nothing else installed still needs.
	mapfile -t KDE_PKGS < <(unneeded "${KDE_PKGS[@]}")
	if [ ${#KDE_PKGS[@]} -gt 0 ]; then
		if ! sudo pacman -Rs --noconfirm "${KDE_PKGS[@]}"; then
			warn "could not remove Plasma; run: sudo pacman -Rs ${KDE_PKGS[*]}"
			notify-send -u critical "the-script: Plasma was not removed" "Run: sudo pacman -Rs ${KDE_PKGS[*]}" 2>/dev/null || true
		fi
	fi
	if ! pacman -Qq sddm >/dev/null 2>&1; then   # SDDM's files from the-script
		sudo rm -f /etc/sddm.conf.d/{10-the-script,20-the-script-scale}.conf /usr/local/share/the-script/sddm-background.jpg \
			/usr/share/sddm/themes/breeze/theme.conf.user
		sudo rmdir -p --ignore-fail-on-non-empty /etc/sddm.conf.d /usr/share/sddm/themes/breeze 2>/dev/null || true
	fi
	# Done once SDDM (and the X server only it needed) is gone too; until then each login tries again.
	if pacman -Qq sddm >/dev/null 2>&1; then touch "$KDE_PENDING"; else rm -f "$KDE_PENDING"; fi
fi

# With Plasma gone, its apps' settings and caches (and niri's, foot's and Kvantum's) move to the backup
# folder.
if ! pacman -Qq plasma-workspace >/dev/null 2>&1; then
	retire "$HOME"/.config/{baloofilerc,dolphinrc,kaccessrc,kactivitymanagerdrc,kactivitymanagerd-statsrc,kate,kate-externaltoolspluginrc} \
		"$HOME"/.config/{katerc,katevirc,kcminputrc,kconf_updaterc,KDE,kded5rc,kded6rc,kdedefaults,kdeglobals,kde-mimeapps.list} \
		"$HOME"/.config/{kglobalshortcutsrc,konsolerc,konsolesshconfig,krunnerrc,kscreenlockerrc,ksmserverrc,ktimezonedrc} \
		"$HOME"/.config/{kuriikwsfilterrc,kwalletrc,kwinrc,kwinrulesrc,plasma-localerc,plasmanotifyrc,plasmaparc,plasmashellrc} \
		"$HOME"/.config/{powerdevilrc,spectaclerc,xsettingsd,session,Kvantum,niri,kxkbrc,ksplashrc,gtkrc,gtkrc-2.0} \
		"$HOME"/.config/plasma-*-appletsrc "$HOME/.gtkrc-2.0" \
		"$HOME"/.local/share/{baloo,color-schemes,dolphin,kactivitymanagerd,kate,klipper,konsole,krunnerstaterc,kwalletd} \
		"$HOME"/.local/share/{plasma,sddm,kxmlgui5,knewstuff3,niri}
	rm -rf "$HOME"/.cache/{plasma*,kwin,krunner*,ksycoca6*,ksvg-elements*,dolphin,konsole,kate,org.kde.*,kioexec,icon-cache.kcache}
fi

# ---------------------------------------------------------------- leftovers from LXQt
# the-script was LXQt on labwc (the ClassicDark look) before Hyprland. Its scripts, themes and autostart
# entries go now (a running LXQt keeps what it loaded until you log out). LXQt's packages, labwc (with
# the-script's patched builds of them) and their apps are removed by a run with no LXQt running:
# the-script-mango starts one at the first Mango login. Their settings move to the backup folder then.
retire "$HOME"/.local/bin/{the-script-lxqt,start-menu-prime,audio-menu,audio-status,battery-text,todo-count,todo-menu} \
	"$HOME"/.config/autostart/{the-script-lxqt,steam-overlay-scale}.desktop \
	"$HOME/.local/share/themes/ClassicDark" "$HOME/.local/share/lxqt/themes/ClassicDark"
rm -rf "$HOME/.local/state/the-script-seeds"
LXQT_PENDING="$HOME/.local/state/the-script-remove-lxqt"
mapfile -t LXQT_PKGS < <({ pacman -Qgq lxqt 2>/dev/null
	printf '%s\n' lxqt-session lxqt-wayland-session labwc lxqt-panel lxqt-config lxqt-qtplugin lxqt-themes \
		lxqt-globalkeys lxqt-notificationd lxqt-policykit lxqt-powermanagement lxqt-runner \
		xdg-desktop-portal-lxqt xdg-desktop-portal-wlr pcmanfm-qt qterminal featherpad lximage-qt pavucontrol-qt \
		mate-icon-theme swaybg swaylock wtype wlrctl
	} | sort -u | xargs -r pacman -Qq 2>/dev/null || true)
mapfile -t LXQT_PKGS < <(not_listed "${LXQT_PKGS[@]}")
if [ ${#LXQT_PKGS[@]} -gt 0 ] && pgrep -x lxqt-session >/dev/null; then
	say "LXQt is running: it is removed after you log into Mango"
	mkdir -p "${LXQT_PENDING%/*}" && touch "$LXQT_PENDING"
elif [ ${#LXQT_PKGS[@]} -gt 0 ]; then
	say "Removing LXQt and labwc"
	# What packages.txt lists stays even where LXQt pulled it in first.
	mapfile -t keep < <(pacman -Qq $(listed packages.txt) 2>/dev/null || true)
	[ ${#keep[@]} -eq 0 ] || sudo pacman -D -q --asexplicit "${keep[@]}" >/dev/null
	mapfile -t LXQT_PKGS < <(unneeded "${LXQT_PKGS[@]}")
	if [ ${#LXQT_PKGS[@]} -gt 0 ] && ! sudo pacman -Rs --noconfirm "${LXQT_PKGS[@]}"; then
		warn "could not remove LXQt; run: sudo pacman -Rs ${LXQT_PKGS[*]}"
		notify-send -u critical "the-script: LXQt was not removed" "Run: sudo pacman -Rs ${LXQT_PKGS[*]}" 2>/dev/null || true
	fi
	rm -f "$LXQT_PENDING"
	retire "$HOME"/.config/{lxqt,labwc,pcmanfm-qt,qterminal.org,featherpad,lximage-qt,pavucontrol-qt}
fi
rm -rf "$HOME"/.cache/the-script-build-mutter.*   # the patched mutter's leftover build folders
sudo rm -f /etc/greetd/lxqt-session

# ---------------------------------------------------------------- leftovers from Hyprland
# the-script was Hyprland with Noctalia and its own Super overview (Quickshell) before GNOME. Its
# settings and scripts go (Noctalia, greetd and foot are part of the Mango desktop again, so they stay).
retire "$HOME"/.config/{hypr,quickshell,mako} "$HOME/.local/share/the-script-plugins" \
	"$HOME"/.local/bin/{the-script-session,the-script-displays,the-script-login,todo-pick} \
	"$HOME/.config/systemd/user/the-script-session.target" "$HOME/.cache/the-script/noctalia-colors.json"
mapfile -t HYPR_PKGS < <(pacman -Qq hyprland hyprland-guiutils hyprpm quickshell xdg-desktop-portal-hyprland \
	hyprpolkitagent hypridle hyprlock mako greetd-tuigreet thunar mousepad imv pavucontrol \
	xorg-xrandr xorg-xdpyinfo blueman network-manager-applet 2>/dev/null || true)
mapfile -t HYPR_PKGS < <(not_listed "${HYPR_PKGS[@]}")
if [ ${#HYPR_PKGS[@]} -gt 0 ] && ! pgrep -x Hyprland >/dev/null; then
	say "Removing Hyprland's leftovers"
	mapfile -t HYPR_PKGS < <(unneeded "${HYPR_PKGS[@]}")
	if [ ${#HYPR_PKGS[@]} -gt 0 ] && ! sudo pacman -Rs --noconfirm "${HYPR_PKGS[@]}"; then
		warn "could not remove Hyprland; run: sudo pacman -Rs ${HYPR_PKGS[*]}"
	fi
fi
rm -f "$HOME/.local/state/the-script-remove-hyprland"

# ---------------------------------------------------------------- leftovers from GNOME
# the-script was GNOME (plain, with a to-do list on the top bar) before Mango. Its scripts, extensions and
# the to-do list go now; a running GNOME keeps what it loaded until you log out. School work is on the
# school calendar (on arch-server) instead. The to-do data in ~/.local/share/dwm-todo stays, unused.
pkill -f '/\.local/bin/todo daemon' 2>/dev/null || true
systemctl --user disable --now display-wake.service >/dev/null 2>&1 || true
retire "$HOME"/.local/bin/{the-script-gnome,todo,todo-bar,display-wake} \
	"$HOME"/.config/autostart/{the-script-gnome,todo}.desktop \
	"$HOME/.config/systemd/user/display-wake.service" \
	"$HOME/.local/share/Anki2/addons21/todo" \
	"$HOME"/.local/share/gnome-shell/extensions/{plain,todo,volume-percent}@the-script \
	"$HOME/.local/share/dbus-1/services/org.gnome.Settings.service"
rm -f "$HOME"/.local/state/the-script-gnome-* "${XDG_RUNTIME_DIR:-/nonexistent}"/todo-*
sudo rm -f /usr/local/libexec/settings-pointer-speed
# GNOME itself, GDM and the patched mutter. Not while GNOME is running: then after the first Mango login
# (the-script-mango runs this installer again).
GNOME_PENDING="$HOME/.local/state/the-script-remove-gnome"
mapfile -t GNOME_PKGS < <(pacman -Qq gnome-shell gdm mutter mutter-debug mutter-devkit mutter-docs gnome-session \
	gnome-control-center gnome-settings-daemon xdg-desktop-portal-gnome gnome-shell-extension-appindicator \
	gnome-console gnome-shell-extensions 2>/dev/null || true)
mapfile -t GNOME_PKGS < <(not_listed "${GNOME_PKGS[@]}")
if [ ${#GNOME_PKGS[@]} -gt 0 ] && pgrep -x gnome-shell >/dev/null; then
	say "GNOME is running: it is removed after you log into Mango"
	mkdir -p "${GNOME_PENDING%/*}" && touch "$GNOME_PENDING"
elif [ ${#GNOME_PKGS[@]} -gt 0 ]; then
	say "Removing GNOME and GDM"
	mapfile -t keep < <(pacman -Qq $(listed packages.txt) 2>/dev/null || true)
	[ ${#keep[@]} -eq 0 ] || sudo pacman -D -q --asexplicit "${keep[@]}" >/dev/null
	mapfile -t GNOME_PKGS < <(unneeded "${GNOME_PKGS[@]}")
	if [ ${#GNOME_PKGS[@]} -gt 0 ] && ! sudo pacman -Rs --noconfirm "${GNOME_PKGS[@]}"; then
		warn "could not remove GNOME; run: sudo pacman -Rs ${GNOME_PKGS[*]}"
		notify-send -u critical "the-script: GNOME was not removed" "Run: sudo pacman -Rs ${GNOME_PKGS[*]}" 2>/dev/null || true
	fi
	pacman -Qq gdm >/dev/null 2>&1 || sudo rm -f /etc/dconf/db/gdm.d/90-the-script-no-suspend /etc/dconf/profile/gdm
	rm -f "$GNOME_PENDING"
	retire "$HOME/.local/share/gnome-shell" "$HOME/.config/monitors.xml"
fi

# ---------------------------------------------------------------- dotfiles + scripts
say "Installing config files and scripts into $HOME"
# Noctalia is restarted below only when its service file changes: a restart hides the bar for a moment,
# and every window on screen resizes into the space and back.
NOCTALIA_CHANGED=0
cmp -s home/.config/systemd/user/noctalia.service "$HOME/.config/systemd/user/noctalia.service" || NOCTALIA_CHANGED=1
# Color files Noctalia writes from the wallpaper: mango's and foot's configs include them, so they exist
# (empty until Noctalia fills them) before those configs are placed.
for f in .config/mango/noctalia.conf .config/foot/themes/noctalia; do
	[ -e "$HOME/$f" ] || install -Dm644 /dev/null "$HOME/$f"
done
# qt5ct and qt6ct use Noctalia's colors. Written once per machine (an older desktop's settings go to the
# backup folder); after that their own settings windows are yours.
for v in qt5ct qt6ct; do
	conf="$HOME/.config/$v/$v.conf"
	[ -e "$HOME/.local/state/the-script-$v" ] && continue
	mkdir -p "$HOME/.local/state" && touch "$HOME/.local/state/the-script-$v"
	[ -e "$conf" ] && { mkdir -p "$BACKUP/.config/$v" && cp -a "$conf" "$BACKUP/.config/$v/"; }
	mkdir -p "${conf%/*}"
	printf '[Appearance]\ncolor_scheme_path=%s/.config/%s/colors/noctalia.conf\ncustom_palette=true\nicon_theme=Adwaita\nstyle=Fusion\n' \
		"$HOME" "$v" > "$conf"
done
while IFS= read -r -d '' f; do
	place "$f" "$HOME/${f#home/}"
done < <(find home -type f -print0)
systemctl --user daemon-reload 2>/dev/null || true

# The greeter starts Mango without a login shell, so ~/.bash_profile never runs for the desktop and
# terminals miss ~/.local/bin (claude, ccb, the-script's tools). Put it on PATH in ~/.bashrc too.
grep -qs 'the-script: ~/.local/bin on PATH' "$HOME/.bashrc" ||
	printf '\n# the-script: ~/.local/bin on PATH (claude, ccb, the-script tools)\ncase ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac\n' >> "$HOME/.bashrc"

# Black hole wallpapers the-script set for a few minutes.
rm -f "$HOME"/.local/share/wallpapers/{black-hole,nasa-black-hole}.png

# Plasma's GTK settings (Breeze title-bar buttons, a Breeze settings.ini) override the dark Adwaita look.
retire "$HOME"/.config/gtk-{3,4}.0/{window_decorations.css,assets,settings.ini}

# ---------------------------------------------------------------- Mango + Noctalia
# Mango's settings are ~/.config/mango/config.conf (keys at the top); the-script-mango runs at every login
# (monitors on the first one, dark style, wallpaper). Noctalia is a user service that mango-session.target
# (which mango starts itself) pulls in.
say "Mango and Noctalia"
systemctl --user enable noctalia.service >/dev/null 2>&1 || warn "could not enable noctalia.service"
# Mango with the-script's patch (pkg/mangowm): drag a window to a screen edge to split the screen with
# the one used before it. the-script-update rebuilds it after an Arch update replaces it with the stock
# one. A running session keeps the Mango it started with until you log out.
if [ "$DO_PACKAGES" -eq 1 ]; then
	./pkg/build-patched.sh || warn "could not build the patched Mango; run: $PWD/pkg/build-patched.sh"
fi
if [ -n "${MANGO_INSTANCE_SIGNATURE:-}" ]; then
	"$HOME/.local/bin/the-script-mango" || warn "could not apply the desktop settings; they apply at the next login"
	if [ "$NOCTALIA_CHANGED" -eq 1 ]; then
		systemctl --user restart noctalia.service || warn "could not restart Noctalia"
	fi
fi

# mouse-dpi reads the DPI from a Razer or Endgame Gear mouse through this udev rule.
sudo_place etc/udev/rules.d/70-mouse-dpi.rules /etc/udev/rules.d/70-mouse-dpi.rules
sudo udevadm control --reload && sudo udevadm trigger --subsystem-match=hidraw \
	|| warn "could not reload udev rules; mouse-dpi reads the DPI after a reboot"

# The login screen: greetd with Noctalia's greeter. It takes over at the next boot; a running session is
# left alone. --force replaces the display-manager link GDM (or SDDM) holds.
say "Login screen: greetd with the Noctalia greeter"
if command -v noctalia-greeter-session >/dev/null; then
	tmp=$(mktemp)
	cat > "$tmp" <<'EOF'
# From the-script: the Noctalia greeter, which starts the desktop you pick (Mango).
[terminal]
vt = 1

[default_session]
command = "/usr/bin/noctalia-greeter-session"
user = "greeter"
EOF
	sudo_place "$tmp" /etc/greetd/config.toml
	rm -f "$tmp"
	# The greeter's own setup, once: a pam_systemd line for greetd and its settings in /var/lib/noctalia-greeter.
	if ! sudo test -e /var/lib/noctalia-greeter/greeter.toml; then
		sudo /usr/share/noctalia-greeter/setup_greeter_system.sh >/dev/null || warn "could not set up the Noctalia greeter"
	fi
	# The password typed at the login screen also unlocks the login keyring, so Noctalia, Brave, Element
	# and the rest stop asking for it after every login (GDM did this; greetd needs the lines added). It
	# works while the keyring's password is the login password; the passwd line keeps them the same.
	if [ -e /usr/lib/security/pam_gnome_keyring.so ]; then
		add_pam_line /etc/pam.d/greetd auth 'auth       optional     pam_gnome_keyring.so'
		add_pam_line /etc/pam.d/greetd session 'session    optional     pam_gnome_keyring.so auto_start'
		add_pam_line /etc/pam.d/passwd password 'password   optional     pam_gnome_keyring.so'
	fi
	# Noctalia may copy the wallpaper and colors to the login screen without asking for the password
	# each time (a polkit rule for exactly that).
	if sudo noctalia-greeter passwordless-sync status "$(id -un)" 2>/dev/null | grep -q ': not enabled'; then
		sudo noctalia-greeter passwordless-sync enable "$(id -un)" >/dev/null \
			|| warn "the login screen's colors will ask for your password to update"
	fi
	if ! systemctl is-enabled -q greetd 2>/dev/null; then
		sudo systemctl enable --force greetd || warn "could not enable greetd; run: sudo systemctl enable --force greetd"
	fi
else
	warn "noctalia-greeter is not installed; the login screen is unchanged"
fi

# arch-server is a server: it never suspends. Masking the sleep targets stops every suspend and
# hibernate, whoever asks (Noctalia's idle settings included). Undo: sudo systemctl unmask sleep.target ...
if [ "$(cat /etc/hostname)" = arch-server ]; then
	say "arch-server: never suspend"
	sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target \
		suspend-then-hibernate.target >/dev/null 2>&1 || warn "could not turn off suspend"
fi

# arch-server: the monitor turns off 1 minute after the lock screen goes idle (never while unlocked).
# Noctalia merges every .toml in ~/.config/noctalia; a key press or mouse move turns it back on.
NOCTALIA_HOST_TOML="$HOME/.config/noctalia/arch-server.toml"
if [ "$(cat /etc/hostname)" = arch-server ]; then
	say "arch-server: monitor off on the lock screen"
	cat >"$NOCTALIA_HOST_TOML" <<'EOF'
# Written by the-script's install.sh on arch-server only; changes here are overwritten.
# Monitor off 60 s after the lock screen goes idle; timeout = 0 means never while unlocked.
[idle.behavior.screen-off]
action = "screen_off"
enabled = true
timeout = 0
locked_timeout = 60
EOF
else
	rm -f "$NOCTALIA_HOST_TOML"
fi

# ---------------------------------------------------------------- Brave
# Brave replaced LibreWolf on 2026-12-09: YouTube stopped playing after ~40 seconds in LibreWolf (and
# in other privacy-hardened Firefox builds), on every machine.
say "Brave"
# Brave is not in Arch's repositories: brave-update builds Brave's own AUR package, now and daily
# after this (brave-update.timer), since pacman -Syu does not update it.
"$HOME/.local/bin/brave-update" || warn "could not install or update Brave; run: brave-update"
systemctl --user enable --now brave-update.timer >/dev/null 2>&1 || warn "could not enable brave-update.timer"
if command -v brave >/dev/null; then
	# Settings every profile gets: no Rewards, Wallet, VPN, AI chat, news or usage reports; passwords
	# stay in KeePassXC (whose extension is installed by policy); notification and location requests
	# blocked; Brave quits with its last window, so history-cleaner can run. The recommended ones (ask
	# where to save downloads, no bookmarks bar) can be changed in Brave's settings.
	sudo_place brave/policies.json /etc/brave/policies/managed/the-script.json
	sudo_place brave/policies-recommended.json /etc/brave/policies/recommended/the-script.json
	# The Always-visible extension; ~/.config/brave-flags.conf has Brave load it from here.
	for f in brave/always-visible/*; do
		sudo_place "$f" "/usr/local/share/the-script/brave/always-visible/${f##*/}"
	done
	# KeePassXC-Browser in Brave talks to KeePassXC through this file (KeePassXC's own "Brave" switch
	# in its browser settings writes the same one, and counts the browser as on when the file is there).
	NM="$HOME/.config/BraveSoftware/Brave-Browser/NativeMessagingHosts/org.keepassxc.keepassxc_browser.json"
	[ -e "$NM" ] || install -Dm644 brave/keepassxc-native-host.json "$NM"
	# Once: LibreWolf's bookmarks and history, or at the next login if a browser is open now.
	"$HOME/.local/bin/brave-import-librewolf" || warn "could not copy LibreWolf's bookmarks and history into Brave"
	# Links opened from other programs (chat apps, the terminal) go to Brave.
	{ xdg-settings set default-web-browser brave-browser.desktop &&
		xdg-mime default brave-browser.desktop text/html x-scheme-handler/http x-scheme-handler/https; } \
		|| warn "could not make Brave the default browser; run: xdg-settings set default-web-browser brave-browser.desktop"
fi

# LibreWolf's leftovers. Its folder (~/.config/librewolf) stays as a backup of its logins and history.
sudo rm -f /etc/pacman.d/hooks/librewolf-policies.hook /usr/local/libexec/librewolf-policies \
	/usr/local/share/the-script/librewolf-policies.json
retire "$HOME/.local/bin/librewolf-import-firefox"
if pacman -Qq librewolf >/dev/null 2>&1 && command -v brave >/dev/null; then
	if pgrep -x librewolf >/dev/null; then
		# Not while it is open; the-script-mango has the updater run this again once it is closed.
		touch "$HOME/.local/state/the-script-remove-librewolf"
		echo "LibreWolf is open; it is removed after it closes (or at the next login)"
	elif sudo pacman -Rs --noconfirm librewolf >/dev/null; then
		sudo rm -rf /etc/librewolf/policies
		rm -f "$HOME/.local/state/the-script-remove-librewolf"
	else
		warn "could not remove LibreWolf; run: sudo pacman -Rs librewolf"
	fi
else
	rm -f "$HOME/.local/state/the-script-remove-librewolf"
fi
# At the login screen and on a text console (Ctrl+Alt+F2) nothing else turns the monitors off.
# console-idle keeps them off while it is blanked (a DisplayPort monitor's hotplug on going to sleep
# would light the console again).
say "Login screen and console: monitors off after 10 minutes idle"
# The Windows 7 desktop copied Windows Live Messenger's icon over Element's own window icon, and on
# machines where that desktop was already gone when the fix above came, it stayed. Reinstalling the same
# version puts Element's icon back (a newer version does it at the next update instead).
if [ "$(sha256sum /usr/lib/element/build/icon.png 2>/dev/null | cut -c1-16)" = 447b418f54deec6d ] \
	&& [ "$(pacman -Q element-desktop | cut -d' ' -f2)" = "$(pacman -Si element-desktop 2>/dev/null | awk '/^Version/ {print $3}')" ]; then
	sudo pacman -S --noconfirm element-desktop >/dev/null || warn "could not restore Element's icon"
fi
# Element's tray icon fills its whole square, so it looked bigger than the others in the tray.
sudo_place usr/local/libexec/element-tray-icon /usr/local/libexec/element-tray-icon
sudo_place etc/pacman.d/hooks/element-tray-icon.hook /etc/pacman.d/hooks/element-tray-icon.hook
[ -e /usr/lib/element/build/icon.png ] && { sudo /usr/local/libexec/element-tray-icon || warn "could not shrink Element's tray icon"; }

sudo_place etc/systemd/system/console-blank.service /etc/systemd/system/console-blank.service
# Restarting console-idle lights the monitors if they are parked (and restarts its idle timer), so only
# do it when its script or unit changed; the update runs this installer all the time.
console_idle_sum() { cat /usr/local/libexec/console-idle /etc/systemd/system/console-idle.service 2>/dev/null | sha256sum; }
console_idle_before=$(console_idle_sum)
sudo_place usr/local/libexec/console-idle /usr/local/libexec/console-idle
sudo_place etc/systemd/system/console-idle.service /etc/systemd/system/console-idle.service
# The udev rule before it turned the monitor off again on each hotplug, which with the login screen
# on the console made a DisplayPort monitor wake every ~30 s.
if [ -e /etc/udev/rules.d/90-console-reblank.rules ]; then
	sudo rm -f /etc/udev/rules.d/90-console-reblank.rules /usr/local/libexec/console-reblank
	sudo udevadm control --reload || true
fi
sudo systemctl daemon-reload
sudo systemctl enable console-blank.service console-idle.service >/dev/null 2>&1 || warn "could not enable console-blank.service and console-idle.service"
sudo systemctl restart console-blank.service || warn "could not start console-blank.service; it runs at the next boot"
if [ "$(console_idle_sum)" != "$console_idle_before" ] || ! systemctl is-active --quiet console-idle.service; then
	sudo systemctl restart console-idle.service || warn "could not start console-idle.service; it runs at the next boot"
fi

# ---------------------------------------------------------------- old site blocklist
# the-script used to block sites in /etc/hosts with a daily timer; undo that where it was installed.
if [ -e /etc/systemd/system/the-script-blocklist.timer ] || grep -q '^# >>> the-script blocklist' /etc/hosts; then
	say "Removing the old site blocklist"
	sudo systemctl disable --now the-script-blocklist.timer >/dev/null 2>&1 || true
	sudo rm -f /etc/systemd/system/the-script-blocklist.service /etc/systemd/system/the-script-blocklist.timer \
		/usr/local/libexec/the-script-blocklist /usr/local/share/the-script/blocked-hosts \
		/usr/local/share/the-script/allowed-hosts /var/lib/the-script/blocklist-hosts
	sudo systemctl daemon-reload
	sudo sed -i '/^# >>> the-script blocklist/,/^# <<< the-script blocklist/d' /etc/hosts
	sudo sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' /etc/hosts
fi

# ---------------------------------------------------------------- local hostnames (mDNS)
# Avahi announces this machine as <hostname>.local, and nss-mdns lets ssh, ping, etc.
# look up other machines' .local names. Adds mdns_minimal to the hosts: line only once.
say "mDNS: .local hostnames"
if [ -e /usr/lib/libnss_mdns_minimal.so.2 ]; then
	if ! grep -q '^hosts:.*mdns' /etc/nsswitch.conf; then
		sudo cp -a /etc/nsswitch.conf "/etc/nsswitch.conf.bak-$(date +%Y%m%d-%H%M%S)"
		sudo sed -Ei '/^hosts:/s/ (resolve|files)/ mdns_minimal [NOTFOUND=return] \1/' /etc/nsswitch.conf
	fi
	sudo systemctl enable --now avahi-daemon \
		|| warn "could not start avahi; run: sudo systemctl enable --now avahi-daemon"
else
	warn "nss-mdns is not installed; skipping .local hostnames"
fi

# ---------------------------------------------------------------- printing (HP DeskJet 2800, Canon MX920)
# Each printer is reached by its mDNS name, so a new IP from the router does not break it, and is
# added only if its queue is missing. Each queue takes the name CUPS gives the discovered printer,
# which hides CUPS's own auto-made entry from print dialogs: that entry can fail (for the HP:
# 'Bad device URI "://"'), and a dialog that remembered it sent jobs nowhere.
# HP DeskJet 2800 (the default): driverless (IPP Everywhere). CUPS reads the printer's attributes
# while adding it, so it must be on; if it is off, run install.sh again once it is.
# Canon MX920: its driverless setup fails (its firmware leaves out the attributes CUPS needs, "PPD
# creation failed"), so it uses Gutenprint's driver, which needs no printer to add.
say "Printing: CUPS, the HP DeskJet 2800 and the Canon MX920"
if command -v lpadmin >/dev/null; then
	sudo systemctl enable --now cups || warn "could not start CUPS; run: sudo systemctl enable --now cups"
	# Only real queues: "lpstat -p NAME" also succeeds for a printer CUPS has merely discovered.
	has_queue() { lpstat -v 2>/dev/null | grep -q "^device for $1:"; }
	if ! has_queue HP_DeskJet_2800_series_E2CA90; then
		sudo lpadmin -p HP_DeskJet_2800_series_E2CA90 -E -v ipp://HP28C5C8E2CA90.local/ipp/print -m everywhere \
			&& lpoptions -d HP_DeskJet_2800_series_E2CA90 >/dev/null \
			|| warn "could not add the HP DeskJet 2800 (is it on and on this Wi-Fi?); run install.sh again once it is"
	fi
	if ! has_queue Canon_MX920_series; then
		sudo lpadmin -p Canon_MX920_series -E -v ipp://488E78000000.local/ipp/print -m gutenprint.5.3://bjc-MX920-series/expert \
			|| warn "could not add the MX920 printer; run the lpadmin line above by hand to see why"
	fi
else
	warn "cups is not installed; skipping the printer"
fi

# ---------------------------------------------------------------- Tailscale + ssh arch-server
say "Tailscale and ssh arch-server"
# ~/.ssh/config stays this machine's own file; the repo's host entries come in through an Include.
SSH_INCLUDE='Include ~/.ssh/config.d/*.conf'
touch "$HOME/.ssh/config" && chmod 600 "$HOME/.ssh/config"
if ! grep -qxF "$SSH_INCLUDE" "$HOME/.ssh/config"; then
	if [ -s "$HOME/.ssh/config" ]; then sed -i "1i $SSH_INCLUDE" "$HOME/.ssh/config"; else echo "$SSH_INCLUDE" > "$HOME/.ssh/config"; fi
fi
if command -v tailscale >/dev/null; then
	sudo systemctl enable --now tailscaled || warn "could not start tailscaled; run: sudo systemctl enable --now tailscaled"
	tailscale status >/dev/null 2>&1 || warn "Tailscale is not logged in yet; run once: sudo tailscale up"
fi

# ---------------------------------------------------------------- Syncthing (KeePassXC sync)
# Only the service is set up here. Device keys and the folder/device pairing live in
# ~/.local/state/syncthing and are never in this repo; pair devices at http://127.0.0.1:8384.
say "Syncthing: start now and at every login"
if command -v syncthing >/dev/null; then
	systemctl --user enable --now syncthing \
		|| warn "could not start syncthing; after logging in run: systemctl --user enable --now syncthing"
else
	warn "syncthing is not installed; skipping"
fi

# ---------------------------------------------------------------- auto-update
# the-script-update.timer pulls this clone every 5 minutes and re-runs this installer on new commits.
say "Auto-update: pull and reinstall on new commits"
ln -sfn "$PWD" "$HOME/.local/share/the-script"
systemctl --user enable --now the-script-update.timer \
	|| warn "could not start the auto-update timer; after logging in run: systemctl --user enable --now the-script-update.timer"

# ---------------------------------------------------------------- bedtime
# Bedtime (off from 9:30 PM to 6:30 AM) was turned off for good on 2026-11-19: stop it and remove its files.
systemctl --user disable --now bedtime.service >/dev/null 2>&1 || true
rm -rf "$HOME/.local/bin/bedtime" "$HOME/.config/systemd/user/bedtime.service" "$HOME/.config/systemd/user/bedtime.service.d"
systemctl --user daemon-reload >/dev/null 2>&1 || true

# presence told arch-server when this computer was in use, for working out a sleep schedule. Done now.
systemctl --user disable --now presence.service >/dev/null 2>&1 || true
retire "$HOME/.local/bin/presence" "$HOME/.config/systemd/user/presence.service"
rm -rf "$HOME/.local/state/presence"
if pacman -Qq swayidle >/dev/null 2>&1; then   # only presence used it
	sudo pacman -Rs --noconfirm swayidle >/dev/null || warn "could not remove swayidle; run: sudo pacman -Rs swayidle"
fi

# ---------------------------------------------------------------- history cleaner
# Deletes porn sites from Brave's history, cookies and closed tabs each time it closes (its files
# can only be changed safely then), and at login. Nothing is blocked.
say "History cleaner: porn sites removed from Brave's history when it closes"
systemctl --user enable history-cleaner.service >/dev/null 2>&1 || warn "could not enable history-cleaner.service"
if [ -n "${WAYLAND_DISPLAY:-}" ] || systemctl --user -q is-active graphical-session.target 2>/dev/null; then
	systemctl --user restart history-cleaner.service || warn "could not start history-cleaner; run: systemctl --user restart history-cleaner"
fi

# ---------------------------------------------------------------- cc-bench (removed)
# The Claude Code model/effort benchmark (ccb, ccbench, cc-bench.timer) is gone: its timer is stopped,
# its scripts and units retired, its status line and SessionStart hook taken out of
# ~/.claude/settings.json, and its data in ~/.local/share/cc-bench deleted.
systemctl --user disable --now cc-bench.timer >/dev/null 2>&1 || true
retire "$HOME/.local/bin/ccb" "$HOME/.local/bin/ccbench" \
	"$HOME/.config/systemd/user/cc-bench.service" "$HOME/.config/systemd/user/cc-bench.timer"
systemctl --user daemon-reload >/dev/null 2>&1 || true
rm -rf "$HOME/.local/share/cc-bench"
if [ -f "$HOME/.claude/settings.json" ]; then
	python3 - "$HOME/.claude/settings.json" <<'EOF' || warn "could not take cc-bench out of ~/.claude/settings.json"
import json, os, sys
p = sys.argv[1]
d = json.load(open(p))
before = json.dumps(d, sort_keys=True)
if "ccbench" in (d.get("statusLine") or {}).get("command", ""):
    del d["statusLine"]
hooks = d.get("hooks", {})
ss = [e for e in hooks.get("SessionStart", [])
      if not any("ccbench" in h.get("command", "") for h in e.get("hooks", []))]
if ss:
    hooks["SessionStart"] = ss
else:
    hooks.pop("SessionStart", None)
if not hooks:
    d.pop("hooks", None)
if json.dumps(d, sort_keys=True) != before:
    with open(p + ".tmp", "w") as f:
        json.dump(d, f, indent=2)
        f.write("\n")
    os.replace(p + ".tmp", p)
EOF
fi

# ---------------------------------------------------------------- Steam overlay scale
# Steam's in-game overlay ignores the display scale (tiny at 4K). overlay-scale.so (pkg/overlay-scale)
# is preloaded into Steam and its games by the Steam launcher entry the-script-mango writes, and fixes
# the scale in memory. It replaces steam-overlay-scale, which patched Steam's overlay library on disk:
# Steam refuses to start games when that library's signature doesn't match ("Corrupt file signature").
say "Steam overlay: follow the display scale"
mkdir -p "$HOME/.local/lib"
if [ ! "$HOME/.local/lib/overlay-scale.so" -nt pkg/overlay-scale/overlay-scale.c ]; then
	gcc -O2 -shared -fPIC -o "$HOME/.local/lib/overlay-scale.so.tmp" pkg/overlay-scale/overlay-scale.c \
		&& mv "$HOME/.local/lib/overlay-scale.so.tmp" "$HOME/.local/lib/overlay-scale.so" \
		|| warn "could not build overlay-scale.so (is gcc installed?)"
fi
systemctl --user disable --now steam-overlay-scale.path >/dev/null 2>&1 || true
retire "$HOME/.local/bin/steam-overlay-scale" "$HOME"/.config/systemd/user/steam-overlay-scale.{path,service}
# Put back the 4 bytes steam-overlay-scale changed, so Steam's own copies match their signatures again.
python3 -I - "$HOME"/.local/share/Steam/{ubuntu12_64,steamrt64}/gameoverlayrenderer.so <<'EOF2' || true
import os, re, sys
for p in sys.argv[1:]:
    try:
        d = bytearray(open(p, "rb").read())
    except OSError:
        continue
    for m in re.finditer(rb"\x48\xb8(....)\xff\xff\xff\xff", d, re.S):
        tail = d[m.end():m.end() + 0x80]
        if m.group(1) != b"\0\0\0\0" and re.search(rb"\xc7[\x87\x83]....\x00\x00\x00\x40\x48\x89[\x87\x83]|\x48\x89\x87\x04\x01\x00\x00", tail, re.S):
            d[m.start(1):m.end(1)] = b"\0\0\0\0"
            open(p + ".tmp", "wb").write(d)
            os.chmod(p + ".tmp", 0o755)
            os.replace(p + ".tmp", p)
            print("restored Steam's", p)
            break
EOF2

# ---------------------------------------------------------------- OBS replay buffer (removed)
# Desktops used to start OBS hidden at login with a replay buffer, saved by Alt+F10 (obs-clip). That
# is gone: its autostart, shortcut and script are retired, and a running replay OBS is closed. OBS
# itself and its settings stay.
retire "$HOME/.config/autostart/obs-replay.desktop" "$HOME/.local/share/applications/obs-clip.desktop" "$HOME/.local/bin/obs-clip"
pkill -f '^/usr/bin/obs --profile Discord --collection Discord --startreplaybuffer' 2>/dev/null || true

# ---------------------------------------------------------------- git identity
# GitHub noreply address, so commits work and push without exposing an email.
say "git: commit name and email"
git config --global user.name 5TN1rcZRS79VAEFuUCRB
git config --global user.email 327155685+5TN1rcZRS79VAEFuUCRB@users.noreply.github.com

# ---------------------------------------------------------------- Steam (optional)
if [ "$WITH_STEAM" -eq 1 ]; then
	say "Steam"
	if ! grep -q '^\[multilib\]' /etc/pacman.conf; then
		warn "[multilib] is not enabled in /etc/pacman.conf. Uncomment the [multilib] section"
		warn "(and its Include line), run 'sudo pacman -Sy', then rerun with --steam."
	else
		gpu="$(lspci 2>/dev/null | grep -Ei 'vga|3d' || true)"
		libs=()
		case "$gpu" in
		*[Nn][Vv][Ii][Dd][Ii][Aa]*) libs+=(lib32-nvidia-utils) ;;
		*AMD*|*ATI*|*Radeon*)      libs+=(lib32-vulkan-radeon) ;;
		*Intel*)                   libs+=(lib32-vulkan-intel) ;;
		esac
		[ ${#libs[@]} -gt 0 ] || warn "unrecognised GPU; you may be asked to pick a 32-bit Vulkan driver"
		sudo pacman -S --needed --noconfirm "${libs[@]}" steam
	fi
fi

# ---------------------------------------------------------------- done
say "Done"
# the-script-update compares this with the pulled commit to know whether to install again.
mkdir -p "$HOME/.local/state"
git rev-parse HEAD > "$HOME/.local/state/the-script-installed"
# Hand edits to these files are gone from the live copies; copy back into the repo any worth keeping.
if [ ${#REPLACED[@]} -gt 0 ]; then
	warn "these files differed from the repo and were replaced or removed (old copies in $BACKUP):"
	printf '  ~/%s\n' "${REPLACED[@]}" >&2
fi
# The clone used to be called niri-script; it takes the repo's name (the updater follows the link).
if [ "$(basename "$PWD")" = niri-script ] && [ ! -e "$(dirname "$PWD")/the-script" ]; then
	mv "$PWD" "$(dirname "$PWD")/the-script" && ln -sfn "$(dirname "$PWD")/the-script" "$HOME/.local/share/the-script" \
		&& echo "Moved this clone to $(dirname "$PWD")/the-script"
fi
# Installed by the-script-update from another desktop: say that a restart switches over.
if { [ "$MIGRATED" -eq 1 ] || [ "$AERO" -eq 1 ] || [ -e "$GNOME_PENDING" ] || [ -e "$KDE_PENDING" ] || [ -e "$LXQT_PENDING" ]; } \
	&& [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -z "${MANGO_INSTANCE_SIGNATURE:-}" ]; then
	notify-send -u critical "the-script is installed" "Restart to switch to Mango (pick Mango on the login screen)." 2>/dev/null || true
fi
cat <<EOF

Next steps:
  1. Restart. The Noctalia login screen comes up; pick Mango and log in. Coming from GNOME (or an older
     desktop), the first Mango login removes it in the background (a notification says if that fails).
  2. Tap Super to search for apps, Alt+Tab to switch windows, Super+Enter a terminal, Super+B the
     browser. Every key is listed at the top of ~/.config/mango/config.conf.
  3. Monitors: the first login picks each one's best mode and a scale (125% laptop/1440p, 150% 4K);
     change them in ~/.config/mango/monitors.conf. Games see the screen's real pixels at any scale.
  4. NVIDIA card? Install the driver yourself first (e.g. 'sudo pacman -S nvidia-open'),
     since the right package depends on your GPU and kernel. It is not part of this repo.
EOF
