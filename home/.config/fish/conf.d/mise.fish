# Put mise's shims (language servers and CLI tools from ~/.config/mise/config.toml)
# on PATH, so Neovim and tmux find them however they are started.
if command -q mise
    mise activate fish --shims | source
    # McFly takes over ctrl-r; here because it needs the shims above.
    if status is-interactive; and command -q mcfly
        mcfly init fish | source
    end
end
