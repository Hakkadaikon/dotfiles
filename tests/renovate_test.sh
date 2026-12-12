#!/usr/bin/env bash
# Dependency updates: the hash-fix scripts (curl stubbed) and static checks of
# renovate.json, the mise pins, the workflows and env.sh.
set -u

cd "$(dirname "$0")/.." || exit 1
REPO=$PWD
fail=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

check() {
  local name="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "ok - $name"
  else
    echo "not ok - $name"
    fail=1
  fi
}

# A scratch copy of nix/ with a fake curl that serves files from $STUB/<url-ish
# name>, so the scripts run offline. Prints the scratch dir.
scratch() {
  local d
  d=$(mktemp -d -p "$TMP")
  mkdir -p "$d/nix/context-mode" "$d/bin" "$d/stub"
  cp "$REPO/nix/update-mise.sh" "$REPO/nix/update-context-mode.sh" "$REPO/nix/mise.json" "$d/nix/"
  cp "$REPO/nix/context-mode/default.nix" "$d/nix/context-mode/"
  cat >"$d/bin/curl" <<'EOF'
#!/bin/bash
url="${*: -1}"
f="$(dirname "$0")/../stub/$(echo "$url" | tr '/:' '__')"
[ -f "$f" ] && cat "$f" || exit 22
EOF
  chmod +x "$d/bin/curl"
  echo "$d"
}

stub() { # stub <dir> <url> <content>
  printf '%s\n' "$3" >"$1/stub/$(echo "$2" | tr '/:' '__')"
}

sums_for() { # sums_for <tag>: a SHASUMS256.txt with distinct hashes per system
  local i=0 s
  for s in linux-x64 linux-arm64 macos-x64 macos-arm64; do
    i=$((i + 1))
    printf '%064d  ./mise-%s-%s\n' "$i" "$1" "$s"
  done
}

test_mise_pins_requested_release() {
  local d
  d=$(scratch)
  stub "$d" "https://github.com/jdx/mise/releases/download/v2030.1.2/SHASUMS256.txt" "$(sums_for v2030.1.2)"
  PATH="$d/bin:$PATH" bash "$d/nix/update-mise.sh" 2030.1.2 &&
    python3 - "$d/nix/mise.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["version"] == "2030.1.2", d
assert d["sha256"] == {
    "x86_64-linux": "%064d" % 1, "aarch64-linux": "%064d" % 2,
    "x86_64-darwin": "%064d" % 3, "aarch64-darwin": "%064d" % 4,
}, d
EOF
}

test_mise_keeps_json_on_missing_checksum() {
  local d before
  d=$(scratch)
  before=$(cat "$d/nix/mise.json")
  stub "$d" "https://github.com/jdx/mise/releases/download/v2030.1.2/SHASUMS256.txt" "$(sums_for v2030.1.2 | grep -v macos-arm64)"
  ! PATH="$d/bin:$PATH" bash "$d/nix/update-mise.sh" 2030.1.2 && [ "$before" = "$(cat "$d/nix/mise.json")" ]
}

test_context_mode_writes_integrity() {
  local d
  d=$(scratch)
  sed -i -E 's/^(  version = ")[^"]*/\19.9.9/' "$d/nix/context-mode/default.nix"
  stub "$d" "https://registry.npmjs.org/context-mode/9.9.9" '{"name":"context-mode","version":"9.9.9","dist":{"integrity":"sha512-AbC+/9==","tarball":"x"}}'
  PATH="$d/bin:$PATH" bash "$d/nix/update-context-mode.sh" &&
    grep -q -F 'hash = "sha512-AbC+/9==";' "$d/nix/context-mode/default.nix" &&
    grep -q -F 'version = "9.9.9";' "$d/nix/context-mode/default.nix"
}

