#!/usr/bin/env bash
# Checks that every relative markdown link in docs/, CLAUDE.md and README.md points at
# a file that exists (URLs, anchors and mailto: are skipped), and that every doc is
# linked from docs/README.md, or from docs/adr/README.md for an ADR.
# Runs in `just ci` and in pr.yml.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

files=(CLAUDE.md README.md)
while IFS= read -r -d '' f; do
    files+=("$f")
done < <(find docs -name '*.md' -print0 2>/dev/null)

fail=0
for f in "${files[@]}"; do
    [ -f "$f" ] || continue
    dir="$(dirname "$f")"
    # Extract the (target) part of every [text](target) markdown link.
    while IFS= read -r target; do
        [ -z "$target" ] && continue
        case "$target" in
            http://*|https://*|mailto:*|\#*) continue ;;
        esac
        target="${target%%#*}"   # strip a trailing #anchor
        [ -z "$target" ] && continue
        resolved="$dir/$target"
        if [ ! -e "$resolved" ]; then
            echo "BROKEN LINK: $f -> $target" >&2
            fail=1
        fi
    done < <(sed -E 's/`[^`]*`//g' "$f" | grep -oE '\]\([^)]+\)' | sed -E 's/^\]\((.*)\)$/\1/')
done

# Every doc must be in the index, or nobody finds it.
while IFS= read -r f; do
    case "$f" in
        docs/README.md) continue ;;
        docs/adr/[0-9]*) index=docs/adr/README.md target="${f#docs/adr/}" ;;
        *) index=docs/README.md target="${f#docs/}" ;;
    esac
    if ! grep -qF "]($target)" "$index"; then
        echo "NOT IN INDEX: $f (add a line to $index)" >&2
        fail=1
    fi
done < <(find docs -name '*.md' | sort)

if [ "$fail" -ne 0 ]; then
    echo "error: fix the docs above; the standard is in docs/README.md" >&2
    exit 1
fi
echo "ok: doc links and index"
