#!/usr/bin/env bash
# check-sanitized.sh — enforce the "Sanitized repo" rule (CLAUDE.md).
#
# Fails (exit 1) when a scanned file, a tracked symlink's target text, or the
# staged (index) version of any file about to be committed contains:
#   - a MAC address other than the placeholder FF:FF:AA:BB:CC:DD
#   - a private / CGNAT IPv4 address (10/8, 172.16/12, 192.168/16, 100.64/10)
#   - an internal-looking hostname (*.lan, *.home.arpa, *.internal; any case)
#   - a YAML credential key whose value is not `!secret ...` (parsed with
#     PyYAML, so quoted keys, flow mappings and multi-line values count, and
#     comments or prose do not)
#   - any finding from gitleaks (when gitleaks is on PATH): history, staged
#     changes, unstaged changes, and each explicitly named file
# Binary files are scanned as text (fail closed): a PNG text chunk can leak too.
#
# Usage:
#   scripts/check-sanitized.sh              scan all git-tracked files
#   scripts/check-sanitized.sh FILE...      scan only the given files
#   scripts/check-sanitized.sh --self-test  prove the scanner can see (positive control)
#
# Exit: 0 clean · 1 findings · 2 bad arguments or a scanner error (an
# unreadable file, a bad pattern, unparseable YAML, PyYAML missing). A
# scanner that could not look never reports "ok".
#
# Extra patterns that must not be published (real hostnames, MACs, …) can be
# kept OUTSIDE this repo, one ERE per line, in the file named by
# $IBAGS_SANITIZE_EXTRA — so the check itself never leaks them.
set -euo pipefail

PLACEHOLDER_MAC='FF:FF:AA:BB:CC:DD'
MAC_RE='\b([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b'
IP_RE='\b(10\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])|192\.168|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7]))\.[0-9]{1,3}\.[0-9]{1,3}\b'
HOST_RE='\b[A-Za-z0-9-]+\.(lan|home\.arpa|internal)\b'

if [ -n "${IBAGS_SANITIZE_EXTRA:-}" ] && [ -r "$IBAGS_SANITIZE_EXTRA" ]; then
  IBAGS_SANITIZE_EXTRA=$(realpath -- "$IBAGS_SANITIZE_EXTRA")
fi

# yaml_creds FILE... — exit 0 clean, 1 findings, 2 cannot parse / no PyYAML.
# Values are never printed, only file:line and the key.
yaml_creds() {
  python3 -I - "$@" <<'PY'
import sys
try:
    import yaml
except ImportError:
    print("check-sanitized: PyYAML is required for the YAML credential check", file=sys.stderr)
    sys.exit(2)
KEYS = {"password", "passwd", "key", "api_key", "api_password", "token",
        "access_token", "psk", "ssid", "encryption_key"}
NULL = "tag:yaml.org,2002:null"
rc = 0

def walk(node, path, cred, seen):
    # cred: this node sits under a credential key, so every scalar in it must
    # be !secret. Visits are keyed by (node, cred) so an alias reached first
    # outside and then under a credential key is still judged.
    global rc
    if (id(node), cred) in seen:
        return
    seen.add((id(node), cred))
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            is_cred = isinstance(k, yaml.ScalarNode) and str(k.value).lower() in KEYS
            walk(v, path, cred or is_cred, seen)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            walk(item, path, cred, seen)
    elif cred and isinstance(node, yaml.ScalarNode):
        if node.tag == "!secret" or node.tag == NULL or node.value == "":
            return
        print(f"{path}:{node.start_mark.line + 1}: credential value not via !secret (redacted)")
        rc = max(rc, 1)

for path in sys.argv[1:]:
    try:
        with open(path, encoding="utf-8", errors="strict") as fh:
            for doc in yaml.compose_all(fh):
                if doc is not None:
                    walk(doc, path, False, set())
    except Exception as e:  # unparseable YAML cannot be judged clean
        print(f"check-sanitized: cannot parse YAML {path}: {type(e).__name__}", file=sys.stderr)
        rc = 2
sys.exit(rc)
PY
}

# g ARGS... — run grep with NULs stripped from its output into $GOUT; a grep
# error (status >1) marks the scan as failed instead of reading as "no match".
g() {
  local rc=0
  GOUT=$(grep "$@" | tr -d '\000') || rc=$?
  if [ "$rc" -gt 1 ]; then
    echo "check-sanitized: grep failed (status $rc)" >&2
    SCAN_ERR=1
  fi
}

