#!/usr/bin/env bash
# 本地 main → ali/main（私仓，细粒度历史）
#            → 扫描 → origin/main（公仓，独立历史，每次一个快照提交）
#
# 同步只搬文件内容（文档与代码），不携带私仓提交信息。
# 公仓自维护的路径列在 .public-sync-exclude 中：快照里保留公仓自己的版本，
# 不会被私仓覆盖。

set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT" || exit 4

PRIVATE_REMOTE=ali
PUBLIC_REMOTE=origin
LOCAL_REF=main
EXCLUDE_FILE="$ROOT/.public-sync-exclude"
STAMP=$(date +%F)
REPORT_DIR="$ROOT/.tmp/sync-public"
REPORT="$REPORT_DIR/$STAMP.md"
STATE="$REPORT_DIR/state.json"
EXTRA_PATTERNS="$REPORT_DIR/extra-patterns.txt"
mkdir -p "$REPORT_DIR"

DRY_RUN=0
SELF_TEST=0
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --self-test) SELF_TEST=1 ;;
        *) echo "unknown argument: $arg" >&2; exit 64 ;;
    esac
done

scan_text() {
    {
        grep -nEi \
            -e 'BEGIN [A-Z ]*PRIVATE KEY' \
            -e 'ghp_[A-Za-z0-9]{36}' \
            -e 'github_pat_[A-Za-z0-9_]{20,}' \
            -e 'AKIA[0-9A-Z]{16}' \
            -e 'sk-[A-Za-z0-9]{20,}' \
            -e 'xox[baprs]-[A-Za-z0-9-]{10,}' \
            -e '(api[_-]?key|secret|token|password|passwd|credential)[[:space:]]*[:=][[:space:]]*["'"'"'][^"'"'"']{8,}' \
            -e '\b(10\.[0-9]{1,3}|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]{1,3}\b' \
            -e '/home/(ccm|cncsmonster)\b'
    } || true
    if [ -f "$EXTRA_PATTERNS" ]; then
        grep -nEf "$EXTRA_PATTERNS" || true
    fi
}

scan_paths() {
    grep -nE \
        -e '(^|/)\.env($|\.)' \
        -e '(^|/)id_(rsa|dsa|ecdsa|ed25519)(\.pub)?$' \
        -e '\.(pem|key|p12|pfx)$' \
        | grep -vE '\.env\.(example|sample|template)$' \
        || true
}

