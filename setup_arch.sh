#!/bin/bash

# Arch Linux setup script for a fresh install.
#
# This script:
#   - Symlinks dotfiles to ~ using stow (common + arch)
#   - Copies root config files (bluetooth, pacman, vconsole, greetd, pam, systemd)
#   - Installs yay (AUR helper)
#   - Installs packages via pacman/yay
#   - Sets zsh as the default shell
#
# NOTE: Must be bash since it runs on a fresh install before zsh is available.

# Stop at the first failed command. Without this, any failure partway through
# like an unavailable package, a stow conflict, a failed build just scrolls past
# and the script still prints "Setup complete!" at the end, leaving a machine
# that looks set up but isn't. Steps that are expected to fail on a fresh
# install are tolerated explicitly below.
set -eo pipefail
trap 'echo >&2; echo "setup_arch.sh: FAILED at line ${LINENO}: ${BASH_COMMAND}" >&2' ERR

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Create any directories you'll need.
# NOTE: This is important since stow will "fold" directories if they don't already exist.
mkdir -p $HOME/.config
mkdir -p $HOME/.config/noctalia
mkdir -p $HOME/.config/niri
mkdir -p $HOME/.local/state/noctalia
mkdir -p $HOME/.local/bin
mkdir -p $HOME/.local/share
mkdir -p $HOME/Documents
mkdir -p $HOME/Downloads
# ~/.claude must be a real directory, not a folded symlink into this repo --
# Claude Code writes credentials, session history, and project state into it,
# and only settings.json belongs under version control.
mkdir -p $HOME/.claude
# ~/.ssh must be a real directory, not a folded symlink into this repo --
# the bootstrap repo's github_ssh.sh writes a private key into it.
mkdir -p $HOME/.ssh
chmod 700 $HOME/.ssh

# ~/.gitconfig must exist, even empty. The static config is stowed to
# ~/.config/git/config, which git reads as a second global file -- but when
# ~/.gitconfig is absent, `git config --global` and `gh auth setup-git` fall
# back to writing ~/.config/git/config instead, which is a symlink into this
# repo. An empty file here keeps every tool write in $HOME.
touch $HOME/.gitconfig

# Move files in repo to their proper location.
# Symlink config files
sudo pacman -S --needed --noconfirm stow
# --restow (unstow, then stow again) rather than a plain stow: it clears links
# for files that have since been renamed or deleted in the repo, which a plain
# re-stow would leave behind pointing at nothing.
stow --restow -d "$REPO_ROOT/dotfiles" -t ~ common arch
# Copy these root files
sudo mkdir -p /etc/bluetooth
sudo cp $REPO_ROOT/dotfiles/arch_root/etc/bluetooth/input.conf /etc/bluetooth/input.conf
sudo cp $REPO_ROOT/dotfiles/arch_root/etc/pacman.conf /etc/pacman.conf
# Sync package databases after copying pacman.conf (which may enable new repos
# like multilib). -Syu rather than -Sy: syncing without also upgrading leaves
# the system in a partial-upgrade state, where everything installed below links
# against libraries the machine doesn't have yet.
sudo pacman -Syu --noconfirm

# yay
sudo pacman -S --needed --noconfirm base-devel git
if ! command -v yay > /dev/null 2>&1; then
    # yay-bin ships a precompiled binary, so a fresh machine doesn't have to
    # build a Go program first. Built in a temp dir that gets cleaned up rather
    # than a permanent ~/yay, which went stale on every re-run.
    yay_build=$(mktemp -d)
    git clone https://aur.archlinux.org/yay-bin.git "$yay_build"
    (cd "$yay_build" && makepkg -si --noconfirm)
    rm -rf "$yay_build"
fi

# Fonts
sudo pacman -S --needed --noconfirm \
    otf-firamono-nerd \
    terminus-font \
    ttf-cascadia-mono-nerd \
    ttf-gohu-nerd \
    ttf-hack-nerd \
    ttf-inconsolata-go-nerd \
    ttf-jetbrains-mono-nerd \
    ttf-martian-mono-nerd \
    ttf-recursive-nerd \
    ttf-terminus-nerd

# vconsole.conf sets FONT=ter-132b, so it's copied only now that terminus-font
# is installed -- otherwise an initramfs rebuild in between would warn about a
# missing console font.
sudo cp $REPO_ROOT/dotfiles/arch_root/etc/vconsole.conf /etc/vconsole.conf

