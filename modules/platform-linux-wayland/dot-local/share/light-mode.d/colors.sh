#!/bin/sh
# Called by darkman when switching to light mode.

gsettings set org.gnome.desktop.interface color-scheme prefer-light

if tmux list-sessions >/dev/null 2>&1; then
  tmux set-option -gu status-style
fi

ln -sf "$HOME/.config/sway/colors-light" "$HOME/.config/sway/colorscheme"
swaymsg reload

systemctl --user restart waybar
