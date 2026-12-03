#!/usr/bin/env bash
# Runs INSTALL with local files and with URLs served from a local HTTP server
# and checks the installed files and the cache. Does not need root or an
# image: CHROOT_MOUNT is a plain directory.
# Requires python3 and curl.
#
# Usage: tests/install.sh

set -euo pipefail

root="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null && pwd)"
work=$(mktemp -d)
server_pid=""
trap '[[ -n "${server_pid}" ]] && kill "${server_pid}"; rm -rf "${work}"' EXIT
cd "${work}"

# shellcheck source=../modules/from_remote.sh
. "${root}/modules/from_remote.sh"
# shellcheck source=../stages/30-chroot.sh
. "${root}/stages/30-chroot.sh"

CHROOT_MOUNT="${work}/mnt"
PIMOD_CACHE="${work}/cache"
mkdir -p "${CHROOT_MOUNT}" srv/releases

fail() {
  echo "### FAIL: $*"
  exit 1
}

echo "remote content" > srv/releases/file
echo "local content" > local

port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
# Serves srv and redirects /redirect to /releases/file, like GitHub release
# downloads redirect to their storage.
python3 - "${port}" > server.log 2>&1 <<'EOF' &
import functools, http.server, sys

class Handler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/releases/file")
            self.end_headers()
        else:
            super().do_GET()

handler = functools.partial(Handler, directory="srv")
http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), handler).serve_forever()
EOF
server_pid=$!
url="http://127.0.0.1:${port}/releases/file"
cached="${PIMOD_CACHE}/127.0.0.1:${port}/releases/file"

for _ in $(seq 50); do
  curl -fs -o /dev/null "${url}" && break
  sleep 0.1
done

# A URL is downloaded to the cache and installed.
INSTALL "${url}" /file
[[ "$(cat "${CHROOT_MOUNT}/file")" == "remote content" ]] || fail "URL was not installed"
[[ -f "${cached}" ]] || fail "URL was not cached at ${cached}"

# The optional mode applies to URLs as well.
INSTALL 755 "${url}" /executable
[[ "$(stat -c %a "${CHROOT_MOUNT}/executable")" == "755" ]] || fail "mode was not applied"

# A URL into a directory uses the URL's file name.
mkdir "${CHROOT_MOUNT}/dir"
INSTALL "${url}" /dir/
[[ -f "${CHROOT_MOUNT}/dir/file" ]] || fail "URL was not installed into the directory"

# Redirects are followed.
INSTALL "http://127.0.0.1:${port}/redirect" /redirected
[[ "$(cat "${CHROOT_MOUNT}/redirected")" == "remote content" ]] || fail "redirect was not followed"

# A missing URL fails and leaves nothing in the cache.
missing="${PIMOD_CACHE}/127.0.0.1:${port}/releases/missing"
if INSTALL "http://127.0.0.1:${port}/releases/missing" /missing; then
  fail "INSTALL of a missing URL succeeded"
fi
[[ ! -e "${missing}" && ! -e "${missing}.part" ]] || fail "missing URL left a file in the cache"
[[ ! -e "${CHROOT_MOUNT}/missing" ]] || fail "missing URL was installed"

# Once cached, a URL is installed without the server.
kill "${server_pid}"
wait "${server_pid}" || true
server_pid=""
INSTALL "${url}" /cached
[[ "$(cat "${CHROOT_MOUNT}/cached")" == "remote content" ]] || fail "cached URL was not installed"

# Local files are installed as before.
INSTALL 600 local /local
[[ "$(cat "${CHROOT_MOUNT}/local")" == "local content" ]] || fail "local file was not installed"
[[ "$(stat -c %a "${CHROOT_MOUNT}/local")" == "600" ]] || fail "mode was not applied to a local file"

echo "### OK"