# scan FILE... — exit 0 clean, 1 findings, 2 scanner error.
scan() {
  local fail=0 hits files=("$@") yrc
  SCAN_ERR=0
  [ "${#files[@]}" -gt 0 ] || return 0

  g -naoHE "$MAC_RE" -- "${files[@]}"
  hits=$([ -z "$GOUT" ] || printf '%s\n' "$GOUT" | grep -viE ":${PLACEHOLDER_MAC}\$" || true)
  [ -z "$hits" ] || { echo "non-placeholder MAC:"; echo "$hits"; fail=1; }

  g -naHE "$IP_RE" -- "${files[@]}"
  [ -z "$GOUT" ] || { echo "private/internal IP:"; echo "$GOUT"; fail=1; }

  g -naHiE "$HOST_RE" -- "${files[@]}"
  [ -z "$GOUT" ] || { echo "internal hostname:"; echo "$GOUT"; fail=1; }

  local yaml=()
  for f in "${files[@]}"; do
    case "$f" in *.yaml|*.yml|*.YAML|*.YML) yaml+=("$f") ;; esac
  done
  if [ "${#yaml[@]}" -gt 0 ]; then
    yrc=0
    yaml_creds "${yaml[@]}" || yrc=$?
    [ "$yrc" -eq 1 ] && fail=1
    [ "$yrc" -gt 1 ] && SCAN_ERR=1
  fi

  if [ -n "${IBAGS_SANITIZE_EXTRA:-}" ]; then
    if [ -r "$IBAGS_SANITIZE_EXTRA" ]; then
      g -naHE -f "$IBAGS_SANITIZE_EXTRA" -- "${files[@]}"
      [ -z "$GOUT" ] || { echo "extra (private) pattern:"; echo "$GOUT"; fail=1; }
    else
      echo "IBAGS_SANITIZE_EXTRA=$IBAGS_SANITIZE_EXTRA is not readable" >&2
      SCAN_ERR=1
    fi
  fi

  [ "$SCAN_ERR" -eq 0 ] || return 2
  return "$fail"
}

self_test() {
  local tmp rc=0 r
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' RETURN
  cat >"$tmp/clean.yaml" <<'YAML'
mac_address: FF:FF:AA:BB:CC:DD
password: !secret wifi_password
wifi: {ssid: !secret s, password: !secret p}
# password: omitted
description: "Use password: reset in the settings screen"
api_key:
YAML
  r=0; scan "$tmp/clean.yaml" >/dev/null 2>&1 || r=$?
  [ "$r" -eq 0 ] || { echo "self-test: clean fixture flagged (status $r)"; rc=1; }
  # Fixtures are split with '' so this file does not trip its own scan.
  local -a bad=(
    'mac_address: A4:C1:38:12:34:''56'
    'host: 192.168.1.''20'
    'host: 10.0.0.''5'
    'host: 100.101.102.''103'
    'url: http://hass.''lan:8123'
    'url: http://router.''LAN:8123'
    'password: hunter2'
    '"password": hunter2'
    'wifi: {ssid: !secret s, password: hunter2}'
    'password: hunter2 # was: !secret wifi_password'
    'password: {value: hunter2}'
    $'defaults: &p hunter2\npassword: *p'
    $'password:\n  hunter2'
    $'password: |\n  hunter2'
  )
  local i=0 line
  for line in "${bad[@]}"; do
    printf '%s\n' "$line" >"$tmp/bad$i.yaml"
    r=0; scan "$tmp/bad$i.yaml" >/dev/null 2>&1 || r=$?
    [ "$r" -eq 1 ] || { echo "self-test: missed (status $r): ${line//$'\n'/\\n}"; rc=1; }
    i=$((i + 1))
  done
  # Binary-looking file (leading NUL) must still be read.
  printf '\0host: 192.168.1.''20\n' >"$tmp/bin.dat"
  r=0; scan "$tmp/bin.dat" >/dev/null 2>&1 || r=$?
  [ "$r" -eq 1 ] || { echo "self-test: missed NUL-prefixed IP (status $r)"; rc=1; }
  # A scanner error must not read as clean.
  printf 'a: [\n' >"$tmp/broken.yaml"
  r=0; scan "$tmp/broken.yaml" >/dev/null 2>&1 || r=$?
  [ "$r" -eq 2 ] || { echo "self-test: unparseable YAML gave status $r, want 2"; rc=1; }
  printf '[\n' >"$tmp/badpat"
  r=0; IBAGS_SANITIZE_EXTRA="$tmp/badpat" scan "$tmp/clean.yaml" >/dev/null 2>&1 || r=$?
  [ "$r" -eq 2 ] || { echo "self-test: invalid extra pattern gave status $r, want 2"; rc=1; }
  # An unstaged edit to a tracked file must reach gitleaks (proves the
  # --pre-commit pass sees the worktree diff on this gitleaks version).
  local gl="skipped (no gitleaks)"
  if command -v gitleaks >/dev/null 2>&1; then
    local repo="$tmp/repo" self
    self=$(realpath -- "$0")
    mkdir -p "$repo"
    git -C "$repo" init -q
    printf 'TOKEN = ""\n' >"$repo/app.py"
    git -C "$repo" add app.py
    git -C "$repo" -c user.name=selftest -c user.email=selftest@example.invalid \
      commit -qm init
    printf 'TOKEN = "ghp_%s"\n' "$(head -c 600 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 36)" >"$repo/app.py"
    r=0; (cd "$repo" && bash "$self") >/dev/null 2>&1 || r=$?
    if [ "$r" -eq 1 ]; then gl="unstaged token caught"
    else echo "self-test: unstaged tracked-file token missed (status $r)"; rc=1; fi
  fi
  [ "$rc" -eq 0 ] && echo "self-test: ok (1 clean, $((${#bad[@]} + 1)) planted leaks caught, 2 scanner errors refused, gitleaks: $gl)"
  return "$rc"
}