# Core tools
sudo pacman -S --needed --noconfirm \
    alacritty \
    bat \
    bottom \
    clang \
    coreutils \
    chafa \
    curl \
    diff-pdf \
    direnv \
    fd \
    firefox \
    fzf \
    git \
    git-delta \
    github-cli \
    go \
    hyprpicker \
    jq \
    less \
    lsd \
    lua \
    man-db \
    man-pages \
    neovim \
    nodejs \
    npm \
    nushell \
    postgresql-libs \
    ripgrep \
    tldr \
    tmux \
    tree-sitter-cli \
    uv \
    wget \
    zoxide \
    zsh

# Audio
sudo pacman -S --needed --noconfirm \
    calf \
    easyeffects \
    kconfig \
    lsp-plugins-lv2 \
    mda.lv2 \
    pipewire \
    pipewire-alsa \
    pipewire-pulse \
    wireplumber

# EasyEffects speaker EQ.
#
# The presets and their per-route autoload bindings are stowed from the repo
# (~/.local/share/easyeffects/{output,autoload/output}), but this setting lives
# in EasyEffects' own db, which the app rewrites on every exit to record window
# size and preset-use counters. Stowing that file would mean constant churn in
# the repo, so it gets set here instead.
#
# Without the fallback, EasyEffects keeps the *last loaded* preset when a device
# has no autoload binding, which leaks the speaker EQ onto HDMI/USB/Bluetooth
# outputs. With it, only the built-in "Speakers" route gets the EQ and every
# other output gets the empty "neutral" preset.
#
# NOTE: the autoload bindings are named after this machine's sink --
# alsa_output.pci-0000_00_1f.3.analog-stereo:{Speakers,Headphones}.json. On
# different hardware, or if the audio device enumerates at another PCI address,
# nothing matches and every output silently falls back to "neutral" -- audible
# as the EQ simply not applying. Check `pactl list short sinks` and rename the
# files in dotfiles/arch/.local/share/easyeffects/autoload/output/ to match.
mkdir -p ~/.config/easyeffects/db
kwriteconfig6 --file ~/.config/easyeffects/db/easyeffectsrc \
    --group Window --key outputAutoloadingUsesFallback true
kwriteconfig6 --file ~/.config/easyeffects/db/easyeffectsrc \
    --group Window --key outputAutoloadingFallbackPreset neutral

# Bluetooth
sudo pacman -S --needed --noconfirm \
    bluez \
    bluez-utils

sudo systemctl enable --now bluetooth.service

# Displays
sudo pacman -S --needed --noconfirm \
    brightnessctl

# Printing
sudo pacman -S --needed --noconfirm \
    cups \
    cups-filters

sudo systemctl enable --now cups.service

# Desktop / Wayland (install portal provider before niri)
sudo pacman -S --needed --noconfirm \
    xdg-desktop-portal-gnome
sudo pacman -S --needed --noconfirm \
    niri \
    obsidian \
    polkit-gnome \
    power-profiles-daemon \
    wezterm \
    wl-clipboard \
    xorg-xwayland \
    xwayland-satellite

# Login manager (greetd + Noctalia Greeter on vt1). The greeter discovers
# sessions from /usr/share/wayland-sessions, so niri has to be installed above
# for "Niri" to show up in its picker.
#
# accountsservice is optional and only supplies the user avatar on the login
# screen; the greeter falls back to a generic icon without it.
#
# No tuigreet here. The recovery greeter is greetd-agreety, which comes in as a
# dependency of greetd itself: if the graphical greeter ever fails to come up,
# /etc/greetd/config.toml.agreety.fallback (installed below) is a one-command
# copy from a TTY.
sudo pacman -S --needed --noconfirm \
    accountsservice \
    greetd \
    noctalia-greeter
sudo mkdir -p /etc/greetd
sudo cp $REPO_ROOT/dotfiles/arch_root/etc/greetd/config.toml /etc/greetd/config.toml
sudo cp $REPO_ROOT/dotfiles/arch_root/etc/greetd/config.toml.agreety.fallback \
    /etc/greetd/config.toml.agreety.fallback

