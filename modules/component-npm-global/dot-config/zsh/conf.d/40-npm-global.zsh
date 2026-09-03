# Send npm global installs to a writable prefix outside the package manager's.
# Incompatible with nvm, which sets a prefix per Node version; profiles that
# manage Node through nvm must not select this component.
export NPM_CONFIG_PREFIX="$HOME/.npm-global"
export PATH="$HOME/.npm-global/bin:$PATH"
