# mise from its official prebuilt release binary (a source build takes ~25 min
# and ~5 GB). Pins live in mise.json; refresh them with update-mise.sh.
{ lib, stdenv, fetchurl, autoPatchelfHook }:

let
  pin = lib.importJSON ./mise.json;
  system = stdenv.hostPlatform.system;
  asset = {
    x86_64-linux = "linux-x64";
    aarch64-linux = "linux-arm64";
    x86_64-darwin = "macos-x64";
    aarch64-darwin = "macos-arm64";
  }.${system};
in
stdenv.mkDerivation {
  pname = "mise";
  inherit (pin) version;

  src = fetchurl {
    url = "https://github.com/jdx/mise/releases/download/v${pin.version}/mise-v${pin.version}-${asset}";
    sha256 = pin.sha256.${system};
  };

  dontUnpack = true;
  # The linux binary links glibc at /lib64; point it at the store's (NixOS has no /lib64).
  nativeBuildInputs = lib.optionals stdenv.isLinux [ autoPatchelfHook ];
  buildInputs = lib.optionals stdenv.isLinux [ stdenv.cc.cc.lib ];
  installPhase = "install -Dm755 $src $out/bin/mise";

  meta = {
    description = "Dev tools, env vars, task runner";
    homepage = "https://mise.jdx.dev";
    license = lib.licenses.mit;
    mainProgram = "mise";
    platforms = builtins.attrNames pin.sha256;
  };
}
