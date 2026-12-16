# pimod
[![CI: Tests](https://github.com/Nature40/pimod/actions/workflows/tests.yml/badge.svg)](https://github.com/Nature40/pimod/actions/workflows/tests.yml)
[![CI: Shellcheck](https://github.com/Nature40/pimod/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/Nature40/pimod/actions/workflows/shellcheck.yml)
[![CI: Build and upload Docker image](https://github.com/Nature40/pimod/actions/workflows/dockerhub.yml/badge.svg)](https://github.com/Nature40/pimod/actions/workflows/dockerhub.yml)
[![Docker Hub: Version](https://img.shields.io/docker/v/nature40/pimod?color=blue&label=Docker%20Hub&logo=docker&logoColor=lightgrey&sort=semver)](https://hub.docker.com/r/nature40/pimod/tags)

Reconfigure Raspberry Pi images with an easy, Docker-like configuration file.

## About
pimod overtakes a given Raspberry Pi image file by mounting a copy and modifying it within a QEMU chroot.
This allows the execution of a Pi's ARM code on whatever target, e.g., a x86\_64 host.

To ease the usability, a Docker-inspired recipe, called the Pifile, is used to instrument pimod.

```
# Example Pifile to create a customized version of the Raspberry Pi OS Lite

# Based on a remote image, which will be cached locally, create the altered raspi_example.img file
FROM https://downloads.raspberrypi.org/raspios_lite_arm64/images/raspios_lite_arm64-2023-02-22/2023-02-21-raspios-bullseye-arm64-lite.img.xz
TO rapsi_example.img

# Increase the image by 100 MB
PUMP 100M

# Install an ssh key from local sources
RUN mkdir -p /home/pi/.ssh
INSTALL id_rsa.pub /home/pi/.ssh/authorized_keys

# Enable the serial console and SSH
RUN raspi-config nonint do_serial 0
RUN raspi-config nonint do_ssh 0

# Install the important cowsay util
RUN apt-get update
RUN apt-get install -y cowsay
```

## Installation, Usage
```
Usage: pimod.sh [Options] Pifile

Options:
  -b --bmap         Create a block map (bmap) of the image as IMAGE.bmap, which
                    lets bmaptool skip unused blocks when flashing.
  -c --cache DEST   Define cache location.
  -d --debug        Debug on failure; run an interactive shell before tear down.
  -h --help         Print this help message.
  -r --resolv TYPE  Specify which /etc/resolv.conf file to use for networking.
                    By default, TYPE "auto" is used, which prefers an already
                    existing resolv.conf, only to be replaced by the host's if
                    missing.
                    TYPE "guest" never mounts the host's file within the guest,
                    even when such a file is absent within the image.
                    TYPE "host" always uses the host's file within the guest.
                    Be aware that when run within Docker, the host's file might
                    be Docker's resolv.conf file.
  -t --trace        Trace each executed command for debugging.
```

### Block Maps
With `--bmap`, pimod writes a block map next to the image, e.g., `rpi.img.bmap` for `rpi.img`.
It lists the parts of the image that hold data, so that [bmaptool](https://github.com/yoctoproject/bmaptool) (`bmaptool copy --bmap rpi.img.bmap rpi.img /dev/sdX`) and other flashing tools only write those and skip the rest.

The map is created after all stages, so it matches the final image, including a `SHRINK`.
pimod deallocates runs of zeros in the image file (`fallocate --dig-holes`) and maps everything else; the content of the image does not change.
Unused space of the root filesystem is only left out if it holds zeros, so use `ZERO` in the Pifile for a small map.
pimod prints a hint if `--bmap` is used without `ZERO`.

`--bmap` requires `bmaptool` and only works for image files, not block devices.
The filesystem holding the image has to report holes in files.
This is the case for common Linux filesystems such as ext4, xfs or btrfs, natively or in Docker on Linux, but not for images on a bind mount of Docker Desktop on macOS or Windows, whose file sharing hides holes: there, creating the map fails.

### Docker
#### Getting or Building the Docker Image
There are pre-built images available on [GitHub Container Registry](https://github.com/Nature40/pimod/pkgs/container/pimod) and, with the same tags, on [Docker Hub](https://hub.docker.com/r/nature40/pimod):

```sh
docker pull ghcr.io/nature40/pimod
# or
docker pull nature40/pimod
```

`latest` and the newest release are checked for known vulnerabilities daily and rebuilt when fixed packages are available.
Each GitHub release lists the image's SBOMs.

Alternatively, you can simply build the image yourself locally.
This is essential for development, among other things:

```sh
git clone https://github.com/Nature40/pimod.git
cd pimod
docker build -t nature40/pimod .
```

#### Using the Docker Image
Afterwards, the Docker image can either be used by `docker` or `docker compose`:

```sh
# Using Docker, run from the directory containing the Pifile:
docker run --rm --privileged -v "$PWD":/work -w /work ghcr.io/nature40/pimod pimod.sh Pifile

# Using Docker from within this repository, with local changes to pimod:
docker run --rm --privileged -v "$PWD":/pimod nature40/pimod pimod.sh examples/RPi-OpenWRT.Pifile

# Using Docker Compose:
docker compose run pimod pimod.sh examples/RPi-OpenWRT.Pifile
```

### Debian
Of course, Docker isn't really necessary and pimod can also be used on, e.g., a Debian directly:

```sh
sudo apt-get install \
  binfmt-support \
  bmaptool \
  curl \
  exfatprogs \
  fdisk \
  file \
  git \
  kpartx \
  lsof \
  p7zip-full \
  qemu-user-static \
  rsync \
  unzip \
  xz-utils \
  units

sudo ./pimod.sh Pifile
```

### GitHub Actions
Pimod can also be used as a GitHub Action and is available on the [marketplace](https://github.com/marketplace/actions/run-pimod).

```yml
name: tests
on: push

jobs:
  build:
    runs-on: ubuntu-26.04
    steps:
      - name: Checkout repository
        uses: actions/checkout@v6
        with:
          submodules: recursive
      - name: Run pimod OpenWRT example
        uses: Nature40/pimod@HEAD
        with:
          pifile: examples/RPi-OpenWRT.Pifile
```

The action runs pimod via `sudo`, which does not pass the step's environment on.
Variables for the Pifile are listed in `environment`, one per line, like the list form of docker compose's `environment`:
`NAME` forwards `NAME` from the step's environment, `NAME=value` sets it.
Use the `NAME` form for secrets and multi-line values; `NAME=value` holds a single line.

```yml
      - name: Run pimod
        uses: Nature40/pimod@HEAD
        env:
          API_TOKEN: ${{ secrets.API_TOKEN }}
        with:
          pifile: Pifile
          environment: |
            API_TOKEN
            STATION_NAME=station-1
```

Within the image, the variables are available to `RUN` commands, e.g., `RUN sh -c 'echo "$STATION_NAME" > /etc/hostname'`.

With `bmap: true`, the action also creates a [block map](#block-maps) of the image:

```yml
      - name: Run pimod
        uses: Nature40/pimod@HEAD
        with:
          pifile: Pifile
          bmap: true
```

## Pifile
The Pifile contains commands to modify the image.

Those commands are grouped in stages which pimod executes in their corresponding order.

- First, all _setup stage_ commands are being executed to download the base image and configure the output.
- The _prepare stage_ follows which pre-flight commands, e.g., resizing the output image.
- The action happens in the _chroot stage_ where the QEMU chroot is built, commands are executed within, files are copied and so on.
- The _postprocess stage_ might clean up some things while the chroot is still active.
- Finally, the _finalize stage_ runs after teardown for image-level operations such as `SHRINK`.

However, as the Pifile being just a Bash script by itself and the commands are functions, which are loaded in different stages, Bash scripting is possible within the Pifile to some extend.

More internals are documented in our [our scientific paper](https://jonashoechst.de/assets/papers/hoechst2020pimod.pdf).
If you stumble upon details there that you think belong in this README, feel free to create an issue or pull request.

### Example
```
$ cat Upgrade.Pifile
FROM 2018-11-13-raspbian-stretch-lite.img

PUMP 100M

RUN raspi-config nonint do_serial 0

RUN apt-get update
RUN bash -c 'DEBIAN_FRONTEND=noninteractive apt-get -y dist-upgrade'
RUN apt-get install -y sl

# The Upgrade.Pifile will create, called by the following command, a new
# Upgrade.img image based on the given Raspbian image. This image's size is
# increased about 100MB, has an enabled UART/serial output, the latest software
# and sl installed.
$ sudo ./pimod.sh Upgrade.Pifile

# Write the new image to a SD card present at /dev/sdc.
$ dd if=Upgrade.img of=/dev/sdc bs=4M status=progress
```

Further and more expressive examples are available in this repository's `./examples` directory.
Please take a look and feel free to submit your own examples if they are covering a current blind spot.

### Remote URLs and S3
`FROM`, `INCLUDE` and `INSTALL` accept `http://`, `https://` and `ftp://` URLs as well as `s3://BUCKET/KEY` URLs to single objects in S3-compatible object storage.
Remote files are downloaded on the host and cached locally (see `--cache` option).

`s3://` URLs are configured with the standard AWS environment variables of the host:

| Variable | Meaning | Default |
|---|---|---|
| `AWS_ENDPOINT_URL` | Endpoint, e.g., `https://nbg1.your-objectstorage.com` for Hetzner | AWS S3 in the region |
| `AWS_REGION` or `AWS_DEFAULT_REGION` | Region used for signing, e.g., `nbg1` | `us-east-1` |
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | Credentials; without them, requests are not signed, e.g., for public buckets | – |

```sh
export AWS_ENDPOINT_URL=https://nbg1.your-objectstorage.com AWS_REGION=nbg1
export AWS_ACCESS_KEY_ID=... AWS_SECRET_ACCESS_KEY=...
sudo -E ./pimod.sh Pifile
```

```
INSTALL 600 s3://my-bucket/models/model.onnx /opt/models/model.onnx
```

The keys are only used on the host and are not written to the image; like every environment variable of the host, they are visible to `RUN` and `HOST` commands.
Downloaded objects are kept unencrypted in the cache.
Only single objects are supported, not prefixes or "directories".

### Commands
#### Stage independent
##### `INCLUDE PATH_TO_PIFILE`, `INCLUDE URL`
`INCLUDE` includes the provided Pifile in the current one for modularity and re-use.
The included file _has_ to have a `.Pifile` extension which need not be specified.

`INCLUDE` can also accept URLs to remote Pifiles, such as raw GitHub URLs, allowing you to use public modules directly.
Remote Pifiles are cached locally (see `--cache` option) and will be reused on subsequent runs.

```
# Include a local module
INCLUDE modules/setup

# Include a remote module from GitHub (omits Pifile extension)
INCLUDE https://raw.githubusercontent.com/user/repo/main/modules/module
```

#### 1. Setup Stage
##### `FROM PATH_TO_IMAGE [PARTITION_NO]`, `FROM URL [PARTITION_NO]`
`FROM` sets the `SOURCE_IMG` variable to a target.
This might be a local file or a remote URL, which will be downloaded.
This file will become the base for the new image.

By default, the Raspberry Pi's default partition number 2 will be used, but can be altered for other targets.

##### `TO PATH_TO_IMAGE`
`TO` sets the `DEST_IMG` variable to the given file.
This file will contain the new image.
Existing files will be overridden.

Instead of calling `TO`, the Pifile's filename can also indicate the output file, if the Pifile ends with *".Pifile"*.
The part before this suffix will be the new `DEST_IMG`.

If neither `TO` is called nor the Pifile indicates the output, `DEST_IMG` will default to *rpi.img* in the source file's directory.

##### `INPLACE FROM_ARGS...`
`INPLACE` does not create a copy of the image, but performs all further operations on the given image.
This is an alternative to `FROM` and `TO`.

#### 2. Prepare Stage
##### `PUMP SIZE`
`PUMP` increases the image's size about the given amount (suffixes K, M, G are allowed).

##### `ADDPART SIZE PTYPE FS`
`PUMP` appends a partition of the size (suffixes K, M, G are allowed) using a partion type and file system (ext4, exfat, ...).

#### 3. Chroot Stage
##### `INSTALL <MODE> SOURCE DEST`, `INSTALL <MODE> URL DEST`
`INSTALL` installs a given file or directory into the destination in the image.
The optionally permission mode (*chmod*) can be set as the first parameter.

`INSTALL` can also accept a URL as its source, e.g., a release file.
The file is downloaded on the host, so the image does not need `curl` or `wget`, and cached locally (see `--cache` option) like `FROM` images and `INCLUDE` Pifiles.
As the URL is the cache key, this suits URLs whose content does not change, such as versioned release files; a URL like `.../releases/latest/download/...` keeps using the first cached copy until it is deleted from the cache.
A local source starting with `http://`, `https://` or `ftp://` is treated as a URL.

```
INSTALL https://github.com/example/foo/releases/download/1.2.3/foo_1.2.3_arm64.deb /tmp/foo.deb
INSTALL 755 https://github.com/example/bar/releases/download/v1.0/bar-linux-arm64 /usr/bin/bar
```

##### `EXTRACT SOURCE DEST`
`EXTRACT` copies a given file or directory from the image to the destination.

##### `PATH /my/guest/path`
`PATH` adds the given path to an overlaying PATH variable, used within the `RUN` command.

##### `WORKDIR /my/guest/path`
`WORKDIR` sets the working directory within the image.

##### `ENV KEY [VALUE]`
`ENV` either sets or unsets an environment variable to be used within the image.
If two parameters are given, the first is the key and the second the value.
If one parameter is given, the environment variable will be removed.

An environment variable can be either used via `$VAR` within another sub-shell (`sh -c 'echo $VAR'`) or substituted beforehand via `@@VAR@@`.

```
ENV FOO BAR

RUN sh -c 'echo FOO = $FOO'   # FOO = BAR - substituted within a sh in the image
RUN echo FOO = @@FOO@@        # FOO = BAR - substituted beforehand via pimod

ENV FOO
```

##### `RUN CMD [PARAMS...]`
`RUN` executes a command in the chrooted image based on QEMU user emulation.

Caveat: because the Pifile is just a Bash script, pipes do not work as one might suspect.
A possible workaround could be the usage of `bash -c`:

```
RUN bash -c 'hexdump /dev/urandom | head'
```

##### `HOST CMD [PARAMS...]`
`HOST` executed a command on the local host and can be used to prepare files, cross-compile software, etc.

##### `CACHE PATH`, `UNCACHE PATH`
`CACHE` keeps a directory in the image across builds, e.g., a package manager's cache, so packages are not downloaded again on every build.
It bind mounts `${PIMOD_CACHE}/mounts/PATH` (see `--cache` option) onto `PATH` in the image; the image's own content at `PATH` is hidden while the cache is mounted.
`UNCACHE` unmounts it again.

```
CACHE /var/cache/apt/archives
RUN apt-get install -y cowsay
UNCACHE /var/cache/apt/archives

RUN apt-get clean
```

Cleanup steps such as `apt-get clean` must run after `UNCACHE`, as they would otherwise clear the cache instead of the image's copy.
Caches still mounted at the end of the chroot stage are unmounted there with a warning.

`PATH` must be absolute and must not traverse a symlink in the image; use the symlink's target instead.
If `PATH` does not exist in the image, an empty directory is left there.
A new cache directory gets the owner and mode of the image's directory.

Common package manager caches:

| Package manager | Cache path | Keeps packages by default |
|---|---|---|
| apt (Debian, Raspberry Pi OS, Ubuntu) | `/var/cache/apt/archives` | `apt-get`: yes; `apt`: no (`APT::Keep-Downloaded-Packages`) |
| pacman (Arch Linux ARM) | `/var/cache/pacman/pkg` | yes |
| dnf (Fedora, RHEL) | `/var/cache/dnf` (dnf5: `/var/cache/libdnf5`) | no, needs `keepcache=1` |
| zypper (openSUSE) | `/var/cache/zypp/packages` | no, needs `keeppackages` per repository |
| apk (Alpine) | `/var/cache/apk` | only if the cache directory exists |
| pip | `/root/.cache/pip` | yes |

Two builds using the same cache at the same time can conflict, e.g., apt locks its archives directory.
The cache grows without limit; run `apt-get autoclean` while it is mounted or delete `${PIMOD_CACHE}/mounts` to clear it.

#### 4. Postprocess Stage
##### `ZERO`
`ZERO` turns unused space in the root filesystem into zeros.
This allows for better compression of the resulting image, resulting in smaller image files.
Useful when creating images for distribution, and to leave unused space out of a [block map](#block-maps).

For image files, pimod discards the free blocks with `fstrim`, which is fast and leaves holes in the image file, so free space takes up no disk space.
If discard is not supported, e.g., for images on Docker Desktop's file sharing on macOS, or for block devices, free space is filled with zeros instead, which writes all of it.

#### 5. Finalize Stage
##### `SHRINK [SIZE]`
`SHRINK` reduces the image file size by shrinking the filesystem and partition.
The operation performs a filesystem check, resizes the filesystem, updates the partition table, and truncates the image file.

**Without SIZE parameter**: Shrinks to the minimum filesystem size plus a 5% safety buffer to prevent the filesystem from being 100% full.

**With SIZE parameter**: Shrinks the image to the exact target size (suffixes K, M, G are allowed).
The target size must be large enough to contain the minimum required filesystem size plus partition overhead.
If the current image is already smaller than the target size, no action is taken.

Examples:
```sh
SHRINK          # Shrink to minimum size + 5% buffer
SHRINK 2G       # Shrink to exactly 2GB (if possible)
SHRINK 500M     # Shrink to exactly 500MB (if possible)
```

After shrinking, free space in the filesystem is discarded, as resizing moves data blocks.
If discard is not supported, free space is only filled with zeros if `ZERO` was used before.

Note: `SHRINK` cannot be used with block devices, only image files.

### Pifile Extensions
Because the *Pifile* is just a Bash script, some ~~dirty~~ brilliant hacks and extensions are possible.

#### Bulk execution
Sub shells can be used with the `RUN` command.

```sh
RUN sh -c '
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get -y dist-upgrade
apt-get install -y sl
'
```

#### Inplace Files
Here documents can also be used to create files inside of the guest system, e.g., by using `tee` or `dd`.

```bash
RUN tee /bin/example.sh <<EOF
#!/bin/sh

echo "Example output."
EOF
```

## Editor support

Visual Studio Code syntax highlighting for `.Pifile` files lives in [`editors/vscode`](editors/vscode). Open that folder and press F5 to try the extension, or package it with `npx @vscode/vsce package` from that directory.

## pidiff

`pidiff` is a tool that compares two disk images and generates an rsync batch file for incremental updates. This allows you to create update packages that can be applied to running systems without requiring a full image reflash.

### Usage

```
Usage: pidiff.sh [OPTIONS] BASE_IMAGE UPDATED_IMAGE

Compare two disk images and generate an rsync batch file for incremental updates.

Arguments:
  BASE_IMAGE      Path to the base image file
  UPDATED_IMAGE   Path to the updated image file

Options:
  --partition=NUM       Rootfs partition number (default: 2)
  --output=PATH         Output batch file path (default: auto-generated)
  --tar                 Create tar archive containing batch and batch.sh files
  --help                Print this help message
  
  Any other options are passed directly to rsync. For example:
  --exclude-from=FILE   Pass --exclude-from to rsync
  --verbose             Pass --verbose to rsync

Examples:
  pidiff.sh base.img updated.img
  pidiff.sh --tar --output=update.batch base.img updated.img
  pidiff.sh --itemize-changes --exclude="*.pyc" base.img updated.img
```

### How It Works

1. **Mount Images**: `pidiff` mounts both the base and updated images, identifying the rootfs partition (default: partition 2).

2. **Generate Batch File**: It uses `rsync --write-batch` to create an incremental update file that contains only the differences between the two images.

3. **Inject Metadata**: The generated batch script includes metadata extracted from both images:
   - Image paths and timestamps
   - OS version information (`PRETTY_NAME`, `VERSION_ID`, `VERSION_COMMIT`)
   - Rsync version and options used
   - Creation timestamp

4. **Safety Checks**: The generated batch script includes safety checks:
   - Verifies root privileges
   - Validates target directory exists
   - Checks that the target system's OS version matches the base image version

### Output Files

By default, `pidiff` creates two files:
- `*.batch`: The rsync batch file containing the incremental changes
- `*.batch.sh`: An enhanced shell script that applies the update with safety checks

With the `--tar` option, both files are bundled into a single tar archive.

### Applying Updates

To apply an update to a running system:

```sh
# Extract the archive (if using --tar)
tar -xf update.batch.tar

# Run the update script as root
sudo ./update.batch.sh /path/to/target/rootfs
```

The script will verify the target system version matches the base image before applying changes.

### Use Cases

- **OTA Updates**: Create incremental update packages for remote systems
- **Version Control**: Track changes between image versions
- **Selective Updates**: Update only changed files without full reimaging
- **Bandwidth Optimization**: Transfer only differences instead of full images

## Scientific Usage & Citation
If you happen to use pimod in a scientific project, we would very much appreciate if you cited [our scientific paper](https://jonashoechst.de/assets/papers/hoechst2020pimod.pdf):

```bibtex
@inproceedings{hoechst2020pimod,
  author = {{Höchst}, Jonas and Penning, Alvar and Lampe, Patrick and Freisleben, Bernd},
  title = {{PIMOD: A Tool for Configuring Single-Board Computer Operating System Images}},
  booktitle = {{2020 IEEE Global Humanitarian Technology Conference (GHTC 2020)}},
  address = {Seattle, USA},
  days = {29},
  month = oct,
  year = {2020},
  keywords = {Single-Board Computer; Operating System Image; System Provisioning},
}
```

## Notable Mentions
- [vscode-pifile](https://github.com/disaac/vscode-pifile), the language extension this repository's editor support is based on
- [Debian Wiki, qemu-user-static](https://wiki.debian.org/RaspberryPi/qemu-user-static)
- [raspberry-pi-chroot-armv7-qemu.md](https://gist.github.com/jkullick/9b02c2061fbdf4a6c4e8a78f1312a689)
- [chroot-to-pi.sh](https://gist.github.com/htruong/7df502fb60268eeee5bca21ef3e436eb)
- [PiShrink](https://github.com/Drewsif/PiShrink)
- [pi-bootstrap](https://github.com/aniongithub/pi-bootstrap)