# 快照树 = 私仓树，但排除项回填公仓自己的版本（公仓没有该路径时则移除）
build_snapshot_tree() {
    local tmp_index line mode type blob tree
    tmp_index=$(mktemp)
    rm -f "$tmp_index"
    export GIT_INDEX_FILE="$tmp_index"
    git read-tree "$LOCAL_SHA"

    while IFS= read -r line; do
        line=${line%%#*}
        line=$(printf '%s' "$line" | sed 's/[[:space:]]*$//')
        [ -n "$line" ] || continue

        while IFS= read -r p; do
            [ -n "$p" ] && git update-index --force-remove -- "$p"
        done < <(git ls-files | grep -E "$line" || true)

        while IFS= read -r p; do
            [ -n "$p" ] || continue
            mode=$(git ls-tree "$PUBLIC_SHA" -- "$p" | awk '{print $1}')
            type=$(git ls-tree "$PUBLIC_SHA" -- "$p" | awk '{print $2}')
            blob=$(git ls-tree "$PUBLIC_SHA" -- "$p" | awk '{print $3}')
            if [ "$type" = "blob" ]; then
                git update-index --add --cacheinfo "$mode,$blob,$p"
            fi
        done < <(git ls-tree -r "$PUBLIC_SHA" --name-only | grep -E "$line" || true)
    done < "$EXCLUDE_FILE"

    tree=$(git write-tree)
    unset GIT_INDEX_FILE
    rm -f "$tmp_index"
    printf '%s' "$tree"
}

if [ "$SELF_TEST" -eq 1 ]; then
    fail=0
    fake_token="ghp_""0123456789abcdefghijklmnopqrstuvwxyz"
    fake_key="-----BEGIN ""OPENSSH ""PRIVATE KEY-----"
    fake_ip="10.""1.2.3"
    fake_home="/home/""ccm/dotfiles"
    hits=$(printf '%s\n' \
        "token = \"$fake_token\"" \
        "$fake_key" \
        "host $fake_ip" \
        "path $fake_home" \
        | scan_text)
    [ -n "$hits" ] || { echo "SELF-TEST FAIL: known secrets not detected"; fail=1; }
    clean=$(printf '%s\n' \
        'pin = "cargo-binstall@v1.29.0"' \
        'timeout = 30' \
        'see https://opencode.ai/docs/' \
        | scan_text)
    [ -z "$clean" ] || { echo "SELF-TEST FAIL: clean text flagged: $clean"; fail=1; }
    badpath=$(printf '%s\n' '.env' 'deploy/id_ed25519' 'certs/server.pem' | scan_paths)
    [ -n "$badpath" ] || { echo "SELF-TEST FAIL: sensitive paths not detected"; fail=1; }
    okpath=$(printf '%s\n' 'scripts/install-uv.sh' 'manifest.toml' '.env.example' | scan_paths)
    [ -z "$okpath" ] || { echo "SELF-TEST FAIL: safe paths flagged: $okpath"; fail=1; }
    [ "$fail" -eq 0 ] && echo "SELF-TEST OK"
    exit "$fail"
fi

fetch_remote() {
    local remote=$1 attempt
    for attempt in 1 2 3; do
        if git fetch --quiet "$remote"; then return 0; fi
        sleep $((attempt * 20))
    done
    return 1
}

state_get() {
    [ -f "$STATE" ] || return 0
    python3 - "$STATE" "$1" <<'PY'
import json, sys
try:
    print(json.load(open(sys.argv[1])).get(sys.argv[2], ""))
except Exception:
    print("")
PY
}

if [ "$(git rev-parse --abbrev-ref HEAD)" != "$LOCAL_REF" ]; then
    echo "VERDICT: WRONG_BRANCH (checkout $LOCAL_REF first)"
    exit 3
fi

if ! fetch_remote "$PRIVATE_REMOTE"; then
    echo "VERDICT: FETCH_FAILED ($PRIVATE_REMOTE)"
    exit 4
fi
if ! fetch_remote "$PUBLIC_REMOTE"; then
    echo "VERDICT: FETCH_FAILED ($PUBLIC_REMOTE)"
    exit 4
fi

LOCAL_SHA=$(git rev-parse "$LOCAL_REF")
PRIVATE_SHA=$(git rev-parse "$PRIVATE_REMOTE/main" 2>/dev/null || echo "")
PUBLIC_SHA=$(git rev-parse "$PUBLIC_REMOTE/main" 2>/dev/null || echo "")

# ── 1. 私仓：细粒度历史，先备份 ──
PRIVATE_PUSHED=no
if [ "$PRIVATE_SHA" != "$LOCAL_SHA" ]; then
    if [ -n "$PRIVATE_SHA" ] && ! git merge-base --is-ancestor "$PRIVATE_SHA" "$LOCAL_SHA"; then
        echo "VERDICT: DIVERGED_PRIVATE (ali/main $PRIVATE_SHA is not an ancestor of local $LOCAL_SHA)"
        exit 3
    fi
    if [ "$DRY_RUN" -eq 0 ]; then
        if ! git push --quiet "$PRIVATE_REMOTE" "$LOCAL_SHA:refs/heads/main"; then
            echo "VERDICT: PUSH_FAILED ($PRIVATE_REMOTE)"
            exit 4
        fi
        PRIVATE_PUSHED=yes
    fi
fi

# ── 2. 公仓：独立历史，按文件差异生成一个快照提交 ──
if [ -z "$PUBLIC_SHA" ]; then
    echo "VERDICT: NO_PUBLIC_REF ($PUBLIC_REMOTE/main missing)"
    exit 4
fi

LAST_PUBLIC=$(state_get public_sha)
if [ -n "$LAST_PUBLIC" ] && [ "$PUBLIC_SHA" != "$LAST_PUBLIC" ]; then
    echo "VERDICT: DIVERGED_PUBLIC (origin/main $PUBLIC_SHA != last synced $LAST_PUBLIC)"
    exit 3
fi

if [ ! -f "$EXCLUDE_FILE" ]; then
    echo "VERDICT: MISSING_EXCLUDE_FILE ($EXCLUDE_FILE)"
    exit 4
fi

SNAPSHOT_TREE=$(build_snapshot_tree)

if git diff --quiet "$PUBLIC_SHA" "$SNAPSHOT_TREE" -- .; then
    echo "VERDICT: UP_TO_DATE (no file changes, private_pushed=$PRIVATE_PUSHED)"
    exit 0
fi

CHANGED_FILES=$(git diff --name-only "$PUBLIC_SHA" "$SNAPSHOT_TREE" | head -500)
ADDED_LINES=$(git diff --unified=0 "$PUBLIC_SHA" "$SNAPSHOT_TREE" -- . | grep -E '^\+' | grep -vE '^\+\+\+' | sed 's/^+//')

PATH_HITS=$(printf '%s\n' "$CHANGED_FILES" | scan_paths)
TEXT_HITS=$(printf '%s\n' "$ADDED_LINES" | scan_text)

if [ -n "$PATH_HITS" ] || [ -n "$TEXT_HITS" ]; then
    {
        echo "# 公开同步被拦截 $STAMP"
        echo
        echo "本地 main: \`$LOCAL_SHA\`，公开 main: \`$PUBLIC_SHA\`"
        echo "私仓推送: $PRIVATE_PUSHED"
        echo
        [ -n "$PATH_HITS" ] && { echo "## 敏感文件路径"; printf '%s\n' "$PATH_HITS" | head -40; echo; }
        [ -n "$TEXT_HITS" ] && { echo "## 新增行命中"; printf '%s\n' "$TEXT_HITS" | head -40; echo; }
        echo "未向公开仓推送任何内容。"
    } >"$REPORT"
    echo "VERDICT: FINDINGS (private_pushed=$PRIVATE_PUSHED, see $REPORT)"
    exit 2
fi

FILE_COUNT=$(git diff --name-only "$PUBLIC_SHA" "$SNAPSHOT_TREE" | wc -l | tr -d ' ')
MSG=$(printf 'sync: %s (%s files)' "$STAMP" "$FILE_COUNT")

if [ "$DRY_RUN" -eq 1 ]; then
    echo "VERDICT: CLEAN_DRY_RUN (private_pushed=$PRIVATE_PUSHED, would add 1 snapshot, files=$FILE_COUNT)"
    exit 0
fi

SNAPSHOT=$(printf '%s\n' "$MSG" | git commit-tree "$SNAPSHOT_TREE" -p "$PUBLIC_SHA")

if git push --quiet "$PUBLIC_REMOTE" "$SNAPSHOT:refs/heads/main"; then
    python3 - "$STATE" "$SNAPSHOT" "$LOCAL_SHA" "$STAMP" <<'PY'
import json, sys
json.dump({"public_sha": sys.argv[2], "private_sha": sys.argv[3], "synced_at": sys.argv[4]},
          open(sys.argv[1], "w"), indent=2)
PY
    echo "VERDICT: PUSHED (private=$PRIVATE_PUSHED, snapshot $SNAPSHOT, files=$FILE_COUNT)"
    exit 0
fi

echo "VERDICT: PUSH_FAILED ($PUBLIC_REMOTE)"
exit 4
