#!/usr/bin/env bash
# Runs INSTALL with s3:// URLs against local S3 servers (rclone serve s3), one
# requiring signed requests and one allowing anonymous access, and checks the
# installed files, the cache and that the secret key is never printed.
# Does not need root or an image: CHROOT_MOUNT is a plain directory.
# Requires rclone (1.65 or later), python3 and curl.
#
# Usage: tests/s3.sh

set -euo pipefail

root="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null && pwd)"
work=$(mktemp -d)
pids=()
trap 'for pid in "${pids[@]}"; do kill "${pid}" 2>/dev/null; done; rm -rf "${work}"' EXIT
cd "${work}"

# Everything printed is also logged, to check that the secret is not in it.
exec > >(tee "${work}/output.log") 2>&1

# shellcheck source=../modules/from_remote.sh
. "${root}/modules/from_remote.sh"
# shellcheck source=../stages/30-chroot.sh
. "${root}/stages/30-chroot.sh"

CHROOT_MOUNT="${work}/mnt"
PIMOD_CACHE="${work}/cache"
mkdir -p "${CHROOT_MOUNT}" private/bucket/dir public/bucket

fail() {
  echo "### FAIL: $*"
  exit 1
}

free_port() {
  python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'
}

# serve DIR PORT [AUTH_KEY] serves DIR as S3, with buckets as directories.
serve() {
  rclone serve s3 --addr "127.0.0.1:${2}" ${3:+--auth-key "${3}"} "${1}" > "${1}.log" 2>&1 &
  local pid=$!
  pids+=("${pid}")
  for _ in $(seq 300); do
    curl -s -o /dev/null "http://127.0.0.1:${2}/" && return
    kill -0 "${pid}" 2>/dev/null || break
    sleep 0.1
  done
  cat "${1}.log"
  fail "S3 server on port ${2} did not start"
}

# install_fails URL checks that INSTALL of URL fails and leaves nothing in
# the cache or the image.
install_fails() {
  local url="${1}"

  if INSTALL "${url}" /failed; then
    fail "INSTALL of ${url} succeeded"
  fi
  [[ -z "$(find "${PIMOD_CACHE}" -name '*.part' 2>/dev/null)" ]] || fail "${url} left a .part file in the cache"
  [[ ! -e "${CHROOT_MOUNT}/failed" ]] || fail "${url} was installed"
}

echo "private content" > private/bucket/dir/file
echo "public content" > public/bucket/file

# The secret contains characters that need escaping in curl's config.
export AWS_ACCESS_KEY_ID="pimod-test"
export AWS_SECRET_ACCESS_KEY='se"cr\et-4b1d'
export AWS_REGION="test-region"

private_port=$(free_port)
serve private "${private_port}" "${AWS_ACCESS_KEY_ID},${AWS_SECRET_ACCESS_KEY}"
public_port=$(free_port)
serve public "${public_port}"

# A signed request downloads the object to the cache below the endpoint's host.
export AWS_ENDPOINT_URL="http://127.0.0.1:${private_port}"
INSTALL 600 s3://bucket/dir/file /file
[[ "$(cat "${CHROOT_MOUNT}/file")" == "private content" ]] || fail "s3 URL was not installed"
[[ "$(stat -c %a "${CHROOT_MOUNT}/file")" == "600" ]] || fail "mode was not applied"
[[ -f "${PIMOD_CACHE}/127.0.0.1:${private_port}/bucket/dir/file" ]] || fail "s3 URL was not cached below the endpoint's host"

# Failing requests: a missing object, a wrong secret, no credentials for a
# private bucket and a URL without a key.
install_fails s3://bucket/dir/missing
AWS_SECRET_ACCESS_KEY="wrong" install_fails s3://bucket/dir/other
AWS_ACCESS_KEY_ID="" install_fails s3://bucket/dir/other
install_fails s3://bucket

# Without credentials, requests are not signed, e.g., for public buckets.
AWS_ENDPOINT_URL="http://127.0.0.1:${public_port}" AWS_ACCESS_KEY_ID="" INSTALL s3://bucket/file /public
[[ "$(cat "${CHROOT_MOUNT}/public")" == "public content" ]] || fail "anonymous s3 URL was not installed"

# Once cached, an s3 URL is installed without the server.
for pid in "${pids[@]}"; do
  kill "${pid}"
done
pids=()
INSTALL s3://bucket/dir/file /cached
[[ "$(cat "${CHROOT_MOUNT}/cached")" == "private content" ]] || fail "cached s3 URL was not installed"

if grep -qF "${AWS_SECRET_ACCESS_KEY}" output.log; then
  fail "the secret key was printed"
fi

echo "### OK"
