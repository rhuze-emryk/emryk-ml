#!/usr/bin/env bash
# Fail before the image build when the two base pins in Containerfile carry
# different kernels.
#
# The akmods-nvidia-open tag names the kernel its modules were built for
# (main-<fedora>-<kver>). The kinoite-main pin is a bare digest, and Renovate
# refreshes it without touching that tag, so a base refresh can pair a new
# kernel with modules built for an older one. build.yml already checks this
# after the build, but a mismatched pair usually breaks the ~8 minute build
# first, with an error that does not name the cause (dnf "nothing provides
# kernel-uname-r", or whatever else changed in the new base). This runs in
# seconds and says what to do.
#
# The base kernel is read from the `ostree.linux` label of the exact pinned
# digest. A missing label is an error, never a pass.
#
# Usage: scripts/verify-kernel-pair.sh [Containerfile]
# Env:   BASE_KERNEL_LABEL  use this value instead of asking the registry
#                           (tests only)
set -euo pipefail

containerfile=${1:-Containerfile}

die() {
    echo "::error::$*" >&2
    exit 1
}

akmods_kver=$(grep -oP 'akmods-nvidia-open:main-[0-9]+-\K[^@[:space:]]+' "$containerfile" || true)
akmods_major=$(grep -oP 'akmods-nvidia-open:main-\K[0-9]+' "$containerfile" || true)
[[ -n $akmods_kver && -n $akmods_major ]] \
    || die "Could not parse the akmods-nvidia-open kernel from ${containerfile} — has the FROM line format changed?"

base_ref=$(grep -oP '^FROM \Kghcr\.io/ublue-os/kinoite-main:[0-9]+@sha256:[0-9a-f]{64}(?= AS kinoite$)' "$containerfile" || true)
[[ -n $base_ref ]] \
    || die "Could not parse the digest-pinned kinoite-main FROM line from ${containerfile} — has its format changed?"

if [[ -v BASE_KERNEL_LABEL ]]; then
    base_kver=$BASE_KERNEL_LABEL
else
    # skopeo rejects a reference carrying both a tag and a digest; the digest
    # is the pin, so drop the tag.
    base_repo=${base_ref%%:*}
    base_digest=${base_ref#*@}
    base_kver=$(skopeo inspect --no-tags "docker://${base_repo}@${base_digest}" | jq -r '.Labels["ostree.linux"] // ""')
fi

echo "akmods tag kernel : ${akmods_kver}"
echo "base image kernel : ${base_kver:-<no ostree.linux label>}"

[[ -n $base_kver ]] \
    || die "${base_ref} has no ostree.linux label, so its kernel cannot be compared with the akmods tag before the build. Check how upstream now records the kernel and update scripts/verify-kernel-pair.sh."

[[ $akmods_kver == "$base_kver" ]] \
    || die "kinoite-main ships kernel ${base_kver} but the akmods-nvidia-open tag in ${containerfile} is pinned to ${akmods_kver}. Bump the akmods tag to main-${akmods_major}-${base_kver} (tag and digest together); see UPDATING.md, Base/kernel coupling."

echo "✓ akmods tag kernel matches the pinned base kernel (${base_kver})"