test_context_mode_keeps_nix_on_bad_integrity() {
  local d before
  d=$(scratch)
  before=$(cat "$d/nix/context-mode/default.nix")
  version=$(sed -n 's/^  version = "\([^"]*\)";/\1/p' "$d/nix/context-mode/default.nix")
  stub "$d" "https://registry.npmjs.org/context-mode/$version" '{"dist":{"shasum":"abc"}}'
  ! PATH="$d/bin:$PATH" bash "$d/nix/update-context-mode.sh" &&
    [ "$before" = "$(cat "$d/nix/context-mode/default.nix")" ]
}

check "update-mise.sh pins the requested release" test_mise_pins_requested_release
check "update-mise.sh keeps mise.json on a missing checksum" test_mise_keeps_json_on_missing_checksum
check "update-context-mode.sh writes the registry integrity" test_context_mode_writes_integrity
check "update-context-mode.sh keeps default.nix on a bad integrity" test_context_mode_keeps_nix_on_bad_integrity

check "renovate waits two days and automerges" python3 -c '
import json
c = json.load(open("renovate.json"))
assert c["minimumReleaseAge"] == "2 days"
assert c["automerge"] is True and c.get("platformAutomerge", True) is True
assert c.get("minimumReleaseAgeBehaviour", "timestamp-required") == "timestamp-required"
# Renovate branches get no CI before their PR exists; "not-pending" would hold PRs ~25h.
assert c.get("prCreation", "immediate") == "immediate"'
check "renovate leaves timestamp-less git pins to update-pins" python3 -c '
import json
c = json.load(open("renovate.json"))
assert c["nix"]["enabled"] is False
assert c["lockFileMaintenance"]["enabled"] is False'
check "renovate tracks the mise binary and context-mode" python3 -c '
import json
m = {(x["managerFilePatterns"][0], x["datasourceTemplate"], x["depNameTemplate"]) for x in json.load(open("renovate.json"))["customManagers"]}
assert ("/^nix/mise\\.json$/", "github-releases", "jdx/mise") in m, m
assert ("/^nix/context-mode/default\\.nix$/", "npm", "context-mode") in m, m'
check "every mise tool is pinned" bash -c '
  tools=$(sed -n "/^\[tools\]/,/^\[/p" home/.config/mise/config.toml | grep -E "^[^#\[].* = ") &&
  [ -n "$tools" ] && ! echo "$tools" | grep -q "\"latest\""'

check "ci builds the tools and runs the tests" bash -c '
  f=.github/workflows/ci.yml
  grep -q "^  pull_request:" $f && grep -q "^  workflow_dispatch:" $f && grep -q "^  test:" $f &&
  grep -q "nix build .#tools" $f && grep -q "./test.sh" $f'
