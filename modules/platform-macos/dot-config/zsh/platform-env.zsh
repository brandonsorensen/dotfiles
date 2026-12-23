# Noninteractive shells (including SSH commands) skip .zshrc's brew shellenv.
if [[ ! -o interactive && -x /opt/homebrew/bin/brew ]]; then
	typeset -U path
	path=(/opt/homebrew/bin /opt/homebrew/sbin "${path[@]}")
fi
