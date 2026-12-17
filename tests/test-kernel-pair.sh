#!/bin/bash
# Offline tests for scripts/verify-kernel-pair.sh: the registry lookup is
# replaced by BASE_KERNEL_LABEL.
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
check=${repo_root}/scripts/verify-kernel-pair.sh

work=$(mktemp -d "${TMPDIR:-/tmp}/emryk-kernel-pair.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

digest_a=$(printf 'a%.0s' {1..64})
digest_b=$(printf 'b%.0s' {1..64})
cat > "$work/Containerfile" <<CF
FROM ghcr.io/ublue-os/akmods-nvidia-open:main-45-7.3.8-300.fc45.x86_64@sha256:${digest_a} AS akmods
FROM ghcr.io/ublue-os/kinoite-main:45@sha256:${digest_b} AS kinoite
CF

# Matching pair passes.
BASE_KERNEL_LABEL=7.3.8-300.fc45.x86_64 "$check" "$work/Containerfile" >/dev/null

# expect_fail <description> <expected text> <label> <containerfile>
expect_fail() {
    local output
    if output=$(BASE_KERNEL_LABEL=$3 "$check" "$4" 2>&1); then
        echo >&2 "kernel pair check passed: $1"
        exit 1
    fi
    if ! grep -Fq -- "$2" <<<"$output"; then
        echo >&2 "kernel pair check failed without the expected message ($1):"
        echo >&2 "$output"
        exit 1
    fi
}

expect_fail "base kernel newer than akmods tag" \
    "Bump the akmods tag to main-45-7.3.9-300.fc45.x86_64" \
    7.3.9-300.fc45.x86_64 "$work/Containerfile"

expect_fail "base has no ostree.linux label" \
    "has no ostree.linux label" \
    "" "$work/Containerfile"

# A base pinned by tag only must not be accepted.
sed 's/@sha256:b\{64\}//' "$work/Containerfile" > "$work/Containerfile.unpinned"
expect_fail "kinoite-main not digest-pinned" \
    "Could not parse the digest-pinned kinoite-main FROM line" \
    7.3.8-300.fc45.x86_64 "$work/Containerfile.unpinned"

grep -v akmods-nvidia-open "$work/Containerfile" > "$work/Containerfile.noakmods"
expect_fail "no akmods FROM line" \
    "Could not parse the akmods-nvidia-open kernel" \
    7.3.8-300.fc45.x86_64 "$work/Containerfile.noakmods"

# The repository's own pins must parse (no registry access needed for that).
BASE_KERNEL_LABEL=$(grep -oP 'akmods-nvidia-open:main-[0-9]+-\K[^@[:space:]]+' "$repo_root/Containerfile") \
    "$check" "$repo_root/Containerfile" >/dev/null

echo "kernel pair check tests passed"
