# pimod

Reconfigure Raspberry Pi images with an easy, Docker-like configuration file.

pimod mounts a copy of an existing SD card image, for example Raspberry Pi OS, OpenWrt or a Jetson image, and modifies it inside a QEMU chroot. ARM code from the image runs on any host, such as an x86_64 laptop or a CI runner. The steps are written in a **Pifile**, a recipe inspired by the Dockerfile.

- Source, documentation and issues: https://github.com/Nature40/pimod
- The same images are available as `ghcr.io/nature40/pimod`
- Releases and changelog: https://github.com/Nature40/pimod/releases

## Example Pifile

```
FROM https://downloads.raspberrypi.org/raspios_lite_arm64/images/raspios_lite_arm64-2023-02-22/2023-02-21-raspios-bullseye-arm64-lite.img.xz
TO my-pi.img

# Grow the image by 100 MB
PUMP 100M

# Install an SSH key and enable SSH
RUN mkdir -p /home/pi/.ssh
INSTALL id_rsa.pub /home/pi/.ssh/authorized_keys
RUN raspi-config nonint do_ssh 0

# Install software
RUN apt-get update
RUN apt-get install -y cowsay
```

`FROM`, `INCLUDE` and `INSTALL` accept local paths, `http(s)://` URLs and `s3://BUCKET/KEY` URLs. Downloads are cached across builds. Other commands include `ENV`, `WORKDIR`, `HOST`, `CACHE`, `ADDPART`, `ZERO` and `SHRINK`. See the full reference at https://github.com/Nature40/pimod#pifile.

## Usage

pimod needs loop devices and binfmt, so the container must run with `--privileged`. Mount the directory that contains your Pifile and run pimod from it:

```sh
docker run --rm --privileged \
  -v "$PWD":/work -w /work \
  nature40/pimod pimod.sh Pifile
```

Don't mount your directory at `/pimod`: that is where pimod itself is installed in the image.

Downloaded images are cached in `.cache` in that directory. Set `PIMOD_CACHE` to put the cache somewhere else:

```sh
docker run --rm --privileged \
  -v "$PWD":/work -w /work \
  -v pimod-cache:/cache -e PIMOD_CACHE=/cache \
  nature40/pimod pimod.sh Pifile
```

Options of `pimod.sh`:

```
-c --cache DEST   Define cache location.
-d --debug        Debug on failure; run an interactive shell before tear down.
-r --resolv TYPE  Which /etc/resolv.conf to use for networking: auto, guest or host.
-t --trace        Trace each executed command for debugging.
```

## Tags

| Tag      | Description                            |
|----------|----------------------------------------|
| `latest` | Current `master` branch                |
| `vX.Y.Z` | Released versions, e.g. `v0.11.0`      |

Images are available for `linux/amd64`, `linux/arm64` and `linux/arm/v7`.

## Security updates

The image is based on `debian:trixie-slim`. `latest` and the newest release are scanned daily for known vulnerabilities and rebuilt when fixed packages are available. Each image carries an SBOM and build provenance attestation, and every GitHub release lists SPDX SBOMs for all platforms.

## Without Docker

pimod is also available as a GitHub Action (`uses: Nature40/pimod@vX.Y.Z`), and it runs directly on Debian-based hosts. See https://github.com/Nature40/pimod#installation-usage.

## License

GPL-3.0, see https://github.com/Nature40/pimod/blob/master/LICENSE
