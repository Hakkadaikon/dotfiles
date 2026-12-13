{
  description = "hakkadaikon dotfiles";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-26.05-darwin";
    flake-utils.url = "github:numtide/flake-utils";
    neovim-nightly-overlay.url = "github:nix-community/neovim-nightly-overlay";
  };

  outputs = {
    self,
    nixpkgs,
    flake-utils,
    neovim-nightly-overlay,
    ...
  }:

  # nix-systems/default dropped x86_64-darwin; keep it while Nixpkgs 26.05 still supports it.
  flake-utils.lib.eachSystem (flake-utils.lib.defaultSystems ++ [ "x86_64-darwin" ]) (system:
    let
      pkgs = import nixpkgs {
        inherit system;
        # context-mode is ELv2 (source-available, unfree to nixpkgs); allow only it.
        config.allowUnfreePredicate = pkg: pkgs.lib.getName pkg == "context-mode";
      };
      context-mode = pkgs.callPackage ./nix/context-mode { };
      mise = pkgs.callPackage ./nix/mise.nix { };
      # The overlay's packages no longer list x86_64-darwin; build it through the overlay there.
      neovim = neovim-nightly-overlay.packages.${system}.default
        or (pkgs.extend neovim-nightly-overlay.overlays.default).neovim;

      # agent-loop / test-design / formal-verification skills (and their
      # TLA+/Apalache/Lean toolchain) moved to the hymme repo's flake.
      # See github:Hakkadaikon/hymme.

      tools = [
        neovim
        pkgs.tree-sitter
        pkgs.stdenv.cc
        pkgs.wezterm
        pkgs.stylua
        pkgs.shfmt
        pkgs.nodejs
        pkgs.fish
        pkgs.fishPlugins.z
        pkgs.fishPlugins.bobthefish
        pkgs.socat
        pkgs.keychain
        context-mode
        mise
        pkgs.gitleaks
        # nixd publishes no release binaries for mise to fetch.
        pkgs.nixd
      ]
      # bubblewrap is Linux-only (namespaces); macOS sandboxing uses seatbelt.
      ++ pkgs.lib.optionals pkgs.stdenv.isLinux [ pkgs.bubblewrap ];
    in
    {
      packages = {
        default = neovim;
        neovim = neovim;
        # `nix profile install .#tools` installs everything env.sh used to apt/brew.
        tools = pkgs.buildEnv {
          name = "dotfiles-tools";
          paths = tools;
        };
      };

      devShells.default = pkgs.mkShell {
        buildInputs = tools;
      };
    }
  );
}