check "every action is pinned to a commit" bash -c '
  uses=$(grep -h -E "^\s+(- )?uses:" .github/workflows/*.yml) && [ -n "$uses" ] &&
  ! echo "$uses" | grep -v -E "uses: [^@ ]+@[0-9a-f]{40}( |$)"'
check "renovate PRs get their hashes fixed and tested" bash -c '
  f=.github/workflows/renovate-fixup.yml
  grep -q "startsWith(github.head_ref, '\''renovate/'\'')" $f &&
  grep -q "nix/update-mise.sh \"\${version}\"" $f && grep -q -F "[ -n \"\${version}\" ]" $f &&
  grep -q "nix/update-context-mode.sh" $f &&
  grep -q "gh workflow run ci.yml" $f'
check "update-pins runs daily and automerges" bash -c '
  f=.github/workflows/update-pins.yml
  grep -q "^  schedule:" $f && grep -q -F "scripts/update_pins.py . \"\${OBSERVATIONS}\"" $f &&
  grep -q "pins-observed:observations.json" $f && grep -q "refs/heads/pins-observed" $f &&
  grep -q -E "gh pr merge .*--auto" $f && grep -q "gh workflow run ci.yml" $f'
# env.sh sync-plugins with a PATH of only uname (env.sh reads it at the top) and,
# optionally, a fake nvim that records how it was run.
sync_plugins() { # sync_plugins <0: no nvim, 1: nvim, 2: failing nvim>; prints the scratch dir
  local d
  d=$(mktemp -d -p "$TMP")
  mkdir -p "$d/bin"
  ln -s "$(command -v uname)" "$d/bin/uname"
  if [ "$1" != 0 ]; then # 1: a working nvim, 2: one that fails
    printf '#!%s\necho "XDG_CONFIG_HOME=$XDG_CONFIG_HOME $*" >"%s/nvim.log"\nexit %s\n' "$BASH" "$d" "$(($1 - 1))" >"$d/bin/nvim"
    chmod +x "$d/bin/nvim"
  fi
  (cd "$REPO" && env -i PATH="$d/bin" HOME="$d" "$BASH" env.sh sync-plugins >"$d/out" 2>&1) &&
    ! grep -q usage "$d/out" && echo "$d"
}
test_sync_plugins_runs_lockfile_update() {
  local d
  d=$(sync_plugins 1) && grep -q -F "XDG_CONFIG_HOME=$REPO/home/.config --headless" "$d/nvim.log" &&
    grep -q -F 'target = "lockfile"' "$d/nvim.log"
}
test_sync_plugins_nvim_fails() {
  ! sync_plugins 2 >/dev/null
}
test_sync_plugins_without_nvim() {
  sync_plugins 0 >/dev/null
}
check "env.sh sync-plugins runs the lockfile update" test_sync_plugins_runs_lockfile_update
check "env.sh sync-plugins succeeds without nvim" test_sync_plugins_without_nvim
check "env.sh sync-plugins fails when nvim fails" test_sync_plugins_nvim_fails
check "env.sh sync-plugins turns a Lua error into a failure" grep -q -F 'if not ok then' env.sh
check "env.sh install syncs the plugins" bash -c 'sed -n "/^function install()/,/^}/p" env.sh | grep -q "^  sync_plugins$"'
# Check runs of workflow_dispatch runs never count as a PR's required checks; commit statuses do.
check "dispatched CI reports its result as the required status" bash -c '
  f=.github/workflows/ci.yml
  grep -q "statuses: write" $f &&
  grep -q -F "github.event_name == '"'"'workflow_dispatch'"'"' && !cancelled()" $f &&
  grep -q -F "repos/\${GITHUB_REPOSITORY}/statuses/\${GITHUB_SHA}" $f && grep -q -F -- "-f context=test" $f &&
  grep -q -F "job.status == '"'"'success'"'"' && '"'"'success'"'"' || '"'"'failure'"'"'" $f'
check "observations are saved even when moving the pins fails" bash -c '
  grep -A1 -F -- "- name: Save the observations" .github/workflows/update-pins.yml | grep -q -F "if: \${{ !cancelled() }}"'
check "fixup and update-pins commit nothing without a diff" bash -c '
  for f in .github/workflows/renovate-fixup.yml .github/workflows/update-pins.yml; do
    # The no-diff exit comes before the first commit in the same step.
    awk "/if git diff --quiet; then exit 0; fi/{q=NR} /^ *git commit /{if(!c)c=NR} END{exit !(q && c && q < c)}" $f || exit 1
  done'
check "workflow steps stop on any failed command" bash -c '
  # shell: bash runs steps with -eo pipefail; the default omits pipefail.
  for f in .github/workflows/*.yml; do
    grep -A2 "^defaults:" $f | grep -q "shell: bash" || exit 1
  done'
check "renovate custom managers match exactly one version" python3 -c '
import json, re
for m in json.load(open("renovate.json"))["customManagers"]:
    path = m["managerFilePatterns"][0].strip("/").lstrip("^").rstrip("$").replace("\\.", ".")
    hits = re.findall(m["matchStrings"][0].replace("(?<", "(?P<"), open(path).read())
    assert len(hits) == 1, (path, hits)'

exit "$fail"
