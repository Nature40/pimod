#!/usr/bin/env bash
# Runs CACHE and UNCACHE on a plain directory as CHROOT_MOUNT and checks that
# the cache is mounted, kept across mounts and unmounted again, and that
# invalid paths are rejected. Does not need an image.
# Requires root for the bind mounts.
#
# Usage: sudo tests/cache.sh

set -euo pipefail

root="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null && pwd)"
work=$(mktemp -d)
trap 'umount -R "${work}/mnt" 2>/dev/null || true; rm -rf "${work}"' EXIT
cd "${work}"

# shellcheck source=../modules/cache.sh
. "${root}/modules/cache.sh"
# shellcheck source=../stages/30-chroot.sh
. "${root}/stages/30-chroot.sh"

# The mount point is a mount itself, like the image's root file system, so
# umount -R in the trap cleans up everything below it.
CHROOT_MOUNT="${work}/mnt"
PIMOD_CACHE="${work}/cache"
mkdir -p "${CHROOT_MOUNT}"
mount -t tmpfs tmpfs "${CHROOT_MOUNT}"

fail() {
  echo "### FAIL: $*"
  exit 1
}

# mounted PATH succeeds if PATH in the image is a mount point.
mounted() {
  mountpoint -q "${CHROOT_MOUNT}${1}"
}

image="${CHROOT_MOUNT}/var/cache/x"
cache="${PIMOD_CACHE}/mounts/var/cache/x"
mkdir -p "${image}"
chown 1:2 "${image}"
chmod 750 "${image}"
echo "image" > "${image}/orig"

# CACHE hides the image's content and creates the cache with its owner and
# mode. A trailing slash is normalized.
CACHE /var/cache/x/
mounted /var/cache/x || fail "cache is not mounted"
[[ ! -e "${image}/orig" ]] || fail "image content is visible while cached"
[[ "$(stat -c %u:%g:%a "${cache}")" == "1:2:750" ]] || fail "cache did not get the owner and mode of the image directory"

# Files written while cached end up in the cache.
echo "cached" > "${image}/pkg"
[[ -f "${cache}/pkg" ]] || fail "file was not written to the cache"

# CACHE of a mounted path fails.
if CACHE /var/cache/x; then
  fail "CACHE of a mounted path succeeded"
fi

# UNCACHE shows the image's content again and keeps the cache.
UNCACHE /var/cache/x
mounted /var/cache/x && fail "cache is still mounted after UNCACHE"
[[ -f "${image}/orig" ]] || fail "image content is not visible after UNCACHE"
[[ ! -e "${image}/pkg" ]] || fail "cached file is in the image"
[[ -f "${cache}/pkg" ]] || fail "cached file was removed from the cache"

# The cache is kept across mounts; a missing path is created in the image.
CACHE /var/cache/x
[[ -f "${image}/pkg" ]] || fail "cached file is not back after CACHE"
CACHE /new/dir
mounted /new/dir || fail "cache for a missing path is not mounted"

# post_stage unmounts caches left mounted.
post_stage
mounted /var/cache/x && fail "post_stage did not unmount /var/cache/x"
mounted /new/dir && fail "post_stage did not unmount /new/dir"
[[ "${#CACHE_MOUNTS[@]}" -eq 0 ]] || fail "CACHE_MOUNTS is not empty after post_stage"

# Invalid paths fail and mount nothing.
ln -s /tmp "${CHROOT_MOUNT}/link"
echo "file" > "${CHROOT_MOUNT}/file"
for path in var/cache/x /var/../x / /link/x /file; do
  if CACHE "${path}"; then
    fail "CACHE ${path} succeeded"
  fi
done
mounted /link/x && fail "CACHE followed a symlink"
[[ "${#CACHE_MOUNTS[@]}" -eq 0 ]] || fail "an invalid path was mounted"
if UNCACHE /var/cache/x; then
  fail "UNCACHE of an unmounted path succeeded"
fi
if CACHE; then
  fail "CACHE without a path succeeded"
fi

echo "### OK"
