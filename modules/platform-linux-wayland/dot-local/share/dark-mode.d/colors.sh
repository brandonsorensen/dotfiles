#!/bin/sh
# Called by darkman when switching to dark mode.

gsettings set org.gnome.desktop.interface color-scheme prefer-dark

if tmux list-sessions >/dev/null 2>&1; then
  tmux set-option -g status-style 'fg=#D8DEE9,bg=#3B4252'
fi

ln -sf "$HOME/.config/sway/colors-dark" "$HOME/.config/sway/colorscheme"
swaymsg reload

systemctl --user restart waybar