# Avatars come over D-Bus from accounts-daemon. The unit is D-Bus activated, so
# enabling it is belt and braces: it makes the daemon available to the greeter
# before anyone has logged in and triggered activation. Tolerated if it fails,
# since a D-Bus-activated unit need not ship an [Install] section, and D-Bus
# activation alone is enough for avatars to work.
sudo systemctl enable accounts-daemon.service \
    || echo "accounts-daemon: no [Install] section; relying on D-Bus activation"

# Greeter state: /var/lib/noctalia-greeter (greeter:greeter 0750) plus baseline
# greeter.toml and sync.toml. noctalia-greeter ships the tmpfiles rule, so this
# only applies it now rather than waiting for the next boot. --setup-system is
# also the documented migration path when the greeter's state format changes,
# and is safe to re-run.
sudo systemd-tmpfiles --create noctalia-greeter.conf
sudo noctalia-greeter-apply-appearance --setup-system

# Our defaults go in last: --setup-system writes a baseline greeter.toml, and
# the greeter reads this file as the greeter account, so it has to be owned by
# that account to be readable inside the 0750 state directory.
sudo install -o greeter -g greeter -m 0644 \
    $REPO_ROOT/dotfiles/arch_root/var/lib/noctalia-greeter/greeter.toml \
    /var/lib/noctalia-greeter/greeter.toml

sudo systemctl enable greetd.service

# Appearance sync: Noctalia pushes its wallpaper, palette, and monitor layout
# into /var/lib/noctalia-greeter so the login screen matches the shell. The
# shell side is [shell.greeter_sync] auto_sync in the noctalia config.
#
# The helper runs as root through pkexec, and its polkit action is auth_admin
# by default -- a password prompt on every wallpaper change. This installs the
# greeter's own managed rule, which is narrow by construction: the constrained
# --sync action only, the packaged helper path only, root target only, local
# active sessions only, this account only. It does not cover the legacy helper
# mode and is not a general passwordless sudo.
sudo noctalia-greeter passwordless-sync enable $USER

# Quiet the boot console so kernel/udev messages don't clutter the greeter, and
# so nothing draws over vt1 before the greeter has claimed it.
#
# ShowStatus=no is the part that matters for the greeter: greetd comes up as
# soon as systemd-user-sessions.service is ready, a beat before the tail of
# graphical.target, so those units' "[ OK ] Started ..." lines would otherwise
# land on vt1 while the greeter is still coming up.
sudo mkdir -p /etc/systemd/system.conf.d
sudo cp $REPO_ROOT/dotfiles/arch_root/etc/systemd/system.conf.d/show-status.conf \
    /etc/systemd/system.conf.d/show-status.conf

