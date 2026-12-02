#!/usr/bin/env bash
# Shared pass/fail helpers for scripts/test-*.sh guard scripts.

failures="${failures:-0}"

record_pass() { printf '  ✓ %s\n' "$1"; }

record_fail() {
    printf '  ✗ %s\n' "$1" >&2
    if [[ -n "${2:-}" ]]; then
        printf '      %s\n' "$2" >&2
    fi
    failures=$((failures + 1))
}
