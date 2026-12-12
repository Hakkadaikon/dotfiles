#!/bin/bash
# Point nix/context-mode at an npm release: the version given, else the one in
# default.nix (Renovate bumps it there; CI runs this to fix the tarball hash).
set -euo pipefail

cd "$(dirname "$0")/context-mode"
version=${1:-$(sed -n 's/^  version = "\([^"]*\)";$/\1/p' default.nix)}
integrity=$(curl -fsSL "https://registry.npmjs.org/context-mode/${version}" |
  sed -n 's/.*"integrity": *"\(sha512-[A-Za-z0-9+/]*=*\)".*/\1/p' | head -1)
if [ -z "${integrity}" ]; then
  echo "no sha512 integrity for context-mode ${version}" >&2
  exit 1
fi

sed -E -e "s|^(  version = \")[^\"]*(\";)$|\1${version}\2|" \
  -e "s|^(    hash = \")[^\"]*(\";)$|\1${integrity}\2|" default.nix >default.nix.new
mv default.nix.new default.nix
echo "context-mode -> ${version}"
