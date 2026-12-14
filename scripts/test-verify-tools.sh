#!/usr/bin/env bash
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python=$(command -v python3)
verify() { TOOL_INSTALLER_STRICT=0 PATH="$tmp" HOME="$tmp" "$python" "$root/scripts/verify-tools.py" >"$tmp/log"; }
if verify; then exit 1; fi
grep -q '^FAIL lua-language-server' "$tmp/log"
grep -q '^WARN codex' "$tmp/log"
grep -q '^FAIL gms' "$tmp/log"
grep -q '^FAIL btop' "$tmp/log"
awk '/^FAIL /{print $2}' "$tmp/log" >"$tmp/names"
while read -r name; do ln -s /usr/bin/true "$tmp/$name"; done <"$tmp/names"
if verify; then echo 'FAIL: accepted missing btop version'; exit 1; fi
rm "$tmp/btop"
pin=$(sed -n 's/^"btop@v\([0-9.]*\)".*/\1/p' "$root/tools.toml")
[[ -n "$pin" ]]
printf '#!/bin/sh\nprintf "btop version: \\033[1m%%s\\033[0m\\n" "$BTOP_TEST_VERSION"\n' >"$tmp/btop"
chmod +x "$tmp/btop"
export BTOP_TEST_VERSION="$pin.1"
if verify; then echo 'FAIL: accepted wrong btop version'; exit 1; fi
export BTOP_TEST_VERSION="$pin"
verify
export BTOP_TEST_VERSION="$pin+87bb161"
verify
ln -sf /usr/bin/false "$tmp/lua-language-server"
if verify; then exit 1; fi
grep -q '^FAIL lua-language-server' "$tmp/log"
echo 'PASS: missing, optional and broken commands'