# The cmdline flags cover what systemd can't: kernel printk and udev, which
# write to the console directly. Patches systemd-boot loader entries in place;
# idempotent on re-run.
#
# NOTE: both the glob and the guard have to run as root. The ESP is mounted
# dmask=0077, so expanding /boot/loader/entries/*.conf in this script's own
# shell fails with EACCES -- the old guard did exactly that and silently
# no-op'd the whole block, which is why `quiet` never reached the cmdline.
sudo sh -c '
    set -e
    found=0
    for entry in /boot/loader/entries/*.conf; do
        [ -e "$entry" ] || continue
        found=1
        sed -i -e "/^options/{/ quiet /!s| root=| quiet loglevel=3 rd.udev.log_level=3 vt.global_cursor_default=0 root=|}" "$entry"
    done
    [ "$found" = 1 ] || echo "setup_arch.sh: no entries under /boot/loader/entries; skipping cmdline quiet flags" >&2
'

# Fingerprint reader (Framework 13 -- Goodix 27c6:609c, which is the power
# button). Supported by stock libfprint's goodixmoc driver, so no AUR driver is
# needed. fprintd itself is D-Bus activated; there is no service to enable.
#
# The pam.d/sudo copy adds `auth sufficient pam_fprintd.so` above the stock
# stack, so a touch authenticates sudo and anything else falls through to the
# password prompt. Copied only after fprintd is installed, so the module the
# file references actually exists.
#
# Enrollment cannot be scripted from the repo -- prints live in /var/lib/fprint.
# Run this once per machine, per finger:
#     fprintd-enroll -f right-index-finger && fprintd-verify
sudo pacman -S --needed --noconfirm \
    fprintd
sudo cp $REPO_ROOT/dotfiles/arch_root/etc/pam.d/sudo /etc/pam.d/sudo

# Gaming / Graphics (install providers before steam/lutris)
sudo pacman -S --needed --noconfirm \
    lib32-mesa \
    lib32-vulkan-radeon \
    mesa \
    vulkan-radeon
sudo pacman -S --needed --noconfirm \
    lib32-alsa-plugins \
    lib32-pipewire \
    libva-mesa-driver \
    libva-utils \
    linux-headers \
    lutris \
    mesa-utils \
    spotify-launcher \
    steam \
    vulkan-tools \
    wine

# Containers / Kubernetes
sudo pacman -S --needed --noconfirm \
    docker \
    docker-compose \
    k9s \
    kubectl \
    kubectx \
    lazydocker \
    lazygit
    # cloud-sql-proxy

sudo systemctl enable docker.service
sudo usermod -aG docker $USER

sudo systemctl enable --now power-profiles-daemon.service

# Local LLM inference (ollama)
#
# The -vulkan variant rather than plain `ollama`: plain is CPU-only, and this
# machine's GPU is the Intel Arc iGPU, so Vulkan is the only acceleration path
# (-cuda and -rocm are for discrete Nvidia/AMD cards). vulkan-intel is the Mesa
# ANV driver that backend needs -- without it ollama silently falls back to CPU.
#
# If Vulkan misbehaves on this iGPU (Panther Lake Xe3 is new), force CPU with:
#     sudo systemctl edit ollama
#     [Service]
#     Environment=OLLAMA_LLM_LIBRARY=cpu
# 62 GB of RAM makes CPU-only inference slow but entirely usable.
#
# Model weights are not pulled here -- repos/llms/setup.sh does that.
# This block is only the daemon.
sudo pacman -S --needed --noconfirm \
    ollama-vulkan \
    vulkan-intel

# ollama finds the iGPU and then drops it unless this says otherwise; see the
# drop-in for why. Copied before the service starts so the first launch already
# has the GPU available.
sudo mkdir -p /etc/systemd/system/ollama.service.d
sudo cp $REPO_ROOT/dotfiles/arch_root/etc/systemd/system/ollama.service.d/igpu.conf \
    /etc/systemd/system/ollama.service.d/igpu.conf

sudo systemctl enable --now ollama

# --needed on every one of these: without it a re-run redownloads and rebuilds
# each AUR package from scratch even though it is already installed.
yay -S --needed --noconfirm aur/1password
yay -S --needed --noconfirm 1password-cli
yay -S --needed --noconfirm google-chrome
yay -S --needed --noconfirm noctalia-git
yay -S --needed --noconfirm pspg
yay -S --needed --noconfirm zen-browser-bin  # Run `xdg-settings set default-web-browser zen.desktop` to make it the default browser.

# claude
curl -fsSL https://claude.ai/install.sh | bash

# kanata
# Runs as a *user* service so the config can be a stow symlink into this repo
# (a system service starts before login, when ~ may not be available yet).
# Needs read on /dev/input/* (the input group) and write on /dev/uinput, which
# logind grants the logged-in user via ACL. Trade-off: no remapping at the
# greeter, only once logged in.
yay -S --needed --noconfirm kanata
sudo usermod -aG input $USER
# Non-fatal: the unit cannot actually start until the `input` group membership
# added just above is live, which takes a fresh login. `enable` still sticks, so
# kanata comes up on its own the next time you log in.
if ! systemctl --user daemon-reload || ! systemctl --user enable --now kanata; then
    echo "WARNING: kanata is enabled but could not start yet -- it needs the 'input' group, which applies after you log in again." >&2
fi

# Tmux agent radar
# git clone errors out if the destination already exists, so on a re-run just
# fast-forward the checkout instead.
agent_radar=$HOME/.git/vieitesss/agent-radar
if [ -d "$agent_radar/.git" ]; then
    git -C "$agent_radar" pull --ff-only
else
    git clone https://github.com/vieitesss/agent-radar.git "$agent_radar"
fi

# Change default shell to zsh
sudo chsh -s /bin/zsh $USER

echo ""
echo "Setup complete!"
echo "Reboot to finish"
echo ""