if [ "${1:-}" = "--self-test" ]; then
  if [ "$#" -ne 1 ]; then
    echo "check-sanitized: --self-test takes no other arguments" >&2
    exit 2
  fi
  self_test
  exit $?
fi

# Explicit FILE arguments are checked as given (relative to the caller's
# cwd), and each must be a readable file: a typo or a wrong path is an
# error (exit 2), never a silent "ok".
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

explicit=0
files=()
links=()
if [ "$#" -gt 0 ]; then
  explicit=1
  for f in "$@"; do
    if [ ! -f "$f" ] || [ ! -r "$f" ]; then
      echo "check-sanitized: not a readable file: $f" >&2
      exit 2
    fi
    files+=("$(realpath -- "$f")")
  done
  top=$(git -C "$(dirname -- "${files[0]}")" rev-parse --show-toplevel) \
    || { echo "check-sanitized: not inside a git repository" >&2; exit 2; }
  cd "$top"
else
  top=$(git rev-parse --show-toplevel) \
    || { echo "check-sanitized: not inside a git repository" >&2; exit 2; }
  cd "$top"
  # Enumerate into a file first so a failing git is an error, not an empty list.
  git ls-files -z >"$tmp/ls-files" \
    || { echo "check-sanitized: git ls-files failed" >&2; exit 2; }
  while IFS= read -r -d '' f; do
    if [ -L "$f" ]; then
      links+=("$f")          # its target text is what git publishes
    elif [ -f "$f" ]; then
      files+=("$f")
    else
      # A pending deletion cannot publish new content; it is named, not read.
      echo "note: skipped (deleted in worktree): $f" >&2
    fi
  done <"$tmp/ls-files"
fi

rc=0
bump() { [ "$1" -gt "$rc" ] && rc=$1; return 0; }
r=0; scan "${files[@]}" || r=$?; bump "$r"

# scan_blobs LABEL DIR PATH... — scan materialized copies under DIR, prefixing
# every reported line with LABEL.
scan_blobs() {
  local label=$1 dir=$2 out r=0
  shift 2
  out=$(cd "$dir" && scan "$@") || r=$?
  [ -z "$out" ] || printf '%s\n' "$out" | sed "s/^/$label: /"
  bump "$r"
}

# Tracked symlinks: git stores the target path as the blob, so scan that text.
if [ "${#links[@]}" -gt 0 ]; then
  for f in "${links[@]}"; do
    mkdir -p "$tmp/links/$(dirname -- "$f")"
    readlink -- "$f" >"$tmp/links/$f"
  done
  scan_blobs symlink "$tmp/links" "${links[@]}"
fi

# What is about to be committed is the index, not the worktree: scan the
# staged blob of every added/copied/modified/renamed path (symlink blobs are
# their target text, read raw rather than followed).
staged=()
git diff --cached --name-only -z --diff-filter=ACMRT >"$tmp/staged" \
  || { echo "check-sanitized: git diff --cached failed" >&2; exit 2; }
while IFS= read -r -d '' f; do staged+=("$f"); done <"$tmp/staged"
if [ "${#staged[@]}" -gt 0 ]; then
  for f in "${staged[@]}"; do
    mkdir -p "$tmp/index/$(dirname -- "$f")"
    git cat-file blob ":$f" >"$tmp/index/$f"
  done
  scan_blobs staged "$tmp/index" "${staged[@]}"
fi

if command -v gitleaks >/dev/null 2>&1; then
  # History alone misses what is about to be committed: also scan the staged
  # index, the unstaged worktree diff, and each explicitly named file (which
  # may be untracked). Any non-zero status (finding or error) fails.
  gitleaks git --no-banner --redact . >/dev/null 2>&1 \
    || { echo "gitleaks: findings in history (run: gitleaks git --redact -v .)"; bump 1; }
  gitleaks git --no-banner --redact --staged . >/dev/null 2>&1 \
    || { echo "gitleaks: findings in staged changes (run: gitleaks git --staged --redact -v .)"; bump 1; }
  gitleaks git --no-banner --redact --pre-commit . >/dev/null 2>&1 \
    || { echo "gitleaks: findings in unstaged changes (run: gitleaks git --pre-commit --redact -v .)"; bump 1; }
  if [ "$explicit" -eq 1 ]; then
    for f in "${files[@]}"; do
      gitleaks dir --no-banner --redact "$f" >/dev/null 2>&1 \
        || { echo "gitleaks: findings in $f (run: gitleaks dir --redact -v $f)"; bump 1; }
    done
  fi
else
  echo "note: gitleaks not on PATH; secret-entropy scan skipped" >&2
fi

[ "$rc" -eq 0 ] && echo "sanitized: ok (${#files[@]} files, ${#links[@]} symlinks, ${#staged[@]} staged)"
exit "$rc"
