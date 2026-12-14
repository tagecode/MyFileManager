#!/bin/bash
# Quick P0 acceptance probe. UI-only checks stay manual; see docs/P0-acceptance.md.
#
#   ./tools/p0-smoke.sh            # build, tests, localization, feature probes
#   ./tools/p0-smoke.sh --perf     # + 1k/10k/100k first-paint budgets
#   ./tools/p0-smoke.sh --strict   # exit 1 when any check fails
#
# The static probes only prove a code path exists. They are a dashboard, not
# sign-off; the P0-* manual checks remain the source of truth.
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
scratch="$HOME/Library/Developer/MyFileManager/test-build"
release_scratch="$HOME/Library/Developer/MyFileManager/release-build"
perf=0
strict=0

for arg in "$@"; do
    case "$arg" in
        --perf) perf=1 ;;
        --strict) strict=1 ;;
        -h|--help)
            sed -n '2,9p' "$0"
            exit 0
            ;;
        *)
            echo "unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

pass=0
fail=0
skip=0

record() {
    local status=$1 id=$2 message=$3
    case "$status" in
        PASS) pass=$((pass + 1)) ;;
        FAIL) fail=$((fail + 1)) ;;
        SKIP) skip=$((skip + 1)) ;;
    esac
    printf '%-5s %-14s %s\n' "$status" "$id" "$message"
}

run() {
    local id=$1
    shift
    local log="/tmp/p0-smoke-${id//[^A-Za-z0-9]/_}.log"
    if "$@" >"$log" 2>&1; then
        record PASS "$id" "ok"
    else
        record FAIL "$id" "failed; log: $log"
        tail -n 8 "$log" | sed 's/^/      /'
    fi
}

probe() {
    local id=$1 pattern=$2 description=$3
    if grep -rEq "$pattern" "$root/Sources" >/dev/null 2>&1; then
        record PASS "$id" "$description (source probe only)"
    else
        record FAIL "$id" "$description: not implemented"
    fi
}

echo "P0 smoke check — $root"
echo

echo "== Build and tests =="
run P0-BUILD swift build --scratch-path "$scratch"
run P0-KIT-TESTS swift test --scratch-path "$scratch" --filter P0AcceptanceTests
run P0-REGRESSION swift test --scratch-path "$scratch"
if [ -x "$root/tools/check-localization.sh" ]; then
    run P0-L10N "$root/tools/check-localization.sh"
else
    record SKIP P0-L10N "tools/check-localization.sh is not executable"
fi

echo
echo "== Feature probes (existence only) =="
probe P0-BRW05 'TabState|TabBar|tabBar' 'tabs'
probe P0-BRW06 'PaneState|secondPane|HSplitView' 'dual panes'
probe P0-BRW07 'Breadcrumb|PathBar' 'breadcrumb / path bar'
probe P0-OPS01 'NSPasteboard' 'clipboard'
probe P0-OPS02 'registerForDraggedTypes|NSFilePromiseProvider' 'drag and drop'
probe P0-OPS03 'trashItem' 'rename / trash'
probe P0-OPS05 'TransferQueue' 'transfer queue'
probe P0-OPS06 'ConflictResolution' 'conflict resolution'
probe P0-OPS07 'OperationJournal|FileUndo' 'operation undo'
probe P0-PRV03 'QLThumbnailGenerator' 'thumbnails'
probe P0-SRCH02 'RecursiveSearch' 'recursive search'
probe P0-SET08 'Full Disk Access|FDA' 'privacy / full disk access'

if [ "$perf" = 1 ]; then
    echo
    echo "== Directory budgets (Intel 4.3) =="
    bin="$release_scratch/release/MyFileManager"
    if ! swift build -c release --product MyFileManager --scratch-path "$release_scratch" >/tmp/p0-smoke-release.log 2>&1; then
        record FAIL P0-PERF "release build failed; log: /tmp/p0-smoke-release.log"
    elif [ ! -x "$bin" ]; then
        record FAIL P0-PERF "missing $bin"
    else
        budget_check() {
            local count=$1
            local budget=$2
            local dir="/tmp/mfm-p0-bench/$count"
            if [ ! -d "$dir" ]; then
                mkdir -p "$dir"
                local i=1
                while [ "$i" -le "$count" ]; do
                    : > "$dir/file-$i.txt"
                    i=$((i + 1))
                done
                # Keep Spotlight from indexing the generated tree.
                touch "$dir/.metadata_never_index" 2>/dev/null || true
            fi
            local log="/tmp/p0-smoke-dir-$count.log"
            APP_BENCHMARK=1 APP_DIR_BENCHMARK_PATH="$dir" "$bin" >"$log" 2>&1
            local line
            line=$(grep '\[dir\] first-worst=' "$log" | tail -n 1)
            if [ -z "$line" ]; then
                record FAIL "P0-PERF-$count" "no result; log: $log"
                return
            fi
            local amount unit seconds
            amount=$(printf '%s\n' "$line" | sed -E 's/.*first-worst=([0-9.]+) ([^ ]+).*/\1/')
            unit=$(printf '%s\n' "$line" | sed -E 's/.*first-worst=[0-9.]+ ([^ ]+).*/\1/')
            seconds=$(awk -v a="$amount" -v u="$unit" 'BEGIN {
                if (u ~ /^millisecond/) print a / 1000;
                else if (u ~ /^microsecond/) print a / 1000000;
                else if (u ~ /^nanosecond/) print a / 1000000000;
                else print a;
            }')
            local verdict message
            verdict=$(awk -v s="$seconds" -v b="$budget" 'BEGIN { print (s <= b) ? "PASS" : "FAIL" }')
            message="first-paint worst=${amount} ${unit} (budget ${budget}s)"
            record "$verdict" "P0-PERF-$count" "$message"
            grep '\[dir\] rss=' "$log" | tail -n 1 | sed 's/^/      /'
        }
        budget_check 1000 0.1
        budget_check 10000 0.3
        budget_check 100000 2.0
    fi
fi

echo
echo "PASS=$pass FAIL=$fail SKIP=$skip"
echo "Manual checks are listed in docs/P0-acceptance.md; this script cannot sign off UI behavior."
if [ "$strict" = 1 ] && [ "$fail" -gt 0 ]; then
    exit 1
fi
exit 0
