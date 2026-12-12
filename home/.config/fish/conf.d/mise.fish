# Put mise's shims (language servers from ~/.config/mise/config.toml) on PATH,
# so Neovim finds them however it is started.
if command -q mise
    mise activate fish --shims | source
end
