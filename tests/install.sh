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
# Serves srv plus some special paths:
# - /redirect redirects to /releases/file, like GitHub release downloads
#   redirect to their storage,
# - /truncated announces 100 bytes but closes the connection after 10,
# - /flaky answers 503 on the first request and serves a file afterwards,
# - /unavailable always answers 503.
python3 - "${port}" > server.log 2>&1 <<'EOF' &
import functools, http.server, sys

class Handler(http.server.SimpleHTTPRequestHandler):
    flaky_requests = 0

    def do_GET(self):
        if self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/releases/file")
            self.end_headers()
        elif self.path == "/truncated":
            self.send_response(200)
            self.send_header("Content-Length", "100")
            self.end_headers()
            self.wfile.write(b"x" * 10)
        elif self.path == "/flaky" and Handler.flaky_requests == 0:
            Handler.flaky_requests += 1
            self.send_response(503)
            self.end_headers()
        elif self.path == "/flaky":
            self.path = "/releases/file"
            super().do_GET()
        elif self.path == "/unavailable":
            self.send_response(503)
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

# A temporary server error is retried.
INSTALL "http://127.0.0.1:${port}/flaky" /flaky
[[ "$(cat "${CHROOT_MOUNT}/flaky")" == "remote content" ]] || fail "temporary server error was not retried"

# install_fails URL checks that INSTALL of URL fails and leaves nothing in
# the cache or the image.
install_fails() {
  local url="${1}"
  local cached_path="${PIMOD_CACHE}/${url#*://}"

  if INSTALL "${url}" /failed; then
    fail "INSTALL of ${url} succeeded"
  fi
  [[ ! -e "${cached_path}" && ! -e "${cached_path}.part" ]] || fail "${url} left a file in the cache"
  [[ ! -e "${CHROOT_MOUNT}/failed" ]] || fail "${url} was installed"
}

# Broken downloads fail: a missing file, a connection closed mid-download, a
# lasting server error and a refused connection.
install_fails "http://127.0.0.1:${port}/releases/missing"
install_fails "http://127.0.0.1:${port}/truncated"
install_fails "http://127.0.0.1:${port}/unavailable"
closed_port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
install_fails "http://127.0.0.1:${closed_port}/releases/file"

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
