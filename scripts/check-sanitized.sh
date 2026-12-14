#!/usr/bin/env bash
# check-sanitized.sh — enforce the "Sanitized repo" rule (CLAUDE.md).
#
# Fails (exit 1) when a scanned file, or the staged (index) version of any
# file about to be committed, contains:
#   - a MAC address other than the placeholder FF:FF:AA:BB:CC:DD
#   - a private / CGNAT IPv4 address (10/8, 172.16/12, 192.168/16, 100.64/10)
#   - an internal-looking hostname (*.lan, *.home.arpa, *.internal)
#   - a YAML credential key whose value is not `!secret ...`
#   - any finding from gitleaks (when gitleaks is on PATH): history, staged
#     changes, unstaged changes, and each explicitly named file
# Binary files are scanned as text (fail closed): a PNG text chunk can leak too.
#
# Usage:
#   scripts/check-sanitized.sh              scan all git-tracked files
#   scripts/check-sanitized.sh FILE...      scan only the given files
#   scripts/check-sanitized.sh --self-test  prove the scanner can see (positive control)
#
# Exit: 0 clean · 1 findings · 2 bad arguments.
#
# Extra patterns that must not be published (real hostnames, MACs, …) can be
# kept OUTSIDE this repo, one ERE per line, in the file named by
# $IBAGS_SANITIZE_EXTRA — so the check itself never leaks them.
set -euo pipefail

PLACEHOLDER_MAC='FF:FF:AA:BB:CC:DD'
MAC_RE='\b([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b'
IP_RE='\b(10\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])|192\.168|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7]))\.[0-9]{1,3}\.[0-9]{1,3}\b'
HOST_RE='\b[A-Za-z0-9-]+\.(lan|home\.arpa|internal)\b'
# A credential key (bare or quoted, block or flow style) and its value up to
# whitespace, a comment, or a flow separator. Only the matched key+value is
# judged, so a `!secret` inside a trailing comment cannot excuse the line.
CRED_KEYS='password|passwd|key|api_key|api_password|token|access_token|psk|ssid|encryption_key'
CRED_RE="(^|[[:space:]{,-])[\"']?($CRED_KEYS)[\"']?[[:space:]]*:[[:space:]]*[^[:space:]#,}]+"

if [ -n "${IBAGS_SANITIZE_EXTRA:-}" ] && [ -r "$IBAGS_SANITIZE_EXTRA" ]; then
  IBAGS_SANITIZE_EXTRA=$(realpath -- "$IBAGS_SANITIZE_EXTRA")
fi

scan() {
  local fail=0 hits files=("$@")
  [ "${#files[@]}" -gt 0 ] || return 0

  hits=$(grep -naoHE "$MAC_RE" -- "${files[@]}" \
    | grep -viE ":${PLACEHOLDER_MAC}\$" || true)
  [ -z "$hits" ] || { echo "non-placeholder MAC:"; echo "$hits"; fail=1; }

  hits=$(grep -naHE "$IP_RE" -- "${files[@]}" | tr -d '\000' || true)
  [ -z "$hits" ] || { echo "private/internal IP:"; echo "$hits"; fail=1; }

  hits=$(grep -naHE "$HOST_RE" -- "${files[@]}" | tr -d '\000' || true)
  [ -z "$hits" ] || { echo "internal hostname:"; echo "$hits"; fail=1; }

  local yaml=()
  for f in "${files[@]}"; do
    case "$f" in *.yaml|*.yml) yaml+=("$f") ;; esac
  done
  if [ "${#yaml[@]}" -gt 0 ]; then
    hits=$(grep -naoHE "$CRED_RE" -- "${yaml[@]}" \
      | grep -vE ":[[:space:]]*!secret\$" || true)
    [ -z "$hits" ] || { echo "credential not via !secret:"; echo "$hits"; fail=1; }
  fi

  if [ -n "${IBAGS_SANITIZE_EXTRA:-}" ]; then
    if [ -r "$IBAGS_SANITIZE_EXTRA" ]; then
      hits=$(grep -naHE -f "$IBAGS_SANITIZE_EXTRA" -- "${files[@]}" | tr -d '\000' || true)
      [ -z "$hits" ] || { echo "extra (private) pattern:"; echo "$hits"; fail=1; }
    else
      echo "IBAGS_SANITIZE_EXTRA=$IBAGS_SANITIZE_EXTRA is not readable" >&2
      fail=1
    fi
  fi

  return "$fail"
}

