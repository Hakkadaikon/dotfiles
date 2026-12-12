#!/bin/bash
# Pin nix/mise.json to a mise release (prebuilt binaries, four systems): the
# version given (Renovate bumps it in mise.json; CI passes it here to fix the
# hashes), else the latest release.
set -euo pipefail

cd "$(dirname "$0")"
if [ -n "${1:-}" ]; then
  tag="v${1#v}"
else
  tag=$(curl -fsSL https://api.github.com/repos/jdx/mise/releases/latest | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p')
fi
sums=$(curl -fsSL "https://github.com/jdx/mise/releases/download/${tag}/SHASUMS256.txt")

# Plain assignments, so set -e aborts on a missing checksum (a $(...) inside the
# heredoc would not).
sha() { echo "${sums}" | grep -E " \./mise-${tag}-$1\$" | cut -d' ' -f1 | grep -E '^[0-9a-f]{64}$'; }
x86_64_linux=$(sha linux-x64)
aarch64_linux=$(sha linux-arm64)
x86_64_darwin=$(sha macos-x64)
aarch64_darwin=$(sha macos-arm64)

cat >mise.json <<EOF
{
  "version": "${tag#v}",
  "sha256": {
    "x86_64-linux": "${x86_64_linux}",
    "aarch64-linux": "${aarch64_linux}",
    "x86_64-darwin": "${x86_64_darwin}",
    "aarch64-darwin": "${aarch64_darwin}"
  }
}
EOF
echo "mise.json -> ${tag}"