self_test() {
  local tmp rc=0
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' RETURN
  printf 'mac_address: FF:FF:AA:BB:CC:DD\npassword: !secret wifi_password\nwifi: {ssid: !secret ssid, password: !secret pw}\n' >"$tmp/clean.yaml"
  scan "$tmp/clean.yaml" >/dev/null || { echo "self-test: clean fixture flagged"; rc=1; }
  # Fixtures are split with '' so this file does not trip its own scan.
  local -a bad=(
    'mac_address: A4:C1:38:12:34:''56'
    'host: 192.168.1.''20'
    'host: 10.0.0.''5'
    'host: 100.101.102.''103'
    'url: http://hass.''lan:8123'
    'password: hunter2'
    '"password": hunter2'
    'wifi: {ssid: !secret s, password: hunter2}'
    'password: hunter2 # was: !secret wifi_password'
  )
  local i=0 line
  for line in "${bad[@]}"; do
    printf '%s\n' "$line" >"$tmp/bad$i.yaml"
    if scan "$tmp/bad$i.yaml" >/dev/null; then
      echo "self-test: missed: $line"; rc=1
    fi
    i=$((i + 1))
  done
  # Binary-looking file (leading NUL) must still be read.
  printf '\0host: 192.168.1.''20\n' >"$tmp/bin.dat"
  if scan "$tmp/bin.dat" >/dev/null; then echo "self-test: missed: NUL-prefixed IP"; rc=1; fi
  [ "$rc" -eq 0 ] && echo "self-test: ok (1 clean, $((${#bad[@]} + 1)) planted leaks caught)"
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
explicit=0
files=()
if [ "$#" -gt 0 ]; then
  explicit=1
  for f in "$@"; do
    if [ ! -f "$f" ] || [ ! -r "$f" ]; then
      echo "check-sanitized: not a readable file: $f" >&2
      exit 2
    fi
    files+=("$(realpath -- "$f")")
  done
  cd "$(git -C "$(dirname -- "${files[0]}")" rev-parse --show-toplevel)"
else
  cd "$(git rev-parse --show-toplevel)"
  while IFS= read -r -d '' f; do
    # A tracked file deleted in the worktree is a pending deletion: it cannot
    # publish new content, so it is skipped (and named), not silently "read".
    if [ -f "$f" ]; then files+=("$f"); else echo "note: skipped (deleted in worktree): $f" >&2; fi
  done < <(git ls-files -z)
fi

rc=0
scan "${files[@]}" || rc=1

# What is about to be committed is the index, not the worktree: scan the
# staged version of every added/copied/modified/renamed file as well.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
staged=()
while IFS= read -r -d '' f; do staged+=("$f"); done \
  < <(git diff --cached --name-only -z --diff-filter=ACMR)
if [ "${#staged[@]}" -gt 0 ]; then
  printf '%s\0' "${staged[@]}" | git checkout-index -z --stdin --prefix="$tmp/index/"
  out=$(cd "$tmp/index" && scan "${staged[@]}") || rc=1
  [ -z "${out:-}" ] || printf '%s\n' "$out" | sed 's/^/staged: /'
fi

if command -v gitleaks >/dev/null 2>&1; then
  # History alone misses what is about to be committed: also scan the staged
  # index, the unstaged worktree diff, and each explicitly named file (which
  # may be untracked).
  gitleaks git --no-banner --redact . >/dev/null 2>&1 \
    || { echo "gitleaks: findings in history (run: gitleaks git --redact -v .)"; rc=1; }
  gitleaks git --no-banner --redact --staged . >/dev/null 2>&1 \
    || { echo "gitleaks: findings in staged changes (run: gitleaks git --staged --redact -v .)"; rc=1; }
  gitleaks git --no-banner --redact --pre-commit . >/dev/null 2>&1 \
    || { echo "gitleaks: findings in unstaged changes (run: gitleaks git --pre-commit --redact -v .)"; rc=1; }
  if [ "$explicit" -eq 1 ]; then
    for f in "${files[@]}"; do
      gitleaks dir --no-banner --redact "$f" >/dev/null 2>&1 \
        || { echo "gitleaks: findings in $f (run: gitleaks dir --redact -v $f)"; rc=1; }
    done
  fi
else
  echo "note: gitleaks not on PATH; secret-entropy scan skipped" >&2
fi

[ "$rc" -eq 0 ] && echo "sanitized: ok (${#files[@]} files, ${#staged[@]} staged)"
exit "$rc"
